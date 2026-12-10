import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple's on-device model as My style and spoken instructions use it; tests stand in for it.
@MainActor
protocol OnDeviceWriting: Sendable {
    /// Why it can't be used on this iPhone now, or nil.
    var unavailableReason: String? { get }
    func supports(language: String) -> Bool
    func respond(to prompt: String, instructions: String, budget: Duration) async throws -> String
}

nonisolated enum OnDeviceWriterError: LocalizedError {
    case timedOut
    case unavailable

    var errorDescription: String? {
        switch self {
        case .timedOut: "Apple Intelligence took too long"
        case .unavailable: "Apple Intelligence is unavailable"
        }
    }
}

extension OnDeviceWriting {
    /// Why a reply can't stand in for the text Rewrite was asked to change, or nil when it can.
    static func rewriteRejection(_ reply: String, to instruction: String, for text: String) -> String? {
        let edited = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if edited.isEmpty { return "the reply was empty" }
        if let talking = InstructionWriter.rejection(edited, prompt: "\(instruction)\n\(text)") { return talking }
        // He may ask for it longer; only a reply far past any expansion is the model running on.
        if edited.count > text.count * 8 + 1500 { return "the reply was much longer than the text" }
        return nil
    }
}

/// Foundation Models, in whichever process is dictating (the app or the keyboard).
@MainActor
struct AppleOnDeviceWriter: OnDeviceWriting {
    var unavailableReason: String? {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *) else { return "Requires iOS 26" }
        switch SystemLanguageModel.default.availability {
        case .available: return nil
        case .unavailable(.deviceNotEligible): return "Apple Intelligence isn't on this iPhone"
        case .unavailable(.appleIntelligenceNotEnabled): return "Apple Intelligence is off"
        case .unavailable(.modelNotReady): return "Apple Intelligence is getting ready"
        case .unavailable: return "Apple Intelligence is unavailable"
        }
        #else
        return "Requires iOS 26"
        #endif
    }

    func supports(language: String) -> Bool {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *) else { return false }
        return SystemLanguageModel.default.supportsLocale(Locale(identifier: language))
        #else
        return false
        #endif
    }

    func respond(to prompt: String, instructions: String, budget: Duration) async throws -> String {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *) else { throw OnDeviceWriterError.unavailable }
        // Races the model against the budget; a late answer is dropped, never awaited.
        let gate = OnceGate()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                let work = Task { @MainActor in
                    guard !Task.isCancelled else { return }
                    let session = LanguageModelSession(model: .default, instructions: instructions)
                    do {
                        let content = try await session.respond(
                            to: prompt,
                            options: GenerationOptions(temperature: 0.2)
                        ).content
                        if gate.claim() { continuation.resume(returning: content) }
                    } catch {
                        if gate.claim() { continuation.resume(throwing: error) }
                    }
                }
                let timeout = Task { @MainActor in
                    try? await Task.sleep(for: budget)
                    if gate.claim() {
                        work.cancel()
                        continuation.resume(throwing: OnDeviceWriterError.timedOut)
                    }
                }
                gate.attach(work: work, timeout: timeout) {
                    continuation.resume(throwing: CancellationError())
                }
            }
        } onCancel: {
            gate.cancel()
        }
        #else
        throw OnDeviceWriterError.unavailable
        #endif
    }
}
