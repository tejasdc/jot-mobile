import XCTest
@testable import HEX

final class JotVocabularyTests: XCTestCase {
    private var folder: URL!
    private var store: JotVocabulary { JotVocabulary(folder: folder) }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func seed() throws {
        let json = #"{"version":1,"entries":[{"term":"Imbue","heard":["MBU"]},{"term":"Will"}],"corrections":[{"term":"Imbue","heard":["MBU","imbu"]},{"term":"Kodiak","heard":["code yak"],"skipWhenFollowedBy":["with"]}]}"#
        store.save(try JSONDecoder().decode(JotVocabulary.Payload.self, from: Data(json.utf8)), etag: "\"abc\"")
    }

    func testNamesBecomeHisWordsButEverydayWordsDoNot() throws {
        try seed()
        XCTAssertEqual(store.keyboardTerms(), ["Imbue"])
        XCTAssertEqual(store.etag, "\"abc\"")
    }

    func testOnlyUnguardedRulesRewriteDictation() throws {
        try seed()
        XCTAssertEqual(store.corrections().map(\.heard), ["MBU", "imbu"])
    }

    func testLearnedWordsAreSentOnceWithTheSameActionUntilAccepted() throws {
        try seed()
        store.learned("imbue")
        store.learned("Zindel")
        store.learned("Zindel")
        let batch = try XCTUnwrap(store.nextBatch())
        XCTAssertEqual(batch.entries.map(\.term), ["Zindel"])
        XCTAssertEqual(store.nextBatch(), batch)
        store.finished(batch)
        XCTAssertNil(store.nextBatch())
    }
}
