import FluidAudio
import Foundation

/// Checks Parakeet V2's text against the speech list (`JotSpeechList`) with FluidAudio's CTC
/// vocabulary boosting (Documentation/ASR/CustomVocabulary.md): a second, small model listens to
/// the same audio and a listed word replaces what Parakeet wrote only where it fits the sound
/// better. The model lives as long as Parakeet does. Whenever it can't run, Parakeet's text goes
/// in as it is and the dictation's record says why.
@MainActor
final class JotWordBooster {
    static let shared = JotWordBooster()

    /// A wrong swap costs more than a miss (FluidAudio #967): the listed word gets no head start
    /// over what was heard and must be spelled close to it, and the acoustic-only rescue, the
    /// main source of false swaps for short lists (#724), is off.
    private static let thresholds = VocabularyBoostingSession.Thresholds(cbw: 0, minSimilarity: 0.7)
    private static let config = VocabularyRescorer.Config(spotterRescueEnabled: false)

    private var parakeetLoaded = false
    private var models: CtcModels?
    private var session: (terms: [JotSpeechList.Term], boosting: VocabularyBoostingSession)?
    private var loadTask: Task<Void, Never>?
    private var tooBig = false
    /// Not tried again in this keyboard process.
    private var loadFailed = false
    private var warnedAt: Date?

    private init() {
        NotificationCenter.default.addObserver(forName: JotSpeechList.changed, object: nil, queue: nil) { _ in
            Task { @MainActor in JotWordBooster.shared.prepare() }
        }
    }

    func parakeetChanged(english: Bool) {
        parakeetLoaded = english
        if english { prepare() } else { release() }
    }

    func memoryWarned() {
        warnedAt = Date()
        release()
    }

    /// Loads the model when there is a word to listen for and room for it. Dictation never
    /// waits for this.
    private func prepare() {
        guard parakeetLoaded, models == nil, loadTask == nil, !tooBig, !loadFailed, !UnfinishedRuns.tooMany,
              warnedAt.map({ Date().timeIntervalSince($0) >= KeyboardParakeet.reloadAfterWarning }) ?? true,
              JotWordModel.isDownloaded, !JotSpeechList().terms().isEmpty else { return }
        let before = KeyboardParakeet.memory()
        guard before.available == 0 || before.available >= KeyboardParakeetBudget.loadHeadroom else {
            KeyboardProbeLog.shared.write("speech list: model not loaded, short of memory \(before)")
            return
        }
        let directory = JotWordModel.directory
        loadTask = Task {
            UnfinishedRuns.begin()
            defer {
                UnfinishedRuns.end()
                loadTask = nil
            }
            do {
                let loaded = try await Task.detached(priority: .utility) {
                    try await CtcModels.loadDirect(from: directory)
                }.value
                guard !Task.isCancelled, parakeetLoaded else { return }
                let after = KeyboardParakeet.memory()
                // Parakeet's own need plus what this model was measured to add must fit.
                let added = max(0, after.footprint - before.footprint)
                KeyboardProbeLog.shared.write(String(
                    format: "speech list: model loaded, added %.1f MB %@", KeyboardParakeet.mb(added), after.description
                ))
                guard after.available == 0
                        || after.footprint + after.available >= KeyboardParakeetBudget.requiredLimit + added else {
                    tooBig = true
                    return
                }
                models = loaded
            } catch {
                loadFailed = true
                KeyboardProbeLog.shared.write("speech list: model didn't load: \(error)")
            }
        }
    }

    private func release() {
        loadTask?.cancel()
        models = nil
        session = nil
    }

