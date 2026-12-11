import UIKit
import UniformTypeIdentifiers

extension UIPasteboard {
    /// Whether Paste has something to type: text, a link or formatted text, and not a file's
    /// path. Reads type names only, which iOS answers without telling the person.
    var jotHasText: Bool {
        guard hasStrings || hasURLs || JotClipboardText.formattedOnlyType(types) != nil else { return false }
        return !types.contains(UTType.fileURL.identifier)
    }
}

/// Jot's side of the keyboard's Paste chip: formatted-text copies, and what each dictation's
/// record says about the clipboard, which is how we learn what an app that can't be run in
/// the Simulator (Gmail) puts there.
@MainActor
enum JotClipboard {
    /// Whether the field was empty when the strip last looked outside a recording: Type as I
    /// speak's own words must not read as a field that already had text.
    private(set) static var fieldWasEmpty: Bool?

    static func noteField(empty: Bool, recording: Bool) {
        if !recording { fieldWasEmpty = empty }
    }

    /// One read of one representation. Nil when iOS gave nothing (Don't Allow).
    static func formattedText(_ pasteboard: UIPasteboard, type: String) -> String? {
        guard let data = pasteboard.data(forPasteboardType: type) else { return nil }
        switch type {
        case JotClipboardText.html: return JotClipboardText.text(fromHTML: data)
        case JotClipboardText.webArchive: return JotClipboardText.text(fromWebArchive: data)
        default:
            let kind: NSAttributedString.DocumentType = type == JotClipboardText.flatRTFD ? .rtfd : .rtf
            let rich = try? NSAttributedString(data: data, options: [.documentType: kind], documentAttributes: nil)
            return JotClipboardText.tidied(richText: rich?.string ?? "")
        }
    }

    /// Type names, counts and the chip's own bookkeeping: never the contents.
    static func evidence(
        pasteboard: UIPasteboard = .general,
        tracker: KeyboardClipboardTracker = KeyboardClipboardTracker(),
        now: Date = Date()
    ) -> DictationRecord.Clipboard {
        var seen = Set<String>()
        let types = (pasteboard.types(forItemSet: nil) ?? []).joined().filter { seen.insert($0).inserted }
        let history = tracker.jotHistory(of: pasteboard.changeCount)
        var reasons: [DictationRecord.Clipboard.NotOffered] = []
        if !pasteboard.jotHasText { reasons.append(.noTextType) }
        if history.pasted { reasons.append(.alreadyPasted) }
        if let first = history.firstSeen, now.timeIntervalSince(first) >= KeyboardClipboardTracker.freshness {
            reasons.append(.stale)
        }
        if fieldWasEmpty == false { reasons.append(.fieldNotEmpty) }
        return DictationRecord.Clipboard(
            types: Array(types.prefix(40)), items: pasteboard.numberOfItems,
            hasStrings: pasteboard.hasStrings, hasURLs: pasteboard.hasURLs,
            fieldWasEmpty: fieldWasEmpty, notOffered: reasons
        )
    }

    /// A turn later, so the dictation's path never waits on the pasteboard server first.
    nonisolated static func note(_ id: UUID, in records: DictationRecords) {
        Task { @MainActor in
            let clipboard = evidence()
            records.update(id) { $0.clipboard = clipboard }
        }
    }
}
