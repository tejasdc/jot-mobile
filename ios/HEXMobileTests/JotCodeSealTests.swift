import CryptoKit
import XCTest
@testable import HEX

final class JotCodeSealTests: XCTestCase {
    private let plaintext = Data(#"{"code":"482913","label":"Google","arrivedAt":1800000000}"#.utf8)

    func testOpensWhatWasSealedToThisKeyOnly() throws {
        let key = Curve25519.KeyAgreement.PrivateKey()
        let push: [AnyHashable: Any] = ["jotCodeSealed": try JotCodeSeal.seal(plaintext, to: key.publicKey)]
        XCTAssertEqual(JotCodeSeal.open(userInfo: push, with: key)?.code, "482913")
        XCTAssertNil(JotCodeSeal.open(userInfo: push, with: Curve25519.KeyAgreement.PrivateKey()))
    }

    func testIgnoresPlainAndDamagedPushes() {
        let key = Curve25519.KeyAgreement.PrivateKey()
        let damaged: [[AnyHashable: Any]] = [
            ["jotCode": ["code": "482913", "arrivedAt": 1_800_000_000]],
            ["jotCodeSealed": "text"],
            ["jotCodeSealed": ["epk": "AAAA", "box": "AAAA"]],
        ]
        for push in damaged { XCTAssertNil(JotCodeSeal.open(userInfo: push, with: key)) }
    }
}
