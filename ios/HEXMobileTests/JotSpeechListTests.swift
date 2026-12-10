import XCTest
@testable import HEX

final class JotSpeechListTests: XCTestCase {
    private var folder: URL!
    private var list: JotSpeechList { JotSpeechList(vocabulary: JotVocabulary(folder: folder)) }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func serve(_ json: String) throws {
        list.vocabulary.save(try JSONDecoder().decode(JotVocabulary.Payload.self, from: Data(json.utf8)), etag: nil)
    }

    func testHisWordsComeFirstAndCarryWhatIsKnownToBeMisheard() throws {
        try serve(#"{"version":1,"entries":[{"term":"Imbue","heard":["MBU"]}],"corrections":[{"term":"Imbue","heard":["MBU","imbu"]}],"speechList":[{"term":"Vercel","heard":["Versal"]},{"term":"imbue","heard":["MBO"]}]}"#)
        XCTAssertEqual(list.listen(for: "Imbue"), .added)
        XCTAssertEqual(list.terms(), [
            .init(term: "Imbue", heard: ["MBO", "MBU", "imbu"]),
            .init(term: "Vercel", heard: ["Versal"]),
        ])
        list.stopListening(for: "imbue")
        XCTAssertEqual(list.terms().map(\.term), ["Vercel", "imbue"])
    }

    func testAPayloadWithoutTheNewFieldsStillReads() throws {
        try serve(#"{"version":1,"entries":[],"corrections":[]}"#)
        XCTAssertEqual(list.terms(), [])
    }

    func testTheListStopsAtItsLimit() {
        for index in 0..<JotSpeechList.limit { XCTAssertEqual(list.listen(for: "Word\(index)"), .added) }
        XCTAssertEqual(list.listen(for: "Extra"), .full)
        XCTAssertEqual(list.listen(for: "word3"), .added)
    }

    func testOnlyANameOrShortPhraseCanBeListenedFor() {
        XCTAssertEqual(JotSpeechList.word(from: " Blygger, "), "Blygger")
        XCTAssertNil(JotSpeechList.word(from: "AI"))
        XCTAssertNil(JotSpeechList.word(from: "this is a whole spoken sentence"))
    }

    func testALongDictationIsCutAtItsLongestPause() {
        // A word a second; a long pause after the eleventh.
        let tokens = (0..<30).map { index in
            let start = Double(index) + (index > 10 ? 0.8 : 0)
            return JotWordWindows.Token(startsWord: true, start: start, end: start + 0.5)
        }
        let windows = JotWordWindows.split(tokens)
        XCTAssertEqual(windows.first, 0..<11)
        XCTAssertEqual(windows.map(\.count).reduce(0, +), 30)
        for window in windows {
            XCTAssertLessThanOrEqual(tokens[window.upperBound - 1].end - tokens[window.lowerBound].start, 14)
        }
    }
}
