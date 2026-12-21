import XCTest
@testable import HEX

/// A host that shows a keyboard only the text near the cursor.
private struct Host {
    enum Window: CustomStringConvertible {
        /// So many characters on each side.
        case characters(Int)
        /// The sentence the cursor is in.
        case sentence

        var description: String {
            switch self {
            case .characters(let count): "\(count) characters"
            case .sentence: "sentence"
            }
        }
    }

    let window: Window
    var text: [Character] = []
    var cursor = 0

    var context: DictationEditTracker.Context {
        var from = 0
        var to = text.count
        switch window {
        case .characters(let count):
            from = max(0, cursor - count)
            to = min(text.count, cursor + count)
        case .sentence:
            var index = cursor - 2
            while index > 0 {
                if ".!?".contains(text[index]) { from = index + 2; break }
                index -= 1
            }
            index = max(0, cursor - 1)
            while index < text.count {
                if ".!?".contains(text[index]), index + 1 >= cursor { to = index + 1; break }
                index += 1
            }
        }
        from = min(from, cursor)
        to = max(to, cursor)
        return .init(before: String(text[from..<cursor]), after: String(text[cursor..<to]), hasText: !text.isEmpty)
    }

    func position(of phrase: String) -> Int {
        let whole = String(text)
        let range = whole.range(of: phrase)!
        return whole.distance(from: whole.startIndex, to: range.lowerBound)
    }
}

@MainActor
final class JotDictationCopyTests: XCTestCase {
    func testOwnedDictationKeepsKeyboardCorrectionAndIgnoresForeignReplacement() throws {
        let foreign = "QA-PASSPORT-XZ7654321"
        let document = UUID()
        let tracker = DictationEditTracker(requiresKeyboardEdits: true)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let records = DictationRecords(folder: folder.appendingPathComponent("records"))
        let ledger = LearningLedger(folder: folder.appendingPathComponent("learning"))
        let learning = JotLearning(ledger: ledger, records: records)
        let id = UUID()
        records.add(DictationRecord(id: id, date: Date(), recordingSeconds: 1, style: "plain"))
        let inserted = "Meet in the green hall"
        records.inserted(id.uuidString, text: inserted, destination: "plain", box: "text",
                         hadTextBefore: true, hadTextAfter: false)
        DictationRecords.flush()
        #if !os(Linux)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let before = XCTAttachment(data: try encoder.encode(XCTUnwrap(records.record(id))), uniformTypeIdentifier: "public.json")
        before.name = "synthetic-dictation-before-edit.json"
        before.lifetime = .keepAlways
        add(before)
        #endif
        tracker.onResult = { [weak tracker] result in learning.didSettle(result, final: tracker?.jotFinalText) }
        tracker.willInsert(heard: inserted, inserted: inserted,
                           context: .init(before: "Existing: ", after: "", hasText: true, document: document))
        learning.didInsert(dictation: id, heard: inserted, inserted: inserted, style: "plain", destination: "plain")
        tracker.keyboardEdit(.init(before: "Existing: Meet in the ", after: " hall", hasText: true, document: document),
                             selected: "green", inserted: "blue", backspace: false)
        tracker.observe(.init(before: "Existing: Meet in the \(foreign)", after: " hall", hasText: true, document: document),
                        fromKeys: false)
        tracker.finish(.init(before: "Existing: Meet in the \(foreign)", after: " hall", hasText: true, document: document))
        DictationRecords.flush()

        let saved = try XCTUnwrap(records.record(id))
        XCTAssertEqual(saved.hadTextBefore, true)
        XCTAssertEqual(saved.hadTextAfter, false)
        XCTAssertEqual(saved.edits.last?.final, "Meet in the blue hall")
        XCTAssertEqual(ledger.pairs().first?.final, "Meet in the blue hall")
        let serialized = String(decoding: try JSONEncoder().encode(saved), as: UTF8.self)
        XCTAssertFalse(serialized.contains(foreign))
        XCTAssertFalse(serialized.contains("Existing:"))
        #if !os(Linux)
        let after = XCTAttachment(data: try encoder.encode(saved), uniformTypeIdentifier: "public.json")
        after.name = "synthetic-dictation-after-edit.json"
        after.lifetime = .keepAlways
        add(after)
        #endif
    }

