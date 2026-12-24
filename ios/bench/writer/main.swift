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
    /// "selection" or "lastDictation": `text` is already in the field and `spoken` (the mark and
    /// an instruction, no words of their own) changes it, as the keyboard does.
    var target: String?
    var text: String?
    /// With `text`: the instruction asks for the earlier version back, and this exact text
    /// must come back, not one the model wrote.
    var original: String?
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
        style: style, language: "en-US", cleanupTagger: false, commandTrigger: SpokenMark.word, writer: recorder
    )
    let started = Date()
    // The cases write the spoken mark as {mark}, so the word he chooses (SpokenMark.word) is
    // the only place it is defined.
    let spoken = test.spoken.replacingOccurrences(of: "{mark}", with: SpokenMark.word)
    let stages = await pipeline.run(spoken)
    var output = stages.formatted
    var failure = stages.instructionFailure
    var heardInstruction = !stages.spokenInstructions.isEmpty
    var reference = SpokenCommands.split(spoken, trigger: SpokenMark.word).dictated
    var why: [String] = []
    if let earlier = test.text {
        // Words already in the field, revised by instructions with nothing before them.
        reference = earlier
        heardInstruction = !stages.unplaced.isEmpty
        let instruction = stages.unplaced.joined(separator: "; then ")
        if !stages.formatted.isEmpty { why.append("inserted \"\(stages.formatted)\" for an instruction") }
        if let original = test.original {
            let log = JotChangeLog(defaults: UserDefaults(suiteName: UUID().uuidString))
            log.record(text: earlier, original: original)
            output = SpokenCommands.split(spoken, trigger: SpokenMark.word).asksForOriginal ? (log.original(for: earlier) ?? "") : ""
            if output != original { why.append("the original did not come back exactly") }
        } else if heardInstruction {
            let result = await recorder.revise(earlier, following: instruction, language: "en-US", style: style)
            output = result.output ?? ""
            failure = result.refusal
        }
    }
    let milliseconds = Int(Date().timeIntervalSince(started) * 1000)
    let errors = recorder.runs.compactMap(\.error)
    let replies = recorder.runs.compactMap(\.output)

    let refused = errors.contains(where: isRefusalError) || (failure.map(isRefusalError) ?? false)
        || replies.contains(where: isRefusalReply)
    if let failure { why.append("instructions left out: \(failure)") }
    if !heardInstruction { why.append("no spoken instruction was detected") }

    var applied = failure == nil && heardInstruction && why.allSatisfy { !$0.hasPrefix("the original") && !$0.hasPrefix("inserted") }
    func miss(_ reason: String) { applied = false; why.append(reason) }
    for word in (test.drop ?? []).map({ $0.replacingOccurrences(of: "{mark}", with: SpokenMark.word) }) where words(output).joined(separator: " ").contains(words(word).joined(separator: " ")) {
        miss("still has “\(word)”")
    }
    let comparable = output.lowercased().replacingOccurrences(of: "’", with: "'")
    for group in test.contains ?? [] where !group.contains(where: { comparable.contains($0.lowercased()) }) {
        miss("has none of \(group)")
    }
    if test.emoji == true, !output.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation || $0.value >= 0x1F300 }) {
        miss("no emoji")
    }
    let said = Double(max(words(reference).count, 1))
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

// MARK: Rewrite-prompt comparison (scripts/writer-bench.py compare)

struct EvalCase: Decodable {
    var id: String
    /// What the writer saw, what Gari typed, and his last text.
    var input: String
    var final: String
}

struct Candidate: Decodable {
    var name: String
    var prompt: String
}

/// Word-level edit distance between two texts as a share of the longer one, 0 identical to 1 apart.
func normalisedDistance(_ left: String, _ right: String) -> Double {
    let a = words(left), b = words(right)
    guard !a.isEmpty || !b.isEmpty else { return 0 }
    var row = Array(0...b.count)
    for (i, wordA) in a.enumerated() {
        var diagonal = row[0]
        row[0] = i + 1
        for (j, wordB) in b.enumerated() {
            let above = row[j + 1]
            row[j + 1] = min(above + 1, row[j] + 1, diagonal + (wordA == wordB ? 0 : 1))
            diagonal = above
        }
    }
    return Double(row[b.count]) / Double(max(a.count, b.count))
}

struct CompareCase: Encodable {
    var id: String
    var distance: Double
    /// The model's own reply, before the app's checks may throw it out and fall back to Polished.
    var rawDistance: Double
    var refused: Int
    var fallbacks: Int
    var output: String
}

