import FluidAudio
import Foundation

/// The 110M CTC model that checks Parakeet V2's text against the speech list (`JotSpeechList`),
/// kept beside Parakeet in the App Group: the app downloads it, the keyboard loads it.
nonisolated enum JotWordModel {
    static var directory: URL {
        SpeechModelStore.root.appendingPathComponent(Repo.parakeetCtc110m.folderName, isDirectory: true)
    }

    static var isDownloaded: Bool { SpeechModelStore.isComplete(directory) }
}
