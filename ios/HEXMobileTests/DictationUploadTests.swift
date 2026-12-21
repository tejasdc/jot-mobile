import XCTest
@testable import HEX

@MainActor
final class DictationUploadTests: XCTestCase {
    private var folder: URL!
    private var records: DictationRecords!

    private var queue: DictationUploadQueue { DictationUploadQueue(records: records) }

    private func setUpRecords() {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("upload-\(UUID().uuidString)", isDirectory: true)
        records = DictationRecords(folder: folder)
    }

    private func wave(rate: Int, samples: Int, declaredSize: Int? = nil) -> Data {
        var data = Data()
        func add(_ value: Int, _ bytes: Int) {
            for index in 0..<bytes { data.append(UInt8(truncatingIfNeeded: value >> (8 * index))) }
        }
        data.append(contentsOf: "RIFF".utf8)
        add(declaredSize ?? 36 + samples * 2, 4)
        data.append(contentsOf: "WAVEfmt ".utf8)
        add(16, 4); add(1, 2); add(1, 2); add(rate, 4); add(rate * 2, 4); add(2, 2); add(16, 2)
        data.append(contentsOf: "data".utf8)
        add(samples * 2, 4)
        data.append(Data(count: samples * 2))
        return data
    }

    private func stopped(at time: TimeInterval = 1000, bytes: Int = 100) throws -> UUID {
        let id = UUID()
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("\(id).wav")
        try wave(rate: 16_000, samples: (bytes - 44) / 2).write(to: source)
        records.recordingStopped(id, audio: source, seconds: 2, style: "polished", livePreview: nil,
                                 date: Date(timeIntervalSince1970: time))
        try FileManager.default.removeItem(at: source)
        DictationRecords.flush()
        return id
    }

    private func sendEverything() {
        for item in queue.pending() {
            XCTAssertNotNil(queue.file(for: item))
            XCTAssertEqual(queue.answered(item, status: 200), .onward)
        }
    }

    private func body(_ item: DictationUploadQueue.Item) throws -> Data {
        try Data(contentsOf: try XCTUnwrap(queue.file(for: item)))
    }

    func testARetryIsTheSameBytesAndAChangeIsANewRevision() throws {
        setUpRecords()
        let id = try stopped()
        let first = try XCTUnwrap(queue.pending().first)
        XCTAssertEqual(first, .init(id: id, piece: .record, revision: 1))
        let bytes = try body(first)
        XCTAssertEqual(queue.answered(first, status: 507), .stop)
        XCTAssertEqual(queue.pending().map(\.piece), [.record, .audio])
        XCTAssertEqual(try body(first), bytes)

        sendEverything()
        XCTAssertEqual(queue.pending(), [])
        records.edited(id, .init(outcome: "edited", source: "pasted"))
        DictationRecords.flush()
        XCTAssertEqual(queue.pending(), [.init(id: id, piece: .record, revision: 2)])
    }

    func testAnOldRevisionMovesPastTheServers() throws {
        setUpRecords()
        let id = try stopped()
        let item = try XCTUnwrap(queue.pending().first)
        let answer = Data(#"{"error":"JOT_RECORD_STALE","revision":7}"#.utf8)
        XCTAssertEqual(queue.answered(item, status: 409, body: answer), .onward)
        XCTAssertEqual(queue.pending().first, .init(id: id, piece: .record, revision: 8))
    }

    func testCachedUploadBodyIsRebuiltFromSanitizedRecordView() throws {
        setUpRecords()
        let id = try stopped()
        let item = try XCTUnwrap(queue.pending().first)
        let cached = try XCTUnwrap(queue.file(for: item))
        XCTAssertTrue(FileManager.default.fileExists(atPath: cached.path))

        var unsafe = try XCTUnwrap(records.record(id))
        unsafe.livePreview = "host text 4111111111111111 and ordinary words"
        let recordFile = try XCTUnwrap((try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))
            .first { $0.pathExtension == "json" })
        try JSONEncoder().encode(unsafe).write(to: recordFile, options: .atomic)

        XCTAssertNil(queue.file(for: item))
        let retry = try XCTUnwrap(queue.pending().first)
        XCTAssertGreaterThan(retry.revision, item.revision)
        let upload = try Data(contentsOf: try XCTUnwrap(queue.file(for: retry)))
        XCTAssertFalse(String(decoding: upload, as: UTF8.self).contains("4111111111111111"))
        XCTAssertTrue(String(decoding: upload, as: UTF8.self).contains("ordinary words"))
    }

    func testBusyWaitsAndARefusalIsNotRepeated() throws {
        setUpRecords()
        _ = try stopped()
        let items = queue.pending()
        XCTAssertEqual(queue.answered(items[1], status: 503, retryAfter: 30), .wait(30))
        XCTAssertEqual(queue.answered(items[1], status: 409), .onward)
        XCTAssertEqual(queue.answered(items[0], status: 400), .onward)
        XCTAssertEqual(queue.pending(), [])
        XCTAssertNotNil(records.audio(items[1].id), "a refused recording stays")
    }

    func testPruningDropsWhatTheServerHasFirst() throws {
        setUpRecords()
        records.limit = 3
        let old = try stopped(at: 1000)
        let sent = try stopped(at: 1001)
        for item in queue.pending() where item.id == sent { _ = queue.answered(item, status: 200) }
        let third = try stopped(at: 1002)
        let fourth = try stopped(at: 1003)
        XCTAssertEqual(records.all().map(\.id), [fourth, third, old])

        records.audioByteLimit = 250
        for item in queue.pending() where item.id == third { _ = queue.answered(item, status: 200) }
        let fifth = try stopped(at: 1004)
        XCTAssertNil(records.record(third))
        XCTAssertNotNil(records.audio(fifth))
        XCTAssertNotNil(records.audio(fourth))
        XCTAssertNil(records.audio(old))
    }

    func testALongRecordingIsMadeSmallerWithoutLosingTime() throws {
        setUpRecords()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("long.wav")
        try wave(rate: 48_000, samples: 480_000).write(to: source)
        XCTAssertEqual(try DictationUploadAudio.fit(source, into: folder.appendingPathComponent("a"), limit: 1_000_000), source)

        // Ten seconds at 8 000 bytes a second is the first choice that fits.
        let small = try DictationUploadAudio.fit(source, into: folder.appendingPathComponent("b.wav"), limit: 100_000)
        let data = try Data(contentsOf: small)
        XCTAssertEqual(data.count, 58 + 80_000)
        XCTAssertEqual(Array(data[20..<22]), [7, 0], "mu-law")
        XCTAssertEqual(Array(data[24..<28]), [0x40, 0x1F, 0, 0], "8 kHz")
        XCTAssertEqual(data[58], DictationUploadAudio.muLaw(0))

        let unfinished = folder.appendingPathComponent("unfinished.wav")
        try wave(rate: 16_000, samples: 100, declaredSize: 0).write(to: unfinished)
        let fixed = try DictationUploadAudio.fit(unfinished, into: folder.appendingPathComponent("c.wav"), limit: 1_000)
        XCTAssertEqual(try Data(contentsOf: fixed), wave(rate: 16_000, samples: 100))
    }
}