    /// Parakeet's `text`, with the listed words put where they were heard.
    func apply(to result: ASRResult, text: String, audio url: URL, english: Bool) async -> String {
        let terms = JotSpeechList().terms()
        guard !terms.isEmpty else { return text }
        let started = Date()
        var report = DictationRecord.WordList(terms: terms.count, before: text, after: text)
        defer {
            report.milliseconds = Int((Date().timeIntervalSince(started) * 1000).rounded())
            TranscriptionWatch.wordList(url, report)
        }
        if let reason = unavailable(english: english) {
            report.notUsed = reason
            return text
        }
        guard let models, let timings = result.tokenTimings, !timings.isEmpty else {
            report.notUsed = .failed
            return text
        }
        UnfinishedRuns.begin()
        defer { UnfinishedRuns.end() }
        do {
            let boosting = try await boostingSession(for: terms, models: models)
            let (source, _) = try AudioSourceFactory().makeDiskBackedSource(
                from: url, targetSampleRate: ASRConstants.sampleRate
            )
            defer { source.cleanup() }
            var pieces: [String] = []
            var swaps: [DictationRecord.WordList.Swap] = []
            let tokens = timings.map {
                JotWordWindows.Token(
                    startsWord: $0.token.hasPrefix(" ") || $0.token.hasPrefix("▁"), start: $0.startTime, end: $0.endTime
                )
            }
            for window in JotWordWindows.split(tokens) {
                // A memory warning released the model: what's left of the dictation stays as heard.
                guard self.models != nil else {
                    report.notUsed = .memoryWarning
                    return text
                }
                let part = Array(timings[window])
                var piece = Self.text(of: part)
                let offset = max(0, part[0].startTime - JotWordWindows.margin)
                let local = part.map {
                    TokenTiming(
                        token: $0.token, tokenId: $0.tokenId, startTime: $0.startTime - offset,
                        endTime: $0.endTime - offset, confidence: $0.confidence
                    )
                }
                // No word here is spelled like a listed one: the audio needn't be heard again.
                if boosting.hasCTCRescoringCandidates(text: piece, tokenTimings: local) {
                    let first = Int(offset * Double(ASRConstants.sampleRate))
                    let last = Int((part[part.count - 1].endTime + JotWordWindows.margin) * Double(ASRConstants.sampleRate))
                    let count = max(0, min(last, source.sampleCount) - first)
                    var samples = [Float](repeating: 0, count: count)
                    try samples.withUnsafeMutableBufferPointer { buffer in
                        if let base = buffer.baseAddress {
                            try source.copySamples(into: base, offset: first, count: count)
                        }
                    }
                    if let output = await boosting.rescore(text: piece, tokenTimings: local, audioSamples: samples),
                       output.wasModified {
                        piece = output.text
                        swaps += output.replacements.compactMap { replacement -> DictationRecord.WordList.Swap? in
                            guard replacement.shouldReplace, let to = replacement.replacementWord else { return nil }
                            return DictationRecord.WordList.Swap(from: replacement.originalWord, to: to)
                        }
                    }
                }
                pieces.append(piece)
            }
            guard !swaps.isEmpty else { return text }
            report.swaps = swaps
            report.after = pieces.filter { !$0.isEmpty }.joined(separator: " ")
            return report.after
        } catch {
            KeyboardProbeLog.shared.write("speech list: failed: \(error)")
            report.notUsed = .failed
            return text
        }
    }

    private func unavailable(english: Bool) -> DictationRecord.WordList.NotUsed? {
        guard english else { return .multilingual }
        guard JotWordModel.isDownloaded else { return .notDownloaded }
        if UnfinishedRuns.tooMany { return .endedKeyboard }
        if tooBig { return .keyboardTooSmall }
        if loadFailed { return .failed }
        guard models != nil else {
            prepare()
            return loadTask != nil ? .stillLoading : .shortOfMemory
        }
        let memory = KeyboardParakeet.memory()
        guard memory.available == 0 || memory.available >= KeyboardParakeetBudget.transcribeHeadroom else {
            return .shortOfMemory
        }
        return nil
    }

    private func boostingSession(for terms: [JotSpeechList.Term], models: CtcModels) async throws -> VocabularyBoostingSession {
        if let session, session.terms == terms { return session.boosting }
        let vocabulary = CustomVocabularyContext(terms: terms.map {
            CustomVocabularyTerm(text: $0.term, aliases: $0.heard)
        })
        let boosting = try await VocabularyBoostingSession(
            vocabulary: vocabulary, ctcModels: models, config: Self.config, thresholds: Self.thresholds
        )
        session = (terms, boosting)
        return boosting
    }

    private static func text(of timings: [TokenTiming]) -> String {
        timings.map(\.token).filter { $0 != "<unk>" }.joined()
            .replacingOccurrences(of: "▁", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}

/// The word model's memory in the keyboard is not yet measured. A run that never ends is iOS
/// closing the keyboard during it: after two in a row it stays off until the app is updated.
private enum UnfinishedRuns {
    private static let countKey = "jot.speechList.unfinished"
    private static let buildKey = "jot.speechList.unfinishedBuild"

    private static var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "" }

    private static var count: Int {
        let defaults = KeyboardBridge.sharedDefaults
        return defaults?.string(forKey: buildKey) == build ? defaults?.integer(forKey: countKey) ?? 0 : 0
    }

    static var tooMany: Bool { count >= 2 }

    static func begin() {
        let next = count + 1
        KeyboardBridge.sharedDefaults?.set(build, forKey: buildKey)
        KeyboardBridge.sharedDefaults?.set(next, forKey: countKey)
    }

    static func end() {
        KeyboardBridge.sharedDefaults?.set(0, forKey: countKey)
    }
}
