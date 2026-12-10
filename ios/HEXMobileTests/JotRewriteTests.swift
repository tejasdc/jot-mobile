import XCTest
@testable import HEX

final class JotRewriteTests: XCTestCase {
    private var folder: URL!
    private var records: DictationRecords { DictationRecords(folder: folder) }
    private let preferences = DictationPipeline.Preferences(style: .verbatim)

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    @MainActor
    private func rewrite() -> JotRewrite {
        JotRewrite(defaults: UserDefaults(suiteName: UUID().uuidString), records: records)
    }

    /// An instruction must never be inserted as a dictation, and only an instruction is held back.
    @MainActor
    func testOnlyTheRecordingRewriteStartedIsTakenAsAnInstruction() async {
        let rewrite = rewrite()
        var heard: [String] = []
        XCTAssertFalse(rewrite.listen(start: {}) { heard.append($0.text) })
        XCTAssertFalse(rewrite.takes("a", heard: "hello", preferences: preferences, language: "en-US", abandoned: false))

        XCTAssertTrue(rewrite.listen(start: { rewrite.started("b") }) { heard.append($0.text) })
        XCTAssertTrue(rewrite.takes("b", heard: " make it shorter ", preferences: preferences, language: "en-US", abandoned: false))
        XCTAssertEqual(heard, ["make it shorter"])

        // A keyboard that closed, and a later one that finds the recording, change nothing.
        rewrite.listen(start: { rewrite.started("c") }) { heard.append($0.text) }
        rewrite.ended()
        XCTAssertTrue(rewrite.takes("c", heard: "shorter", preferences: preferences, language: "en-US", abandoned: false))
        XCTAssertEqual(heard.count, 1)
    }

    @MainActor
    func testUndoPutsTheOriginalBackAndTheRecordSaysSo() async {
        let rewrite = rewrite()
        let id = UUID()
        records.add(DictationRecord(id: id, date: Date(), recordingSeconds: 1, style: "verbatim"))
        rewrite.inserted(id.uuidString, text: " see you Tuesday ", before: "Hi.", after: "", destination: "plain")
        let last = rewrite.lastDictation
        let text = JotRewrite.replacement("See you Thursday.", for: " see you Tuesday ")
        XCTAssertEqual(text, " See you Thursday. ")
        let entry = DictationRecord.Rewrite(source: .lastDictation, instruction: "Thursday", input: " see you Tuesday ", output: "See you Thursday.")
        rewrite.wrote(text, over: " see you Tuesday ", last: last, rewrite: entry, records: [id, nil])
        XCTAssertEqual(rewrite.lastDictation?.text, text)
        XCTAssertNil(rewrite.undone("something else"))
        XCTAssertEqual(rewrite.undone(text), " see you Tuesday ")
        XCTAssertEqual(rewrite.lastDictation?.text, " see you Tuesday ")
        DictationRecords.flush()
        XCTAssertEqual(records.record(id)?.rewrites?.map(\.undone), [true])
    }
}
