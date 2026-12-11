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

    /// Apple's token for this install, asked afresh: it can change.
    static func token() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            waiting.append(continuation)
            UIApplication.shared.registerForRemoteNotifications()
        }
    }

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
            Task { await JotPairing.send(request) }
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
    #if DEBUG
    private static let environment = "development"
    #else
    private static let environment = "production"
    #endif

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

    static func send(_ request: URLRequest) async {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (_, response) = try await session.data(for: request)
            JotPush.log.notice("token refresh answered \((response as? HTTPURLResponse)?.statusCode ?? 0)")
        } catch {
            JotPush.log.error("token refresh failed: \(error.localizedDescription, privacy: .public)")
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

/// Settings › Keyboard: pair this iPhone. Only his build shows it.
struct JotCodesSettingsCard: View {
    @Environment(\.webAuthenticationSession) private var webSession
    @State private var paired = JotPush.keyID != nil
    @State private var pairing = false
    @State private var problem: String?

    var body: some View {
        if DictationUploader.token != nil {
            SettingsCard {
                Button {
                    Task { await pair() }
                } label: {
                    SettingsLinkLabel(title: String(localized: "Get my codes on this keyboard"))
                }
                .buttonStyle(.plain)
                .disabled(pairing)

                SettingsDivider()

                SettingsRowLabel(title: status, detail: problem)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            }
        }
    }

    private var status: String {
        if pairing { return String(localized: "Pairing…") }
        return paired
            ? String(localized: "Verification codes from your email and texts show above the keys")
            : String(localized: "Off")
    }

    private func pair() async {
        pairing = true
        problem = nil
        defer { pairing = false }
        do {
            // The alert says a code is waiting; without it iOS runs nothing when it arrives.
            guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) else {
                problem = String(localized: "Allow notifications for Gari in Settings, then try again")
                return
            }
            guard let key = JotDeviceKey.agreementKey(create: true),
                  let signingKey = JotDeviceKey.signingKey(create: true) else {
                problem = String(localized: "This iPhone could not make a key")
                return
            }
            let token = try await JotPush.token()
            let callback = try await webSession.authenticate(
                using: JotPairing.pageURL(
                    token: token, key: key.publicKey, signingKey: signingKey.publicKey, name: UIDevice.current.name
                ),
                callbackURLScheme: JotPairing.callbackScheme
            )
            guard let keyID = JotPairing.keyID(from: callback) else {
                problem = String(localized: "thnkr.ing did not confirm the pairing")
                return
            }
            JotPush.keyID = keyID
            paired = true
        } catch ASWebAuthenticationSessionError.canceledLogin {
            return
        } catch {
            problem = error.localizedDescription
        }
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
