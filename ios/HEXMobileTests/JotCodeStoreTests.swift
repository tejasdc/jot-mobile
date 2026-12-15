import Foundation
import XCTest
@testable import HEX

final class JotCodeStoreTests: XCTestCase {
    private final class Memory: JotCodeStorage {
        var data: Data?
        func read() -> Data? { data }
        func write(_ data: Data) -> Bool {
            self.data = data
            return true
        }
        func delete() { data = nil }
    }

    private let memory = Memory()
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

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

    func testACodeExpiresAfterFiveMinutesAndIsDeleted() {
        let store = JotCodeStore(storage: memory)
        XCTAssertTrue(store.save(code(), now: now))
        XCTAssertEqual(store.current(now: now.addingTimeInterval(299)), code())
        XCTAssertNil(store.current(now: now.addingTimeInterval(300)))
        XCTAssertNil(store.current(now: now), "the expired code is gone")
        XCTAssertFalse(store.save(code(age: 300), now: now), "already too old")
    }

    func testACodeIsConsumedOnce() {
        let store = JotCodeStore(storage: memory)
        store.save(code(), now: now)
        store.consume(code(), now: now)
        XCTAssertNil(store.current(now: now))
    }

    func testTheNewestCodeStays() {
        let store = JotCodeStore(storage: memory)
        store.save(code("111111", age: 60), now: now)
        store.save(code("222222"), now: now)
        XCTAssertFalse(store.save(code("111111", age: 60), now: now), "a late older push")
        store.consume(code("111111", age: 60), now: now)
        XCTAssertEqual(store.current(now: now), code("222222"))
    }

    func testAnUnreadableItemIsDeleted() {
        memory.data = Data("not json".utf8)
        XCTAssertNil(JotCodeStore(storage: memory).current(now: now))
        XCTAssertNil(memory.data)
    }
}
