import Foundation

/// The text before each recent change Gari made to his writing, kept exactly, so "keep the
/// original" puts back what was there and never something regenerated. In the App Group, so a
/// keyboard iOS started afresh still has it.
nonisolated struct JotChangeLog {
    struct Change: Codable, Equatable, Sendable {
        /// What the change left in the field.
        var text: String
        /// What was there before it.
        var original: String
        var date = Date()
    }

    static let key = "jot.changes.recent"
    /// Several, because a dictation, a rewrite and a restore can follow one another.
    static let limit = 8

    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = KeyboardBridge.sharedDefaults) {
        self.defaults = defaults
    }

    var changes: [Change] {
        defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Change].self, from: $0) } ?? []
    }

    /// `text` replaced `original`. A change that left the text as it was is not one.
    func record(text: String, original: String) {
        guard text != original, !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        // A persisted undo cannot restore an exact original if a card needs to be withheld.
        guard JotAutofillPrivacy.redactCardNumbers(text) == text,
              JotAutofillPrivacy.redactCardNumbers(original) == original else { return }
        var all = changes.filter { $0.text != text }
        all.insert(Change(text: text, original: original), at: 0)
        defaults?.set(try? JSONEncoder().encode(Array(all.prefix(Self.limit))), forKey: Self.key)
    }

    /// What was in the field before the change that produced exactly `text`.
    func original(for text: String) -> String? {
        changes.first { $0.text == text }?.original
    }

    /// `text` is gone from the field (put back, or edited): its change is spent.
    func spend(_ text: String) {
        defaults?.set(try? JSONEncoder().encode(changes.filter { $0.text != text }), forKey: Self.key)
    }
}
