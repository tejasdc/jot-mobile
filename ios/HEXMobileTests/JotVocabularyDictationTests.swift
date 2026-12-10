import XCTest
@testable import HEX

/// Mac only (the Linux check stubs the sound-alike matcher): a name synced from thnkr.ing that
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
}
