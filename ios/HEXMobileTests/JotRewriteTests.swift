import XCTest
@testable import HEX

final class JotRewriteTests: XCTestCase {
    private var folder: URL!
    private var records: DictationRecords { DictationRecords(folder: folder) }
    private let preferences = DictationPipeline.Preferences(style: .verbatim)

    @MainActor
    func testRewriteKeepsPositionAnchorsOnlyInMemory() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let rewrite = JotRewrite(defaults: defaults, records: records)
        rewrite.remember(JotLastDictation(text: "Meet this Friday", before: "Foreign passport: XZ7654321", after: "Foreign tail"))
        XCTAssertEqual(rewrite.lastDictation?.before, "Foreign passport: XZ7654321")
        let saved = String(decoding: try XCTUnwrap(defaults.data(forKey: JotLastDictation.key)), as: UTF8.self)
        XCTAssertTrue(saved.contains("Meet this Friday"))
        XCTAssertFalse(saved.contains("XZ7654321"))
        XCTAssertFalse(saved.contains("Foreign tail"))
        XCTAssertEqual(JotRewrite(defaults: defaults, records: records).lastDictation?.before, "")
    }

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

    /// A rewrite may lengthen when asked; a model that chats back is still refused.
    @MainActor
    func testARewriteMayLengthenButNotChat() async {
        let long = String(repeating: "We should meet on Thursday to settle it. ", count: 12)
        XCTAssertNil(StandInWriter.rewriteRejection(long, to: "expand this", for: "meet Thursday"))
        XCTAssertNotNil(StandInWriter.rewriteRejection("Sure, here is the expanded text.", to: "expand this", for: "meet Thursday"))
        XCTAssertNotNil(StandInWriter.rewriteRejection(String(repeating: long, count: 6), to: "expand this", for: "meet Thursday"))
        XCTAssertNotNil(StandInWriter.rewriteRejection(" ", to: "expand this", for: "meet Thursday"))
    }

    private static let dictation = """
        First paragraph, which is long enough that the field cannot show it at once. It has two sentences.

        Second paragraph, a good deal later. It also runs on for a while before it stops.

        And a third one to finish.
        """

    @MainActor
    private func replace(
        _ field: WindowedField, _ text: String = dictation, before: String = "Hi. ", after: String = ""
    ) async -> Bool {
        await JotHiddenText(text, before: before, after: after, in: field, pause: {}).replace(with: "Short.")
    }

    @MainActor
    func testALongTextShownAWindowAtATimeIsReplacedWhole() async {
        for window in [WindowedField.Window.characters(40), .paragraph, .sentence] {
            let field = WindowedField("Hi. " + Self.dictation, window: window)
            XCTAssertTrue(JotHiddenText.partlyShown(Self.dictation, after: "", in: field), "\(window)")
            let done = await replace(field)
            XCTAssertTrue(done, "\(window)")
            XCTAssertEqual(field.text, "Hi. Short.", "\(window)")
        }
    }

    /// Anything that isn't the text, however far back, leaves the field as it was.
    @MainActor
    func testAMismatchAnywhereLeavesTheTextAlone() async {
        let changed = [
            "Hi. " + Self.dictation.replacingOccurrences(of: "First paragraph", with: "First draft"),
            "Hi. " + Self.dictation.replacingOccurrences(of: "a good deal later", with: "much later"),
            "Hi. " + Self.dictation.replacingOccurrences(of: "two sentences.", with: "two sentences. Plus mine."),
            "Something else. " + Self.dictation.dropFirst(60),
            String(Self.dictation.dropFirst(60)),
        ]
        for text in changed {
            for window in [WindowedField.Window.characters(40), .paragraph, .sentence] {
                let field = WindowedField(text, window: window)
                let done = await replace(field)
                XCTAssertFalse(done, "\(window) \(text.prefix(30))")
                XCTAssertEqual(field.text, text)
                XCTAssertEqual(field.cursor, text.count)
            }
        }
    }

    /// A field that ignores the cursor, or stops matching midway through deleting, keeps its text.
    @MainActor
    func testAFieldThatDoesNotFollowKeepsItsText() async {
        let stuck = WindowedField(Self.dictation, window: .characters(40))
        stuck.ignoresMoves = true
        var done = await replace(stuck, before: "")
        XCTAssertFalse(done)
        XCTAssertEqual(stuck.text, Self.dictation)

        let odd = WindowedField(Self.dictation, window: .characters(40))
        odd.deletesBeforeStopping = 60
        done = await replace(odd, before: "")
        XCTAssertFalse(done)
        XCTAssertEqual(odd.text, Self.dictation)
    }
}

@MainActor
private struct StandInWriter: OnDeviceWriting {
    var unavailableReason: String? { nil }
    func supports(language: String) -> Bool { true }
    func respond(to prompt: String, instructions: String, budget: Duration) async throws -> String { prompt }
}

/// A field that shows the keyboard only what is near the cursor, as iOS does.
@MainActor
private final class WindowedField: JotField {
    enum Window { case characters(Int), paragraph, sentence }

    private var characters: [Character]
    private(set) var cursor: Int
    private let window: Window
    var ignoresMoves = false
    /// After this many deletions, further ones do nothing.
    var deletesBeforeStopping = Int.max
    let documentIdentifier: UUID? = UUID()

    init(_ text: String, window: Window) {
        characters = Array(text)
        cursor = characters.count
        self.window = window
    }

    var text: String { String(characters) }

    var documentContextBeforeInput: String? {
        var start = cursor
        switch window {
        case .characters(let count): start = max(0, cursor - count)
        case .paragraph:
            while start > 0, characters[start - 1] != "\n" { start -= 1 }
        case .sentence:
            while start > 0, characters[start - 1] != "\n",
                  !(start > 1 && start < cursor && characters[start - 1] == " " && characters[start - 2] == ".") { start -= 1 }
        }
        return String(characters[start..<cursor])
    }

    var documentContextAfterInput: String? {
        var end = cursor
        switch window {
        case .characters(let count): end = min(characters.count, cursor + count)
        case .paragraph, .sentence:
            while end < characters.count, characters[end] != "\n" { end += 1 }
        }
        return String(characters[cursor..<end])
    }

    func insertText(_ text: String) {
        characters.insert(contentsOf: text, at: cursor)
        cursor += text.count
    }

    func deleteBackward() {
        guard cursor > 0, deletesBeforeStopping > 0 else { return }
        deletesBeforeStopping -= 1
        cursor -= 1
        characters.remove(at: cursor)
    }

    func adjustTextPosition(byCharacterOffset offset: Int) {
        guard !ignoresMoves else { return }
        cursor = max(0, min(characters.count, cursor + offset))
    }
}
