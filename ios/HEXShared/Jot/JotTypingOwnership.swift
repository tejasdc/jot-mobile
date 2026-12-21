import Foundation

/// Tracks only the contiguous text that the keyboard can attribute to its own direct edits.
/// The host context, cursor side, and field identifier are anchors, not retained text.
struct JotTypingOwnership {
    private var beforeSnapshot: String?
    private var ownedSuffix: String?
    private var afterAnchor: String?
    private var documentIdentifier: UUID?

    mutating func owns(_ text: String?, before: String?, after: String?, document: UUID?) -> Bool {
        guard let text, !text.isEmpty,
              let owned = ownedContext(before: before, after: after, document: document) else { return false }
        return owned.hasSuffix(text)
    }

    mutating func ownedContext(before: String?, after: String?, document: UUID?) -> String? {
        guard let before, let beforeSnapshot,
              documentIdentifier == document,
              Self.snapshot(after ?? "") == afterAnchor,
              Self.snapshot(before) == beforeSnapshot,
              let ownedSuffix, !ownedSuffix.isEmpty,
              before.hasSuffix(ownedSuffix) else {
            reset()
            return nil
        }
        return ownedSuffix
    }

    mutating func noteEdit(
        inserted: String, backspace: Bool, before originalBefore: String?, after: String?,
        document: UUID?, hasText: Bool, selectedText: String?
    ) {
        guard let before = originalBefore ?? (!hasText ? "" : nil) else { reset(); return }
        let continuous = beforeSnapshot == Self.snapshot(before) && documentIdentifier == document
        if backspace {
            guard selectedText?.isEmpty != false, continuous,
                  let suffix = ownedSuffix, !suffix.isEmpty, before.last == suffix.last else {
                reset()
                return
            }
            let nextBefore = String(before.dropLast())
            let nextSuffix = String(suffix.dropLast())
            beforeSnapshot = Self.snapshot(nextBefore)
            ownedSuffix = nextSuffix.isEmpty ? nil : nextSuffix
            afterAnchor = Self.snapshot(after ?? "")
            documentIdentifier = document
            return
        }
        guard !inserted.isEmpty else { return }
        let base = continuous ? (ownedSuffix ?? "") : ""
        ownedSuffix = String((base + inserted).suffix(256))
        beforeSnapshot = Self.snapshot(before + inserted)
        afterAnchor = Self.snapshot(after ?? "")
        documentIdentifier = document
    }

    mutating func noteReplacement(
        before: String?, replaced: String, inserted: String, wasOwned: Bool,
        after: String?, document: UUID?
    ) {
        guard wasOwned, let before, let ownedSuffix,
              documentIdentifier == document,
              beforeSnapshot == Self.snapshot(before), ownedSuffix.hasSuffix(replaced),
              before.hasSuffix(replaced) else { reset(); return }
        let next = String((String(ownedSuffix.dropLast(replaced.count)) + inserted).suffix(256))
        let nextBefore = String(before.dropLast(replaced.count)) + inserted
        beforeSnapshot = Self.snapshot(nextBefore)
        self.ownedSuffix = next.isEmpty ? nil : next
        afterAnchor = Self.snapshot(after ?? "")
        documentIdentifier = document
    }

    mutating func reset(document: UUID? = nil) {
        beforeSnapshot = nil
        ownedSuffix = nil
        afterAnchor = nil
        documentIdentifier = document
    }

    private static func snapshot(_ text: String) -> String { String(text.suffix(256)) }
}
