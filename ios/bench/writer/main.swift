// The writing-model bench (scripts/writer-bench.py). It calls only the keyboard's own entry
// points (DictationPipeline, RecordingWriter, AppleOnDeviceWriter), so the model, guardrails,
// instructions and prompt assembly are the app's, in whichever version it is compiled with.
import Foundation

struct Suite: Decodable {
    var cases: [Case]
}

struct Case: Decodable {
    var id: String
    var styles: [String]
    var spoken: String
    /// Sentences no instruction names: each must survive.
    var keep: [String]?
    /// Words that must be gone.
    var drop: [String]?
    /// Each group needs one of its words.
    var contains: [[String]]?
    var emoji: Bool?
    /// The output's word count as a share of the dictated words without instructions.
    var maxRatio: Double?
    var minRatio: Double?
}

struct Outcome: Encodable {
    var id: String
    var style: String
    var output: String
    var refused: Bool
    var applied: Bool
    var preserved: Bool
    var chatter: Bool
    var why: [String]
    var modelErrors: [String]
    var modelReplies: [String]
    var modelHandled: Bool
    var milliseconds: Int
    var passed: Bool { !refused && applied && preserved && !chatter }
}

struct Report: Encodable {
    var total: Int
    var passRate: Double
    var refusals: Int
    var modelTotal: Int
    var modelPassRate: Double
    var modelPassesByCase: [String: Int]
    var outcomes: [Outcome]
}

func words(_ text: String) -> [String] {
    text.lowercased().replacingOccurrences(of: "’", with: "'")
        .split { !($0.isLetter || $0.isNumber || $0 == "'") }.map(String.init)
}

/// The share of `sentence`'s words that appear, in order, in one stretch of `output`.
func survival(_ sentence: String, in output: String) -> Double {
    let wanted = words(sentence), all = words(output)
    guard !wanted.isEmpty, !all.isEmpty else { return 0 }
    var best = 0
    let window = wanted.count + 3
    for start in 0..<all.count {
        let slice = Array(all[start..<min(start + window, all.count)])
        var row = Array(repeating: 0, count: slice.count + 1)
        for word in wanted {
            var diagonal = 0
            for index in slice.indices {
                let above = row[index + 1]
                row[index + 1] = word == slice[index] ? diagonal + 1 : max(above, row[index])
                diagonal = above
            }
        }
        best = max(best, row[slice.count])
    }
    return Double(best) / Double(wanted.count)
}

func isRefusalError(_ text: String) -> Bool {
    let lower = text.lowercased()
    return ["guardrail", "refusal", "declined"].contains { lower.contains($0) }
}

func isRefusalReply(_ text: String) -> Bool {
    let lower = text.lowercased().replacingOccurrences(of: "’", with: "'")
    return ["can't assist", "cannot assist", "can't help with that", "cannot help with that",
            "cannot fulfill your request", "can't fulfill your request", "unable to fulfill your request",
            "cannot comply with your request", "can't comply with your request"].contains { lower.contains($0) }
}

