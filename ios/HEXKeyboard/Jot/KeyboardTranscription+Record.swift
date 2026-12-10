import Foundation

/// Which dictation each recording being transcribed belongs to, so what Parakeet and iOS say
/// about it while it runs reaches that dictation's record at once.
@MainActor
enum TranscriptionWatch {
    private static var open: [URL: UUID] = [:]
    private static let apple = "Apple Speech (keyboard)"

    /// Returns once the attempt is on disk.
    static func begin(_ url: URL, record id: UUID) async {
        open[url] = id
        let records = DictationRecords()
        if let choice = KeyboardParakeet.choice() {
            records.transcriptionStarted(id, engine: choice.engineName)
        } else {
            // Parakeet is never asked: the plan left it out.
            let (fallback, reason) = planReason()
            records.transcriptionStarted(id, engine: apple)
            records.parakeetDeclined(id, engine: apple, fallback, reason)
        }
        await DictationRecords.flushed()
    }

    static func declined(_ url: URL, _ fallback: DictationRecord.ParakeetFallback, _ reason: String) {
        guard let id = open[url] else { return }
        DictationRecords().parakeetDeclined(id, engine: apple, fallback, reason)
    }

    static func wordList(_ url: URL, _ wordList: DictationRecord.WordList) {
        guard let id = open[url] else { return }
        DictationRecords().wordListApplied(id, wordList)
    }

    static func memoryWarning() {
        JotWordBooster.shared.memoryWarned()
        for id in Set(open.values) { DictationRecords().memoryWarned(id) }
    }

    static func end(_ url: URL) { open[url] = nil }

    /// Why a model the keyboard would use isn't loaded.
    static func notLoaded(loading: Bool, warned: Bool) -> DictationRecord.ParakeetFallback {
        if loading { return .stillLoading }
        if warned { return .memoryWarning }
        return switch KeyboardParakeetSettings().unavailableReason {
        case .shortOfMemory: .shortOfMemory
        case .noNeuralEngine, .notOnNeuralEngine: .noNeuralEngine
        case .loadFailed: .loadFailed
        case nil: .notLoaded
        }
    }

    private static func planReason() -> (DictationRecord.ParakeetFallback, String) {
        switch KeyboardParakeetPlan.current() {
        case .off: (.off, "Parakeet in the keyboard is off, or this iPhone has too little memory for it")
        case .twoLanguage: (.twoLanguage, "two-language dictation is on")
        case .multilingual(_, let downloaded, let fits):
            !downloaded ? (.notDownloaded, "multilingual Parakeet isn't downloaded")
                : !fits ? (.keyboardTooSmall, "the keyboard's memory limit is too small for multilingual Parakeet")
                : (.notLoaded, "Parakeet wasn't used")
        case .notEnglish: (.notEnglish, "the dictation language isn't English")
        case .tooSmall: (.keyboardTooSmall, "the keyboard's memory limit is too small for Parakeet")
        case .awaitingV2Download: (.notDownloaded, "Parakeet isn't downloaded yet")
        case .unmeasured: (.unmeasured, "the keyboard's memory limit hasn't been measured yet")
        case .awaitingV2DownloadUsingUltra, .readyV2: (.notLoaded, "Parakeet wasn't used")
        }
    }
}

@available(iOS 26.0, *)
extension KeyboardTranscription {
    /// `transcribe`, with the engine, its time and any failure noted on the dictation's record.
    @MainActor
    static func transcribe(
        _ url: URL, hints: [String], audioSeconds: Double, record id: UUID?
    ) async throws -> (String, SpeechLanguage, String) {
        guard let id else { return try await transcribe(url, hints: hints, audioSeconds: audioSeconds) }
        let records = DictationRecords()
        await TranscriptionWatch.begin(url, record: id)
        defer { TranscriptionWatch.end(url) }
        let started = Date()
        do {
            let (text, language, engine) = try await transcribe(url, hints: hints, audioSeconds: audioSeconds)
            records.transcribed(
                id, text: text, engine: engine, language: language.identifier,
                milliseconds: Int((Date().timeIntervalSince(started) * 1000).rounded())
            )
            return (text, language, engine)
        } catch {
            records.failed(id, error is CancellationError ? "Cancelled" : error.localizedDescription)
            throw error
        }
    }
}
