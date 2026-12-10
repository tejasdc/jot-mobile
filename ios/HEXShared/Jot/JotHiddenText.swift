import Foundation

/// The field as the keyboard has it: only the text near the cursor, caught up a moment after
/// each move or deletion.
@MainActor
protocol JotField: AnyObject {
    var documentContextBeforeInput: String? { get }
    var documentContextAfterInput: String? { get }
    var documentIdentifier: UUID? { get }
    func insertText(_ text: String)
    func deleteBackward()
    func adjustTextPosition(byCharacterOffset offset: Int)
}

/// Replaces a stretch of text ending at the cursor that is too long for the field to show at
/// once. The cursor walks back through it first, matching every window against the text, and
/// only a stretch matched all the way is deleted, again window by window. Any mismatch leaves
/// the field's text as it was.
@MainActor
struct JotHiddenText {
    private let field: any JotField
    private let text: [Character]
    /// What stood either side of the text when it went in.
    private let before: String
    private let after: [Character]
    private let document: UUID?
    private let pause: () async -> Void

    init(
        _ text: String, before: String, after: String, in field: any JotField,
        pause: @escaping () async -> Void = { try? await Task.sleep(for: .milliseconds(30)) }
    ) {
        self.field = field
        self.text = Array(text)
        self.before = before
        self.after = Array(after)
        document = field.documentIdentifier
        self.pause = pause
    }

    /// Whether the cursor may be at the end of `text` with only that end of it showing.
    static func partlyShown(_ text: String, after: String, in field: any JotField) -> Bool {
        let shown = field.documentContextBeforeInput ?? ""
        let following = field.documentContextAfterInput ?? ""
        guard following.hasPrefix(after) || after.hasPrefix(following) else { return false }
        // At the start of a line some fields show nothing before the cursor.
        guard !shown.isEmpty else { return text.last?.isNewline == true }
        return shown.count < text.count && text.hasSuffix(shown)
    }

    /// `replacement` in place of the text. False when the field didn't match, with its text
    /// unchanged. `willDelete` runs once the whole stretch has matched.
    func replace(with replacement: String, willDelete: () -> Void = {}) async -> Bool {
        guard await matches() else { return false }
        willDelete()
        var removed = 0
        while removed < text.count {
            let end = text.count - removed
            guard let shown = window(at: end, following: after[...]) else { break }
            // A line break or space the field hides is the only thing deleted unseen.
            guard shown.before > 0 || text[end - 1].isWhitespace else { break }
            let count = max(1, shown.before)
            let caughtUp = await change(crossing: text[(end - count)..<end]) {
                for _ in 0..<count { field.deleteBackward() }
            }
            removed += count
            guard caughtUp else { break }
            if removed == text.count {
                field.insertText(replacement)
                return true
            }
        }
        if removed > 0, field.documentIdentifier == document {
            field.insertText(String(text[(text.count - gone(of: removed))...]))
        }
        return false
    }

    /// How many of `asked` deletions the field took, by where its text now ends, so putting
    /// them back never writes a stretch twice.
    private func gone(of asked: Int) -> Int {
        guard !(field.documentContextBeforeInput ?? "").isEmpty else { return asked }
        return (0...asked).reversed().first { window(at: text.count - $0, following: after[...]) != nil } ?? asked
    }

    /// Walks the cursor back through the text and then to its end again, changing nothing.
    private func matches() async -> Bool {
        // Distances are counted in characters back from the text's end.
        var cursor = 0
        var seen = 0
        var all = false
        while let shown = window(at: text.count - cursor, following: text[(text.count - cursor)...] + after) {
            guard blank(seen, cursor - shown.after) else { break }
            seen = max(seen, cursor + shown.before)
            if seen == text.count || (shown.before == 0 && blank(seen, text.count)) {
                all = true
                break
            }
            let next = min(text.count, max(seen, cursor + 1))
            guard await move(from: cursor, to: next) else { break }
            cursor = next
        }
        while cursor > 0 {
            // Never past what the field shows, or it may drop the move.
            let next = cursor - max(1, min((field.documentContextAfterInput ?? "").count, cursor))
            guard await move(from: cursor, to: next) else { return false }
            cursor = next
        }
        return all && field.documentIdentifier == document
    }

    /// How much of the text shows either side of a cursor at `index` in it, or nil when what
    /// the field shows is something else.
    private func window(at index: Int, following: ArraySlice<Character>) -> (before: Int, after: Int)? {
        guard field.documentIdentifier == document else { return nil }
        let shownBefore = Array(field.documentContextBeforeInput ?? "")
        let shownAfter = Array(field.documentContextAfterInput ?? "")
        let head = text[..<index]
        if shownBefore.count <= head.count {
            guard head.suffix(shownBefore.count).elementsEqual(shownBefore) else { return nil }
        } else {
            guard shownBefore.suffix(head.count).elementsEqual(head) else { return nil }
            let earlier = String(shownBefore.dropLast(head.count))
            guard earlier.hasSuffix(before) || before.hasSuffix(earlier) else { return nil }
        }
        let common = min(shownAfter.count, following.count)
        guard following.prefix(common).elementsEqual(shownAfter.prefix(common)) else { return nil }
        return (min(shownBefore.count, head.count), shownAfter.count)
    }

    /// Whether the characters between two distances are none, or a little white space.
    private func blank(_ from: Int, _ to: Int) -> Bool {
        guard to > from else { return true }
        return to - from <= 2 && text[(text.count - to)..<(text.count - from)].allSatisfy(\.isWhitespace)
    }

    private func move(from: Int, to: Int) async -> Bool {
        let crossed = text[(text.count - max(from, to))..<(text.count - min(from, to))]
        let units = String(crossed).utf16.count
        return await change(crossing: crossed) {
            field.adjustTextPosition(byCharacterOffset: to > from ? -units : units)
        }
    }

    /// Acts, then waits for the field to show something else. Across a blank line it may look
    /// the same; anywhere else, unchanged means the field didn't follow.
    private func change(crossing: ArraySlice<Character>, _ act: () -> Void) async -> Bool {
        let was = [field.documentContextBeforeInput ?? "", field.documentContextAfterInput ?? ""]
        let blank = crossing.count <= 2 && crossing.allSatisfy(\.isWhitespace)
        act()
        for _ in 0..<(blank ? 5 : 30) {
            await pause()
            if [field.documentContextBeforeInput ?? "", field.documentContextAfterInput ?? ""] != was {
                return field.documentIdentifier == document
            }
        }
        return blank && field.documentIdentifier == document
    }
}
