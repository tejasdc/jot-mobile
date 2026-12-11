// The command-word recognition runner (scripts/command-word-test.py). It listens to
// recordings with the speech engines Gari ships and reports, for each candidate word, what the
// app's own splitter (SpokenCommands) makes of what each engine heard. It scores nothing itself.
//
//   Runner <manifest.json> <results.json> <engine,engine,...>
//
// Engines: parakeet (FluidAudio Parakeet V2, as the keyboard runs it), apple (SpeechTranscriber),
// dictation (DictationTranscriber). Needs a Mac with Apple silicon and macOS 26 or later.
import AVFoundation
import CoreML
import FluidAudio
import Foundation
import Speech

struct Entry: Decodable {
    var id: String
    var path: String
    /// The words to find in what was heard, each judged by `SpokenCommands.split`.
    var triggers: [String]
}

struct Reading: Encodable {
    var hasMarkers: Bool
    var instructions: [String]
    var dictated: String
}

struct Heard: Encodable {
    var id: String
    var engine: String
    var text: String
    var error: String?
    var readings: [String: Reading]
}

protocol Engine {
    var name: String { get }
    func transcribe(_ url: URL) async throws -> String
}

final class ParakeetEngine: Engine {
    let name = "parakeet"
    private let manager: AsrManager

    init() async throws {
        let models = try await AsrModels.downloadAndLoad(version: .v2)
        manager = AsrManager(config: ASRConfig(parallelChunkConcurrency: 1))
        try await manager.loadModels(models)
    }

    func transcribe(_ url: URL) async throws -> String {
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        return try await manager.transcribe(url, decoderState: &state).text
    }
}

final class AppleEngine: Engine {
    let name: String
    private let dictation: Bool
    private let locale = Locale(identifier: "en-US")

    init(dictation: Bool) {
        self.dictation = dictation
        name = dictation ? "dictation" : "apple"
    }

    func transcribe(_ url: URL) async throws -> String {
        let file = try AVAudioFile(forReading: url)
        var segments: [String] = []
        if dictation {
            let module = DictationTranscriber(locale: locale, preset: .longDictation)
            try await install(module)
            let analyzer = SpeechAnalyzer(modules: [module])
            try await analyzer.start(inputAudioFile: file, finishAfterFile: true)
            for try await result in module.results where result.isFinal { segments.append(String(result.text.characters)) }
        } else {
            let module = SpeechTranscriber(
                locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: []
            )
            try await install(module)
            let analyzer = SpeechAnalyzer(modules: [module])
            try await analyzer.start(inputAudioFile: file, finishAfterFile: true)
            for try await result in module.results where result.isFinal { segments.append(String(result.text.characters)) }
        }
        return segments.joined()
    }

    private func install(_ module: any SpeechModule) async throws {
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await request.downloadAndInstall()
        }
    }
}

@MainActor
func main() async throws {
    let arguments = CommandLine.arguments
    guard arguments.count >= 4 else {
        print("usage: Runner <manifest.json> <results.json> <parakeet,apple,dictation>")
        exit(2)
    }
    let entries = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: URL(fileURLWithPath: arguments[1])))
    var engines: [any Engine] = []
    for name in arguments[3].split(separator: ",") {
        switch name {
        case "parakeet": engines.append(try await ParakeetEngine())
        case "apple": engines.append(AppleEngine(dictation: false))
        case "dictation": engines.append(AppleEngine(dictation: true))
        default: fatalError("unknown engine \(name)")
        }
    }
    var results: [Heard] = []
    for (index, entry) in entries.enumerated() {
        for engine in engines {
            var heard = Heard(id: entry.id, engine: engine.name, text: "", error: nil, readings: [:])
            do {
                heard.text = try await engine.transcribe(URL(fileURLWithPath: entry.path))
                for trigger in entry.triggers {
                    let split = SpokenCommands.split(heard.text, trigger: trigger)
                    heard.readings[trigger] = Reading(
                        hasMarkers: split.hasMarkers, instructions: split.instructions, dictated: split.dictated
                    )
                }
            } catch {
                heard.error = String(describing: error)
            }
            results.append(heard)
        }
        if (index + 1) % 25 == 0 { print("\(index + 1)/\(entries.count) recordings heard") }
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted]
    try encoder.encode(results).write(to: URL(fileURLWithPath: arguments[2]))
}

try await main()
