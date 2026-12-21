import Foundation

/// How one dictation was made, kept on this iPhone so he can see how the system behaved and
/// replay the audio through other models. It exists from the moment recording stops and is
/// filled in as each step finishes, so a dictation that fails or whose keyboard iOS ends
/// still leaves what is known about it.
nonisolated struct DictationRecord: Codable, Identifiable, Equatable, Sendable {
    /// A selection belongs to the host document, not to a span Gari can prove it inserted.
    /// Keep the action and timing, but never put the selected text or the model's text response
    /// into a durable record. Every other text field is still protected against card numbers.
    fileprivate mutating func redactForPersistence() {
        func redact(_ value: String) -> String { JotAutofillPrivacy.redactCardNumbers(value) }
        livePreview = livePreview.map(redact)
        parakeetNotUsed = parakeetNotUsed.map(redact)
        if var wordList {
            wordList.before = redact(wordList.before)
            wordList.after = redact(wordList.after)
            wordList.swaps = wordList.swaps.map { .init(from: redact($0.from), to: redact($0.to)) }
            self.wordList = wordList
        }
        speechText = speechText.map(redact)
        if let steps {
            self.steps = Steps(heard: redact(steps.heard), fixed: redact(steps.fixed), spelled: redact(steps.spelled),
                               tagged: redact(steps.tagged), cleaned: redact(steps.cleaned),
                               translated: steps.translated.map(redact), formatted: redact(steps.formatted))
        }
        modelRuns = modelRuns.map { run in
            var safe = run
            safe.instructions = redact(run.instructions)
            safe.input = redact(run.input)
            safe.output = run.output.map(redact)
            safe.error = run.error.map(redact)
            safe.rejected = run.rejected.map(redact)
            return safe
        }
        commandFailures = commandFailures.map(redact)
        spokenInstructions = spokenInstructions.map { $0.map(redact) }
        instructionFailure = instructionFailure.map(redact)
        styleFallback = styleFallback.map(redact)
        failure = failure.map(redact)
        inserted = inserted.map(redact)
        destination = destination.map(redact)
        box = box.map(redact)
        edits = edits.map { edit in
            var safe = edit
            safe.outcome = redact(edit.outcome)
            safe.changes = edit.changes.map { .init(from: redact($0.from), to: redact($0.to)) }
            safe.final = edit.final.map(redact)
            safe.source = redact(edit.source)
            return safe
        }
        if let rewrites {
            self.rewrites = rewrites.map { rewrite in
            var safe = rewrite
            safe.instruction = redact(rewrite.instruction)
            if rewrite.source == .selection {
                safe.input = ""
                safe.output = nil
                safe.notApplied = nil
            } else {
                safe.input = redact(rewrite.input)
                safe.output = rewrite.output.map(redact)
                safe.notApplied = rewrite.notApplied.map(redact)
            }
            return safe
            }
        }
    }

    /// `DictationPipeline.Stages` as stored.
    struct Steps: Codable, Equatable, Sendable {
        var heard: String
        var fixed: String
        var spelled: String
        var tagged: String
        var cleaned: String
        var translated: String?
        var formatted: String
    }

    /// One call to Apple's writing model.
    struct ModelRun: Codable, Equatable, Sendable {
        enum Purpose: String, Codable, Sendable {
            case command, myStyle
        }
        var purpose: Purpose
        var instructions: String
        var input: String
        var output: String?
        /// The model didn't answer.
        var error: String?
        /// It answered and Jot didn't use the answer.
        var rejected: String?
        var milliseconds: Int
    }

    /// Why Parakeet didn't serve a dictation, as a code a rate can be grouped by
    /// (`parakeetNotUsed` says it in words).
    enum ParakeetFallback: String, Codable, Sendable {
        case off, twoLanguage, notEnglish, notDownloaded, keyboardTooSmall, unmeasured
        case stillLoading, memoryWarning, shortOfMemory, noNeuralEngine, loadFailed, notLoaded
        case busy, heardNothing, failed
        /// Type as I speak's words were sent: no model heard the recording a second time.
        case liveWords
    }

    /// What the curated speech list did to Parakeet's text (`JotSpeechList`).
    struct WordList: Codable, Equatable, Sendable {
        struct Swap: Codable, Equatable, Sendable {
            var from: String
            var to: String
        }
        /// Why the list wasn't applied, or only partly.
        enum NotUsed: String, Codable, Sendable {
            case multilingual, notDownloaded, stillLoading, shortOfMemory, keyboardTooSmall
            case endedKeyboard, memoryWarning, failed
        }
        /// How many words were on it.
        var terms: Int
        var before: String
        var after: String
        var swaps: [Swap] = []
        var notUsed: NotUsed?
        var milliseconds = 0
    }

    /// One transcription of the recording. One that never `ended` is the keyboard dying during
    /// it (or the record being read while it runs).
    struct Attempt: Codable, Equatable, Sendable {
        var date = Date()
        /// The engine running.
        var engine: String
        /// iOS's memory warnings while it ran.
        var memoryWarnings = 0
        var ended = false
    }

    /// One use of the Rewrite action: what he said, the text, and what the model made of it.
    struct Rewrite: Codable, Equatable, Sendable {
        enum Source: String, Codable, Sendable {
            case selection, lastDictation
        }
        var date = Date()
        var source: Source
        var instruction: String
        var input: String
        var output: String?
        /// Why the field was left alone; nil when `output` replaced `input`.
        var notApplied: String?
        var milliseconds = 0
        var undone = false
    }

    /// The clipboard when the dictation was made: type names and counts, never contents, and
    /// what the keyboard's Paste chip made of them (`JotClipboard`).
    struct Clipboard: Codable, Equatable, Sendable {
        enum NotOffered: String, Codable, Sendable {
            case noTextType, alreadyPasted, stale, fieldNotEmpty
        }
        var types: [String]
        var items: Int
        var hasStrings: Bool
        var hasURLs: Bool
        /// Nil on a keyboard that never showed the strip.
        var fieldWasEmpty: Bool?
        /// Empty: the chip would be offered.
        var notOffered: [NotOffered]
    }

    /// What the learning ledger saw him do with it.
    struct Edit: Codable, Equatable, Sendable {
        var date = Date()
        var outcome: String
        var changes: [LearningPair.Change] = []
        var final: String?
        /// keyboard (watched automatically) or pasted (he gave the corrected text).
        var source: String
    }

    /// The same id as its History entry, its inserted result and its learning pairs.
    var id: UUID
    var date: Date
    var recordingSeconds: Double
    var style: String
    /// Sent with the app's Send while Type as I speak had typed it: no second transcription.
    var sentWhileTyping = false
    /// Why recording stopped; nil on records from before this was kept, and on sends.
    var endedBecause: JotRecordingEnd?
    /// Times the keyboard left the screen during the recording, for how long in all, and how
    /// much audio arrived in that time.
    var hides: Int?
    var hiddenSeconds: Double?
    var hiddenAudioSeconds: Double?
    var livePreview: String?
    var engine: String?
    /// Why `engine` isn't Parakeet.
    var parakeetNotUsed: String?
    var parakeetFallback: ParakeetFallback?
    /// A recording a later keyboard transcribes again has one for each time.
    var attempts: [Attempt]?
    var language: String?
    var wordList: WordList?
    /// The speech model's final text, after the speech list.
    var speechText: String?
    var steps: Steps?
    var modelRuns: [ModelRun] = []
    var usedCommands = false
    var commandFailures: [String] = []
    /// The instructions heard, in order, and why they were left out.
    var spokenInstructions: [String]?
    var instructionFailure: String?
    var rewrittenInMyStyle = false
    /// Why My style went in as Polished, whether or not the model ran.
    var styleFallback: String?
    var translationFailed = false
    var transcriptionMilliseconds: Int?
    var transcriptionSecondsPerAudioSecond: Double?
    var pipelineMilliseconds: Int?
    var failure: String?
    var inserted: String?
    /// Whether host text surrounded the inserted dictation. Presence is enough for downstream
    /// formatting and rewrite behavior; the host's words are not part of Gari's record.
    var hadTextBefore: Bool?
    var hadTextAfter: Bool?
    var destination: String?
    /// The text box's settings (return key | keyboard type | content type): all iOS shows a
    /// keyboard of the app it is in, kept so his own use shows which apps' boxes can be told apart.
    var box: String?
    var edits: [Edit] = []
    /// On the rewritten dictation's record, or on the instruction's own when it has none.
    var rewrites: [Rewrite]?
    var clipboard: Clipboard?
    /// Set in an export: the recording beside `records.jsonl`.
    var audioFile: String?
}

