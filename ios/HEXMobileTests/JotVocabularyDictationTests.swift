import XCTest
@testable import HEX

/// A name synced from thnkr.ing that
/// the recogniser spelled by sound is put right in dictation, with no replacement rule for it.
final class JotVocabularyDictationTests: XCTestCase {
    func testSyncedNamesFixASoundAlikeInDictation() async {
        let store = JotVocabulary()
        let before = store.payload
        store.save(.init(version: 1, entries: [.init(term: "Vercel")], corrections: []), etag: nil)
        defer { store.save(before ?? .init(version: 1, entries: [], corrections: []), etag: nil) }
        let stages = await DictationPipeline(style: .polished, language: "en-US", cleanupTagger: false)
            .run("we deploy the site on Versal.")
        XCTAssertTrue(stages.formatted.contains("Vercel"), stages.formatted)
    }

    func testASyncedNameThatIsAnOrdinaryWordNeverReplacesBySound() async {
        let store = JotVocabulary()
        let before = store.payload
        store.save(.init(version: 1, entries: [.init(term: "Queen")], corrections: []), etag: nil)
        defer { store.save(before ?? .init(version: 1, entries: [], corrections: []), etag: nil) }
        let stages = await DictationPipeline(style: .polished, language: "en-US", cleanupTagger: false)
            .run("did you see that Quen 4 was released.")
        XCTAssertTrue(stages.formatted.contains("Quen 4"), stages.formatted)
    }

    func testAWordParakeetListensForIsSpelledInDictation() async {
        let store = JotVocabulary()
        let before = store.payload
        store.save(.init(version: 1, entries: [.init(term: "Queen")], corrections: [], speechList: [.init(term: "Qwen")]), etag: nil)
        defer { store.save(before ?? .init(version: 1, entries: [], corrections: []), etag: nil) }
        let stages = await DictationPipeline(style: .polished, language: "en-US", cleanupTagger: false)
            .run("did you see that Quen 4 was released.")
        XCTAssertTrue(stages.formatted.contains("Qwen 4"), stages.formatted)
    }
}
