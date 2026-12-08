import Foundation
import NaturalLanguage

/// Applies spoken edits to the dictation so far. The caller keeps the original
/// transcript and shows failed instructions in history.
enum SpokenDictationCommands {
    static let defaultTrigger = "hashtag"

    struct Result: Equatable, Sendable {
        var text: String
        var failedInstructions: [String] = []
        var hadCommands = false
    }

    static func apply(
        to transcript: String,
        trigger: String = defaultTrigger,
        rewrite: (String, String) async throws -> String?
    ) async throws -> Result {
        let trigger = trigger.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trigger.isEmpty else { return Result(text: transcript) }
        let escaped = NSRegularExpression.escapedPattern(for: trigger)
        let alternatives = trigger.caseInsensitiveCompare(defaultTrigger) == .orderedSame
            ? "(?<![\\p{L}\\p{N}_])\(escaped)(?![\\p{L}\\p{N}_])|(?<!\\S)#"
            : "(?<![\\p{L}\\p{N}_])\(escaped)(?![\\p{L}\\p{N}_])"
        let pattern = try NSRegularExpression(pattern: alternatives, options: .caseInsensitive)
        let markers = pattern.matches(in: transcript, range: NSRange(transcript.startIndex..., in: transcript))
            .compactMap { Range($0.range, in: transcript) }
        guard !markers.isEmpty else { return Result(text: transcript) }

        var result = Result(text: "", hadCommands: true)
        var cursor = transcript.startIndex
        var edits: [(before: String, after: String)] = []

        for (index, marker) in markers.enumerated() {
            try Task.checkCancellation()
            appendSpeech(transcript[cursor..<marker.lowerBound], to: &result.text)
            let limit = index + 1 < markers.count ? markers[index + 1].lowerBound : transcript.endIndex
            let instructionRegion = transcript[marker.upperBound..<limit]
            let end = instructionRegion.firstIndex(where: { ".!?\n".contains($0) }) ?? limit
            let instruction = instructionRegion[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
            cursor = end == limit ? limit : transcript.index(after: end)
            let command = instruction.lowercased()
            let before = result.text

            if command == "undo last command" {
                if let edit = edits.popLast() {
                    let laterSpeech = result.text.dropFirst(edit.after.count)
                    result.text = edit.before
                    appendSpeech(laterSpeech, to: &result.text)
                } else {
                    result.failedInstructions.append(instruction)
                }
                continue
            }

            if command == "new line" || command == "new paragraph" {
                result.text += command == "new line" ? "\n" : "\n\n"
                edits.append((before, result.text))
                continue
            }

            guard !instruction.isEmpty, !result.text.isEmpty,
                  let target = scope(in: result.text, command: command) else {
                result.failedInstructions.append(instruction.isEmpty ? trigger : instruction)
                continue
            }

            let original = String(result.text[target])
            let replacement: String?
            switch deterministicEdit(command: command, instruction: instruction, text: original) {
            case .handled(let value):
                replacement = value
            case .needsModel:
                do {
                    let value = try await rewrite(instruction, original)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    replacement = value.flatMap { $0.isEmpty ? nil : $0 }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    replacement = nil
                }
            }
            try Task.checkCancellation()
            if let replacement {
                result.text.replaceSubrange(target, with: replacement)
                result.text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                edits.append((before, result.text))
            } else {
                result.failedInstructions.append(instruction)
            }
        }
        appendSpeech(transcript[cursor...], to: &result.text)
        result.text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return result
    }

    private static func appendSpeech(_ speech: Substring, to text: inout String) {
        let content = speech.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        if let last = text.last, !last.isWhitespace {
            text += " "
        }
        text += content
    }

    private static func scope(in text: String, command: String) -> Range<String.Index>? {
        let end = text.endIndex
        if command.hasSuffix("everything") || command.hasSuffix("all of it") {
            return text.startIndex..<end
        }
        if command.contains("previous paragraph") {
            let start = text.range(of: "\n\n", options: .backwards)?.upperBound ?? text.startIndex
            return start..<end
        }
        if let count = command.firstMatch(of: /\blast (\d+) words?\b/),
           let number = Int(count.1), number > 0 {
            let words = text.ranges(of: /\S+/)
            guard number <= words.count else { return nil }
            return words[words.count - number].lowerBound..<end
        }
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        return tokenizer.tokens(for: text.startIndex..<end).last
    }

    private enum Edit {
        case handled(String?)
        case needsModel
    }

    private static func deterministicEdit(command: String, instruction: String, text: String) -> Edit {
        if command.firstMatch(of: /^(delete|remove|scratch)(?:\s+(?:(?:the )?previous sentence|(?:the )?previous paragraph|(?:the )?last \d+ words?|that|everything|all of it))?$/) != nil {
            return .handled("")
        }
        if command.hasPrefix("replace "),
           let divider = instruction.range(of: " with ", options: .caseInsensitive) {
            let from = instruction.dropFirst("replace ".count)[..<divider.lowerBound]
            let to = instruction[divider.upperBound...]
            guard !from.isEmpty, !to.isEmpty,
                  let range = text.range(of: String(from), options: .caseInsensitive) else {
                return .handled(nil)
            }
            return .handled(text.replacingCharacters(in: range, with: to))
        }
        let body = text.trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
        switch command {
        case "make that a bullet": return .handled("- " + body)
        case "make that a list": return .handled(makeList(body))
        case "quote that": return .handled("“" + text + "”")
        case "make that a question": return .handled(body + "?")
        default:
            if command.firstMatch(of: /^(?:make )?(?:that )?(?:all caps)(?: .+)?$/) != nil {
                return .handled(text.uppercased())
            }
            if command.firstMatch(of: /^capitali[sz]e(?: .+)?$/) != nil {
                return .handled(text.prefix(1).uppercased() + text.dropFirst())
            }
            return .needsModel
        }
    }

    private static func makeList(_ text: String) -> String {
        let normalized = text.replacingOccurrences(of: " and ", with: ",", options: .caseInsensitive)
        if text.lowercased().hasPrefix("buy "), !text.contains(",") {
            let items = normalized.dropFirst(4).split(whereSeparator: { $0 == "," || $0.isWhitespace })
            return items.map { "- Buy " + $0 }.joined(separator: "\n")
        }
        return normalized.split(separator: ",")
            .map { "- " + $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n")
    }
}
