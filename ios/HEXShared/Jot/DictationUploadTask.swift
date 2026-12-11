import BackgroundTasks
import Foundation

/// The background run in which the app sends dictation records to thnkr.ing. iOS runs a
/// processing task only while the iPhone is idle, and ends it when he picks the phone up.
/// The app registers it (`DictationUploader`); the app and the keyboard ask for it.
nonisolated enum DictationUploadTask {
    static let identifier = "com.jot.mobile.Jot.upload-dictations"
    private static let askedKey = "jot.upload.asked"
    private static let keyboardInterval: TimeInterval = 6 * 60 * 60

    /// A new request replaces the one waiting.
    static func ask(after delay: TimeInterval) throws {
        let request = BGProcessingTaskRequest(identifier: identifier)
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false
        request.earliestBeginDate = Date(timeIntervalSinceNow: delay)
        try BGTaskScheduler.shared.submit(request)
    }

    /// So he never has to open Jot. This one request is all the keyboard does for uploading: it
    /// reads, encodes and sends nothing. At most every six hours, so that a keyboard in steady
    /// use doesn't keep pushing the run back, and well after the keyboard has come up.
    static func askFromKeyboard() {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5) {
            let defaults = KeyboardBridge.sharedDefaults
            let now = Date().timeIntervalSince1970
            guard now - (defaults?.double(forKey: askedKey) ?? 0) >= keyboardInterval else { return }
            do {
                try ask(after: 30 * 60)
                defaults?.set(now, forKey: askedKey)
            } catch {
                NSLog("Gari: iOS did not take the keyboard's upload request: %@", error.localizedDescription)
            }
        }
    }
}
