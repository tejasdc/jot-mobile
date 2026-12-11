import Foundation
import XCTest
@testable import HEX

final class JotCodeStoreTests: XCTestCase {
    private var directory: URL!
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func code(_ value: String = "482913", age: TimeInterval = 0) -> JotPushedCode {
        JotPushedCode(code: value, label: "Google", arrivedAt: now.addingTimeInterval(-age))
    }

    func testReadsTheUnsealedCode() {
        for arrivedAt in ["\"2027-01-15T08:00:00Z\"", "\"2027-01-15T08:00:00.000Z\"", "1800000000", "1800000000000"] {
            let json = "{\"code\":\"482913\",\"label\":\"Google\",\"arrivedAt\":\(arrivedAt)}"
            XCTAssertEqual(JotPushedCode(plaintext: Data(json.utf8)), code(), arrivedAt)
        }
    }

    func testIgnoresAMalformedPayload() {
        let malformed = [
            "not json", "[]", "{}",
            "{\"label\":\"Google\",\"arrivedAt\":1800000000}",
            "{\"code\":482913,\"arrivedAt\":1800000000}",
            "{\"code\":\"\",\"arrivedAt\":1800000000}",
            "{\"code\":\"48\\n29\",\"arrivedAt\":1800000000}",
            "{\"code\":\"482913\"}",
            "{\"code\":\"482913\",\"arrivedAt\":\"yesterday\"}",
        ]
        for json in malformed { XCTAssertNil(JotPushedCode(plaintext: Data(json.utf8)), json) }
    }

    func testACodeExpiresAfterTenMinutesAndIsDeleted() {
        let store = JotCodeStore(directory: directory)
        XCTAssertTrue(store.save(code(), now: now))
        XCTAssertEqual(store.current(now: now.addingTimeInterval(599)), code())
        XCTAssertNil(store.current(now: now.addingTimeInterval(600)))
        XCTAssertNil(store.current(now: now), "the expired file is gone")
        XCTAssertFalse(store.save(code(age: 600), now: now), "already too old")
    }

    func testACodeIsConsumedOnce() {
        let store = JotCodeStore(directory: directory)
        store.save(code(), now: now)
        store.consume(code(), now: now)
        XCTAssertNil(store.current(now: now))
    }

    func testTheNewestCodeStays() {
        let store = JotCodeStore(directory: directory)
        store.save(code("111111", age: 60), now: now)
        store.save(code("222222"), now: now)
        XCTAssertFalse(store.save(code("111111", age: 60), now: now), "a late older push")
        store.consume(code("111111", age: 60), now: now)
        XCTAssertEqual(store.current(now: now), code("222222"))
    }

    func testAnUnreadableFileIsDeleted() throws {
        let file = directory.appendingPathComponent("JotCode.json")
        try Data("not json".utf8).write(to: file)
        XCTAssertNil(JotCodeStore(directory: directory).current(now: now))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
}