    func testCardRedactionHandlesSpacesDashesAndSeveralRuns() {
        XCTAssertEqual(JotAutofillPrivacy.redactCardNumbers("Before 4111 1111-1111 1111 and 5555-5555-5555-4444 after"),
                       "Before [card number withheld] and [card number withheld] after")
        XCTAssertEqual(JotAutofillPrivacy.redactCardNumbers("Example 4111 1111 1111 1112"), "Example 4111 1111 1111 1112")
        XCTAssertEqual(JotAutofillPrivacy.redactCardNumbers("Card 4111 1111 1111 1111 2028 expires"),
                       "Card [card number withheld] 2028 expires", "a year after the card must not hide it")
        XCTAssertEqual(JotAutofillPrivacy.redactCardNumbers("Order 12 4111-1111-1111-1111"),
                       "Order 12 [card number withheld]", "a number before the card must not hide it")
    }

    private var results: [DictationEditResult] = []
    private var tracker: DictationEditTracker!
    private var host = Host(window: .sentence)

    private let subjects = ["garden", "meeting", "river", "library", "engine", "market", "window", "letter", "journey", "kitchen"]
    private let verbs = ["opened", "carried", "studied", "painted", "followed", "repaired", "counted", "borrowed", "watched", "planned"]
    private let extras = ["slowly", "before lunch", "with care", "after dark", "twice", "near home", "all week", "by hand", "in spring", "quietly"]

    /// About 1,500 words in sentences that all differ.
    private func dictation(first: String = "We should ask cloud about the opening plan.",
                           middle: String = "Then Priya moved the sink up to Friday morning.",
                           last: String = "Finally we send the notes to Marko tonight.") -> String {
        var sentences = [first]
        for index in 0..<190 {
            if index == 95 { sentences.append(middle) }
            sentences.append("The \(subjects[index % 10]) number \(index) was \(verbs[(index / 10) % 10]) \(extras[(index * 7 + index / 10) % 10]).")
        }
        sentences.append(last)
        return sentences.joined(separator: " ")
    }

    private func start(_ window: Host.Window, inserted: String, prefix: String = "") {
        results = []
        tracker = DictationEditTracker(requiresKeyboardEdits: false, now: { 1_000 })
        tracker.onResult = { [unowned self] in self.results.append($0) }
        host = Host(window: window, text: Array(prefix), cursor: prefix.count)
        tracker.willInsert(heard: nil, inserted: inserted, context: host.context)
        host.text += Array(inserted)
        host.cursor = host.text.count
        tracker.observe(host.context, fromKeys: true)
    }

    private func move(to cursor: Int) {
        host.cursor = cursor
        tracker.observe(host.context, fromKeys: false)
    }

    /// Deletes `old` and types `new` where it was, one key at a time, as he does.
    private func retype(_ old: String, as new: String) {
        move(to: host.position(of: old) + old.count)
        for _ in old {
            host.cursor -= 1
            host.text.remove(at: host.cursor)
            tracker.observe(host.context, fromKeys: true)
            tracker.observe(host.context, fromKeys: false)
        }
        for character in new {
            host.text.insert(character, at: host.cursor)
            host.cursor += 1
            tracker.observe(host.context, fromKeys: true)
        }
    }

    /// Replaces `old` in one step (a suggestion, a paste over a selection).
    private func replace(_ old: String, with new: String) {
        let at = host.position(of: old)
        move(to: at + old.count)
        host.text.replaceSubrange(at..<(at + old.count), with: Array(new))
        host.cursor = at + new.count
        tracker.observe(host.context, fromKeys: false)
    }

    private var fixes: [String] { results.first?.pairs.map { "\($0.inserted)>\($0.meant)" } ?? [] }

    func testEditsAtTheStartMiddleAndEndOfALongDictationAddUp() {
        for window in [Host.Window.characters(300), .characters(150), .sentence] {
            for keyByKey in [true, false] {
                let text = dictation()
                XCTAssertGreaterThan(DictationText.words(in: text).count, 1_400)
                start(window, inserted: text)
                let edits = [("cloud", "Claude"), ("sink", "sync"), ("Marko", "Marco")]
                for (old, new) in edits {
                    if keyByKey { retype(old, as: new) } else { replace(old, with: new) }
                }
                move(to: host.text.count / 3)
                tracker.finish(host.context)
                XCTAssertEqual(results.map(\.outcome), [.edited], "\(window) \(keyByKey)")
                XCTAssertEqual(fixes, ["cloud>Claude", "sink>sync", "Marko>Marco"], "\(window) \(keyByKey)")
            }
        }
    }

