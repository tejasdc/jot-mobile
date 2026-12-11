import Foundation

/// The words Gari listens for while he writes with his voice, each defined once. Everything
/// that needs the spoken editing mark (the pipeline's split, the live preview's ink, the
/// writer bench, Settings' starting value, the command-word test) reads it from here, so the
/// word he finally chooses is a one-line change below.
nonisolated enum SpokenMark {
    /// Said before a change to what he wrote: "<mark> make that softer".
    static let word = "hashtag"

    /// Ends an instruction in the middle of a recording, so the words after it are writing
    /// again. Optional: stopping the recording ends an instruction too.
    static let endingPhrase = "back to text"

    /// After the mark, an instruction that only means "put it back the way it was".
    static let keepOriginalPhrases = ["keep the original", "keep original", "undo", "undo that", "put it back"]

    /// "<mark> mark this paragraph as the plan": names the paragraph just written.
    static let bookmarkPhrase = "mark this paragraph"
    /// "<mark> go back to the marked paragraph and make it shorter", or "…the plan paragraph…".
    static let returnPhrase = "go back to the"

    /// How a speech engine may write `word` besides the word itself. Only "hashtag" has any:
    /// engines write it as "hash tag" or "#".
    static func spellings(of word: String) -> [String] {
        word.caseInsensitiveCompare("hashtag") == .orderedSame ? ["hash[ -]?tag"] : []
    }

    static func isKeepOriginal(_ instruction: String) -> Bool {
        let plain = instruction.lowercased()
            .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        return keepOriginalPhrases.contains(plain)
    }

    /// What a spoken bookmark instruction asks, or nil when the instruction is not one.
    enum Bookmark: Equatable, Sendable {
        /// Remember the paragraph just written, under `name` when one was spoken.
        case mark(name: String?)
        /// Return to the paragraph marked `name` (nil: the latest), and `then` do this to it.
        case goBack(name: String?, then: String)
    }

    static func bookmark(_ instruction: String) -> Bookmark? {
        let text = instruction.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,!?")))
        let mark = NSRegularExpression.escapedPattern(for: bookmarkPhrase)
        if let match = text.wholeMatch(of: try! Regex("(?i)\\s*\(mark)(?:\\s+(?:as|called|named)\\s+(?:the\\s+)?(.+?))?")) {
            return .mark(name: match.output[1].substring.map { clean(String($0)) })
        }
        let back = NSRegularExpression.escapedPattern(for: returnPhrase)
        if let match = text.wholeMatch(of: try! Regex("(?i)\\s*\(back)\\s+(?:(marked)|(.+?))\\s+paragraph(?:\\s*(?:,|and|then)\\s*(.+))?")) {
            let name = match.output[2].substring.map { clean(String($0)) }
            let then = match.output[3].substring.map { String($0) } ?? ""
            return .goBack(name: name, then: then.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    private static func clean(_ name: String) -> String {
        name.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,!?\"“”")))
            .lowercased()
    }
}