/// The records: one JSON file and one recording each in the App Group, named by time like
/// History's files. The app sends them to thnkr.ing (`DictationUploader`). `limit` are kept, and
/// recordings only up to `audioByteLimit` together; what thnkr.ing already has goes first.
nonisolated struct DictationRecords: Sendable {
    var folder: URL?
    var limit = 200
    var audioByteLimit = 500 * 1_048_576

    init(folder: URL? = DictationRecords.sharedFolder) {
        self.folder = folder
    }

    static var sharedFolder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: KeyboardBridge.appGroup)?
            .appendingPathComponent("DictationRecords", isDirectory: true)
    }

    /// A record and its recording reach thnkr.ing separately.
    enum Piece: String, Sendable {
        case record, audio
    }

    /// The app's upload bookkeeping (`DictationUploadQueue`), files named after each dictation.
    var uploadFolder: URL? { folder?.appendingPathComponent("Upload", isDirectory: true) }

    /// This file existing says thnkr.ing has that piece as it is stored now.
    func sentMarker(_ id: UUID, _ piece: Piece) -> URL? {
        uploadFolder?.appendingPathComponent("\(id.uuidString).\(piece.rawValue)-sent")
    }

    /// Where writes happen, one at a time and in order, off the dictation's path.
    private static let queue = DispatchQueue(label: "jot.dictation-records", qos: .utility)

    /// Waits for the writes queued so far.
    static func flush() { queue.sync {} }

    /// As `flush`, without holding the caller's thread.
    static func flushed() async {
        await withCheckedContinuation { done in queue.async { done.resume() } }
    }

    /// Retains the closed recording by adding a directory entry on the same volume. This
    /// does no audio I/O, and the caller can remove its own path as soon as this returns.
    /// A link failure loses only the recording; dictation still uses its original file.
    func keepAudio(_ source: URL, id: UUID, date: Date) {
        guard let folder, files(for: id, extension: "wav").isEmpty else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let kept = folder.appendingPathComponent(Self.stem(id: id, date: date) + ".wav")
        guard (try? FileManager.default.linkItem(at: source, to: kept)) != nil else { return }
        #if os(iOS)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: kept.path
        )
        #endif
    }

    /// Adds the record unless this dictation already has one.
    func add(_ record: DictationRecord) {
        Self.queue.async {
            if self.record(record.id) == nil { self.write(record) }
            self.prune()
        }
    }

    /// Changes the record of `id`; nothing happens for a dictation without one (the app's own).
    func update(_ id: UUID, _ change: @escaping @Sendable (inout DictationRecord) -> Void) {
        Self.queue.async {
            guard var record = self.record(id) else { return }
            change(&record)
            self.write(record)
        }
    }

    private func updateFirst(of ids: [UUID?], _ change: @escaping @Sendable (inout DictationRecord) -> Void) {
        Self.queue.async {
            guard var record = ids.compactMap({ $0 }).lazy.compactMap({ self.record($0) }).first else { return }
            change(&record)
            self.write(record)
        }
    }

    func record(_ id: UUID) -> DictationRecord? {
        files(for: id, extension: "json").first.flatMap(Self.read)
    }

    /// Newest first.
    func all() -> [DictationRecord] {
        files(extension: "json").compactMap(Self.read)
    }

    func audio(_ id: UUID) -> URL? {
        files(for: id, extension: "wav").first
    }

    func delete(_ id: UUID) {
        Self.queue.sync {
            for url in files().filter({ $0.lastPathComponent.contains(id.uuidString) }) {
                try? FileManager.default.removeItem(at: url)
            }
            forgetUpload([id.uuidString])
        }
    }

    func clear() {
        guard let folder else { return }
        Self.queue.sync { try? FileManager.default.removeItem(at: folder) }
    }

    /// Fills `destination` with `records.jsonl` (oldest first) and `audio/`, for replaying
    /// the dictations on a computer.
    func export(to destination: URL) throws {
        let manager = FileManager.default
        let audioFolder = destination.appendingPathComponent("audio", isDirectory: true)
        try manager.createDirectory(at: audioFolder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var lines = Data()
        for var record in all().reversed() {
            if let source = audio(record.id) {
                try manager.copyItem(at: source, to: audioFolder.appendingPathComponent(source.lastPathComponent))
                record.audioFile = "audio/" + source.lastPathComponent
            }
            lines.append(try encoder.encode(record))
            lines.append(0x0A)
        }
        try lines.write(to: destination.appendingPathComponent("records.jsonl"))
    }

    private static func stem(id: UUID, date: Date) -> String {
        String(format: "%017.3f-%@", date.timeIntervalSince1970, id.uuidString)
    }

    private static func read(_ url: URL) -> DictationRecord? {
        guard var record = (try? Data(contentsOf: url)).flatMap({ try? JSONDecoder().decode(DictationRecord.self, from: $0) })
        else { return nil }
        record.redactForPersistence()
        return record
    }

    private func write(_ record: DictationRecord) {
        var safeRecord = record
        safeRecord.redactForPersistence()
        guard let folder, let data = try? JSONEncoder().encode(safeRecord) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Changed since thnkr.ing had it.
        if let marker = sentMarker(safeRecord.id, .record) { try? FileManager.default.removeItem(at: marker) }
        try? data.write(
            to: folder.appendingPathComponent(Self.stem(id: safeRecord.id, date: safeRecord.date) + ".json"),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }

    private func prune() {
        let manager = FileManager.default
        let marks = Set(uploadFolder.flatMap { try? manager.contentsOfDirectory(atPath: $0.path) } ?? [])
        func id(_ url: URL) -> String { String(url.deletingPathExtension().lastPathComponent.suffix(36)) }
        func sent(_ url: URL, _ piece: Piece) -> Bool { marks.contains("\(id(url)).\(piece.rawValue)-sent") }
        /// What goes first: what thnkr.ing has, then the rest, oldest first in each.
        func inLine(_ newestFirst: [URL], _ safe: (URL) -> Bool) -> [URL] {
            let oldestFirst = Array(newestFirst.reversed())
            return oldestFirst.filter(safe) + oldestFirst.filter { !safe($0) }
        }

        let records = files(extension: "json")
        if records.count > limit {
            let recorded = Set(files(extension: "wav").map(id))
            let old = inLine(records) { sent($0, .record) && (!recorded.contains(id($0)) || sent($0, .audio)) }
                .prefix(records.count - limit)
            for url in old {
                try? manager.removeItem(at: url)
                try? manager.removeItem(at: url.deletingPathExtension().appendingPathExtension("wav"))
            }
            forgetUpload(old.map(id))
        }

        let recordings = files(extension: "wav")
        let sizes = Dictionary(uniqueKeysWithValues: recordings.map {
            ($0, (try? manager.attributesOfItem(atPath: $0.path)[.size] as? Int) ?? 0)
        })
        var count = recordings.count
        var bytes = sizes.values.reduce(0, +)
        for url in inLine(recordings, { sent($0, .audio) }) {
            guard count > limit || bytes > audioByteLimit else { break }
            try? manager.removeItem(at: url)
            count -= 1
            bytes -= sizes[url] ?? 0
        }
    }

    private func forgetUpload(_ ids: [String]) {
        guard !ids.isEmpty, let uploadFolder,
              let all = try? FileManager.default.contentsOfDirectory(at: uploadFolder, includingPropertiesForKeys: nil)
        else { return }
        for url in all where ids.contains(where: { url.lastPathComponent.hasPrefix($0) }) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Newest first.
    private func files(extension wanted: String? = nil) -> [URL] {
        guard let folder,
              let all = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [] }
        return all.filter { wanted == nil || $0.pathExtension == wanted }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    private func files(for id: UUID, extension wanted: String) -> [URL] {
        files(extension: wanted).filter { $0.lastPathComponent.contains(id.uuidString) }
    }
}

extension DictationRecord {
    /// Changes the attempt under way.
    fileprivate mutating func changeAttempt(_ change: (inout Attempt) -> Void) {
        guard var all = attempts, !all.isEmpty else { return }
        change(&all[all.count - 1])
        attempts = all
    }
}

// MARK: - What each step of a dictation reports

extension DictationRecords {
    /// Recording stopped: the record starts and the audio is kept.
    func recordingStopped(
        _ id: UUID, audio: URL, seconds: Double, style: String, livePreview: String?, date: Date = Date()
    ) {
        keepAudio(audio, id: id, date: date)
        var record = DictationRecord(id: id, date: date, recordingSeconds: seconds, style: style)
        record.livePreview = livePreview.flatMap { $0.isEmpty ? nil : $0 }
        add(record)
        #if canImport(UIKit)
        JotClipboard.note(id, in: self)
        #endif
    }

    func recordingEnded(_ id: UUID, _ notes: JotRecordingNotes, sampleRate: Double) {
        update(id) {
            $0.endedBecause = notes.ended
            guard notes.hides > 0 else { return }
            $0.hides = notes.hides
            $0.hiddenSeconds = notes.hiddenSeconds
            $0.hiddenAudioSeconds = Double(notes.hiddenAudioBytes / 2) / sampleRate
        }
    }

    /// A recording a later keyboard found: if nothing said why it stopped, iOS ended its keyboard.
    func foundLeft(_ id: UUID) {
        update(id) { $0.endedBecause = $0.endedBecause ?? .keyboardEnded }
    }

    /// Written before the engine runs, so a keyboard that dies in it leaves the attempt.
    func transcriptionStarted(_ id: UUID, engine: String) {
        update(id) {
            $0.attempts = ($0.attempts ?? []) + [DictationRecord.Attempt(engine: engine)]
            $0.wordList = nil
        }
    }

    /// Parakeet won't serve it; `engine` takes it instead.
    func parakeetDeclined(_ id: UUID, engine: String, _ fallback: DictationRecord.ParakeetFallback, _ reason: String) {
        update(id) {
            $0.parakeetFallback = fallback
            $0.parakeetNotUsed = reason
            $0.changeAttempt { $0.engine = engine }
        }
    }

    func wordListApplied(_ id: UUID, _ wordList: DictationRecord.WordList) {
        update(id) { $0.wordList = wordList }
    }

    func memoryWarned(_ id: UUID) {
        update(id) { $0.changeAttempt { $0.memoryWarnings += 1 } }
    }

    func transcribed(_ id: UUID, text: String, engine: String, language: String, milliseconds: Int) {
        update(id) {
            $0.speechText = text
            $0.engine = engine
            if engine.hasPrefix("Parakeet") {
                $0.parakeetFallback = nil
                $0.parakeetNotUsed = nil
            }
            $0.language = language
            $0.failure = nil
            $0.transcriptionMilliseconds = milliseconds
            $0.transcriptionSecondsPerAudioSecond = $0.recordingSeconds > 0
                ? Double(milliseconds) / 1000 / $0.recordingSeconds : nil
            $0.changeAttempt {
                $0.engine = engine
                $0.ended = true
            }
        }
    }

    func failed(_ id: UUID, _ reason: String) {
        update(id) {
            $0.failure = reason
            $0.changeAttempt { $0.ended = true }
        }
    }

    func inserted(
        _ id: String, text: String, destination: String, box: String? = nil,
        hadTextBefore: Bool? = nil, hadTextAfter: Bool? = nil
    ) {
        guard let id = UUID(uuidString: id) else { return }
        update(id) {
            $0.inserted = text
            $0.destination = destination
            $0.box = box
            $0.hadTextBefore = hadTextBefore
            $0.hadTextAfter = hadTextAfter
        }
    }

    func edited(_ id: UUID, _ edit: DictationRecord.Edit) {
        update(id) { $0.edits.append(edit) }
    }

    /// Onto the first of `ids` that has a record.
    func rewrote(_ ids: [UUID?], _ rewrite: DictationRecord.Rewrite) {
        updateFirst(of: ids) { $0.rewrites = ($0.rewrites ?? []) + [rewrite] }
    }

    func rewriteUndone(_ ids: [UUID?], date: Date) {
        updateFirst(of: ids) { record in
            guard let index = record.rewrites?.lastIndex(where: { $0.date == date }) else { return }
            record.rewrites?[index].undone = true
        }
    }
}

/// Stands in front of the writing model and notes each call; the calls themselves are unchanged.
@MainActor
final class RecordingWriter: OnDeviceWriting {
    private let base: any OnDeviceWriting
    private(set) var runs: [DictationRecord.ModelRun] = []

    init(_ base: any OnDeviceWriting) { self.base = base }

    var unavailableReason: String? { base.unavailableReason }
    func supports(language: String) -> Bool { base.supports(language: language) }

    func respond(to prompt: String, instructions: String, budget: Duration) async throws -> String {
        let started = Date()
        var run = DictationRecord.ModelRun(
            purpose: InstructionWriter.isSpokenEdit(instructions, prompt: prompt) ? .command : .myStyle,
            instructions: instructions, input: prompt, milliseconds: 0
        )
        defer {
            run.milliseconds = Int((Date().timeIntervalSince(started) * 1000).rounded())
            runs.append(run)
        }
        do {
            let output = try await base.respond(to: prompt, instructions: instructions, budget: budget)
            run.output = output
            return output
        } catch {
            // The exact case, not Apple's sentence for it.
            run.error = switch error {
            case OnDeviceWriterError.declined(let errorCase): errorCase
            case is OnDeviceWriterError: error.localizedDescription
            default: "\(OnDeviceWriterError.errorCase(error)): \(error.localizedDescription)"
            }
            throw error
        }
    }

    /// The runs, each marked with why its answer wasn't used.
    func markedRuns() -> [DictationRecord.ModelRun] {
        var marked = runs
        for index in marked.indices {
            guard let output = marked[index].output else { continue }
            let input = marked[index].input
            if InstructionWriter.isRefusal(output, to: input) {
                marked[index].rejected = "\(OnDeviceWriterError.declinedReason) (\(InstructionWriter.refusalReply))"
                continue
            }
            marked[index].rejected = marked[index].purpose == .command
                ? InstructionWriter.rejection(output, prompt: input)
                : MyStyleRules.rejection(
                    input: input, output: output.trimmingCharacters(in: .whitespacesAndNewlines)
                )?.reason
        }
        return marked
    }
}

extension DictationPipeline {
    /// `run`, with what each step produced noted on the dictation's record.
    @MainActor
    func runRecorded(
        _ spoken: String,
        translationSource: Locale.Language? = nil,
        record id: UUID?,
        in records: DictationRecords = DictationRecords()
    ) async -> Stages {
        let recording = RecordingWriter(writer ?? AppleOnDeviceWriter())
        var pipeline = self
        pipeline.writer = recording
        let started = Date()
        let stages = await pipeline.run(spoken, translationSource: translationSource)
        guard let id else { return stages }
        let milliseconds = Int((Date().timeIntervalSince(started) * 1000).rounded())
        let runs = recording.markedRuns()
        records.update(id) {
            $0.steps = DictationRecord.Steps(
                heard: stages.heard, fixed: stages.fixed, spelled: stages.spelled, tagged: stages.tagged,
                cleaned: stages.cleaned, translated: stages.translated, formatted: stages.formatted
            )
            $0.modelRuns = runs
            $0.usedCommands = stages.usedCommands
            $0.commandFailures = stages.commandFailures
            $0.spokenInstructions = stages.spokenInstructions.isEmpty ? nil : stages.spokenInstructions
            $0.instructionFailure = stages.instructionDecline.map { MyStyleFallback.declined($0).recorded }
                ?? stages.instructionFailure
            $0.rewrittenInMyStyle = stages.rewritten
            $0.styleFallback = stages.styleFallback?.recorded
            $0.translationFailed = stages.translationFailure != nil
            $0.pipelineMilliseconds = milliseconds
        }
        return stages
    }
}

/// Type as I speak's words went out with the app's Send: the record is made from the words as
/// typed, and its audio follows when the keyboard closes that stretch of the recording.
@MainActor
enum SentDictation {
    private static var waitingForAudio: (id: UUID, date: Date)?

    static func sent(heard: String, typed: String, style: String, records: DictationRecords = DictationRecords()) -> UUID {
        var record = DictationRecord(id: UUID(), date: Date(), recordingSeconds: 0, style: style)
        record.sentWhileTyping = true
        record.engine = "Apple Speech (live words)"
        record.parakeetFallback = .liveWords
        record.parakeetNotUsed = "sent while typing as you spoke, so Apple's live words stayed"
        record.livePreview = heard
        record.speechText = heard
        record.inserted = typed
        records.add(record)
        #if canImport(UIKit)
        JotClipboard.note(record.id, in: records)
        #endif
        waitingForAudio = (record.id, record.date)
        return record.id
    }

    static func keepAudio(_ audio: URL, seconds: Double, records: DictationRecords = DictationRecords()) {
        guard let waiting = waitingForAudio else { return }
        waitingForAudio = nil
        records.keepAudio(audio, id: waiting.id, date: waiting.date)
        records.update(waiting.id) { $0.recordingSeconds = seconds }
    }
}
