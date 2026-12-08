import Foundation
import NaturalLanguage

/// Settings › Dictation › Command word, in the shared App Group. "hashtag" by default;
/// empty turns spoken commands off.
nonisolated struct SpokenCommandSettings {
    static let triggerKey = "jot.spokenCommands.trigger"
    static let defaultTrigger = "hashtag"

    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = KeyboardBridge.sharedDefaults) {
        self.defaults = defaults
    }

    var trigger: String {
        get { defaults?.string(forKey: Self.triggerKey) ?? Self.defaultTrigger }
        nonmutating set {
            defaults?.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.triggerKey)
        }
    }
}

/// Edits spoken in the middle of a dictation: the command word, then an instruction up to the
/// end of that sentence, applied to what was said before it. The instruction never reaches the
/// output; one that can't be applied leaves the text as spoken and is reported.
nonisolated enum SpokenCommands {
    struct Result: Equatable, Sendable {
        var text: String
        var failedInstructions: [String] = []
        var hadCommands = false

        @MainActor
        func cleaned(
            tidy: (String) async -> String,
            refine: ((String) async -> String)?
        ) async -> (tagged: String, refined: String) {
            guard hadCommands else {
                let tagged = await tidy(text)
                return (tagged, await refine?(tagged) ?? tagged)
            }

            var lines: [String] = []
            for line in text.components(separatedBy: "\n") {
                lines.append(SpokenCommands.isBullet(line) ? line : await tidy(line))
            }
            let tagged = lines.joined(separator: "\n")
            // Apple Intelligence's cleanup would flatten the lines a command made.
            return (tagged, tagged)
        }
    }

    /// Applies an instruction the closed library doesn't know to the scoped text; nil if it can't.
    typealias Rewrite = @MainActor (_ instruction: String, _ text: String) async -> String?

    @MainActor
    static func apply(to transcript: String, trigger: String, language: String, writer: any OnDeviceWriting) async -> Result {
        guard !trigger.isEmpty else { return Result(text: transcript) }
        return await apply(to: transcript, trigger: trigger) { instruction, text in
            await writer.apply(instruction: instruction, to: text, language: language)
        }
    }

    static func formatPreservingBullets(_ text: String, using format: (String) -> String) -> String {
        text.components(separatedBy: "\n").map { isBullet($0) ? $0 : format($0) }.joined(separator: "\n")
    }

    private static func isBullet(_ line: String) -> Bool { line.hasPrefix("- ") }

    /// The stretches of `transcript` that are commands (command word through instruction), for
    /// live words to mark while speaking.
    static func commandRanges(in transcript: String, trigger: String) -> [Range<String.Index>] {
        let markers = markers(in: transcript, trigger: trigger)
        return markers.enumerated().map { index, marker in
            let limit = index + 1 < markers.count ? markers[index + 1].lowerBound : transcript.endIndex
            let parsed = instruction(in: transcript, from: marker.upperBound, to: limit)
            return marker.lowerBound..<parsed.resume
        }
    }

    @MainActor
    static func apply(
        to transcript: String,
        trigger: String = SpokenCommandSettings.defaultTrigger,
        rewrite: Rewrite
    ) async -> Result {
        let markers = markers(in: transcript, trigger: trigger)
        guard !markers.isEmpty else { return Result(text: transcript) }

        var result = Result(text: "", hadCommands: true)
        var cursor = transcript.startIndex
        var edits: [(before: String, after: String)] = []

        for (index, marker) in markers.enumerated() {
            if cursor < marker.lowerBound {
                appendSpeech(transcript[cursor..<marker.lowerBound], to: &result.text, beforeCommand: true)
            }
            let limit = index + 1 < markers.count ? markers[index + 1].lowerBound : transcript.endIndex
            let parsed = instruction(in: transcript, from: marker.upperBound, to: limit)
            cursor = parsed.resume
            let spoken = parsed.text
            let command = normalized(spoken)
            let before = result.text

            if matches(command, "undo( the)?( last)?( command| that)?") {
                if let edit = edits.popLast() {
                    // Keeps what was said after the edit being undone.
                    let later = result.text.hasPrefix(edit.after) ? String(result.text.dropFirst(edit.after.count)) : ""
                    result.text = edit.before
                    appendSpeech(later[...], to: &result.text)
                } else {
                    result.failedInstructions.append(spoken)
                }
                continue
            }

            if matches(command, "(a )?new ?(line|paragraph)") {
                if !result.text.isEmpty {
                    result.text = trimmingTrailingSpace(result.text) + (command.hasSuffix("line") ? "\n" : "\n\n")
                    edits.append((before, result.text))
                }
                continue
            }

            if let swap = replacement(in: spoken) {
                if let range = lastOccurrence(of: swap.old, in: result.text) {
                    result.text.replaceSubrange(range, with: swap.new)
                    edits.append((before, result.text))
                } else {
                    result.failedInstructions.append(spoken)
                }
                continue
            }

            guard !command.isEmpty, let target = scope(in: result.text, command: command) else {
                result.failedInstructions.append(spoken.isEmpty ? trigger : spoken)
                continue
            }
            let original = String(result.text[target])
            let edited: String?
            if let known = deterministic(command, on: original) {
                edited = known
            } else {
                let value = await rewrite(spoken, original)?.trimmingCharacters(in: .whitespacesAndNewlines)
                edited = value.flatMap { $0.isEmpty ? nil : $0 }
            }
            guard var edited else {
                result.failedInstructions.append(spoken)
                continue
            }
            // A list starts on its own line.
            if edited.hasPrefix("- "), target.lowerBound > result.text.startIndex,
               result.text[result.text.index(before: target.lowerBound)] != "\n" {
                edited = "\n" + edited
                var head = String(result.text[..<target.lowerBound])
                head = trimmingTrailingSpace(head)
                result.text = head + edited + String(result.text[target.upperBound...])
            } else {
                result.text.replaceSubrange(target, with: edited)
            }
            result.text = trimmingTrailingSpace(result.text)
            edits.append((before, result.text))
        }
        if cursor < transcript.endIndex {
            appendSpeech(transcript[cursor...], to: &result.text)
        }
        result.text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return result
    }

    // MARK: - Parsing

    private static func markers(in transcript: String, trigger: String) -> [Range<String.Index>] {
        let trigger = trigger.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trigger.isEmpty else { return [] }
        let boundaryBefore = "(?<![\\p{L}\\p{N}_])"
        let boundaryAfter = "(?![\\p{L}\\p{N}_])"
        let pattern: String
        if trigger.caseInsensitiveCompare(SpokenCommandSettings.defaultTrigger) == .orderedSame {
            // Speech engines write it as "hashtag", "hash tag" or "#"; "#1" is a number.
            pattern = "\(boundaryBefore)hash[ -]?tag\(boundaryAfter)|(?<!\\S)#(?!\\d)"
        } else {
            pattern = boundaryBefore + NSRegularExpression.escapedPattern(for: trigger) + boundaryAfter
        }
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        return regex.matches(in: transcript, range: NSRange(transcript.startIndex..., in: transcript))
            .compactMap { Range($0.range, in: transcript) }
    }

    /// The instruction after a command word: to the end of its sentence, or to a comma when
    /// what comes before the comma is already a whole known command, so speech after it
    /// isn't taken as part of the instruction.
    private static func instruction(
        in transcript: String, from start: String.Index, to limit: String.Index
    ) -> (text: String, resume: String.Index) {
        // The engine may put punctuation right after the command word.
        var begin = start
        while begin < limit, transcript[begin].isWhitespace || ",.:;-".contains(transcript[begin]) {
            begin = transcript.index(after: begin)
        }
        var index = begin
        var end = limit
        var resume = limit
        while index < limit {
            let character = transcript[index]
            let next = transcript.index(after: index)
            let endsSentence = character == "\n" || character == "。"
                || (".!?".contains(character) && (next >= transcript.endIndex || transcript[next].isWhitespace))
            let endsKnownCommand = character == ","
                && isWholeKnownCommand(normalized(String(transcript[begin..<index])))
            if endsSentence || endsKnownCommand {
                end = index
                resume = next
                break
            }
            index = next
        }
        let text = transcript[begin..<end]
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",:;")))
        return (text, resume)
    }

    private static let numberWords = [
        "one": "1", "two": "2", "three": "3", "four": "4", "five": "5",
        "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10",
    ]

    private static func normalized(_ instruction: String) -> String {
        var words = instruction.lowercased()
            .replacingOccurrences(of: ",", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .map { numberWords[String($0)] ?? String($0) }
        while words.first == "please" || words.first == "actually" { words.removeFirst() }
        while words.last == "please" { words.removeLast() }
        return words.joined(separator: " ")
    }

    // MARK: - The closed library

    private static let target = "(that|this|it|everything|all of it|all|((the|that) )?((last|previous) )?(sentence|paragraph|word|\\d+ words?))"
    private static let deleteCommand = "(delete|remove|scratch)( \(target))?"
    private static let listCommand = "(make|turn) \(target) (in)?(to )?a (bulleted |bullet )?list"
    private static let bulletCommand = "(make|turn) \(target) (in)?(to )?a bullet( point)?"
    private static let questionCommand = "(make|turn) \(target) (in)?(to )?a question"
    private static let quoteCommand = "quote( \(target))?|put \(target) in quotes"
    private static let capitalizeCommand = "capitali[sz]e( \(target))?"
    private static let capsCommand = "((make|put) \(target) (in )?)?all[ -]?caps|all[ -]?caps( \(target))?|uppercase( \(target))?"

    private static func matches(_ command: String, _ pattern: String) -> Bool {
        command.range(of: "^(?:\(pattern))$", options: .regularExpression) != nil
    }

    private static func isWholeKnownCommand(_ command: String) -> Bool {
        [deleteCommand, listCommand, bulletCommand, questionCommand, quoteCommand, capitalizeCommand, capsCommand,
         "(a )?new ?(line|paragraph)", "undo( the)?( last)?( command| that)?"]
            .contains { matches(command, $0) }
    }

    /// The library's edit of the scoped text, or nil when the instruction needs the model.
    private static func deterministic(_ command: String, on text: String) -> String? {
        let body = text.trimmingCharacters(in: CharacterSet(charactersIn: ".!?,;: "))
        if matches(command, deleteCommand) { return "" }
        if matches(command, listCommand) { return list(body) }
        if matches(command, bulletCommand) { return "- " + body }
        if matches(command, questionCommand) { return body + "?" }
        if matches(command, quoteCommand) { return "“" + text + "”" }
        if matches(command, capsCommand) { return text.uppercased() }
        if matches(command, capitalizeCommand) { return text.prefix(1).uppercased() + text.dropFirst() }
        return nil
    }

    /// Bullets from items said with commas; nil without them, as only the model can tell
    /// where "milk eggs and bread" divides.
    private static func list(_ text: String) -> String? {
        var items = text.split(whereSeparator: { $0 == "," || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard items.count > 1, var last = items.popLast() else { return nil }
        if last.lowercased().hasPrefix("and ") {
            last = String(last.dropFirst(4))
            items.append(last)
        } else if let and = last.range(of: " and ", options: .caseInsensitive) {
            items.append(String(last[..<and.lowerBound]))
            items.append(String(last[and.upperBound...]))
        } else {
            items.append(last)
        }
        return items.map { "- " + $0 }.joined(separator: "\n")
    }

    private static func replacement(in instruction: String) -> (old: String, new: String)? {
        guard let verb = instruction.range(of: "replace ", options: [.caseInsensitive, .anchored]),
              let divider = instruction.range(of: " with ", options: .caseInsensitive, range: verb.upperBound..<instruction.endIndex)
        else { return nil }
        let old = String(instruction[verb.upperBound..<divider.lowerBound])
        let new = String(instruction[divider.upperBound...])
        return old.isEmpty || new.isEmpty ? nil : (old, new)
    }

    /// The last time `phrase` was said, as whole words.
    private static func lastOccurrence(of phrase: String, in text: String) -> Range<String.Index>? {
        let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: phrase) + "(?![\\p{L}\\p{N}])"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).last
        else { return nil }
        return Range(match.range, in: text)
    }

    // MARK: - Scope

    /// What the instruction acts on: the previous sentence unless it names something else.
    private static func scope(in text: String, command: String) -> Range<String.Index>? {
        let end = trimmingTrailingSpace(text).endIndex
        guard end > text.startIndex else { return nil }
        if command.range(of: "\\b(everything|all of it)\\b", options: .regularExpression) != nil
            || matches(command, "(delete|remove|scratch) all") {
            return text.startIndex..<end
        }
        if command.range(of: "\\bparagraph\\b", options: .regularExpression) != nil {
            let start = text.range(of: "\n\n", options: .backwards, range: text.startIndex..<end)?.upperBound
            return (start ?? text.startIndex)..<end
        }
        if let found = command.range(of: "\\b(last|previous) (\\d+ )?words?\\b", options: .regularExpression) {
            let count = command[found].split(separator: " ").compactMap { Int($0) }.first ?? 1
            let words = text[..<end].ranges(of: /\S+/)
            guard count > 0, count <= words.count else { return nil }
            return words[words.count - count].lowerBound..<end
        }
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        guard let sentence = tokenizer.tokens(for: text.startIndex..<end).last else { return nil }
        // Not the line break before it.
        var start = sentence.lowerBound
        while start < end, text[start].isWhitespace { start = text.index(after: start) }
        return start..<end
    }

    // MARK: - Joining

    private static func trimmingTrailingSpace(_ text: String) -> String {
        var text = text
        while text.last == " " || text.last == "\t" { text.removeLast() }
        return text
    }

    private static func appendSpeech(_ speech: Substring, to text: inout String, beforeCommand: Bool = false) {
        var content = speech.trimmingCharacters(in: .whitespacesAndNewlines)
        // "bread, hashtag make that a list": the comma led into the command.
        if beforeCommand {
            while let last = content.last, ",;:".contains(last) { content.removeLast() }
        }
        guard !content.isEmpty else { return }
        if let last = text.last, !last.isWhitespace {
            let endsInBullet = text.split(separator: "\n").last?.hasPrefix("- ") == true
            text += endsInBullet ? "\n" : " "
        }
        text += content
    }
}
