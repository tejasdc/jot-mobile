import XCTest
@testable import HEX

@MainActor
private struct StubWriter: OnDeviceWriting {
    var unavailableReason: String?
    var speaksLanguage = true
    var answer: Result<String, OnDeviceWriterError> = .success("")

    func supports(language: String) -> Bool { speaksLanguage }

    func respond(to prompt: String, instructions: String, budget: Duration) async throws -> String {
        try answer.get()
    }
}

@MainActor
final class MyStyleTests: XCTestCase {
    private let spoken = """
        so basically what I want is, like, not just a way to talk about things, you know, \
        but to dictate things and get them written in my style, because if I'm doing a \
        verbal vomit and thinking out loud I don't want all of that, um, thinking out loud \
        to fall through, it has to be neatly rewritten
        """
    private let written = """
        What I want is not just a way to talk about things, but to dictate them and get \
        them written in my style. If I'm thinking out loud, I don't want all of that to \
        fall through. It has to be neatly rewritten.
        """

    private func run(_ writer: StubWriter, _ text: String? = nil) async -> DictationPipeline.Stages {
        await DictationPipeline(style: .myStyle, language: "en-US", cleanupTagger: false, writer: writer)
            .run(text ?? spoken)
    }

    func testTheSeedExamplePasses() {
        XCTAssertNil(MyStyleRules.rejection(input: spoken, output: written))
    }

    func testRejectsAMuchShorterRewrite() {
        XCTAssertEqual(MyStyleRules.rejection(input: spoken, output: "Write it my way."), .tooShort)
        XCTAssertEqual(MyStyleRules.rejection(input: spoken, output: "  "), .tooShort)
    }

    func testRejectsNewContent() {
        let padded = written + " Ultimately this empowers seamless creative expression for everyone involved."
        XCTAssertEqual(MyStyleRules.rejection(input: spoken, output: padded), .addedContent)
        XCTAssertEqual(
            MyStyleRules.rejection(input: "we need three people on it", output: "We need 4 people on it."),
            .addedContent
        )
        XCTAssertEqual(
            MyStyleRules.rejection(input: "send the file today", output: "Here is the text: send the file today."),
            .addedContent
        )
    }

    func testAGoodRewriteGoesInAsWritten() async {
        let stages = await run(StubWriter(answer: .success(written)))
        XCTAssertEqual(stages.formatted, written)
        XCTAssertTrue(stages.rewritten)
        XCTAssertNil(stages.styleFallback)
        XCTAssertEqual(stages.historyEntry.original, spoken)
        XCTAssertNil(stages.learnable)
    }

    func testExplicitListSurvivesMyStyle() async {
        let stages = await DictationPipeline(
            style: .myStyle, language: "en-US", cleanupTagger: false, commandTrigger: "hashtag",
            writer: StubWriter(answer: .success("Buy milk.\n\nEggs.\n\nBread."))
        ).run("Buy milk, eggs, and bread, hashtag make that a list.")
        XCTAssertEqual(stages.formatted, "- Buy milk\n- eggs\n- bread")
        XCTAssertFalse(stages.rewritten)
        XCTAssertNil(stages.styleFallback)
    }

    func testEveryFailureFallsBackToPolishedAndSaysSo() async {
        let polished = await DictationPipeline(style: .polished, language: "en-US", cleanupTagger: false)
            .run(spoken).formatted
        let cases: [(StubWriter, MyStyleFallback)] = [
            (StubWriter(unavailableReason: "Apple Intelligence is off"), .unavailable("Apple Intelligence is off")),
            (StubWriter(speaksLanguage: false), .language),
            (StubWriter(answer: .failure(.timedOut)), .timedOut),
            (StubWriter(answer: .success("Okay.")), .tooShort),
        ]
        for (writer, fallback) in cases {
            let stages = await run(writer)
            XCTAssertEqual(stages.formatted, polished, "\(fallback)")
            XCTAssertEqual(stages.styleFallback, fallback)
            XCTAssertEqual(stages.note, fallback.note)
            XCTAssertFalse(stages.rewritten)
        }
    }

    func testALongDictationIsRewrittenInStretchesThatKeepEveryWord() {
        let long = Array(repeating: "This is one sentence of seven words.", count: 200).joined(separator: " ")
        let parts = MyStyleRules.parts(long)
        XCTAssertGreaterThan(parts.count, 1)
        XCTAssertTrue(parts.allSatisfy { MyStyleRules.words($0).count <= MyStyleRules.wordsPerPart + 20 })
        XCTAssertTrue(parts.dropLast().allSatisfy { $0.hasSuffix(".") })
        XCTAssertEqual(parts.joined(separator: " "), long)
    }

    func testSamplesAreLeftOutOfALongStretch() {
        let profile = MyStyleProfile(guide: "GUIDE", samples: "SAMPLE")
        XCTAssertTrue(MyStyleRules.instructions(profile: profile, wordCount: 40).contains("SAMPLE"))
        XCTAssertFalse(MyStyleRules.instructions(profile: profile, wordCount: 400).contains("SAMPLE"))
    }

    func testHistoryKeepsBothAndBringsInOldJotsDictations() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let history = DictationHistory(folder: root.appendingPathComponent("History"))
        history.add(DictationHistoryEntry(date: Date(timeIntervalSince1970: 2_000_000_000), text: "New.", original: "um new"))
        let old = #"[{"id":"6F1B1E52-3C0B-4E0D-9C55-0F4B7F3B2C11","text":"Old one","createdAt":"2026-04-22T10:00:00Z","ledgerIndex":1}]"#
        try Data(old.utf8).write(to: root.appendingPathComponent("transcript-history.json"))
        history.importOldJotHistory()
        history.importOldJotHistory()
        XCTAssertEqual(history.entries().map(\.text), ["New.", "Old one"])
        XCTAssertEqual(history.entries().first?.original, "um new")
    }
}
