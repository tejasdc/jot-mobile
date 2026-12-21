import Foundation

/// Follows each dictation Hex inserts until it is sent, the field changes or the keyboard goes
/// away, and reports what became of it: kept, edited (with word pairs), rewritten, undone,
/// deleted, or dictated again. It holds the dictation's text only in memory while it follows it.
@MainActor
final class DictationEditTracker {
    static let redictationWindow: TimeInterval = 20

    /// The text around the cursor, as the host shows it.
    struct Context: Equatable {
        var before: String?
        var after: String?
        var hasText: Bool
        /// The field's identifier, where UIKit names it.
        var document: UUID? = nil
    }

    private struct Tracked {
        let insertion: DictationInsertion
        let heard: String?
        let document: UUID?
        var copy: JotDictationCopy
        var latest: DictationSpan
        /// True once the dictation was seen in place; nothing is reported before that.
        var located = false
        var emptiedAt: TimeInterval?
        var undone = false
    }

    private var tracked: Tracked?
    /// A dictation you removed, held for the redictation window in case you dictate again.
    private var removed: (tracked: Tracked, at: TimeInterval)?
    private let now: () -> TimeInterval
    private let requiresKeyboardEdits: Bool
    var onResult: ((DictationEditResult) -> Void)?
    /// While `onResult` runs: the dictation as the copy of the field last had it.
    private(set) var jotFinalText: String?
    var jotFollowed: (inserted: String, now: String)? { tracked.map { ($0.insertion.inserted, $0.latest.text) } }

    init(requiresKeyboardEdits: Bool = true, now: @escaping () -> TimeInterval = { Date().timeIntervalSince1970 }) {
        self.now = now
        self.requiresKeyboardEdits = requiresKeyboardEdits
    }

    var isTracking: Bool { tracked != nil || removed != nil }

    /// Hex is about to insert `inserted` at the cursor; `context` is the text around it
    /// now. Settles the dictation before, pairing it with this one if you just removed it.
    /// `heard` is the raw transcript, or nil when its words can't be learned from.
    func willInsert(heard: String?, inserted: String, context: Context) {
        let time = now()
        if var previous = tracked {
            tracked = nil
            _ = update(&previous, with: context, fromKeys: false)
            settle(previous, next: inserted, at: time)
        } else if let pending = removed {
            removed = nil
            if time - pending.at <= Self.redictationWindow {
                emit(DictationEditClassifier.redictation(
                    previousHeard: pending.tracked.heard,
                    previousInserted: pending.tracked.insertion.inserted,
                    nextInserted: inserted
                ))
            } else {
                emitRemoval(pending.tracked)
            }
        }
        tracked = Tracked(
            insertion: DictationInsertion(inserted: inserted, before: context.before, after: context.after),
            heard: heard,
            document: context.document,
            copy: JotDictationCopy(inserted: inserted, before: context.before, after: context.after),
            latest: DictationSpan(text: inserted, startIsCertain: true, endIsCertain: true)
        )
        if requiresKeyboardEdits { tracked?.located = true }
    }

    func keyboardEdit(_ context: Context, selected: String?, inserted: String, backspace: Bool) {
        guard var current = tracked, current.document == context.document,
              let span = current.copy.applyKeyboardEdit(before: context.before, after: context.after,
                  selected: selected, inserted: inserted, backspace: backspace) else { return }
        current.latest = span
        current.located = true
        current.emptiedAt = span.hasWords ? nil : now()
        current.undone = false
        tracked = current
    }

    /// The text changed: by Hex's own keys (`fromKeys`) or by the host (cursor moves,
    /// a send that clears the field, another field).
    func observe(_ context: Context, fromKeys: Bool) {
        guard var current = tracked else { return }
        if update(&current, with: context, fromKeys: fromKeys) {
            tracked = current
        } else {
            tracked = nil
            settle(current, next: nil, at: now())
        }
    }

    /// Undo dictation took the dictation back.
    func didUndo() {
        guard var current = tracked else { return }
        current.latest.text = ""
        current.copy.empty()
        current.located = true
        current.undone = true
        current.emptiedAt = now()
        tracked = current
    }

    /// The keyboard is going away, the field changed, or you sent: report everything now.
    func finish(_ context: Context?) {
        if var current = tracked {
            tracked = nil
            if let context {
                _ = update(&current, with: context, fromKeys: false)
            }
            settle(current, next: nil, at: now())
        }
        if let pending = removed {
            removed = nil
            emitRemoval(pending.tracked)
        }
    }

    /// Called on the keyboard's poll: ends the redictation window.
    func tick() {
        let time = now()
        if let pending = removed, time - pending.at > Self.redictationWindow {
            removed = nil
            emitRemoval(pending.tracked)
        }
        if let current = tracked, let emptiedAt = current.emptiedAt, time - emptiedAt > Self.redictationWindow {
            tracked = nil
            emitRemoval(current)
        }
    }

    /// Updates the dictation from the context; false when it can no longer be
    /// followed (another field, or the host cleared this one), so it
    /// settles on what was last seen. Until it was first seen in place, the host may
    /// simply be behind, so it keeps waiting (the keyboard going away ends that).
    private func update(_ current: inout Tracked, with context: Context, fromKeys: Bool) -> Bool {
        // Another field can hold text that looks like an edit of a dictation into an empty one.
        if let was = current.document, let now = context.document, was != now { return false }
        if requiresKeyboardEdits { return context.hasText || !current.latest.hasWords }
        guard context.hasText else {
            guard current.located else { return true }
            // Hex's delete key emptied the field: a deletion. The host emptying it is a send.
            guard fromKeys || !current.latest.hasWords else { return false }
            current.latest.text = ""
            current.copy.empty()
            current.emptiedAt = current.emptiedAt ?? now()
            return true
        }
        // A window that is elsewhere in the field, or can't be placed, changes nothing.
        guard let span = current.copy.observe(before: context.before, after: context.after, fromKeys: fromKeys) else {
            return true
        }
        if span.hasWords {
            current.latest = span
            current.located = true
            current.emptiedAt = nil
            current.undone = false
        } else if current.located {
            // Before it was ever seen in place an empty gap means the host is behind, not a deletion.
            current.latest = span
            current.emptiedAt = current.emptiedAt ?? now()
        }
        return true
    }

    private func settle(_ current: Tracked, next inserted: String?, at time: TimeInterval) {
        guard current.located else { return }
        guard !current.latest.hasWords else {
            jotFinalText = current.latest.text
            defer { jotFinalText = nil }
            emit(DictationEditClassifier.classify(
                heard: current.heard,
                inserted: current.insertion.inserted,
                final: current.latest
            ))
            return
        }
        let emptiedAt = current.emptiedAt ?? time
        if time - emptiedAt > Self.redictationWindow {
            emitRemoval(current)
        } else if let inserted {
            emit(DictationEditClassifier.redictation(
                previousHeard: current.heard,
                previousInserted: current.insertion.inserted,
                nextInserted: inserted
            ))
        } else {
            removed = (current, emptiedAt)
        }
    }

    private func emitRemoval(_ current: Tracked) {
        emit(DictationEditClassifier.classify(
            heard: current.heard,
            inserted: current.insertion.inserted,
            final: DictationSpan(text: "", startIsCertain: true, endIsCertain: true),
            undone: current.undone
        ))
    }

    private func emit(_ result: DictationEditResult?) {
        guard let result else { return }
        onResult?(result)
    }
}
