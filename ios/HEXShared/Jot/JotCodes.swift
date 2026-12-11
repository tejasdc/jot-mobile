import UIKit

/// Codes that just arrived in his Gmail, as a strip chip that types them. iOS gives Messages and
/// Mail codes only to Apple's keyboard, so his server serves these (thinkering,
/// `GET /api/jot/v1/codes`, newest first). The keyboard asks only while it is on screen with
/// Full Access: every few seconds in a field that expects a code, for about two minutes, and
/// once per appearance in any other empty field.
///
/// Codes live in memory only, until the keyboard hides; the one thing stored is the id of the
/// message whose code he typed. Nothing here logs them, and the URL session keeps no cache.
/// The credential is put into his build by `scripts/testflight.sh`; without it nothing happens.
@MainActor
final class JotCodes {
    struct Code: Equatable, Sendable {
        let id: String
        let code: String
        let from: String
        let receivedAt: Date
    }

    static let shared = JotCodes()
    static let freshness: TimeInterval = 5 * 60
    static let pollInterval: TimeInterval = 3
    static let pollDuration: TimeInterval = 2 * 60
    private static let usedKey = "jot.codes.used"
    private static let senderLength = 14

    /// The server's codes, nil when it can't be asked. Replaced to show a stand-in response.
    var fetch: (@Sendable () async -> [Code]?)? = JotCodes.server()

    private weak var keyboard: FullKeyboardView?
    private var newest: Code?
    private var inCodeField = false
    private var checked = false
    private var asking: Task<Void, Never>?
    private var expiry: Task<Void, Never>?

    /// The keyboard came up for a (possibly new) field.
    func appeared(on keyboard: FullKeyboardView) {
        forget()
        self.keyboard = keyboard
    }

    /// The keyboard went off screen: stop asking and keep nothing.
    func hidden(_ keyboard: FullKeyboardView) {
        guard keyboard === self.keyboard else { return }
        forget()
        self.keyboard = nil
    }

    private func forget() {
        asking?.cancel()
        expiry?.cancel()
        (asking, expiry, newest, inCodeField, checked) = (nil, nil, nil, false, false)
    }

    /// Called with every strip refresh: starts and stops asking, and returns the code to offer.
    func code(on keyboard: FullKeyboardView, expectsCode: Bool, empty: Bool, fullAccess: Bool) -> Code? {
        guard keyboard === self.keyboard else { return nil }
        guard fullAccess else {
            forget()
            return nil
        }
        if expectsCode, !inCodeField {
            ask(for: Self.pollDuration)
        } else if !expectsCode, inCodeField {
            asking?.cancel()
        } else if !expectsCode, empty, !checked {
            ask(for: 0)
        }
        inCodeField = expectsCode
        guard empty, let newest, Date().timeIntervalSince(newest.receivedAt) < Self.freshness,
              KeyboardBridge.sharedDefaults?.string(forKey: Self.usedKey) != newest.id else { return nil }
        return newest
    }

    private func ask(for duration: TimeInterval) {
        guard let fetch else { return }
        checked = true
        asking?.cancel()
        let deadline = Date().addingTimeInterval(duration)
        asking = Task { [weak self] in
            repeat {
                let codes = await fetch()
                guard !Task.isCancelled, let self else { return }
                if let codes { self.received(codes.first) }
                guard Date() < deadline else { return }
                try? await Task.sleep(nanoseconds: UInt64(Self.pollInterval * 1_000_000_000))
            } while !Task.isCancelled
        }
    }