struct CompareCandidate: Encodable {
    var name: String
    var cases: [CompareCase]
}

/// Runs each candidate's rewrite prompt through the real My style pipeline on every case, as the
/// phone would receive it from thnkr.ing (the vocabulary profile's `rewritePrompt`).
@MainActor
func compare(_ arguments: [String]) async throws {
    let evalLines = try String(contentsOf: URL(fileURLWithPath: arguments[2]), encoding: .utf8)
        .split(separator: "\n").map(String.init)
    let cases = try evalLines.map { try JSONDecoder().decode(EvalCase.self, from: Data($0.utf8)) }
    let candidates = try JSONDecoder().decode([Candidate].self, from: Data(contentsOf: URL(fileURLWithPath: arguments[3])))
    let repeats = Int(arguments[6]) ?? 3
    let writer = AppleOnDeviceWriter()
    if let reason = writer.unavailableReason ?? (writer.supports(language: "en-US") ? nil : "no English support") {
        print("Apple's on-device model is unavailable here: \(reason). Nothing was scored.")
        exit(3)
    }
    var results: [CompareCandidate] = []
    for candidate in candidates {
        let vocabulary = JotVocabulary()
        vocabulary.save(.init(version: 1, entries: [], corrections: [], speechList: nil,
                              rewritePrompt: candidate.prompt.isEmpty ? nil : candidate.prompt), etag: nil)
        var scored: [CompareCase] = []
        for test in cases {
            var distances: [Double] = [], raws: [Double] = [], refusals = 0, fallbacks = 0, last = ""
            for _ in 0..<repeats {
                let recorder = RecordingWriter(AppleOnDeviceWriter())
                let pipeline = DictationPipeline(
                    style: .myStyle, language: "en-US", cleanupTagger: false, commandTrigger: SpokenMark.word, writer: recorder)
                let stages = await pipeline.run(test.input)
                let errors = recorder.runs.compactMap(\.error)
                let replies = recorder.runs.compactMap(\.output)
                if errors.contains(where: isRefusalError) || replies.contains(where: isRefusalReply)
                    || stages.styleFallback?.decline != nil { refusals += 1 }
                if stages.styleFallback != nil { fallbacks += 1 }
                distances.append(normalisedDistance(stages.formatted, test.final))
                raws.append(normalisedDistance(replies.first ?? stages.formatted, test.final))
                last = stages.formatted
            }
            scored.append(.init(id: test.id, distance: distances.reduce(0, +) / Double(distances.count),
                                rawDistance: raws.reduce(0, +) / Double(raws.count),
                                refused: refusals, fallbacks: fallbacks, output: last))
        }
        results.append(.init(name: candidate.name, cases: scored))
    }
    JotVocabulary().save(.init(version: 1, entries: [], corrections: [], speechList: nil, rewritePrompt: nil), etag: nil)

    // Counts only: the first candidate is the current prompt; the others are judged against it.
    struct Summary: Encodable {
        var name: String
        var cases: Int
        var meanDistance: Double
        var meanRawDistance: Double
        var refusals: Int
        var fallbacks: Int
        var worseThanFirst: Int
        var betterThanFirst: Int
    }
    let baseline = results[0]
    let summaries = results.map { result -> Summary in
        var worse = 0, better = 0
        for (mine, base) in zip(result.cases, baseline.cases) {
            if mine.distance > base.distance + 0.001 { worse += 1 } else if mine.distance < base.distance - 0.001 { better += 1 }
        }
        let mean = result.cases.isEmpty ? 0 : result.cases.map(\.distance).reduce(0, +) / Double(result.cases.count)
        return Summary(name: result.name, cases: result.cases.count, meanDistance: (mean * 1000).rounded() / 1000,
                       meanRawDistance: ((result.cases.isEmpty ? 0 : result.cases.map(\.rawDistance).reduce(0, +) / Double(result.cases.count)) * 1000).rounded() / 1000,
                       refusals: result.cases.map(\.refused).reduce(0, +), fallbacks: result.cases.map(\.fallbacks).reduce(0, +),
                       worseThanFirst: worse, betterThanFirst: better)
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(results).write(to: URL(fileURLWithPath: arguments[4]))
    try encoder.encode(summaries).write(to: URL(fileURLWithPath: arguments[5]))
}

@MainActor
func main() async throws {
    let arguments = CommandLine.arguments
    if arguments.count > 1, arguments[1] == "compare" {
        try await compare(arguments)
        return
    }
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
