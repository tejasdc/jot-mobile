import UIKit

/// A pushed code as a strip chip that types it. iOS gives Messages and Mail codes only to
/// Apple's keyboard, so his server pushes them to this iPhone and the notification extension
/// leaves the newest in the code's keychain group (`JotCodeStore`). The keyboard only reads it, as
/// it appears and when told a code arrived while it is up. It never asks the network.
@MainActor
final class JotCodes {
    static let shared = JotCodes()
    private static let labelLength = 14
    #if DEBUG
    /// The app's `--jot-test-code` leaves its code here for the keyboard to store.
    nonisolated static let testCodeKey = "jot.codes.test"
    #endif

    var store = JotCodeStore()
    /// Set by the keyboard: stop following the last dictation, so the code is not read as an
    /// edit of it and written into its record.
    var willType: (() -> Void)?

    private weak var keyboard: FullKeyboardView?
    private var code: JotPushedCode?
    private var expiry: Task<Void, Never>?
    private var listening = false

    /// The keyboard came up. The caller refreshes the strip.
    func appeared(on keyboard: FullKeyboardView) {
        self.keyboard = keyboard
        listen()
        read()
    }

    /// The keyboard went off screen: keep nothing in memory.
    func hidden(_ keyboard: FullKeyboardView) {
        guard keyboard === self.keyboard else { return }
        self.keyboard = nil
        code = nil
        expiry?.cancel()
    }

    func offer(on keyboard: FullKeyboardView, fullAccess: Bool) -> JotPushedCode? {
        // Without Full Access the keyboard cannot delete the code once typed.
        guard keyboard === self.keyboard, fullAccess, let code else { return nil }
        guard code.isFresh() else {
            // Past its lifetime: gone from memory and the keychain, not only from the strip.
            self.code = store.current()
            return nil
        }
        return code
    }

    /// The code the chip showed, once.
    func use() -> String? {
        guard let shown = code, shown.isFresh() else { return nil }
        store.consume(shown)
        code = nil
        return shown.code
    }

    private func read() {
        #if DEBUG
        if let data = KeyboardBridge.sharedDefaults?.data(forKey: Self.testCodeKey),
           let test = try? JSONDecoder().decode(JotPushedCode.self, from: data) {
            KeyboardBridge.sharedDefaults?.removeObject(forKey: Self.testCodeKey)
            store.save(test)
        }
        #endif
        code = store.current()
        expiry?.cancel()
        guard let code else { return }
        // An idle keyboard drops the chip, and the stored code, when that gets too old.
        let wait = max(0, JotCodeStore.lifetime - Date().timeIntervalSince(code.arrivedAt))
        expiry = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.readAndShow()
        }
    }

    private func readAndShow() {
        // Reading deletes a stale code from the keychain even with no keyboard to redraw.
        read()
        keyboard?.refreshStrip()
    }

    private func listen() {
        guard !listening else { return }
        listening = true
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            { _, _, _, _, _ in DispatchQueue.main.async { JotCodes.shared.readAndShow() } },
            JotCodeStore.arrived as CFString,
            nil,
            .deliverImmediately
        )
    }

    static func title(_ code: JotPushedCode) -> String {
        let label = code.label.count > labelLength ? String(code.label.prefix(labelLength - 1)) + "…" : code.label
        return label.isEmpty ? code.code : "\(code.code) · \(label)"
    }

    /// A code chip carries no icon; Paste keeps its clipboard.
    static func pasteImage(for offer: KeyboardClipboardOffer?) -> UIImage? {
        guard offer?.jotCodeTitle == nil else { return nil }
        return UIImage(
            systemName: "doc.on.clipboard",
            withConfiguration: UIImage.SymbolConfiguration(font: .systemFont(ofSize: 17), scale: .small)
        )
    }
}

extension KeyboardClipboardOffer {
    /// The chip's words when it offers a pushed code.
    var jotCodeTitle: String? {
        if case .pushedCode(let title, _, _) = self { title } else { nil }
    }

    /// Whether the chip beside Paste is Passwords.
    var jotOffersPasswords: Bool {
        switch self {
        case .passwords, .pushedCode(_, true, _): true
        default: false
        }
    }
}

@MainActor
extension FullKeyboardView {
    /// A fresh code takes Paste's place, beside Code from Messages or Passwords where those
    /// show. A dictation waiting to be pasted keeps the strip.
    func jotCodeOffer(over offer: KeyboardClipboardOffer?) -> KeyboardClipboardOffer? {
        guard offer != .dictation,
              let code = JotCodes.shared.offer(on: self, fullAccess: model.hasFullAccess) else { return offer }
        return .pushedCode(JotCodes.title(code), passwords: offer?.jotOffersPasswords ?? false, opensList: offer?.opensList)
    }

    func jotTypeCode() {
        guard let code = JotCodes.shared.use() else { return refreshStrip() }
        keyFeedback()
        // Neither Record typing logs nor the dictation's record may keep the code.
        typingLog?.endSession(reason: "pushed_code")
        JotCodes.shared.willType?()
        engine.commitHangulComposition()
        engine.forgetTextAroundKeys()
        engine.target.insertText(code)
        engine.textDidChange()
        refreshStrip()
    }
}
