import Foundation

/// A paragraph he named while writing ("mark this paragraph as the plan") and where it went,
/// so "go back to the plan paragraph and make it shorter" finds it later. In the App Group.
nonisolated struct JotBookmark: Codable, Equatable, Sendable {
    /// Lowercased; nil when he marked it without a name.
    var name: String?
    var paragraph: String
    /// The dictation holding the paragraph, with the text around it, to find it in its field.
    var dictation: JotLastDictation
    var date = Date()
}

/// What was said to mark a paragraph, before it is placed in a dictation.
nonisolated struct JotBookmarkMark: Codable, Equatable, Sendable {
    var name: String?
    var paragraph: String
}

nonisolated struct JotBookmarks {
    static let key = "jot.bookmarks"
    static let limit = 8

    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = KeyboardBridge.sharedDefaults) {
        self.defaults = defaults
    }

    var all: [JotBookmark] {
        defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([JotBookmark].self, from: $0) } ?? []
    }

    /// Marking a name again moves it to the new paragraph; an unnamed mark replaces the last unnamed one.
    func save(_ mark: JotBookmarkMark, in dictation: JotLastDictation) {
        // Matching a bookmarked paragraph requires exact text. A redacted marker could
        // match somewhere else, so skip it rather than save the card number.
        guard JotAutofillPrivacy.redactCardNumbers(mark.paragraph) == mark.paragraph,
              JotAutofillPrivacy.redactCardNumbers(mark.name ?? "") == (mark.name ?? "") else { return }
        var kept = all.filter { $0.name != mark.name }
        kept.insert(JotBookmark(name: mark.name, paragraph: mark.paragraph, dictation: dictation), at: 0)
        defaults?.set(try? JSONEncoder().encode(Array(kept.prefix(Self.limit))), forKey: Self.key)
    }

    /// The paragraph marked `name`; the latest one when no name was spoken.
    func find(_ name: String?) -> JotBookmark? {
        guard let name else { return all.first }
        return all.first { $0.name == name }
    }

    /// The paragraph of `text` the words `said` were about: the one sharing most of their words,
    /// and at least half of them. Nil when none does.
    static func paragraph(of text: String, matching said: String) -> String? {
        let paragraphs = text.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard paragraphs.count > 1 else { return paragraphs.first ?? nil }
        let wanted = Set(MyStyleRules.words(said))
        guard !wanted.isEmpty else { return nil }
        let scored = paragraphs.map { paragraph in
            (paragraph, Double(Set(MyStyleRules.words(paragraph)).intersection(wanted).count) / Double(wanted.count))
        }
        guard let best = scored.max(by: { $0.1 < $1.1 }), best.1 >= 0.5 else { return nil }
        return best.0
    }
}
