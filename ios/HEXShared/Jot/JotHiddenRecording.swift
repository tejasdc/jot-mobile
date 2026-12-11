import Foundation
#if canImport(AVFAudio)
import AVFAudio
#endif
#if canImport(UIKit)
import UIKit
#endif

/// Why a keyboard recording ended, on its dictation record.
nonisolated enum JotRecordingEnd: String, Codable, Sendable {
    /// Done, or a push-to-talk release.
    case done
    /// The keyboard hid and didn't come back within `JotHiddenRecording.window`.
    case keyboardHidden
    /// It came back in another field.
    case fieldChanged
    /// Another dictation was started while it was hidden.
    case newDictation
    /// iOS was about to suspend the hidden keyboard, so the microphone was closed first.
    case suspending
    /// Another sound held the microphone past `KeyboardJobWatchdog.captureInterruption`: a call
    /// or an alarm, which a keyboard can't tell apart.
    case interruptionTimeout
    /// No audio came and nothing said why.
    case silence
    /// WebKit's capture process ended (iOS reclaiming memory) after the keyboard had hidden.
    case memory
    /// The capture failed after the keyboard had hidden.
    case captureFailed
    /// iOS ended the keyboard itself (memory, most likely); a later one transcribed the audio.
    case keyboardEnded
}

/// What a keyboard can tell of the field it is in. UIKit's document identifier alone isn't
/// enough: the same text field gets a new one after losing focus or after its app went to the
/// background (iOS 27.2 Simulator), so the kind of box and the text at the cursor count too.
/// Held in memory only. Two empty boxes of one kind look the same; nothing goes into either
/// until he taps Done there.
nonisolated struct JotSeenField: Equatable, Sendable {
    var document: UUID?
    /// Keyboard type, return key, capitalization, autocorrection and content type.
    var kind: String
    /// The text before and after the cursor; nil where it can't be compared.
    var text: [String]?

    func isSame(as other: JotSeenField) -> Bool {
        if let document, document == other.document { return true }
        guard kind == other.kind else { return false }
        guard let text, let others = other.text else { return true }
        return text == others
    }

    /// No text on either side of the cursor.
    var isBlank: Bool { text?.allSatisfy(\.isEmpty) == true }
}

#if canImport(UIKit)
extension JotSeenField {
    @MainActor
    init(_ proxy: any UITextDocumentProxy, document: UUID?) {
        let traits: [Any?] = [
            proxy.keyboardType?.rawValue, proxy.returnKeyType?.rawValue, proxy.autocapitalizationType?.rawValue,
            proxy.autocorrectionType?.rawValue, proxy.textContentType ?? nil,
        ]
        self.init(
            document: document,
            kind: traits.map { $0.map { "\($0)" } ?? "-" }.joined(separator: " "),
            text: [proxy.documentContextBeforeInput ?? "", proxy.documentContextAfterInput ?? ""]
        )
    }
}
#endif

/// What one recording's record says of how it ended and the time it spent hidden.
nonisolated struct JotRecordingNotes: Equatable, Sendable {
    var ended: JotRecordingEnd?
    /// The field as the keyboard last saw it while recording on screen.
    var field: JotSeenField?
    private(set) var hides = 0
    private(set) var hiddenSeconds: TimeInterval = 0
    /// Audio that arrived while hidden: less than `hiddenSeconds` is what iOS withheld.
    var hiddenAudioBytes = 0
    private(set) var hiddenSince: TimeInterval?

    mutating func hid(at time: TimeInterval) {
        hides += 1
        hiddenSince = time
    }

    mutating func shown(at time: TimeInterval) {
        guard let since = hiddenSince else { return }
        hiddenSeconds += max(0, time - since)
        hiddenSince = nil
    }
}

