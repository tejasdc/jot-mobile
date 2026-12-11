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
    /// "<mark> go back to the marked paragraph and make it shorter" / "…the plan paragraph…".
    static let returnPhrase = "go back to the marked paragraph"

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
}
