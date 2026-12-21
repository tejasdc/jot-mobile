import XCTest
@testable import HEX

final class LearnedPreferencesTests: XCTestCase {
    private func pair(_ outcome: String, heard: String = "so i think we should go", inserted: String = "I think we should go",
                      final: String? = nil, changes: [(String, String)] = [], style: String = "myStyle") -> LearningPair {
        LearningPair(heard: heard, inserted: inserted, final: final, outcome: outcome,
                     changes: changes.map { .init(from: $0.0, to: $0.1) }, style: style, destination: "plain", source: "keyboard")
    }

    func testNothingLearnedFromNothing() {
        XCTAssertEqual(LearnedPreferences.block(from: []), "")
        XCTAssertEqual(LearnedPreferences.block(from: [pair("kept", heard: "short one")]), "")
    }

    func testARepeatedFixBecomesARule() {
        let once = LearnedPreferences.block(from: [pair("edited", changes: [("utilize", "use")])])
        XCTAssertFalse(once.contains("utilize"))
        let twice = LearnedPreferences.block(from: [
            pair("edited", changes: [("utilize", "use")]), pair("edited", changes: [("Utilize", "use")]),
        ])
        XCTAssertTrue(twice.contains("changes “utilize” to “use”"))
    }

    func testACorrectedPairIsShownAsAnExample() {
        var pasted = pair("edited", final: "We should go.")
        pasted.source = "pasted"
        let block = LearnedPreferences.block(from: [pasted])
        XCTAssertTrue(block.contains("What he wanted: We should go."))
    }

    func testUnchangedIsNotTaughtAsAccepted() {
        XCTAssertEqual(LearnedPreferences.block(from: [pair("kept", heard: "so i think we should probably go there tomorrow morning")]), "")
    }

    func testEditsTheKeyboardSawAreNotWholeTargets() {
        XCTAssertEqual(LearnedPreferences.block(from: [pair("edited", final: "We should go.")]), "")
    }

    func testOtherStylesAreNotTaughtToMyStyle() {
        XCTAssertEqual(LearnedPreferences.block(from: [pair("kept", style: "polished")]), "")
    }

    func testTheBlockStaysSmall() {
        let long = String(repeating: "word ", count: 50)
        let pairs = (0..<10).map { _ -> LearningPair in
            var p = pair("edited", heard: long, inserted: long, final: long + "x"); p.source = "pasted"; return p
        }
        XCTAssertLessThanOrEqual(LearnedPreferences.block(from: pairs).count, LearnedPreferences.maxCharacters)
    }

    func testTheLedgerKeepsPairsNewestFirstAndExports() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let ledger = LearningLedger(folder: folder)
        var first = pair("kept"); first.date = Date(timeIntervalSince1970: 1)
        var second = pair("edited"); second.date = Date(timeIntervalSince1970: 2)
        ledger.add(first); ledger.add(second)
        XCTAssertEqual(ledger.pairs().map(\.outcome), ["edited", "kept"])
        XCTAssertEqual(ledger.exportLines().split(separator: "\n").count, 2)
    }

    func testLedgerRedactsLuhnRunsWhileKeepingOrdinaryText() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let ledger = LearningLedger(folder: folder)
        var value = pair("edited", heard: "before 4111 1111 1111 1111 after", inserted: "keep 4111111111111111 words",
                         final: "final 4111-1111-1111-1111 context",
                         changes: [("4111111111111111", "4111 1111 1111 1111")])
        ledger.add(value)
        value = try XCTUnwrap(ledger.pairs().first)
        let encoded = ledger.exportLines()
        XCTAssertTrue(value.heard.contains("before"))
        XCTAssertTrue(value.heard.contains("after"))
        XCTAssertFalse(encoded.contains("4111"))
        XCTAssertTrue(encoded.contains("before"))
    }
}
