import Foundation

/// An unfinished word: letters that are no word yet but start common words ("intere" in
/// "looks intere"). The strip leads with the likeliest word they start, and space leaves the
/// letters as typed instead of reading the taps as a shorter word ("inter"). Before this, a
/// vocabulary phrase ("Interest graph") and that shorter reading took both places in the strip,
/// and "interesting" never showed however many letters were typed (Tejas, 2026-12-11).
@MainActor
extension AutocorrectEngine {
    /// The common words `token` starts, likeliest first: the typing model's for this phrase,
    /// then the dictionary's. Empty when `token` is shorter than four letters (too early to
    /// tell a start from a typo), is a word as typed, or starts no common word.
    func unfinishedWordCompletions(for token: String, model: TypingDecoderModel?) -> [String] {
        guard token.count >= 4, token.allSatisfy(\.isLetter), !knowsAsTyped(token) else { return [] }
        let lower = token.lowercased()
        let previous = Self.previousWord(beforeInput ?? "", token: token)
        var words: [String] = []
        if let model, model.language == language.rawValue {
            words = model.completions(of: lower, after: previous, allowing: { mayOffer($0, after: previous) })
                .map { stripSpelling(of: $0) }
        }
        // The dictionary's own order is by frequency; a capitalised entry is a name, not the
        // word being typed.
        words += checker.completions(for: lower)
            .map { SmartPunctuation.plain($0) }
            .filter { $0.first?.isLowercase == true && mayOffer($0, after: previous) }
        var seen: Set<String> = []
        return words
            .filter { $0.count > token.count && $0.lowercased().hasPrefix(lower) && seen.insert($0.lowercased()).inserted }
            .map { Self.matchCase(of: token, onto: $0) }
    }

    /// Whether autocorrect's `fix` for `token` stands: always for the same word with a capital
    /// or accent added ("mary" -> "Mary", "aqui" -> "aquí", "gari" -> "Gari"), and otherwise
    /// only when `token` isn't an unfinished word (`unfinished` empty).
    func keepsFix(_ fix: String, of token: String, unfinished: [String]) -> Bool {
        let fold: (String) -> String = { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        return unfinished.isEmpty || fold(fix) == fold(token)
    }

    /// The strip for an unfinished word: its likeliest word, then a single word of your
    /// vocabulary that it starts, else the next likeliest. Empty when `token` isn't unfinished.
    func unfinishedWordStrip(for token: String, model: TypingDecoderModel?) -> [String] {
        let words = unfinishedWordCompletions(for: token, model: model)
        guard let first = words.first else { return [] }
        let yours = vocabularyCompletion(for: token).flatMap { $0.contains(" ") ? nil : $0 }
        let second = yours ?? words.dropFirst().first
        return [first] + (second.map { [$0] } ?? [])
    }
}