/// A recording stays open while its keyboard is briefly off screen (a screenshot's preview,
/// Control Center, a quick look elsewhere) and carries on when a keyboard comes back to the
/// same field (`KeyboardLocalDictation`).
nonisolated enum JotHiddenRecording {
    /// The same 30 s in which a finished dictation still goes straight into its field
    /// (`KeyboardHeldDictation.insertWindow`). Longer keeps the microphone open with nothing on
    /// screen; passing it loses nothing said, only the joining up.
    static let window: TimeInterval = 30

    enum Return: Equatable {
        case resume
        /// Too early for UIKit to say which field this is.
        case wait
        case end(JotRecordingEnd)
    }

    /// What the keyboard now showing does with a hidden recording. Until its view is in a
    /// window (`onScreen`) its field may not be connected yet.
    static func onReturn(startedIn: JotSeenField?, now field: JotSeenField, onScreen: Bool, hiddenFor: TimeInterval) -> Return {
        if hiddenFor >= window { return .end(.keyboardHidden) }
        guard onScreen else { return .wait }
        guard let startedIn else { return .resume }
        return startedIn.isSame(as: field) ? .resume : .end(.fieldChanged)
    }

    private static let heldKey = "jot.hiddenRecording.held"

    /// Keeps other keyboards from transcribing the safety copy of a recording still open
    /// (`KeyboardInterruptedRecording`) until `until`.
    static func hold(_ jobID: String, until: TimeInterval, defaults: UserDefaults? = KeyboardBridge.sharedDefaults) {
        defaults?.set("\(jobID) \(until)", forKey: heldKey)
    }

    static func isHeld(_ jobID: String, at now: TimeInterval, defaults: UserDefaults? = KeyboardBridge.sharedDefaults) -> Bool {
        let held = defaults?.string(forKey: heldKey)?.split(separator: " ") ?? []
        guard held.count == 2, held[0] == jobID, let until = TimeInterval(held[1]) else { return false }
        return now < until
    }

    #if os(iOS)
    /// Asks iOS to keep the keyboard running for the window. `suspending` runs when iOS won't,
    /// while there is still time to close the microphone. Returns what gives the time back.
    static func stayAwake(suspending: @escaping @MainActor @Sendable () -> Void) -> @Sendable () -> Void {
        let finished = DispatchSemaphore(value: 0)
        ProcessInfo.processInfo.performExpiringActivity(withReason: "jot.hidden-recording") { @Sendable expired in
            guard expired else {
                _ = finished.wait(timeout: .now() + window + 1)
                return
            }
            finished.signal()
            DispatchQueue.main.sync { MainActor.assumeIsolated { suspending() } }
        }
        return { finished.signal() }
    }
    #endif

    #if canImport(AVFAudio)
    /// One 16-bit WAV of `parts` in order, at `destination` (which may be one of them), a
    /// buffer at a time. Nil, with the parts left as they are, when it can't be written.
    static func join(_ parts: [URL], into destination: URL) -> AVAudioFramePosition? {
        let joining = destination.deletingPathExtension().appendingPathExtension("joining.wav")
        do {
            let frames = try write(parts, to: joining)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: joining, to: destination)
            return frames
        } catch {
            try? FileManager.default.removeItem(at: joining)
            return nil
        }
    }

    /// Its own function so the written file is closed, header and all, when it returns.
    private static func write(_ parts: [URL], to url: URL) throws -> AVAudioFramePosition {
        var output: AVAudioFile?
        var frames: AVAudioFramePosition = 0
        for part in parts {
            let input = try AVAudioFile(forReading: part, commonFormat: .pcmFormatInt16, interleaved: true)
            let file = try output ?? AVAudioFile(forWriting: url, settings: input.fileFormat.settings, commonFormat: .pcmFormatInt16, interleaved: true)
            output = file
            guard let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 16_384) else {
                throw CocoaError(.featureUnsupported)
            }
            while input.framePosition < input.length {
                try input.read(into: buffer)
                guard buffer.frameLength > 0 else { break }
                try file.write(from: buffer)
                frames += AVAudioFramePosition(buffer.frameLength)
            }
        }
        return frames
    }
    #endif
}
