import XCTest
@testable import HEX

@MainActor
private struct AnsweringWriter: OnDeviceWriting {
    var unavailableReason: String?
    var answer: String

    func supports(language: String) -> Bool { true }
    func respond(to prompt: String, instructions: String, budget: Duration) async throws -> String { answer }
}

@MainActor
final class DictationRecordTests: XCTestCase {
    private var folder: URL!
    private var records: DictationRecords!

    private func setUpRecords() {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("records-\(UUID().uuidString)", isDirectory: true)
        records = DictationRecords(folder: folder)
    }

    private func audio(bytes: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).wav")
        try Data(count: bytes).write(to: url)
        return url
    }

    private func stopped(_ id: UUID = UUID(), bytes: Int = 4, at time: TimeInterval = 1000) throws -> UUID {
        let source = try audio(bytes: bytes)
        records.recordingStopped(id, audio: source, seconds: 2, style: "myStyle", livePreview: "",
                                 date: Date(timeIntervalSince1970: time))
        // The keyboard deletes its own file straight after.
        try FileManager.default.removeItem(at: source)
        DictationRecords.flush()
        return id
    }

    private let spoken = """
        so basically what I want is, like, not just a way to talk about things, you know, \
        but to dictate things and get them written in my style because it has to be neat
        """

    func testARejectedRewriteKeepsWhatTheModelSaidAndWhy() async throws {
        setUpRecords()
        let id = try stopped()
        let pipeline = DictationPipeline(style: .myStyle, language: "en-US", cleanupTagger: false,
                                         writer: AnsweringWriter(answer: "Write it my way."))
        let stages = await pipeline.runRecorded(spoken, record: id, in: records)
        DictationRecords.flush()

        let record = try XCTUnwrap(records.record(id))
        XCTAssertEqual(record.steps?.formatted, stages.formatted)
        XCTAssertEqual(record.modelRuns.map(\.purpose), [.myStyle])
        XCTAssertEqual(record.modelRuns.first?.output, "Write it my way.")
        XCTAssertEqual(record.modelRuns.first?.rejected, MyStyleFallback.tooShort.reason)
        XCTAssertEqual(record.styleFallback, MyStyleFallback.tooShort.reason)
        XCTAssertNil(record.livePreview)
        XCTAssertNotNil(records.audio(id))
    }

    func testAnInstructionPassIsKeptOnTheRecord() async throws {
        setUpRecords()
        let id = try stopped()
        let pipeline = DictationPipeline(style: .polished, language: "en-US", cleanupTagger: false,
                                         commandTrigger: "hashtag",
                                         writer: AnsweringWriter(answer: "As an AI I can't."))
        _ = await pipeline.runRecorded("We ship today. hashtag make that friendlier.", record: id, in: records)
        DictationRecords.flush()

        let record = try XCTUnwrap(records.record(id))
        XCTAssertEqual(record.modelRuns.map(\.purpose), [.command, .command], "declined once, asked again")
        XCTAssertEqual(record.modelRuns.first?.input, "Instruction: make that friendlier\n\nMessage:\n<<<\nWe ship today.\n>>>")
        XCTAssertEqual(record.modelRuns.first?.output, "As an AI I can't.")
        XCTAssertEqual(record.modelRuns.first?.rejected, "Apple's writing model declined it (refusal written as the reply)")
        XCTAssertEqual(record.spokenInstructions, ["make that friendlier"])
        XCTAssertEqual(record.instructionFailure, "Apple's writing model declined it (refusal written as the reply)")
        XCTAssertNotNil(record.pipelineMilliseconds)
    }

    func testInsertionAndEditsLandOnTheSameRecord() throws {
        setUpRecords()
        let id = try stopped()
        records.inserted(id.uuidString, text: " Hello.", destination: "chat")
        records.edited(id, .init(outcome: "edited", changes: [.init(from: "Hello", to: "Hi")], source: "keyboard"))
        records.inserted(UUID().uuidString, text: "the app's own dictation", destination: "plain")
        DictationRecords.flush()

        XCTAssertEqual(records.all().count, 1)
        XCTAssertEqual(records.record(id)?.inserted, " Hello.")
        XCTAssertEqual(records.record(id)?.edits.map(\.outcome), ["edited"])
    }

    func testPersistentRecordAndExportRedactLuhnRunsAndSelectionRewriteText() throws {
        setUpRecords()
        let id = try stopped()
        let card = "4111 1111 1111 1111"
        records.update(id) { record in
            record.livePreview = "ordinary words \(card) stay"
            record.speechText = "heard \(card) here"
            record.modelRuns = [.init(purpose: .command, instructions: "use \(card)",
                                      input: "input \(card)", output: "output \(card)", milliseconds: 1)]
            record.rewrites = [.init(source: .selection, instruction: "Rewrite \(card)", input: card,
                                     output: "new \(card)", notApplied: "failed \(card)")]
        }
        DictationRecords.flush()

        let record = try XCTUnwrap(records.record(id))
        XCTAssertTrue(record.livePreview?.contains("ordinary words") == true)
        XCTAssertFalse(record.livePreview?.contains("4111") == true)
        XCTAssertFalse(record.speechText?.contains("4111") == true)
        XCTAssertFalse(record.modelRuns.first?.input.contains("4111") == true)
        XCTAssertEqual(record.rewrites?.first?.input, "")
        XCTAssertNil(record.rewrites?.first?.output)
        XCTAssertNil(record.rewrites?.first?.notApplied)
        XCTAssertTrue(record.rewrites?.first?.instruction.contains("4111") == false)

        let export = folder.appendingPathExtension("redacted-export")
        try records.export(to: export)
        let bytes = try Data(contentsOf: export.appendingPathComponent("records.jsonl"))
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("4111"))
    }

    func testOnlyTheNewestRecordsAndRecordingBytesAreKept() throws {
        setUpRecords()
        records.limit = 3
        records.audioByteLimit = 250
        let ids = try (0..<5).map { try stopped(bytes: 100, at: 1000 + Double($0)) }

        XCTAssertEqual(records.all().map(\.id), [ids[4], ids[3], ids[2]])
        XCTAssertNotNil(records.audio(ids[4]))
        XCTAssertNotNil(records.audio(ids[3]))
        XCTAssertNil(records.audio(ids[2]), "over the byte limit, the record stays and its audio goes")
        XCTAssertNil(records.audio(ids[0]))
    }

    func testExportIsOneLinePerRecordWithItsAudio() throws {
        setUpRecords()
        let ids = try (0..<2).map { try stopped(at: 1000 + Double($0)) }
        let out = folder.appendingPathExtension("export")
        try records.export(to: out)

        let lines = try String(contentsOf: out.appendingPathComponent("records.jsonl"), encoding: .utf8)
            .split(separator: "\n")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let exported = try lines.map { try decoder.decode(DictationRecord.self, from: Data($0.utf8)) }
        XCTAssertEqual(exported.map(\.id), ids)
        for record in exported {
            let file = try XCTUnwrap(record.audioFile)
            XCTAssertTrue(FileManager.default.fileExists(atPath: out.appendingPathComponent(file).path))
        }

        records.delete(ids[0])
        XCTAssertEqual(records.all().map(\.id), [ids[1]])
        XCTAssertNil(records.audio(ids[0]))
    }
}
