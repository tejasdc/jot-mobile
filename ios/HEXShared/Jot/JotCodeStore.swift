import Foundation

/// A verification code his server pushed to this iPhone (a Gmail or Messages code).
struct JotPushedCode: Codable, Equatable, Sendable {
    let code: String
    /// Who sent it, as the server names them ("Google"). May be empty.
    let label: String
    let arrivedAt: Date

    init(code: String, label: String, arrivedAt: Date) {
        (self.code, self.label, self.arrivedAt) = (code, label, arrivedAt)
    }

    /// The unsealed `{code, label, arrivedAt}`; nil when malformed.
    /// `arrivedAt` is ISO 8601 text or a Unix time in seconds or milliseconds.
    init?(plaintext: Data) {
        guard let body = (try? JSONSerialization.jsonObject(with: plaintext)) as? [String: Any],
              let code = body["code"] as? String,
              (3...12).contains(code.count), !code.contains(where: \.isNewline),
              let arrivedAt = Self.date(body["arrivedAt"]) else { return nil }
        self.init(code: code, label: body["label"] as? String ?? "", arrivedAt: arrivedAt)
    }

    private static func date(_ value: Any?) -> Date? {
        if let text = value as? String {
            let plain = ISO8601DateFormatter()
            let fraction = ISO8601DateFormatter()
            fraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return fraction.date(from: text) ?? plain.date(from: text)
        }
        guard let number = (value as? NSNumber)?.doubleValue, number > 0 else { return nil }
        return Date(timeIntervalSince1970: number > 100_000_000_000 ? number / 1000 : number)
    }

    /// Offered for ten minutes after it arrived. One dated further ahead than that is wrong.
    func isFresh(at now: Date = Date()) -> Bool {
        abs(now.timeIntervalSince(arrivedAt)) < JotCodeStore.lifetime
    }
}

/// Where the one held code is kept: the keychain on an iPhone, memory in tests.
protocol JotCodeStorage {
    func read() -> Data?
    func write(_ data: Data) -> Bool
    func delete()
}

/// The newest pushed code: the notification extension writes it, the keyboard reads it and
/// deletes it once typed or too old. The value is never logged. It is a keychain item and not
/// an App Group file because the App Store Connect key cannot give a new extension the group.
struct JotCodeStore {
    /// At most five minutes on the keyboard (his words, Dec 15: "an expiration date, maybe 5
    /// minutes at the max"); a code is meant to be typed within seconds of arriving.
    static let lifetime: TimeInterval = 5 * 60
    /// The Darwin notification that tells a keyboard on screen to read again.
    static let arrived = "com.jot.mobile.Jot.codeArrived"

    private let storage: any JotCodeStorage

    init(storage: any JotCodeStorage) {
        self.storage = storage
    }

    /// False when nothing was written: too old, older than the one held, or storage refused.
    @discardableResult
    func save(_ code: JotPushedCode, now: Date = Date()) -> Bool {
        guard code.isFresh(at: now),
              current(now: now).map({ $0.arrivedAt <= code.arrivedAt }) ?? true,
              let data = try? JSONEncoder().encode(code) else { return false }
        return storage.write(data)
    }

    /// The held code while it is fresh. A stale or unreadable one is deleted.
    func current(now: Date = Date()) -> JotPushedCode? {
        guard let data = storage.read() else { return nil }
        if let code = try? JSONDecoder().decode(JotPushedCode.self, from: data), code.isFresh(at: now) { return code }
        storage.delete()
        return nil
    }

    /// Takes `code` out once it is typed. A newer one that arrived meanwhile stays.
    func consume(_ code: JotPushedCode, now: Date = Date()) {
        guard current(now: now) == code else { return }
        storage.delete()
    }

    #if canImport(Darwin)
    static func announce() {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(arrived as CFString), nil, nil, true
        )
    }
    #endif
}

#if canImport(Security)
import Security

/// The two keychain groups in the entitlements. The keyboard runs inside other apps with the
/// network, so it joins only the code's group and can never read the pairing keys.
enum JotKeychainGroup {
    /// The pushed code: notification extension and keyboard.
    static let codes = teamPrefix + "com.jot.mobile.Jot.codes"
    /// This iPhone's private keys: app and notification extension.
    static let codeKeys = teamPrefix + "com.jot.mobile.Jot.codekeys"

    /// `TEAM.`, read from the group iOS gives an item saved without naming one (the first of
    /// this target's `keychain-access-groups`). Empty if it can't be read: iOS then refuses
    /// every query, rather than putting an item in the wrong group.
    private static let teamPrefix: String = {
        let probe: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.jot.mobile.Jot.teamPrefix",
            kSecAttrAccount as String: "probe",
        ]
        var request = probe
        request[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        var status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound {
            request[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(request as CFDictionary, &result)
        }
        guard status == errSecSuccess,
              let group = (result as? [String: Any])?[kSecAttrAccessGroup as String] as? String,
              let team = group.split(separator: ".").first else { return "" }
        return team + "."
    }()
}

/// One generic-password item in the code's group.
struct JotCodeKeychain: JotCodeStorage {
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrAccessGroup as String: JotKeychainGroup.codes,
         kSecAttrService as String: "com.jot.mobile.Jot.pushedCode",
         kSecAttrAccount as String: "newest"]
    }

    func read() -> Data? {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    func write(_ data: Data) -> Bool {
        let value = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        var item = query
        item[kSecValueData as String] = data
        // Readable while locked after the first unlock: pushes arrive on a locked iPhone.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    func delete() {
        SecItemDelete(query as CFDictionary)
    }
}

extension JotCodeStore {
    init() {
        self.init(storage: JotCodeKeychain())
    }
}
#endif
