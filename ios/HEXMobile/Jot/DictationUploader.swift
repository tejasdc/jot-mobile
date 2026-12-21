import BackgroundTasks
import UIKit

/// Sends the keyboard's dictation records and recordings to thnkr.ing: in the processing task
/// iOS gives the app while the iPhone is idle, and for the moment iOS allows after he leaves
/// Jot. One file at a time, stopping the moment a Jot keyboard is on screen. The credential only
/// writes these and is put into the build on the Mac (`scripts/testflight.sh`); a build without
/// it sends nothing.
actor DictationUploader {
    static let shared = DictationUploader()
    private static let base = URL(string: "https://thnkr.ing/api/jot/v1/dictations")!

    private struct KeyboardInUse: Error {}

    private var running = false

    /// Called as the app launches, which is when iOS wants the task registered.
    nonisolated static func start() {
        // Registered even without a credential: iOS must find a handler for what the keyboard asks.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: DictationUploadTask.identifier, using: nil) { task in
            nonisolated(unsafe) let task = task
            let run = Task {
                let finished = await shared.run()
                askAgain(finished: finished)
                task.setTaskCompleted(success: finished)
            }
            task.expirationHandler = { run.cancel() }
        }
        guard token != nil else { return }
        askAgain(finished: false)
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { sendOnLeaving() }
        }
    }

    private nonisolated static func askAgain(finished: Bool) {
        guard token != nil else { return }
        try? DictationUploadTask.ask(after: finished ? 6 * 60 * 60 : 15 * 60)
    }

    @MainActor
    private static func sendOnLeaving() {
        let run = Task { await shared.run() }
        let background = UIApplication.shared.beginBackgroundTask(withName: "jot.upload") { run.cancel() }
        Task {
            _ = await run.value
            UIApplication.shared.endBackgroundTask(background)
        }
    }

    nonisolated static var token: String? {
        guard let file = Bundle.main.url(forResource: "jot-dictation", withExtension: "token"),
              let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }

    /// True when nothing is left that could be sent now.
    @discardableResult
    func run() async -> Bool {
        guard !running, let token = Self.token else { return false }
        running = true
        defer { running = false }
        let queue = DictationUploadQueue()
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        var left = false
        for item in queue.pending() {
            var tries = 0
            sending: while true {
                guard !Task.isCancelled, !(await Self.keyboardShown()) else { return false }
                guard let file = queue.file(for: item) else {
                    if item.piece == .record { left = true }
                    break
                }
                var request = URLRequest(url: Self.base
                    .appendingPathComponent(item.id.uuidString.lowercased())
                    .appendingPathComponent(item.piece.rawValue))
                request.httpMethod = "PUT"
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                request.setValue(item.piece == .record ? "application/json" : "audio/wav",
                                 forHTTPHeaderField: "Content-Type")
                // Recordings are large: they wait for Wi-Fi.
                request.allowsExpensiveNetworkAccess = item.piece == .record
                request.allowsConstrainedNetworkAccess = item.piece == .record
                do {
                    let (data, response) = try await Self.upload(request, from: file, in: session)
                    guard let response = response as? HTTPURLResponse else { return false }
                    let retryAfter = response.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
                    switch queue.answered(item, status: response.statusCode, body: data, retryAfter: retryAfter) {
                    case .onward:
                        break sending
                    case .wait(let seconds):
                        tries += 1
                        guard tries <= 3 else { return false }
                        try await Task.sleep(for: .seconds(seconds))
                    case .stop:
                        return false
                    }
                } catch {
                    // No Wi-Fi for a recording leaves it for later; anything else ends the run.
                    guard (error as? URLError)?.networkUnavailableReason != nil else { return false }
                    left = true
                    break sending
                }
            }
        }
        return !left
    }

    @MainActor
    private static func keyboardShown() -> Bool { KeyboardBridge().isKeyboardShown() }

    /// The upload, cancelled if a keyboard comes up while it runs.
    private nonisolated static func upload(
        _ request: URLRequest, from file: URL, in session: URLSession
    ) async throws -> (Data, URLResponse) {
        try await withThrowingTaskGroup(of: (Data, URLResponse).self) { group in
            group.addTask { try await session.upload(for: request, fromFile: file) }
            group.addTask {
                while !(await keyboardShown()) {
                    try await Task.sleep(for: .seconds(1))
                }
                throw KeyboardInUse()
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }
}