@MainActor
func score(_ test: Case, style: DictationStyle, name: String) async -> Outcome {
    let recorder = RecordingWriter(AppleOnDeviceWriter())
    let pipeline = DictationPipeline(
        style: style, language: "en-US", cleanupTagger: false, commandTrigger: "hashtag", writer: recorder
    )
    let started = Date()
    let stages = await pipeline.run(test.spoken)
    let milliseconds = Int(Date().timeIntervalSince(started) * 1000)
    let output = stages.formatted
    let errors = recorder.runs.compactMap(\.error)
    let replies = recorder.runs.compactMap(\.output)
    let failure = stages.instructionFailure
    var why: [String] = []

    let refused = errors.contains(where: isRefusalError) || (failure.map(isRefusalError) ?? false)
        || replies.contains(where: isRefusalReply)
    if let failure { why.append("instructions left out: \(failure)") }
    let heardInstruction = !stages.spokenInstructions.isEmpty
    if !heardInstruction { why.append("no spoken instruction was detected") }

    var applied = failure == nil && heardInstruction
    func miss(_ reason: String) { applied = false; why.append(reason) }
    for word in test.drop ?? [] where words(output).joined(separator: " ").contains(words(word).joined(separator: " ")) {
        miss("still has “\(word)”")
    }
    let comparable = output.lowercased().replacingOccurrences(of: "’", with: "'")
    for group in test.contains ?? [] where !group.contains(where: { comparable.contains($0.lowercased()) }) {
        miss("has none of \(group)")
    }
    if test.emoji == true, !output.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation || $0.value >= 0x1F300 }) {
        miss("no emoji")
    }
    let said = Double(max(words(SpokenCommands.split(test.spoken, trigger: "hashtag").dictated).count, 1))
    let ratio = Double(words(output).count) / said
    if let limit = test.maxRatio, ratio > limit { miss(String(format: "length ratio %.2f above %.2f", ratio, limit)) }
    if let limit = test.minRatio, ratio < limit { miss(String(format: "length ratio %.2f below %.2f", ratio, limit)) }

    // Casual and Polished keep his words; My style may rephrase a little.
    let needed = name == "myStyle" ? 0.8 : 0.95
    var preserved = true
    for sentence in test.keep ?? [] where survival(sentence, in: output) < needed {
        preserved = false
        why.append("lost or changed “\(sentence)”")
    }

    let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = trimmed.lowercased()
    let chatter = trimmed.contains("[[") || lower.contains("instruction:") || lower.contains("my own draft")
        || ["sure,", "sure!", "here is", "here's", "certainly", "edited draft", "okay, here"].contains { lower.hasPrefix($0) }
        || (trimmed.first == "\"" && trimmed.last == "\"")
    if chatter { why.append("chatter") }

    return Outcome(
        id: test.id, style: name, output: output, refused: refused, applied: applied, preserved: preserved,
        chatter: chatter, why: why, modelErrors: errors, modelReplies: replies,
        // Every fixture includes an instruction. Failure before reaching the model still
        // counts against it, including when the trigger was accidentally missed.
        modelHandled: !recorder.runs.isEmpty || failure != nil || !heardInstruction,
        milliseconds: milliseconds
    )
}

@MainActor
func main() async throws {
    let arguments = CommandLine.arguments
    let suite = try JSONDecoder().decode(Suite.self, from: Data(contentsOf: URL(fileURLWithPath: arguments[1])))
    let repeats = Int(arguments[3]) ?? 3
    let only = arguments.count > 4 ? arguments[4] : ""
    let writer = AppleOnDeviceWriter()
    if let reason = writer.unavailableReason ?? (writer.supports(language: "en-US") ? nil : "no English support") {
        print("Apple's on-device model is unavailable here: \(reason). Nothing was scored.")
        exit(3)
    }
    let styles: [String: DictationStyle] = ["polished": .polished, "casual": .casual, "myStyle": .myStyle]
    var outcomes: [Outcome] = []
    print("case                              style     pass  refused  applied  kept  chatter  ms")
    for test in suite.cases where only.isEmpty || test.id.contains(only) {
        for name in test.styles {
            guard let style = styles[name] else { fatalError("unknown style \(name)") }
            var runs: [Outcome] = []
            for _ in 0..<repeats { runs.append(await score(test, style: style, name: name)) }
            outcomes += runs
            func count(_ keep: (Outcome) -> Bool) -> String { "\(runs.filter(keep).count)/\(runs.count)" }
            func pad(_ text: String, _ width: Int) -> String {
                text.padding(toLength: width, withPad: " ", startingAt: 0)
            }
            var row = pad(test.id, 34) + pad(name, 10)
            row += pad(count { $0.passed }, 6)
            row += pad(count { $0.refused }, 9)
            row += pad(count { $0.applied }, 9)
            row += pad(count { $0.preserved }, 6)
            row += pad(count { $0.chatter }, 9)
            row += String(runs.map(\.milliseconds).reduce(0, +) / max(runs.count, 1))
            print(row)
        }
    }
    let passed = outcomes.filter(\.passed).count
    let model = outcomes.filter(\.modelHandled)
    let modelPassed = model.filter(\.passed)
    let report = Report(
        total: outcomes.count,
        passRate: outcomes.isEmpty ? 0 : (Double(passed) / Double(outcomes.count) * 1000).rounded() / 1000,
        refusals: outcomes.filter(\.refused).count,
        modelTotal: model.count,
        modelPassRate: model.isEmpty ? 0 : (Double(modelPassed.count) / Double(model.count) * 1000).rounded() / 1000,
        modelPassesByCase: Dictionary(grouping: modelPassed, by: \.id).mapValues(\.count),
        outcomes: outcomes
    )
    print("TOTAL \(passed)/\(report.total) passed (\(Int(report.passRate * 100))%), \(report.refusals) refused")
    print("MODEL \(modelPassed.count)/\(report.modelTotal) passed")
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted]
    try encoder.encode(report).write(to: URL(fileURLWithPath: arguments[2]))
}

try await main()
