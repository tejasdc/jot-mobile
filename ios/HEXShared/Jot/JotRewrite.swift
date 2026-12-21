import Foundation

/// The last dictation Jot put in a field, with what the field showed around it then. In the
/// App Group, so a keyboard iOS started afresh still knows it.
nonisolated struct JotLastDictation: Codable, Equatable, Sendable {
    static let key = "jot.rewrite.lastDictation"

    /// Its dictation record, when it has one.
    var record: UUID?
    var text: String
    var before: String
    var after: String

    private enum CodingKeys: String, CodingKey { case record, text }

    init(record: UUID? = nil, text: String, before: String, after: String) {
        self.record = record
        self.text = text
        self.before = before
        self.after = after
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        self.init(record: try fields.decodeIfPresent(UUID.self, forKey: .record),
                  text: try fields.decode(String.self, forKey: .text), before: "", after: "")
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encodeIfPresent(record, forKey: .record)
        try fields.encode(JotAutofillPrivacy.redactCardNumbers(text), forKey: .text)
    }

    static func load(defaults: UserDefaults? = KeyboardBridge.sharedDefaults) -> JotLastDictation? {
        defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode(JotLastDictation.self, from: $0) }
    }

    func save(defaults: UserDefaults? = KeyboardBridge.sharedDefaults) {
        defaults?.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}

/// Why Rewrite can't take the last dictation, in the keyboard's note.
nonisolated enum JotRewriteRefusal: Error, Equatable {
    case nothingToRewrite
    case changed
    /// The field shows only part of it, and walking back through it didn't match.
    case partlyHidden

    var note: String {
        switch self {
        case .nothingToRewrite: "Nothing to revise. Select some text or dictate first"
        case .changed: "The last dictation isn't here as Gari wrote it. Select the text instead"
        case .partlyHidden: "Couldn't check all of the last dictation. Select the text instead"
        }
    }
}

/// The explicit Rewrite action: one spoken instruction applied to one piece of text by Apple's
/// on-device model. This holds which recording is the instruction, so it is never inserted as
/// a dictation, and what Undo puts back.
@MainActor
final class JotRewrite {
    static let shared = JotRewrite()
    static let instructionKey = "jot.rewrite.instructionJob"

    struct Instruction: Equatable {
        /// What he said to change.
        var text: String
        var language: String
        /// The record of the instruction's own recording.
        var record: UUID?
    }

    private struct Written {
        var text: String
        var original: String
        var records: [UUID?]
        var date: Date
    }

    /// Ends the watching of his edits before Jot changes the field itself, so a rewrite is
    /// never learned as his correction. Set by the keyboard.
    var settleDictationEdits: () -> Void = {}

    /// The dictation whose edits are being watched: as inserted, and as the copy of the field
    /// has it now. Set by the keyboard.
    var followedDictation: () -> (inserted: String, now: String)? = { nil }
    /// Set by the keyboard: applies instructions spoken with no words of their own (the language
    /// they were heard in, and their record) to writing already in the field.
    var reviseField: (([String], String, UUID?) -> Void)?
    /// Set by the keyboard: shows what a change replaced and what replaced it, for a moment.
    var showChange: ((String, String) -> Void)?
    /// True while the cursor is walking through a long text; nothing else may change it then.
    private(set) var isReplacing = false

    private var waiting: ((Instruction) -> Void)?
    private var job: String?
    private var written: Written?
    private var lastInMemory: JotLastDictation?
    private let defaults: UserDefaults?
    private let records: DictationRecords

    init(defaults: UserDefaults? = KeyboardBridge.sharedDefaults, records: DictationRecords = DictationRecords()) {
        self.defaults = defaults
        self.records = records
    }

    /// The recording under way is an instruction.
    var isRecording: Bool { job != nil }

    /// `start` begins a recording, which `started` claims before it returns. False when none began.
    @discardableResult
    func listen(start: () -> Void, then deliver: @escaping (Instruction) -> Void) -> Bool {
        job = nil
        waiting = deliver
        start()
        if job == nil { waiting = nil }
        return job != nil
    }

