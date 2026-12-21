import Foundation

/// Keeps card-like number runs out of the keyboard's learned word pairs. An affected pair is
/// discarded rather than replaced with a teachable placeholder, since these records feed live
/// suggestions as well as the file on disk.
nonisolated enum JotTypingJournalPrivacy {
    static func redact(_ snapshot: TypingJournalSnapshot) -> TypingJournalSnapshot {
        var safe = snapshot
        safe.corrections = snapshot.corrections.filter {
            isSafe($0.typed) && isSafe($0.final)
        }
        safe.dictationFixes = snapshot.dictationFixes.filter {
            isSafe($0.heard) && isSafe($0.inserted) && isSafe($0.meant)
                && isSafe($0.before ?? "") && isSafe($0.after ?? "")
        }
        return safe
    }

    static func redact(_ result: DictationEditResult) -> DictationEditResult {
        var safe = result
        safe.pairs = result.pairs.filter {
            isSafe($0.heard) && isSafe($0.inserted) && isSafe($0.meant)
                && isSafe($0.before ?? "") && isSafe($0.after ?? "")
        }
        return safe
    }

    static func isSafe(_ text: String) -> Bool {
        JotAutofillPrivacy.redactCardNumbers(text) == text
    }
}