    private func received(_ code: Code?) {
        guard code != newest else { return }
        newest = code
        expiry?.cancel()
        if let code {
            // An idle keyboard drops the chip when the code gets too old.
            let wait = max(0, Self.freshness - Date().timeIntervalSince(code.receivedAt))
            expiry = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.keyboard?.refreshStrip()
            }
        }
        keyboard?.refreshStrip()
    }

    /// The code to type, once.
    func use() -> String? {
        guard let newest, Date().timeIntervalSince(newest.receivedAt) < Self.freshness else { return nil }
        KeyboardBridge.sharedDefaults?.set(newest.id, forKey: Self.usedKey)
        self.newest = nil
        return newest.code
    }

    static func title(_ code: Code) -> String {
        let from = code.from.count > senderLength ? code.from.prefix(senderLength - 1) + "…" : Substring(code.from)
        return from.isEmpty ? code.code : "\(code.code) · \(from)"
    }

    /// A code chip carries no icon; Paste keeps its clipboard.
    static func pasteImage(for offer: KeyboardClipboardOffer?) -> UIImage? {
        guard offer?.jotCodeTitle == nil else { return nil }
        return UIImage(
            systemName: "doc.on.clipboard",
            withConfiguration: UIImage.SymbolConfiguration(font: .systemFont(ofSize: 17), scale: .small)
        )
    }

    // MARK: - Server

    private static func server() -> (@Sendable () async -> [Code]?)? {
        guard let file = Bundle.main.url(forResource: "jot-codes", withExtension: "token"),
              let token = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty else { return nil }
        // Ephemeral: a response holding codes never reaches the disk.
        let session = URLSession(configuration: .ephemeral)
        var request = URLRequest(
            url: URL(string: "https://thnkr.ing/api/jot/v1/codes")!,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 10
        )
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return { [request] in
            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return decode(data)
        }
    }

    /// `receivedAt` as ISO 8601 text or as a Unix time in seconds or milliseconds.
    nonisolated static func decode(_ data: Data) -> [Code]? {
        guard let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = body["codes"] as? [[String: Any]] else { return nil }
        let iso = ISO8601DateFormatter()
        let isoFraction = ISO8601DateFormatter()
        isoFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return rows.compactMap { row in
            guard let id = row["id"] as? String, let code = row["code"] as? String, !code.isEmpty else { return nil }
            let date: Date?
            if let text = row["receivedAt"] as? String {
                date = isoFraction.date(from: text) ?? iso.date(from: text)
            } else {
                date = (row["receivedAt"] as? Double).map { Date(timeIntervalSince1970: $0 > 100_000_000_000 ? $0 / 1000 : $0) }
            }
            return date.map { Code(id: id, code: code, from: row["from"] as? String ?? "", receivedAt: $0) }
        }
    }
}

extension KeyboardClipboardOffer {
    /// The chip's words when it offers a code from his mail.
    var jotCodeTitle: String? {
        if case .mailCode(let title, _, _) = self { title } else { nil }
    }

    /// Whether the chip beside Paste is Passwords.
    var jotOffersPasswords: Bool {
        switch self {
        case .passwords, .mailCode(_, true, _): true
        default: false
        }
    }
}

@MainActor
extension FullKeyboardView {
    /// A fresh code takes Paste's place, beside Code from Messages or Passwords where those
    /// show. A dictation waiting to be pasted keeps the strip.
    func jotCodeOffer(over offer: KeyboardClipboardOffer?, fieldIsEmpty: Bool) -> KeyboardClipboardOffer? {
        let keyboardType = engine.target.keyboardType
        let expectsCode = KeyboardClipboardTracker.isNumberPad(keyboardType) || KeyboardClipboardTracker.expectsCode(
            textContentType: engine.target.textContentType,
            keyboardType: keyboardType,
            autocorrectionType: engine.target.autocorrectionType
        )
        guard let code = JotCodes.shared.code(
            on: self,
            expectsCode: expectsCode,
            empty: fieldIsEmpty && !showsRecording,
            fullAccess: model.hasFullAccess
        ), offer != .dictation else { return offer }
        return .mailCode(JotCodes.title(code), passwords: offer?.jotOffersPasswords ?? false, opensList: offer?.opensList)
    }

    func jotTypeCode() {
        guard let code = JotCodes.shared.use() else { return refreshStrip() }
        keyFeedback()
        // Record typing logs stops for this field, so the code is never written down.
        typingLog?.endSession(reason: "mail_code")
        engine.commitHangulComposition()
        engine.forgetTextAroundKeys()
        engine.target.insertText(code)
        engine.textDidChange()
        refreshStrip()
        onTextEdit?()
    }
}
