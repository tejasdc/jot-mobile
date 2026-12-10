import Foundation

/// Why Parakeet didn't take a recording, noted by `KeyboardParakeet` as it declines it.
@MainActor
enum ParakeetDecline {
    private static var reasons: [URL: String] = [:]

    static func note(_ reason: String, for url: URL) { reasons[url] = reason }
    static func take(_ url: URL) -> String? { reasons.removeValue(forKey: url) }

    /// When Parakeet was never asked: the plan that left it out.
    static func planReason() -> String {
        switch KeyboardParakeetPlan.current() {
        case .off: "Parakeet in the keyboard is off, or this iPhone has too little memory for it"
        case .twoLanguage: "two-language dictation is on"
        case .multilingual(_, let downloaded, let fits):
            !downloaded ? "multilingual Parakeet isn't downloaded"
                : !fits ? "the keyboard's memory limit is too small for multilingual Parakeet"
                : "Parakeet wasn't used"
        case .notEnglish: "the dictation language isn't English"
        case .tooSmall: "the keyboard's memory limit is too small for Parakeet"
        case .awaitingV2Download: "Parakeet isn't downloaded yet"
        case .unmeasured: "the keyboard's memory limit hasn't been measured yet"
        case .awaitingV2DownloadUsingUltra, .readyV2: "Parakeet wasn't used"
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
        let records = DictationRecords()
        let started = Date()
        do {
            let (text, language, engine) = try await transcribe(url, hints: hints, audioSeconds: audioSeconds)
            let declined = ParakeetDecline.take(url)
            if let id {
                records.transcribed(
                    id, text: text, engine: engine,
                    parakeetNotUsed: engine.hasPrefix("Apple Speech") ? declined ?? ParakeetDecline.planReason() : nil,
                    language: language.identifier,
                    milliseconds: Int((Date().timeIntervalSince(started) * 1000).rounded())
                )
            }
            return (text, language, engine)
        } catch {
            let declined = ParakeetDecline.take(url)
            if let id {
                records.failed(
                    id, error is CancellationError ? "Cancelled" : error.localizedDescription,
                    parakeetNotUsed: declined
                )
            }
            throw error
        }
    }
}
