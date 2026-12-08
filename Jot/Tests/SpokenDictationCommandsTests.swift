import XCTest
@testable import Jot

final class SpokenDictationCommandsTests: XCTestCase {
    func testRemovePreviousSentenceAndKeepFollowingSpeech() async throws {
        let result = try await SpokenDictationCommands.apply(
            to: "I'm going to the store. Actually no. hashtag remove the previous sentence. I'm staying home.",
            rewrite: { _, _ in nil }
        )
        XCTAssertEqual(result.text, "I'm going to the store. I'm staying home.")
        XCTAssertEqual(result.failedInstructions, [])
    }

    func testMakeShoppingList() async throws {
        let result = try await SpokenDictationCommands.apply(
            to: "Buy milk eggs and bread #make that a list",
            rewrite: { _, _ in nil }
        )
        XCTAssertEqual(result.text, "- Buy milk\n- Buy eggs\n- Buy bread")
    }

    func testUnavailableEditPreservesTextAndRecordsInstruction() async throws {
        let result = try await SpokenDictationCommands.apply(
            to: "First sentence. Please stop. hashtag make that polite. Thanks.",
            rewrite: { instruction, scopedText in
                XCTAssertEqual(instruction, "make that polite")
                XCTAssertEqual(scopedText, "Please stop.")
                return nil
            }
        )
        XCTAssertEqual(result.text, "First sentence. Please stop. Thanks.")
        XCTAssertEqual(result.failedInstructions, ["make that polite"])
    }

    func testUndoPreservesSpeechSinceTheEdit() async throws {
        let result = try await SpokenDictationCommands.apply(
            to: "First sentence. Second sentence. edit remove that. Third sentence. edit undo last command",
            trigger: "edit",
            rewrite: { _, _ in nil }
        )
        XCTAssertEqual(result.text, "First sentence. Second sentence. Third sentence.")
    }
}
