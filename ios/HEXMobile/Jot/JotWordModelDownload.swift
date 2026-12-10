import FluidAudio
import Foundation

/// Gets the speech list's model (about 103 MB) into the App Group once Parakeet V2 is there, the
/// way Hex gets Parakeet: by itself on Wi-Fi (or any connection when the keyboard's speech model
/// was turned on by hand), picked up from where it stopped at each launch and return.
@MainActor
enum JotWordModelDownload {
    private static var task: Task<Void, Never>?
    private static var watching = false

    static func startIfWanted() {
        let settings = KeyboardParakeetSettings()
        // Gone with Parakeet itself: it is no use without it.
        guard FileManager.default.fileExists(atPath: ParakeetTranscriber.cacheDirectory.path), !settings.isTurnedOff else {
            if task == nil { try? FileManager.default.removeItem(at: JotWordModel.directory) }
            return
        }
        guard task == nil, KeyboardParakeetSettings.fits(), !JotWordModel.isDownloaded,
              SpeechModelStore.isComplete(ParakeetTranscriber.cacheDirectory) else { return }
        let network = SpeechModelDownloadNetwork.shared
        guard settings.isTurnedOnByHand || network.mayDownload(.english) else {
            network.watch()
            if !watching {
                watching = true
                network.observe { unmetered in
                    if unmetered { startIfWanted() }
                }
            }
            return
        }
        task = Task {
            defer { task = nil }
            do {
                SpeechModelStore.prepareRoot()
                try await ModelHub.download(.parakeetCtc110m, to: SpeechModelStore.root)
                let tokenizer = JotWordModel.directory.appendingPathComponent("tokenizer.json")
                guard CtcModels.modelsExist(at: JotWordModel.directory),
                      FileManager.default.fileExists(atPath: tokenizer.path) else { return }
                SpeechModelStore.markComplete(JotWordModel.directory)
            } catch {
                print("speech list model: download stopped: \(error)")
            }
        }
    }
}
