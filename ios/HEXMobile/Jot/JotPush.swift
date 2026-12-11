import AuthenticationServices
import CryptoKit
import os
import SwiftUI
import UIKit
import UserNotifications

/// Pairing this iPhone with his server for pushed verification codes. His thnkr.ing sign-in, on
/// the pairing page, decides who receives codes; the app's upload credential has no part in it.
@MainActor
enum JotPush {
    nonisolated static let log = Logger(subsystem: "com.jot.mobile.Jot", category: "push")
    private static var waiting: [CheckedContinuation<Data, any Error>] = []

    /// The server's id for this iPhone once approved.
    static var keyID: String? {
        get { UserDefaults.standard.string(forKey: "jot.codes.deviceKeyID") }
        set { UserDefaults.standard.set(newValue, forKey: "jot.codes.deviceKeyID") }
    }

    /// Apple's token for this install, asked afresh: it can change. iOS may call back with
    /// neither a token nor an error (no network), so the wait ends by itself.
    static func token() async throws -> Data {
        let deadline = Task {
            try await Task.sleep(for: .seconds(15))
            JotPush.received(.failure(JotPairingFailure(String(localized: "Apple gave this iPhone no push address. Check the connection."))))
        }
        defer { deadline.cancel() }
        return try await withCheckedThrowingContinuation { continuation in
            waiting.append(continuation)
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

    /// Why the server last refused this paired iPhone's token, shown in Settings.
    static var refusal: String?

    static func received(_ result: Result<Data, any Error>) {
        let asked = waiting
        waiting = []
        asked.forEach { $0.resume(with: result) }
        switch result {
        case .success(let token):
            // A paired iPhone tells the server its token every time, so a change, or a
            // refresh the server never got, is sent again.
            guard let keyID, let key = JotDeviceKey.signingKey(),
                  let request = try? JotPairing.tokenRequest(keyID: keyID, token: token, key: key) else { return }
            Task { JotPush.refusal = await JotPairing.send(request) }
        case .failure(let error):
            log.error("iOS gave no push token: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// The server's pairing contract (thinkering), in one place.
enum JotPairing {
    static let callbackScheme = "jot-pair"
    private static let page = URL(string: "https://thnkr.ing/jot/pair")!
    private static let tokenURL = URL(string: "https://thnkr.ing/api/jot/devices/token")!
    private static let environment =
        Bundle.main.object(forInfoDictionaryKey: "JOTPushEnvironment") as? String == "development"
        ? "development" : "production"

    static func pageURL(
        token: Data,
        key: Curve25519.KeyAgreement.PublicKey,
        signingKey: Curve25519.Signing.PublicKey,
        name: String
    ) -> URL {
        var url = URLComponents(url: page, resolvingAgainstBaseURL: false)!
        url.queryItems = [
            URLQueryItem(name: "key", value: base64URL(key.rawRepresentation)),
            URLQueryItem(name: "signingKey", value: base64URL(signingKey.rawRepresentation)),
            URLQueryItem(name: "token", value: hex(token)),
            URLQueryItem(name: "environment", value: environment),
            URLQueryItem(name: "name", value: name),
            // An older thnkr.ing service worker serves the app shell for plain /jot/pair;
            // with app=gari it passes the request to the server's approval page.
            URLQueryItem(name: "app", value: "gari"),
        ]
        return url.url!
    }

    /// `jot-pair://paired?keyId=…`
    static func keyID(from callback: URL) -> String? {
        URLComponents(url: callback, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "keyId" }?.value
            .flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The body, signed as sent (Ed25519, base64 in `X-Jot-Signature`).
    static func tokenRequest(keyID: String, token: Data, key: Curve25519.Signing.PrivateKey) throws -> URLRequest {
        let body = try JSONEncoder().encode([
            "keyId": keyID, "token": hex(token), "environment": environment,
            "issuedAt": ISO8601DateFormatter().string(from: Date()),
        ])
        var request = URLRequest(url: tokenURL, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(try key.signature(for: body).base64EncodedString(), forHTTPHeaderField: "X-Jot-Signature")
        request.httpBody = body
        return request
    }

    /// The reason to show him when the server refuses the token. Being offline is not one:
    /// the next time Gari comes forward sends it again.
    static func send(_ request: URLRequest) async -> String? {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (_, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            JotPush.log.notice("token refresh answered \(status)")
            return status == 403 ? String(localized: "thnkr.ing no longer accepts this iPhone.") : nil
        } catch {
            JotPush.log.error("token refresh failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

final class JotPushDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return true }
        #if DEBUG
        JotTestPush.runIfAsked()
        #endif
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                if JotPush.keyID != nil { UIApplication.shared.registerForRemoteNotifications() }
            }
        }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        JotPush.received(.success(deviceToken))
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        JotPush.received(.failure(error))
    }
}

/// A step of turning codes on that did not work, in words for him.
struct JotPairingFailure: LocalizedError {
    let reason: String
    init(_ reason: String) { self.reason = reason }
    var errorDescription: String? { reason }
}

/// Settings › Keyboard: what codes on the keyboard are, turning them on, and why it did not work.
/// Only his build shows it.
struct JotCodesSettingsCard: View {
    @Environment(\.webAuthenticationSession) private var webSession
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var paired = JotPush.keyID != nil
    @State private var explaining = false
    @State private var continuing = false
    @State private var working = false
    @State private var problem: String?
    @State private var notificationsDenied = false

    var body: some View {
        if DictationUploader.token != nil {
            SettingsCard {
                SettingsRowLabel(title: String(localized: "Verification codes on the keyboard"), detail: detail)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)

                if notificationsDenied {
                    action(String(localized: "Open iOS Settings")) {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                }
                if problem != nil {
                    action(String(localized: "Try again")) { explaining = true }
                } else if !paired {
                    action(String(localized: "Turn on")) { explaining = true }
                }
            }
            .task(id: scenePhase) { await check() }
            // The steps start once the sheet is gone: iOS cannot show the approval page over it.
            .sheet(isPresented: $explaining, onDismiss: {
                guard continuing else { return }
                continuing = false
                Task { await turnOn() }
            }) {
                JotCodesSteps {
                    continuing = true
                    explaining = false
                }
            }
        }
    }

    private func action(_ title: String, perform: @escaping @MainActor () -> Void) -> some View {
        VStack(spacing: 0) {
            SettingsDivider()
            Button(action: perform) {
                SettingsLinkLabel(title: title)
            }
            .buttonStyle(.plain)
            .disabled(working)
        }
    }

    private var detail: String {
        if working { return String(localized: "Turning on…") }
        if let problem { return problem }
        return paired
            ? String(localized: "On. Codes from your email appear above the keys.")
            : String(localized: "Codes from your email appear above the keys. One tap types them.")
    }

    /// What changed while he was away: notifications turned off or back on, a refused token.
    private func check() async {
        guard !working else { return }
        let denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
        if denied, paired {
            notificationsDenied = true
            problem = String(localized: "Off: notifications are not allowed for Gari, so codes cannot arrive.")
            return
        }
        if notificationsDenied, !denied {
            notificationsDenied = false
            problem = nil
        }
        if let refusal = JotPush.refusal { problem = refusal }
    }

    private func turnOn() async {
        working = true
        problem = nil
        notificationsDenied = false
        defer { working = false }
        do {
            try await pair()
            JotPush.refusal = nil
            paired = true
        } catch {
            let reason = (error as? JotPairingFailure)?.reason ?? plainReason(error)
            JotPush.log.error("turning codes on failed: \(reason, privacy: .public)")
            problem = reason
        }
    }

    private func plainReason(_ error: any Error) -> String {
        if case ASWebAuthenticationSessionError.canceledLogin = error {
            return String(localized: "The approval page was closed before this iPhone was approved.")
        }
        return error.localizedDescription
    }

    private func pair() async throws {
        // The alert says a code is waiting; without it iOS runs nothing when it arrives.
        guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) else {
            notificationsDenied = true
            throw JotPairingFailure(String(localized: "Notifications are not allowed for Gari, so codes cannot arrive."))
        }
        guard let key = JotDeviceKey.agreementKey(create: true),
              let signingKey = JotDeviceKey.signingKey(create: true) else {
            throw JotPairingFailure(String(localized: "This iPhone could not make its key."))
        }
        let token = try await JotPush.token()
        let callback = try await webSession.authenticate(
            using: JotPairing.pageURL(
                token: token, key: key.publicKey, signingKey: signingKey.publicKey, name: UIDevice.current.name
            ),
            callbackURLScheme: JotPairing.callbackScheme
        )
        guard let keyID = JotPairing.keyID(from: callback) else {
            throw JotPairingFailure(String(localized: "thnkr.ing did not confirm this iPhone."))
        }
        JotPush.keyID = keyID
    }
}

/// What the two taps after Turn on are for, before iOS asks anything.
private struct JotCodesSteps: View {
    let onContinue: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Two steps: allow notifications (codes arrive as a notification), then approve this iPhone with your thnkr.ing passkey.")
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: onContinue) {
                Text("Continue").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Button("Not now") { dismiss() }
                .frame(maxWidth: .infinity)
        }
        .padding(24)
        .presentationDetents([.height(260)])
    }
}

#if DEBUG
/// `--jot-test-code 482913`: seals that code to this install's own key, writes the push to
/// Documents/jot-test-push.apns for `xcrun simctl push`, and (a simulated push may not run the
/// extension) opens it as the extension would and hands the code to the keyboard in the App Group.
/// The app has no part in the code's keychain group, so the keyboard puts it there itself.
enum JotTestPush {
    static func runIfAsked() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "--jot-test-code"), flag + 1 < arguments.count,
              let key = JotDeviceKey.agreementKey(create: true),
              let plaintext = try? JSONSerialization.data(withJSONObject: [
                  "code": arguments[flag + 1], "label": "Google", "arrivedAt": Date().timeIntervalSince1970,
              ]),
              let sealed = try? JotCodeSeal.seal(plaintext, to: key.publicKey) else { return }
        let push: [String: Any] = [
            "aps": ["alert": ["body": "Code from Google, ready on your Gari keyboard"], "mutable-content": 1],
            "jotCodeSealed": sealed,
        ]
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? JSONSerialization.data(withJSONObject: push)
            .write(to: documents.appendingPathComponent("jot-test-push.apns"))
        if let code = JotCodeSeal.open(userInfo: push, with: key), let data = try? JSONEncoder().encode(code) {
            KeyboardBridge.sharedDefaults?.set(data, forKey: JotCodes.testCodeKey)
        }
    }
}
#endif
