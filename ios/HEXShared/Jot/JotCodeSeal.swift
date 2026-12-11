import CryptoKit
import Foundation
import Security

/// This iPhone's keys for pushed codes. Made when he pairs, kept in the group only the app and
/// the notification extension join (`JotKeychainGroup.codeKeys`), readable while locked after the
/// first unlock.
enum JotDeviceKey {
    private static let service = "com.jot.mobile.Jot.codes"

    /// Codes are sealed to this one.
    static func agreementKey(create: Bool = false) -> Curve25519.KeyAgreement.PrivateKey? {
        if let data = load("agreement") { return try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: data) }
        guard create else { return nil }
        let key = Curve25519.KeyAgreement.PrivateKey()
        return save(key.rawRepresentation, "agreement") ? key : nil
    }

    /// Signs a changed push token. X25519 cannot sign, so this is a second key.
    static func signingKey(create: Bool = false) -> Curve25519.Signing.PrivateKey? {
        if let data = load("signing") { return try? Curve25519.Signing.PrivateKey(rawRepresentation: data) }
        guard create else { return nil }
        let key = Curve25519.Signing.PrivateKey()
        return save(key.rawRepresentation, "signing") ? key : nil
    }

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrAccessGroup as String: JotKeychainGroup.codeKeys,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private static func load(_ account: String) -> Data? {
        var request = query(account)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    private static func save(_ data: Data, _ account: String) -> Bool {
        var item = query(account)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}

/// A push's `jotCodeSealed` {epk, box}, both base64: `epk` is the server's one-use X25519
/// public key, `box` ChaCha20-Poly1305's nonce, ciphertext and tag. The key is HKDF-SHA256 of
/// the shared secret, salted with `epk` then this iPhone's public key, info `jot-code-v1`.
/// Inside is `{code, label, arrivedAt}`.
enum JotCodeSeal {
    private static let info = Data("jot-code-v1".utf8)

    static func open(userInfo: [AnyHashable: Any], with key: Curve25519.KeyAgreement.PrivateKey) -> JotPushedCode? {
        guard let sealed = userInfo["jotCodeSealed"] as? [String: Any],
              let epk = (sealed["epk"] as? String).flatMap({ Data(base64Encoded: $0) }),
              let box = (sealed["box"] as? String).flatMap({ Data(base64Encoded: $0) }),
              let sender = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: epk),
              let secret = try? key.sharedSecretFromKeyAgreement(with: sender),
              let combined = try? ChaChaPoly.SealedBox(combined: box),
              let plaintext = try? ChaChaPoly.open(
                  combined, using: symmetric(secret, epk, key.publicKey.rawRepresentation)
              ) else { return nil }
        return JotPushedCode(plaintext: plaintext)
    }

    private static func symmetric(_ secret: SharedSecret, _ epk: Data, _ recipient: Data) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: epk + recipient, sharedInfo: info, outputByteCount: 32)
    }

    #if DEBUG
    /// What the server sends, for tests and the Simulator's test push.
    static func seal(_ plaintext: Data, to recipient: Curve25519.KeyAgreement.PublicKey) throws -> [String: String] {
        let sender = Curve25519.KeyAgreement.PrivateKey()
        let epk = sender.publicKey.rawRepresentation
        let secret = try sender.sharedSecretFromKeyAgreement(with: recipient)
        let box = try ChaChaPoly.seal(plaintext, using: symmetric(secret, epk, recipient.rawRepresentation))
        return ["epk": epk.base64EncodedString(), "box": box.combined.base64EncodedString()]
    }
    #endif
}

/// A push's way into the store, for the notification extension.
enum JotCodeIntake {
    @discardableResult
    static func receive(_ userInfo: [AnyHashable: Any], store: JotCodeStore = JotCodeStore()) -> Bool {
        guard userInfo["jotCodeSealed"] != nil, let key = JotDeviceKey.agreementKey(),
              let code = JotCodeSeal.open(userInfo: userInfo, with: key), store.save(code) else { return false }
        JotCodeStore.announce()
        return true
    }
}
