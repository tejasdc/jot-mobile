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
    /// Apple's model refused; the value is the exact error case, for the dictation record.
    case declined(String)

    static let declinedReason = "Apple's writing model declined it"

    var errorDescription: String? {
        switch self {
        case .timedOut: "Apple Intelligence took too long"
        case .unavailable: "Apple Intelligence is unavailable"
        case .declined: Self.declinedReason
        }
    }

    /// The type and case of a model error. Read by name, so both Xcode 26's
    /// `GenerationError` and the types that replace it in iOS 27 are covered.
    static func errorCase(_ error: Error) -> String {
        let name = Mirror(reflecting: error).children.first?.label ?? String(describing: error)
        return "\(String(reflecting: type(of: error))).\(name)"
    }

    /// `.declined` when the error is the model refusing, nil for every other failure.
    static func decline(from error: Error) -> OnDeviceWriterError? {
        let name = errorCase(error)
        return name.hasSuffix(".guardrailViolation") || name.hasSuffix(".refusal") ? .declined(name) : nil
    }
}

extension OnDeviceWriting {
    /// One edit of his own words. When the model declines (an error, or a refusal written as
    /// the reply), it is asked once more with the request put as an edit of his own draft,
    /// and `.declined` is thrown if it declines again.
    func edit(
        _ prompt: String, retryLead: String, instructions: String, budget: Duration
    ) async throws -> String {
        var declined = ""
        for lead in ["", retryLead + "\n\n"] {
            do {
                var reply = try await respond(to: lead + prompt, instructions: instructions, budget: budget)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if InstructionWriter.isRefusal(reply, to: prompt) {
                    declined = InstructionWriter.refusalReply
                    continue
                }
                // The retry's opening line is not part of his draft.
                if !lead.isEmpty, reply.hasPrefix(retryLead) {
                    reply = String(reply.dropFirst(retryLead.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                return reply
            } catch OnDeviceWriterError.declined(let errorCase) {
                declined = errorCase
            }
        }
        throw OnDeviceWriterError.declined(declined)
    }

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
    #if canImport(FoundationModels)
    /// Every call here edits his own words, which is what Apple's permissive content
    /// transformations are for. The default guardrails are for open-ended generation and
    /// refused ordinary instructions.
    private static let storedModel: Any? = {
        guard #available(iOS 26.0, *) else { return nil }
        return SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)
    }()

    @available(iOS 26.0, *)
    private static var model: SystemLanguageModel { storedModel as? SystemLanguageModel ?? .default }
    #endif

    var unavailableReason: String? {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *) else { return "Requires iOS 26" }
        switch Self.model.availability {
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
        return Self.model.supportsLocale(Locale(identifier: language))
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
                    let session = LanguageModelSession(model: Self.model, instructions: instructions)
                    do {
                        let options = InstructionWriter.isSpokenEdit(instructions, prompt: prompt)
                            ? GenerationOptions(sampling: .greedy)
                            : GenerationOptions(temperature: 0.2)
                        let content = try await session.respond(
                            to: prompt,
                            options: options
                        ).content
                        if gate.claim() { continuation.resume(returning: content) }
                    } catch {
                        if gate.claim() { continuation.resume(throwing: OnDeviceWriterError.decline(from: error) ?? error) }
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