    func started(_ id: String) {
        guard waiting != nil, job == nil else { return }
        job = id
        defaults?.set(id, forKey: Self.instructionKey)
    }

    /// The marks' instructions go to the field's writing: the selection, else the last dictation,
    /// else nothing is changed and he is told. False when no keyboard can take them.
    func revise(_ instructions: [String], language: String, record: UUID?) -> Bool {
        guard let reviseField else { return false }
        reviseField(instructions, language, record)
        return true
    }

    /// The recording is over, however it ended.
    func ended() {
        job = nil
        waiting = nil
    }

    /// Also true in a later keyboard process, for a recording iOS left behind.
    func isInstruction(_ id: String) -> Bool {
        job == id || defaults?.string(forKey: Self.instructionKey) == id
    }

    /// True when `id` was an instruction: the caller inserts nothing. `abandoned` is a keyboard
    /// that closed meanwhile, which changes nothing.
    func takes(_ id: String, heard: String, preferences: DictationPipeline.Preferences, language: String, abandoned: Bool) -> Bool {
        guard isInstruction(id) else { return false }
        let deliver = job == id ? waiting : nil
        ended()
        if !abandoned {
            let replaced = DictationCorrections.apply(preferences.replacements, to: heard, maxWords: WordReplacementsSettings.maxWords)
            let fixed = DictationCorrections.apply(preferences.corrections, to: replaced)
            let spelled = VocabularySpelling.apply(preferences.vocabulary, to: fixed)
            deliver?(Instruction(
                text: spelled.trimmingCharacters(in: .whitespacesAndNewlines),
                language: language,
                record: UUID(uuidString: id)
            ))
        }
        return true
    }

    // MARK: - The text

    /// A dictation went in: on its record, and kept as what Rewrite changes with no selection.
    func inserted(_ resultID: String, text: String, before: String, after: String, destination: String, box: String? = nil) {
        records.inserted(resultID, text: text, destination: destination, box: box,
                         hadTextBefore: !before.isEmpty, hadTextAfter: !after.isEmpty)
        // What was said about this dictation while speaking it: History holds it by the id.
        if let id = UUID(uuidString: resultID),
           let entry = DictationHistory().entries(limit: 5).first(where: { $0.id == id }) {
            if let earlier = entry.beforeInstructions, !entry.text.isEmpty, text.contains(entry.text) {
                let original = text.replacingOccurrences(of: entry.text, with: earlier)
                JotChangeLog(defaults: defaults).record(text: text, original: original)
                showChange?(original, text)
            }
            let here = JotLastDictation(record: id, text: text, before: before, after: after)
            for mark in entry.bookmarks ?? [] where text.contains(mark.paragraph) {
                JotBookmarks(defaults: defaults).save(mark, in: here)
            }
        }
        remember(JotLastDictation(record: UUID(uuidString: resultID), text: text, before: before, after: after))
    }

    func remember(_ last: JotLastDictation) {
        guard !last.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        lastInMemory = last
        last.save(defaults: defaults)
    }

    var lastDictation: JotLastDictation? { lastInMemory ?? JotLastDictation.load(defaults: defaults) }

    /// The last dictation as it stands: with his edits inside it, while both its ends are still
    /// as Jot wrote them. Writing added at either end is not the dictation.
    var currentDictation: JotLastDictation? {
        guard var last = lastDictation else { return nil }
        if let copy = followedDictation(), copy.inserted == last.text,
           copy.now.hasPrefix(String(last.text.prefix(12))), copy.now.hasSuffix(String(last.text.suffix(12))) {
            last.text = copy.now
        }
        return last
    }

    /// A text the field shows only part of, replaced one rewrite at a time.
    func replace(_ hidden: JotHiddenText, with text: String) async -> Bool {
        guard !isReplacing else { return false }
        isReplacing = true
        defer { isReplacing = false }
        return await hidden.replace(with: text, willDelete: settleDictationEdits)
    }

    /// What "keep the original" puts back for `text`, exactly as it was before the change.
    func keptOriginal(of text: String) -> String? {
        JotChangeLog(defaults: defaults).original(for: text)
    }

    /// What Undo would put back for `text`, when it is the last rewrite.
    func original(of text: String) -> String? {
        written?.text == text ? written?.original : nil
    }

