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

/// The newest pushed code, in one App Group file: the notification extension writes it, the
/// keyboard reads it and deletes it once typed or too old. The value is never logged.
struct JotCodeStore {
    static let lifetime: TimeInterval = 10 * 60
    /// The Darwin notification that tells a keyboard on screen to read again.
    static let arrived = "com.jot.mobile.Jot.codeArrived"

    private let file: URL?

    init(directory: URL? = JotCodeStore.appGroupDirectory) {
        file = directory?.appendingPathComponent("JotCode.json")
    }

    static var appGroupDirectory: URL? {
        #if canImport(Darwin)
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.jot.mobile.shared")
        #else
        nil
        #endif
    }

    /// False when nothing was written: too old, older than the one held, or the disk refused.
    @discardableResult
    func save(_ code: JotPushedCode, now: Date = Date()) -> Bool {
        guard let file, code.isFresh(at: now),
              current(now: now).map({ $0.arrivedAt <= code.arrivedAt }) ?? true,
              let data = try? JSONEncoder().encode(code) else { return false }
        // Readable while locked after the first unlock: pushes arrive on a locked iPhone.
        return (try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }

    /// The held code while it is fresh. A stale or unreadable file is deleted.
    func current(now: Date = Date()) -> JotPushedCode? {
        guard let file, let data = try? Data(contentsOf: file) else { return nil }
        if let code = try? JSONDecoder().decode(JotPushedCode.self, from: data), code.isFresh(at: now) { return code }
        try? FileManager.default.removeItem(at: file)
        return nil
    }

    /// Takes `code` out once it is typed. A newer one that arrived meanwhile stays.
    func consume(_ code: JotPushedCode, now: Date = Date()) {
        guard let file, current(now: now) == code else { return }
        try? FileManager.default.removeItem(at: file)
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
