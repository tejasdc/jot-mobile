import AppIntents
import Foundation
import UniformTypeIdentifiers

/// Shortcuts: an audio file in, its text out. Carried over from the first Jot.
nonisolated struct TranscribeAudioFileIntent: AppIntent {
    static let title: LocalizedStringResource = "Transcribe Audio File"
    static let description = IntentDescription("Turns an audio file into text on this device.")

    @Parameter(title: "Audio File", supportedContentTypes: [.audio])
    var audioFile: IntentFile

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let name = audioFile.filename as NSString
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jot-file-\(UUID().uuidString)")
            .appendingPathExtension(name.pathExtension.isEmpty ? "m4a" : name.pathExtension)
        try audioFile.data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let text = try await DictationController.shared.transcribeFile(url)
        return .result(value: text)
    }
}

extension DictationController {
    /// A file goes through the same steps as speech, without spoken commands: what a
    /// recording says is not an instruction to Jot.
    func transcribeFile(_ url: URL) async throws -> String {
        if !isModelReady {
            prepareModel()
            for _ in 0..<120 where !isModelReady {
                try await Task.sleep(for: .milliseconds(500))
            }
        }
        guard isModelReady else { throw ParakeetTranscriber.TranscriberError.notPrepared }
        let engine = transcriber
        var preferences = DictationPipeline.Preferences.current(style: style)
        preferences.commandTrigger = ""
        let heard = try await engine.transcribe(url, vocabulary: preferences.recognitionHints)
        let stages = await DictationPipeline(preferences: preferences, language: await engine.languageIdentifier)
            .run(heard)
        DictationHistory().add(stages.historyEntry)
        return stages.formatted
    }
}