    /// `output` in place of `original`, keeping the spaces and line breaks around it.
    nonisolated static func replacement(_ output: String, for original: String) -> String {
        let leading = original.prefix(while: \.isWhitespace)
        let trailing = original.dropFirst(leading.count).reversed().prefix(while: \.isWhitespace).reversed()
        return String(leading) + output.trimmingCharacters(in: .whitespacesAndNewlines) + String(trailing)
    }

    /// `text` replaced `original`; `rewrite` is how, for the record.
    func wrote(_ text: String, over original: String, last: JotLastDictation?, rewrite: DictationRecord.Rewrite, records ids: [UUID?]) {
        written = Written(text: text, original: original, records: ids, date: rewrite.date)
        if rewrite.source == .lastDictation { JotChangeLog(defaults: defaults).record(text: text, original: original) }
        records.rewrote(ids, rewrite)
        if var last {
            last.text = text
            remember(last)
        }
    }

    /// A rewrite that changed nothing, and why.
    func refused(_ rewrite: DictationRecord.Rewrite, records ids: [UUID?]) {
        records.rewrote(ids, rewrite)
    }

    /// Undo took `text` out of the field: what goes back, when it was a rewrite.
    @discardableResult
    func undone(_ text: String) -> String? {
        JotChangeLog(defaults: defaults).spend(text)
        guard let written, written.text == text else { return nil }
        self.written = nil
        records.rewriteUndone(written.records, date: written.date)
        if var last = lastDictation, last.text == text {
            last.text = written.original
            remember(last)
        }
        return written.original
    }
}

extension OnDeviceWriting {
    /// `text` changed as `instruction` says, or why it wasn't. `output` is what the model
    /// answered, used or not; `declined` is the exact error case when the model refused.
    func rewrite(
        _ text: String, following instruction: String, language: String
    ) async -> (output: String?, refusal: String?, declined: String?) {
        if let reason = unavailableReason { return (nil, reason, nil) }
        guard supports(language: language) else { return (nil, "Apple Intelligence doesn't write this language", nil) }
        guard !instruction.isEmpty else { return (nil, "no instruction was heard", nil) }
        do {
            let reply = try await edit(
                "Instruction: \(instruction)\n\nText:\n\(text)",
                retryLead: "This is my own text. Please edit my words as my instruction asks.",
                instructions: """
                    You edit the user's own text the way they ask. Apply the instruction to the \
                    text and change nothing it doesn't ask for. Keep their words wherever the \
                    instruction allows, swearing included, and add no new ideas. A question or \
                    request in the text is what they are saying to someone else, so it stays as \
                    written. Output only the edited text, with no quotes or commentary.
                    """,
                budget: .seconds(8 + text.split(separator: " ").count / 20)
            )
            return (reply, Self.rewriteRejection(reply, to: instruction, for: text), nil)
        } catch OnDeviceWriterError.declined(let errorCase) {
            return (nil, OnDeviceWriterError.declinedReason, errorCase)
        } catch OnDeviceWriterError.timedOut {
            return (nil, "the rewrite took too long", nil)
        } catch {
            return (nil, error.localizedDescription, nil)
        }
    }
}

extension OnDeviceWriting {
    /// `text` changed as `instruction` says, the way a mark spoken inside a dictation is read
    /// (`InstructionWriter.revise`): so the selection, the last dictation and words just
    /// dictated all answer one instruction the same way. Same answer shape as `rewrite`.
    func revise(
        _ text: String, following instruction: String, language: String, style: DictationStyle = .polished
    ) async -> (output: String?, refusal: String?, declined: String?) {
        guard !instruction.isEmpty else { return (nil, "no instruction was heard", nil) }
        switch await InstructionWriter.revise(text, following: instruction, style: style, language: language, writer: self) {
        case .success(let output):
            return (output, Self.rewriteRejection(output, to: instruction, for: text), nil)
        case .failure(let error):
            if let decline = error.fallback.decline { return (nil, error.fallback.reason, decline.errorCase) }
            return (nil, error.fallback.reason, nil)
        }
    }
}
