import CryptoKit
import UIKit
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

    @MainActor
    func testBackgroundPushStoresTheCodeForTheKeyboard() throws {
        let store = JotCodeStore()
        try XCTSkipIf(store.current() != nil, "Use a Simulator without a pending code.")
        defer {
            if let received = store.current(), received.code == "635128", received.label == "Simulator fixture" {
                store.consume(received)
            }
        }
        let key = try XCTUnwrap(JotDeviceKey.agreementKey(create: true))
        let plaintext = try JSONSerialization.data(withJSONObject: [
            "code": "635128", "label": "Simulator fixture", "arrivedAt": Date().timeIntervalSince1970,
        ])
        let delegate = JotPushDelegate()
        let push: [AnyHashable: Any] = [
            "aps": ["content-available": 1],
            "jotCodeSealed": try JotCodeSeal.seal(plaintext, to: key.publicKey),
        ]
        var results: [UIBackgroundFetchResult] = []
        delegate.application(.shared, didReceiveRemoteNotification: push) { results.append($0) }
        XCTAssertEqual(results, [.newData])
        XCTAssertEqual(store.current()?.code, "635128")
    }

    /// A fixed vector sealed by the server's own code (thinkering), so the two can't drift apart.
    func testOpensTheServersFixedVector() throws {
        let key = try Curve25519.KeyAgreement.PrivateKey(
            rawRepresentation: XCTUnwrap(Data(base64Encoded: "ERERERERERERERERERERERERERERERERERERERERERE="))
        )
        let push: [AnyHashable: Any] = ["jotCodeSealed": [
            "epk": "D6poTtKIZ7l/Smot7l34zpdOdrcBjj8iocTPJnhXDyA=",
            "box": "MzMzMzMzMzMzMzMzPCiuF3N1i1FAojyq9PrsOfDAfVZtoEMmWLpjgl0b+vABMwX5qtZ5hZhHhLZ21GHm3IMnQX1zdVG+pr1ycgjqc31ME60+GnmHTModO7L8y3Ybo0SO9dW/kStGNZwqzQ==",
        ]]
        // Opening has no freshness check; the store applies it.
        XCTAssertEqual(JotCodeSeal.open(userInfo: push, with: key), JotPushedCode(
            code: "123987",
            label: "Jot fixture", // The server's sealed fixture contains this exact label.
            arrivedAt: try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-12-11T08:00:00Z"))
        ))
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
