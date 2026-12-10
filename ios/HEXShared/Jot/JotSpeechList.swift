import Foundation

/// The curated words Parakeet listens for: the ones he picked with Listen for this, and the ones
/// thnkr.ing sends (`speechList`, where a nightly agent adds real mishearings). Separate from the
/// full synced name list, and short on purpose: every word on it is one that could wrongly replace
/// another. Nothing on the phone adds to it by itself.
nonisolated struct JotSpeechList {
    struct Term: Equatable, Sendable {
        var term: String
        /// What the speech model has written for it.
        var heard: [String]
    }

    enum Added: Equatable {
        case added, full
    }

    static let limit = 100
    /// The list or the server's part of it changed, in this process.
    static let changed = Notification.Name("jot.speechList.changed")
    private static let file = "listen-for.json"

    let vocabulary: JotVocabulary

    init(vocabulary: JotVocabulary = JotVocabulary()) { self.vocabulary = vocabulary }

    /// His own words, oldest first.
    var picked: [String] { vocabulary.read(Self.file) ?? [] }

    func isPicked(_ word: String) -> Bool { picked.contains { Self.same($0, word) } }

    func listen(for word: String) -> Added {
        let others = picked.filter { !Self.same($0, word) }
        guard others.count < Self.limit else { return .full }
        write(others + [word])
        return .added
    }

    func stopListening(for word: String) {
        write(picked.filter { !Self.same($0, word) })
    }

    /// What Parakeet is given: his words first, then the server's, each with every mishearing
    /// known for it.
    func terms() -> [Term] {
        let payload = vocabulary.payload
        let served = payload?.speechList ?? []
        var known: [String: [String]] = [:]
        func note(_ term: String, _ heard: [String]?) {
            known[term.lowercased(), default: []] += heard ?? []
        }
        for entry in served { note(entry.term, entry.heard) }
        for entry in payload?.entries ?? [] { note(entry.term, entry.heard) }
        for rule in payload?.corrections ?? [] { note(rule.term, rule.heard) }

        var listed: Set<String> = []
        var terms: [Term] = []
        for word in picked.reversed() + served.map(\.term) {
            let term = word.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty, terms.count < Self.limit, listed.insert(term.lowercased()).inserted else { continue }
            var seen: Set<String> = [term.lowercased()]
            let heard = (known[term.lowercased()] ?? []).filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
            terms.append(Term(term: term, heard: heard))
        }
        return terms
    }

    /// The selection as a word to listen for: a name or short phrase. Parakeet's word list
    /// ignores anything under three characters.
    static func word(from selection: String) -> String? {
        let word = selection.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard (3...60).contains(word.count), word.contains(where: \.isLetter), !word.contains(where: \.isNewline),
              word.split(separator: " ").count <= 4 else { return nil }
        return word
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        a.caseInsensitiveCompare(b) == .orderedSame
    }

    private func write(_ words: [String]) {
        vocabulary.write(words, to: Self.file)
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }
}

/// A long dictation is checked against the list one stretch at a time, so its length costs the
/// keyboard no memory. A stretch fits one 15 s window of the word model with half a second of
/// audio on each side, and ends at the longest pause available.
nonisolated enum JotWordWindows {
    struct Token: Equatable, Sendable {
        var startsWord: Bool
        var start: Double
        var end: Double
    }

    static let seconds = 14.0
    static let margin = 0.5

    static func split(_ tokens: [Token], seconds limit: Double = seconds) -> [Range<Int>] {
        var windows: [Range<Int>] = []
        var first = 0
        while first < tokens.count {
            var end = first + 1
            while end < tokens.count, tokens[end].end - tokens[first].start <= limit { end += 1 }
            if end < tokens.count {
                // Among word starts in the window's second half, the one after the longest pause.
                var best: (index: Int, pause: Double)?
                for index in (first + 1)...end where tokens[index].startsWord
                    && tokens[index].start - tokens[first].start >= limit / 2 {
                    let pause = tokens[index].start - tokens[index - 1].end
                    if best == nil || pause >= best!.pause { best = (index, pause) }
                }
                end = best?.index ?? end
            }
            windows.append(first..<end)
            first = end
        }
        return windows
    }
}
