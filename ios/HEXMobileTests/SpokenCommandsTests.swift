import XCTest
@testable import HEX

@MainActor
final class SpokenCommandsTests: XCTestCase {
    private func apply(
        _ transcript: String,
        trigger: String = "hashtag",
        rewrite: SpokenCommands.Rewrite = { _, _ in nil }
    ) async -> SpokenCommands.Result {
        await SpokenCommands.apply(to: transcript, trigger: trigger, rewrite: rewrite)
    }

    private func assertText(
        _ transcript: String, _ expected: String, trigger: String = "hashtag",
        file: StaticString = #filePath, line: UInt = #line
    ) async {
        let result = await apply(transcript, trigger: trigger)
        XCTAssertEqual(result.text, expected, file: file, line: line)
        XCTAssertEqual(result.failedInstructions, [], file: file, line: line)
    }

    func testRemovesThePreviousSentenceAndKeepsWhatFollows() async {
        await assertText(
            "I'm going to the store. Actually no. hashtag remove the previous sentence. I'm staying home.",
            "I'm going to the store. I'm staying home."
        )
    }

    func testTheEnginesSpellingsOfTheCommandWord() async {
        for word in ["hashtag", "Hashtag,", "hash tag", "#"] {
            await assertText("Keep this. Drop this. \(word) scratch that.", "Keep this.")
        }
        await assertText("We are the #1 team.", "We are the #1 team.")
    }

    func testScopes() async {
        await assertText("One two three four. hashtag delete the last two words", "One two")
        await assertText("First. Second. hashtag remove everything. Third.", "Third.")
        await assertText("Keep.\n\nGone. Also gone. hashtag delete the previous paragraph", "Keep.")
    }

    func testACommaEndsAKnownCommandSoSpeechAfterItStays() async {
        await assertText("Keep this. Not this. hashtag remove that, and carry on.", "Keep this. and carry on.")
    }

    func testListFromItemsSaidWithCommas() async {
        await assertText("Buy milk, eggs, and bread, hashtag make that a list", "- Buy milk\n- eggs\n- bread")
        await assertText("milk, eggs and bread. hashtag turn that into a list", "- milk\n- eggs\n- bread")
    }

    func testAListWithoutCommasGoesToTheModel() async {
        let result = await apply("Buy milk eggs and bread hashtag make that a list") { instruction, text in
            XCTAssertEqual(instruction, "make that a list")
            XCTAssertEqual(text, "Buy milk eggs and bread")
            return "- Milk\n- Eggs\n- Bread"
        }
        XCTAssertEqual(result.text, "- Milk\n- Eggs\n- Bread")
    }

    func testFormattingCommands() async {
        await assertText("see you hashtag all caps", "SEE YOU")
        await assertText("monday works hashtag capitalize that", "Monday works")
        await assertText("Ship it. hashtag quote that", "“Ship it.”")
        await assertText("You are coming. hashtag make that a question", "You are coming?")
        await assertText("Eggs. hashtag make that a bullet. Then more.", "- Eggs\nThen more.")
        await assertText("Hello. hashtag new paragraph. World.", "Hello.\n\nWorld.")
        await assertText("Hello. hashtag new line. World.", "Hello.\nWorld.")
    }

    func testReplaceTakesTheLastTimeItWasSaid() async {
        await assertText(
            "Meet Sam on Friday. Sam will bring it. hashtag replace Sam with Alex.",
            "Meet Sam on Friday. Alex will bring it."
        )
    }

    func testUndoKeepsSpeechSinceTheEdit() async {
        await assertText(
            "First. Second. edit remove that. Third. edit undo last command",
            "First. Second. Third.",
            trigger: "edit"
        )
    }

    func testAnInstructionThatCantBeAppliedLeavesTheTextAndIsReported() async {
        let result = await apply("First sentence. Please stop. hashtag make that polite. Thanks.") { instruction, text in
            XCTAssertEqual(instruction, "make that polite")
            XCTAssertEqual(text, "Please stop.")
            return nil
        }
        XCTAssertEqual(result.text, "First sentence. Please stop. Thanks.")
        XCTAssertEqual(result.failedInstructions, ["make that polite"])
    }

    func testAnEmptyCommandWordTurnsCommandsOff() async {
        let result = await apply("Say hashtag remove that.", trigger: "")
        XCTAssertEqual(result.text, "Say hashtag remove that.")
        XCTAssertFalse(result.hadCommands)
    }

    func testCommandRangesForLiveWords() {
        let spoken = "Buy milk hashtag make that a list. Done"
        let ranges = SpokenCommands.commandRanges(in: spoken, trigger: "hashtag")
        XCTAssertEqual(ranges.map { String(spoken[$0]) }, ["hashtag make that a list."])
    }

    func testThePipelineRunsCommandsBeforeStyleAndKeepsTheBullets() async {
        let stages = await DictationPipeline(
            style: .polished, language: "en-US", cleanupTagger: false, commandTrigger: "hashtag"
        ).run("milk, eggs and bread hashtag make that a list")
        XCTAssertEqual(stages.formatted, "- milk\n- eggs\n- bread")
        XCTAssertEqual(stages.heard, "milk, eggs and bread hashtag make that a list")
        XCTAssertNil(stages.learnable)
    }
}