    func testTheFirstAndLastWordsWithTextAroundTheDictation() {
        for window in [Host.Window.characters(200), .sentence] {
            start(window, inserted: " " + dictation(first: "Cloud will draft the opening plan.", last: "Send the notes to Marko."), prefix: "Hi Sam.")
            retype("Cloud", as: "Claude")
            retype("Marko", as: "Marco")
            tracker.finish(host.context)
            XCTAssertEqual(fixes, ["Cloud>claude", "Marko>Marco"], "\(window)")
        }
    }

    func testBackspacingTheEndAwayAndTypingItAgain() {
        for window in [Host.Window.characters(300), .sentence] {
            start(window, inserted: dictation())
            retype("Marko tonight.", as: "Marco tonight.")
            tracker.finish(host.context)
            XCTAssertEqual(fixes, ["Marko>Marco"], "\(window)")
        }
    }

    func testARepeatedSentenceIsSkippedRatherThanGuessed() {
        let repeated = "Please call the cloud team today."
        start(.sentence, inserted: dictation(first: repeated, middle: repeated))
        let second = String(host.text).ranges(of: repeated).last!
        let at = String(host.text).distance(from: String(host.text).startIndex, to: second.lowerBound) + "Please call the ".count
        move(to: at + 5)
        host.text.replaceSubrange(at..<(at + 5), with: Array("Claude"))
        host.cursor = at + 6
        tracker.observe(host.context, fromKeys: false)
        retype("Marko", as: "Marco")
        tracker.finish(host.context)
        XCTAssertEqual(fixes, ["Marko>Marco"], "which copy changed can't be told from the sentence alone")
    }

    func testARepeatedSentenceIsPlacedByTheTextAroundIt() {
        let repeated = "Please call the cloud team today."
        start(.characters(300), inserted: dictation(first: repeated, middle: repeated))
        retype("cloud", as: "Claude")
        tracker.finish(host.context)
        XCTAssertEqual(fixes, ["cloud>Claude"])
        XCTAssertEqual(results.first?.changedWordCount, 1)
    }

    func testNewWritingElsewhereTeachesNothing() {
        for window in [Host.Window.characters(300), .sentence] {
            start(window, inserted: dictation())
            move(to: host.text.count)
            for character in " The weather turned out far better than anyone had guessed." {
                host.text.insert(character, at: host.cursor)
                host.cursor += 1
                tracker.observe(host.context, fromKeys: true)
            }
            tracker.finish(host.context)
            XCTAssertEqual(results.map(\.outcome), [.kept], "\(window)")
        }
    }

    func testASelectedDictationDeletedAfterOtherTextIsDeleted() {
        start(.characters(300), inserted: " Meet at noon by the old library entrance.", prefix: "Hi Sam.")
        host.text = Array("Hi Sam.")
        host.cursor = host.text.count
        tracker.observe(host.context, fromKeys: true)
        tracker.finish(host.context)
        tracker.finish(nil)
        XCTAssertEqual(results.map(\.outcome), [.deleted])
    }

    func testASendKeepsTheEditsMadeBeforeIt() {
        start(.sentence, inserted: dictation())
        retype("sink", as: "sync")
        host.text = []
        host.cursor = 0
        tracker.observe(host.context, fromKeys: false)
        XCTAssertEqual(results.map(\.outcome), [.edited])
        XCTAssertEqual(fixes, ["sink>sync"])
    }

    func testMovingTheCursorAloneChangesNothing() {
        for window in [Host.Window.characters(150), .sentence] {
            start(window, inserted: dictation())
            for cursor in stride(from: 0, to: host.text.count, by: 97) { move(to: cursor) }
            tracker.finish(host.context)
            XCTAssertEqual(results.map(\.outcome), [.kept], "\(window)")
        }
    }
}
