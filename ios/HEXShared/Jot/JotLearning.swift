import Foundation

#if JOT_AUTOFILL_SENSITIVE
nonisolated struct JotPastedCorrection: Sendable {
    struct Redacted: Sendable {
        fileprivate let heard: String
        fileprivate let inserted: String
        fileprivate let final: String
    }

    let heard: String
    let inserted: String
    let final: String

    func redacted(privateValues: Set<String>) -> Redacted {
        func safe(_ text: String) -> String { JotAutofillPrivacy.redact(text, privateValues: privateValues) }
        return Redacted(heard: safe(heard), inserted: safe(inserted), final: safe(final))
    }
}

extension JotAutofillStore {
    func redactCorrection(_ correction: JotPastedCorrection) -> JotPastedCorrection.Redacted? {
        withPrivateValues { correction.redacted(privateValues: $0) }
    }
}
#endif

/// Watches what happens to each dictation the keyboard inserts (Hex's edit tracker reports it
/// once it is sent, left or the keyboard goes) and keeps the result in the ledger, so My style can learn from it.
/// Automatic: nothing for him to do. It follows Hex's own "Learn how I type" switch.
@MainActor
final class JotLearning {
    static let shared = JotLearning()

    private struct Inserted {
        var dictation: UUID?
        var heard: String
        var inserted: String
        var style: String
        var destination: String
    }

    /// Where the dictation now going in is headed, set as it is formatted.
    var lastDestination = "plain"
    /// The settings of the box it is going into (`DictationDestination.Field.signature`).
    var lastBox: String?
    private var latest: Inserted?
    private let ledger: LearningLedger
    private let records: DictationRecords

    init(ledger: LearningLedger = LearningLedger(), records: DictationRecords = DictationRecords()) {
        self.ledger = ledger
        self.records = records
    }

    /// Called as a dictation goes in. Hex's tracker settles the one before it first, so the
    /// previous one is still `latest` when its result arrives.
    func didInsert(dictation: UUID?, heard: String?, inserted: String, style: String, destination: String) {
        latest = Inserted(dictation: dictation, heard: heard ?? inserted, inserted: inserted, style: style, destination: destination)
    }

    /// Called with what became of the previous dictation.
    func didSettle(_ result: DictationEditResult, final: String? = nil) {
        guard let was = latest else { return }
        let changes = result.pairs.map { LearningPair.Change(from: $0.inserted, to: $0.meant) }
        var pair = LearningPair(
            heard: was.heard, inserted: was.inserted, outcome: result.outcome.rawValue,
            changes: changes, style: was.style, destination: was.destination, source: "keyboard"
        )
        // The whole text as followed; rebuilding it from the pairs fails when a word repeats.
        pair.final = final.flatMap { $0 == was.inserted ? nil : $0 } ?? Self.apply(changes, to: was.inserted)
        pair.dictation = was.dictation
        add(pair)
    }

    #if JOT_AUTOFILL_SENSITIVE
    /// Explicit History teaching, with all three texts sanitized before deriving a change.
    func addPasted(entryID: UUID, correction: JotPastedCorrection.Redacted, style: String) {
        let final = correction.final.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !final.isEmpty else { return }
        let result = DictationEditClassifier.classify(
            heard: correction.heard, inserted: correction.inserted,
            final: DictationSpan(text: final, startIsCertain: true, endIsCertain: true)
        )
        let changes = result?.pairs.map { LearningPair.Change(from: $0.inserted, to: $0.meant) } ?? []
        var pair = LearningPair(heard: correction.heard, inserted: correction.inserted, final: final,
                                outcome: final == correction.inserted ? "kept" : "edited",
                                changes: changes, style: style, destination: "plain", source: "pasted")
        pair.dictation = entryID
        add(pair)
    }
    #endif

    /// Into the ledger, and onto the record of the dictation it is about.
    private func add(_ pair: LearningPair) {
        ledger.add(pair)
        guard let dictation = pair.dictation else { return }
        records.edited(dictation, DictationRecord.Edit(
            date: pair.date, outcome: pair.outcome, changes: pair.changes, final: pair.final, source: pair.source
        ))
    }

    /// The edited text, when every change can be found once in what was inserted.
    static func apply(_ changes: [LearningPair.Change], to text: String) -> String? {
        guard !changes.isEmpty else { return nil }
        var out = text
        for change in changes where !change.from.isEmpty {
            guard let range = out.range(of: change.from, options: .caseInsensitive),
                  out.range(of: change.from, options: .caseInsensitive, range: range.upperBound..<out.endIndex) == nil
            else { return nil }
            out.replaceSubrange(range, with: change.to)
        }
        return out == text ? nil : out
    }
}
