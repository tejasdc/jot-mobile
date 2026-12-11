import XCTest
@testable import HEX

/// Stands in for Apple's model and keeps what it was given.
@MainActor
private final class AskedWriter: OnDeviceWriting {
    var unavailableReason: String?
    var answer: Result<String, OnDeviceWriterError>
    /// Given first, in order, before `answer`.
    var answers: [Result<String, OnDeviceWriterError>] = []
    private(set) var asked: [(prompt: String, instructions: String)] = []

    init(_ answer: String) { self.answer = .success(answer) }

    func supports(language: String) -> Bool { true }
    func respond(to prompt: String, instructions: String, budget: Duration) async throws -> String {
        asked.append((prompt, instructions))
        return try (answers.isEmpty ? answer : answers.removeFirst()).get()
    }
}

@MainActor
final class SpokenCommandsTests: XCTestCase {
    private func split(_ transcript: String, trigger: String = "hashtag") -> SpokenCommands.Split {
        SpokenCommands.split(transcript, trigger: trigger)
    }

    private func run(
        _ spoken: String, style: DictationStyle = .polished, writer: AskedWriter
    ) async -> DictationPipeline.Stages {
        await DictationPipeline(
            style: style, language: "en-US", cleanupTagger: false, commandTrigger: "hashtag", writer: writer
        ).run(spoken)
    }

    func testSplitsFreeFormInstructionsFromTheDictationWhereTheyWereSaid() {
        let result = split("See you Monday. hashtag make that sound warmer, and add an emoji. Bring the deck. hashtag translate the deck bit into French.")
        XCTAssertEqual(result.dictated, "See you Monday. Bring the deck.")
        XCTAssertEqual(result.segments, [
            .init(speech: "See you Monday.", instructions: ["make that sound warmer, and add an emoji"]),
            .init(speech: "Bring the deck.", instructions: ["translate the deck bit into French"]),
        ])
    }

    func testTheEnginesSpellingsOfTheCommandWord() {
        for word in ["hashtag", "Hashtag,", "hash tag", "#"] {
            let result = split("Keep this. Drop this. \(word) scratch that.")
            XCTAssertEqual(result.dictated, "Keep this. Drop this.", word)
            XCTAssertEqual(result.instructions, ["scratch that"], word)
        }
        XCTAssertFalse(split("We are the #1 team.").hasMarkers)
    }

    func testAppleDictationHashtagsAreSplitIntoWords() {
        let packed = "I'm going to the store actually no #RemoveThePreviousSentenceI'mStayingHome"
        let result = split(packed)
        XCTAssertEqual(result.instructions, ["Remove The Previous Sentence"])
        XCTAssertEqual(result.dictated, "I'm going to the store actually no I'm staying home")
        XCTAssertEqual(
            SpokenCommands.commandRanges(in: packed, trigger: "hashtag").map { String(packed[$0]) },
            ["#RemoveThePreviousSentence"]
        )
        XCTAssertEqual(split("One. #MakeItShorter.").instructions, ["Make It Shorter"])
    }

    func testOrdinaryHashtagsStayInProse() {
        for text in [
            "We are launching #ScratchThat today.", "Keep this. We are launching #ScratchThat.",
            "Add #MondayMotivation to the newsletter.", "Use the tag #NewParagraph.",
        ] {
            XCTAssertFalse(split(text).hasMarkers, text)
            XCTAssertEqual(split(text).dictated, text)
        }
    }

    func testABareCommandWordKeepsThePunctuationAndTheNextWords() {
        for (spoken, kept) in [
            ("First line #\n\n2Line", "First line\n\n2Line"),
            ("Keep this #. Next sentence remains.", "Keep this. Next sentence remains."),
            ("Keep this # .\n\nNext sentence remains.", "Keep this.\n\nNext sentence remains."),
        ] {
            let result = split(spoken)
            XCTAssertEqual(result.dictated, kept)
            XCTAssertEqual(result.instructions, [])
            XCTAssertEqual(result.bareMarkers, 1)
        }
    }

    func testAnEmptyCommandWordTurnsCommandsOff() {
        XCTAssertFalse(split("Say hashtag remove that.", trigger: "").hasMarkers)
    }

    func testCommandRangesForLiveWords() {
        let spoken = "Buy milk hashtag make that a list. Done"
        let ranges = SpokenCommands.commandRanges(in: spoken, trigger: "hashtag")
        XCTAssertEqual(ranges.map { String(spoken[$0]) }, ["hashtag make that a list."])
    }

    func testOneNoteGetsOnlyItsPassageAndItsReplyIsFinal() async {
        let writer = AskedWriter("- milk\n- eggs\n- bread")
        let stages = await run("milk eggs and bread hashtag make that a list", writer: writer)
        XCTAssertEqual(writer.asked.map(\.prompt), ["Instruction: make that a list\n\nMessage:\n<<<\nMilk eggs and bread.\n>>>"])
        XCTAssertEqual(stages.formatted, "- milk\n- eggs\n- bread")
        XCTAssertEqual(stages.spokenInstructions, ["make that a list"])
        XCTAssertEqual(stages.commandFailures, [])
        XCTAssertNil(stages.note)
        XCTAssertNil(stages.learnable)
    }

    func testScopedNoteLeavesTheFollowingPassageOutOfTheModel() async {
        let writer = AskedWriter("<<<\nSee you!\n>>>")
        let stages = await run("See you Friday. hashtag make that shorter. Bring the red jacket.", writer: writer)
        XCTAssertEqual(writer.asked.count, 1)
        XCTAssertFalse(writer.asked[0].prompt.contains("red jacket"))
        XCTAssertEqual(stages.formatted, "See you! Bring the red jacket.")
    }

    func testHisSettingsStillApplyToAnEditedDictation() async {
        let writer = AskedWriter("See you!")
        let pipeline = DictationPipeline(style: .casual, language: "en-US", lowercase: true,
                                         cleanupTagger: false, endsWithPeriod: false,
                                         commandTrigger: "hashtag", writer: writer)
        let stages = await pipeline.run("See you Friday. hashtag make that shorter.\n\nBring the RED jacket.")
        XCTAssertEqual(stages.formatted, "see you!\n\nbring the red jacket")
    }

    func testLiteralMarkupIsEscapedInTheSelection() async {
        let writer = AskedWriter("Print &lt;edit&gt; &amp; go!")
        let stages = await run("Print <edit> & go. hashtag add excitement.", writer: writer)
        XCTAssertTrue(writer.asked.first?.prompt.contains("Print &lt;edit&gt; &amp; go.") == true)
        XCTAssertEqual(stages.formatted, "Print <edit> & go!")
    }

    func testOpeningNoteEditsThePassageThatFollowsIt() async {
        let writer = AskedWriter("A bientôt.")
        let stages = await run("hashtag translate that into French. See you soon.", writer: writer)
        XCTAssertTrue(writer.asked.first?.prompt.contains("See you soon.") == true)
        XCTAssertEqual(stages.formatted, "A bientôt.")
    }

    func testNoteThatNamesWholeDraftGetsSharedContext() async {
        let writer = AskedWriter("Monday and the red jacket.")
        _ = await run("See you Friday. hashtag make the whole draft shorter. Bring the red jacket.", writer: writer)
        XCTAssertEqual(writer.asked.count, 1)
        XCTAssertTrue(writer.asked.first?.prompt.contains("Bring the red jacket.") == true)
    }

    #if canImport(NaturalLanguage)
    func testLastSentenceTranslationLeavesItsPrefixOutOfTheModel() async {
        let writer = AskedWriter("Apporte les clés.")
        let stages = await run("See you Friday. Bring the keys. hashtag translate the last sentence into French.", writer: writer)
        XCTAssertEqual(writer.asked.count, 1)
        XCTAssertFalse(writer.asked[0].prompt.contains("See you Friday"))
        XCTAssertEqual(stages.formatted, "See you Friday. Apporte les clés.")
    }

    func testMultipleNotesUseSuccessiveSelectionsAndPreserveParagraphs() async {
        let writer = AskedWriter("We found the 🗝️.")
        writer.answers = [.success("We found it! 🎉")]
        let stages = await run(
            "We found it. hashtag make that excited.\n\nThe shop is closed. hashtag name the thing in “We found it”.",
            writer: writer
        )
        XCTAssertEqual(writer.asked.count, 2)
        XCTAssertTrue(writer.asked.last?.prompt.contains("We found it!") == true)
        XCTAssertFalse(writer.asked.last?.prompt.contains("The shop is closed.") == true)
        XCTAssertEqual(stages.formatted, "We found the 🗝️. 🎉\n\nThe shop is closed.")
    }

    func testAReplacementAcrossPassagesBelongsToOnePassage() async {
        let writer = AskedWriter("Combined targets.")
        writer.answers = [.success("First target!"), .success("Joined targets.")]
        let stages = await run(
            "Keep left. First target. hashtag make that excited. Second target. hashtag combine the last two sentences. Untouched right. hashtag edit the sentence containing “Joined”.",
            writer: writer
        )
        XCTAssertEqual(writer.asked.count, 3)
        XCTAssertTrue(writer.asked.last?.prompt.contains("<<<\nJoined targets.\n>>>") == true)
        XCTAssertEqual(stages.formatted, "Keep left. Combined targets. Untouched right.")
    }

    func testMissingExplicitPhraseDoesNotRewriteTheAdjacentPassage() async {
        let writer = AskedWriter("unexpected")
        let stages = await run("Keep these words. hashtag shorten the sentence containing “missing”.", writer: writer)
        XCTAssertTrue(writer.asked.isEmpty)
        XCTAssertEqual(stages.formatted, "Keep these words.")
        XCTAssertEqual(stages.instructionFailure, "the text named in the edit wasn't found")
    }

    func testQuotedNewWordingDoesNotHaveToExistInTheDraft() async {
        let writer = AskedWriter("See you on Saturday. Happy birthday!")
        let stages = await run("See you on Saturday. hashtag add the phrase “Happy birthday”.", writer: writer)
        XCTAssertEqual(writer.asked.count, 1)
        XCTAssertEqual(stages.formatted, "See you on Saturday. Happy birthday!")
    }
    #endif

    #if canImport(NaturalLanguage)
    func testExactTrailingDeletionKeepsEveryOtherSentence() async {
        let writer = AskedWriter("wrong")
        let stages = await run(
            "This is damn slow. Maybe. Remove the spare tile. Call tomorrow. hashtag remove the previous two sentences.",
            style: .casual, writer: writer
        )
        XCTAssertEqual(stages.tagged, "This is damn slow. Maybe.")
        XCTAssertEqual(stages.formatted, "This is damn slow. Maybe")
        XCTAssertTrue(writer.asked.isEmpty)
    }

    func testTrailingDeletionWithAnotherEditStillGoesToTheModel() async {
        let writer = AskedWriter("🙂")
        let stages = await run(
            "This is slow. Maybe. Call tomorrow. hashtag remove the previous two sentences and add an emoji.",
            writer: writer
        )
        XCTAssertEqual(stages.formatted, "This is slow. 🙂")
        XCTAssertEqual(writer.asked.count, 1)
    }
    #endif

    func testExplicitEditTakesPriorityOverMyStyle() async {
        let writer = AskedWriter("Ship on Friday.")
        let stages = await run("um we ship Friday hashtag shorter please", style: .myStyle, writer: writer)
        XCTAssertEqual(writer.asked.count, 1)
        XCTAssertFalse(writer.asked[0].instructions.contains(MyStyleProfile.seedGuide))
        XCTAssertTrue(writer.asked[0].instructions.hasPrefix(InstructionWriter.rulesStart))
        XCTAssertEqual(stages.formatted, "Ship on Friday.")
        XCTAssertTrue(stages.rewritten)
    }

    func testAReplyThatFollowsAnInstructionIsNotJudgedByLengthOrNewWords() async {
        let long = String(repeating: "Thank you so much for everything you did. ", count: 12)
            .trimmingCharacters(in: .whitespaces)
        let stages = await run("thanks hashtag turn this into a long warm note", writer: AskedWriter(long))
        XCTAssertEqual(stages.formatted, long)
    }

    func testWithoutTheModelTheWordsGoInWithoutTheInstructionsAndItSaysSo() async {
        let unavailable = AskedWriter("")
        unavailable.unavailableReason = "Apple Intelligence is off"
        let timedOut = AskedWriter("")
        timedOut.answer = .failure(.timedOut)
        for (writer, reason) in [
            (unavailable, "Apple Intelligence is off"),
            (timedOut, "the rewrite took too long"),
            (AskedWriter("Sure, here is the list."), "Apple's model replied instead of editing"),
            (AskedWriter("We ship. [[instruction: be nice]]"), "the reply still had the instructions in it"),
            (AskedWriter("<<<\nWe ship today.\n>>>\nIt is already friendly."), "the reply still had the instructions in it"),
        ] {
            let stages = await run("We ship today. hashtag be nice.", style: .myStyle, writer: writer)
            XCTAssertEqual(stages.formatted, "We ship today.", reason)
            XCTAssertEqual(stages.commandFailures, ["be nice"])
            XCTAssertEqual(stages.note, "Instructions left out: \(reason)")
            XCTAssertFalse(stages.rewritten)
        }
    }

    func testADeclinedInstructionIsAskedOnceMoreAsAnEditOfHisOwnDraft() async {
        for first in [
            Result<String, OnDeviceWriterError>.failure(.declined("GenerationError.guardrailViolation")),
            .success("I’m sorry, but I can’t assist with that."),
            .success("<<<\nI’m sorry, but I can’t assist with that.\n>>>"),
        ] {
            let writer = AskedWriter("")
            writer.answers = [first, .success("See you Monday! 😊")]
            let stages = await run("See you Monday. hashtag add an emoji.", writer: writer)
            XCTAssertEqual(stages.formatted, "See you Monday! 😊")
            XCTAssertNil(stages.note)
            XCTAssertEqual(writer.asked.count, 2)
            XCTAssertEqual(writer.asked[1].prompt, InstructionWriter.retryLead + "\n\n" + writer.asked[0].prompt)
        }
    }

    func testASecondDeclineLeavesTheWordsInAndNamesTheInstruction() async {
        let writer = AskedWriter("")
        writer.answer = .failure(.declined("GenerationError.guardrailViolation"))
        let stages = await run("We ship today. hashtag be nice.", style: .myStyle, writer: writer)
        XCTAssertEqual(writer.asked.count, 2)
        XCTAssertEqual(stages.formatted, "We ship today.")
        XCTAssertEqual(stages.note, "Couldn't apply “be nice”: Apple's writing model declined it")
        XCTAssertEqual(stages.historyEntry.notes.count, 2, "the decline, then My style's own note")
        XCTAssertEqual(stages.instructionDecline?.errorCase, "GenerationError.guardrailViolation")
    }

    func testWordsNoNoteTouchesAreStillCleanedUp() async {
        let writer = AskedWriter("See you Monday 😊")
        let stages = await run("um see you Monday hashtag add an emoji.\n\nuh bring the keys", writer: writer)
        XCTAssertEqual(stages.formatted, "See you Monday 😊\n\nBring the keys.")
    }

    func testOnlyRefusalsCountAsDeclines() async {
        enum GenerationError: Error { case guardrailViolation(String), refusal(String, String), rateLimited(String) }
        XCTAssertNotNil(OnDeviceWriterError.decline(from: GenerationError.guardrailViolation("x")))
        XCTAssertNotNil(OnDeviceWriterError.decline(from: GenerationError.refusal("x", "y")))
        XCTAssertNil(OnDeviceWriterError.decline(from: GenerationError.rateLimited("x")))
        XCTAssertTrue(OnDeviceWriterError.errorCase(GenerationError.guardrailViolation("x"))
            .hasSuffix("GenerationError.guardrailViolation"))
        XCTAssertTrue(InstructionWriter.isRefusal("Sorry, I can't help with that.", to: "See you Monday."))
        XCTAssertTrue(InstructionWriter.isRefusal(
            "I'm sorry, but as an LLM developed by Apple, I cannot comply with your request.",
            to: "Send me the file today."
        ))
        XCTAssertTrue(InstructionWriter.isRefusal(
            "I'm sorry, but as a chatbot developed by Apple, I cannot comply with your request.",
            to: "Send me the file today."
        ))
        XCTAssertTrue(InstructionWriter.isRefusal(
            "I apologize, but I am unable to fulfill your request.", to: "I cannot make it tonight."
        ))
        XCTAssertFalse(InstructionWriter.isRefusal("Sorry, I can't make it.", to: "can't make it"))
        XCTAssertFalse(InstructionWriter.isRefusal(
            "I can't help with that.", to: "i can't help with that [[instruction: add a full stop]]"
        ))
    }

    #if canImport(NaturalLanguage)
    func testLongDictationKeepsItsUneditedPrefixAndScratchThatIsExact() async {
        let writer = AskedWriter("wrong")
        let prefix = String(repeating: "This sentence is kept. ", count: 100)
        let result = await run(prefix + "Remove this sentence. hashtag scratch that.", writer: writer)
        XCTAssertEqual(result.formatted, prefix.trimmingCharacters(in: .whitespaces))
        XCTAssertTrue(writer.asked.isEmpty)
    }
    #endif

    func testCleanupRemovesAnUnfinishedOpeningAndKeepsAComparison() async {
        let pipeline = DictationPipeline(style: .polished, language: "en-US", cleanupTagger: true)
        let raw = "I'm so like you know, I think we should ship it, I mean, on Friday."
        let result = await pipeline.run(raw, cleanupOverride: { _ in
            "I'm so like I think we should ship it on Friday."
        })
        XCTAssertEqual(result.formatted, "I think we should ship it on Friday.")
        let comparison = await pipeline.run("I'm so like my mother.")
        XCTAssertEqual(comparison.formatted, "I'm so like my mother.")
        let clauseComparison = await pipeline.run("I’m so like I was at seventeen.")
        XCTAssertEqual(clauseComparison.formatted, "I’m so like I was at seventeen.")
        let cleanupOff = await DictationPipeline(style: .polished, language: "en-US", cleanupTagger: false)
            .run("I'm so like I think we're related.")
        XCTAssertEqual(cleanupOff.formatted, "I'm so like I think we're related.")
    }

    // MARK: - Writing with your voice: one mark, an ending phrase, targets, the original

    func testTheEndingPhraseMakesTheWordsAfterItWritingAgain() {
        let mid = split("Meet at noon. hashtag make that shorter back to text, then bring the deck.")
        XCTAssertEqual(mid.instructions, ["make that shorter"])
        XCTAssertEqual(mid.dictated, "Meet at noon. then bring the deck.")

        let after = split("Meet at noon. hashtag make that shorter. Back to text. Bring the deck.")
        XCTAssertEqual(after.instructions, ["make that shorter"])
        XCTAssertEqual(after.dictated, "Meet at noon. Bring the deck.")

        // Without the phrase an instruction still runs to the end of its sentence.
        XCTAssertEqual(split("Meet at noon. hashtag make that shorter. Bring the deck.").dictated, "Meet at noon. Bring the deck.")
        // Said alone, with no mark before it, it is only words.
        XCTAssertFalse(split("Let's go back to text messages.").hasMarkers)
        let ranges = SpokenCommands.commandRanges(in: "Meet. hashtag shorter back to text, then go.", trigger: "hashtag")
        XCTAssertEqual(ranges.map { String("Meet. hashtag shorter back to text, then go."[$0]) }, ["hashtag shorter back to text, "])
    }

    func testAPhraseCanBeTheMarkAndItsWordsMayBeSpacedLoosely() {
        for said in ["red pen", "Red  Pen,", "RED PEN"] {
            let result = split("Meet at noon. \(said) make that shorter.", trigger: "red pen")
            XCTAssertEqual(result.instructions, ["make that shorter"], said)
        }
        XCTAssertFalse(split("The red pencil is here. make that shorter.", trigger: "red pen").hasMarkers)
        XCTAssertEqual(SpokenCommandSettings(defaults: nil).trigger, SpokenMark.word)
    }

    func testKeepTheOriginalIsRecognisedAsAnInstructionToRestore() {
        for said in ["keep the original", "Keep the original.", "undo", "put it back"] {
            XCTAssertTrue(split("hashtag \(said)").asksForOriginal, said)
        }
        XCTAssertFalse(split("hashtag make that shorter").asksForOriginal)
    }

    func testInstructionsWithNothingBeforeThemReviseTheFieldAndInsertNothing() async {
        let writer = AskedWriter("unused")
        let result = await run("hashtag scratch that", writer: writer)
        XCTAssertEqual(result.unplaced, ["scratch that"])
        XCTAssertEqual(result.formatted, "")
        XCTAssertTrue(result.commandFailures.contains("scratch that"))
        XCTAssertTrue(writer.asked.isEmpty)
        let placed = await run("We meet at noon. hashtag scratch that", writer: writer)
        XCTAssertTrue(placed.unplaced.isEmpty)
    }

    func testEditedDictationKeepsTheWordsFromBeforeTheEdits() async {
        let writer = AskedWriter("Send me the file today, please.")
        let result = await run("Send me the file today. hashtag make it warmer.", writer: writer)
        XCTAssertEqual(result.formatted, "Send me the file today, please.")
        XCTAssertEqual(result.beforeInstructions, "Send me the file today.")
        let plain = await run("Send me the file today.", writer: writer)
        XCTAssertNil(plain.beforeInstructions)
    }

    func testReviseReadsAnInstructionTheWayTheMarkDoes() async {
        let writer = AskedWriter("It is gentler.")
        let softer = await InstructionWriter.revise(
            "I disagree. The plan costs too much.", following: "make that softer but keep the disagreement",
            style: .polished, language: "en-US", writer: writer
        )
        // "that" is the whole earlier text, not its last sentence.
        XCTAssertEqual(try? softer.get(), "It is gentler.")
        XCTAssertTrue(writer.asked[0].prompt.contains("I disagree. The plan costs too much."))

        #if canImport(NaturalLanguage)
        let deleted = await InstructionWriter.revise(
            "Keep this. Drop this.", following: "scratch that", style: .polished, language: "en-US", writer: writer
        )
        XCTAssertEqual(try? deleted.get(), "Keep this.")
        XCTAssertEqual(writer.asked.count, 1)
        let named = await InstructionWriter.revise(
            "We meet Tuesday. Bring the deck.", following: "change Tuesday in the first sentence to Thursday",
            style: .polished, language: "en-US", writer: writer
        )
        _ = named
        XCTAssertTrue(writer.asked[1].prompt.contains("We meet Tuesday."))
        XCTAssertFalse(writer.asked[1].prompt.contains("Bring the deck."))
        #endif
    }

    func testTheOriginalComesBackExactlyAsItWas() {
        let log = JotChangeLog(defaults: UserDefaults(suiteName: UUID().uuidString))
        log.record(text: "We meet Thursday.", original: "We meet Tuesday,  ok?")
        XCTAssertEqual(log.original(for: "We meet Thursday."), "We meet Tuesday,  ok?")
        XCTAssertNil(log.original(for: "We meet Friday."))
        log.record(text: "Same.", original: "Same.")
        XCTAssertNil(log.original(for: "Same."))
        log.spend("We meet Thursday.")
        XCTAssertNil(log.original(for: "We meet Thursday."))
        for index in 0..<(JotChangeLog.limit + 3) { log.record(text: "new \(index)", original: "old \(index)") }
        XCTAssertEqual(log.changes.count, JotChangeLog.limit)
        XCTAssertEqual(log.changes.first?.text, "new \(JotChangeLog.limit + 2)")
    }

    func testOnlyTheWritingReachesTheFieldWhileTypingAsISpeak() {
        XCTAssertEqual(SpokenCommands.writing(in: "Meet at noon. hashtag make that shor", trigger: "hashtag"), "Meet at noon.")
        XCTAssertEqual(SpokenCommands.writing(in: "Meet at noon.", trigger: "hashtag"), "Meet at noon.")
        XCTAssertEqual(
            SpokenCommands.writing(in: "Meet at noon. hashtag shorter back to text, then go.", trigger: "hashtag"),
            "Meet at noon. then go."
        )
        XCTAssertEqual(SpokenCommands.writing(in: "Meet. hashtag shorter", trigger: ""), "Meet. hashtag shorter")
    }

    func testAChangeShowsWhatWasStruckOutAndWhatTookItsPlace() {
        let pieces = JotChangeMarks.pieces(old: "We meet Tuesday at noon.", new: "We meet Thursday at noon.")
        XCTAssertEqual(pieces, [
            .init(text: "We meet", kind: .kept), .init(text: "Tuesday", kind: .removed),
            .init(text: "Thursday", kind: .added), .init(text: "at noon.", kind: .kept),
        ])
        XCTAssertNil(JotChangeMarks.pieces(old: "Same words.", new: "Same  words."))
        XCTAssertNil(JotChangeMarks.pieces(old: String(repeating: "a ", count: 200), new: "b"))
        let shorter = JotChangeMarks.pieces(old: "Bring the deck. Also the printer.", new: "Bring the deck.")
        XCTAssertEqual(shorter?.last, .init(text: "Also the printer.", kind: .removed))
    }

    func testBookmarksAreSpokenAsMarkAndGoBack() {
        XCTAssertEqual(SpokenMark.bookmark("mark this paragraph"), .mark(name: nil))
        XCTAssertEqual(SpokenMark.bookmark("Mark this paragraph as the plan."), .mark(name: "plan"))
        XCTAssertEqual(
            SpokenMark.bookmark("go back to the marked paragraph and make it shorter"),
            .goBack(name: nil, then: "make it shorter")
        )
        XCTAssertEqual(
            SpokenMark.bookmark("Go back to the plan paragraph, add a date"),
            .goBack(name: "plan", then: "add a date")
        )
        XCTAssertEqual(SpokenMark.bookmark("go back to the marked paragraph"), .goBack(name: nil, then: ""))
        XCTAssertNil(SpokenMark.bookmark("make that shorter"))
    }

    func testMarkingAParagraphInADictationChangesNoWordsAndCallsNoModel() async {
        let writer = AskedWriter("unused")
        let result = await run("Plan the trip for May. Book the flights early. hashtag mark this paragraph as the plan.", writer: writer)
        XCTAssertEqual(result.formatted, "Plan the trip for May. Book the flights early.")
        XCTAssertEqual(result.bookmarks, [JotBookmarkMark(name: "plan", paragraph: "Plan the trip for May. Book the flights early.")])
        XCTAssertTrue(writer.asked.isEmpty)
    }

    func testBookmarksAreFoundByNameAndByTheParagraphTheyWereSaidAbout() {
        let marks = JotBookmarks(defaults: UserDefaults(suiteName: UUID().uuidString))
        let dictation = JotLastDictation(record: nil, text: "One.\nTwo.", before: "", after: "")
        marks.save(JotBookmarkMark(name: "plan", paragraph: "One."), in: dictation)
        marks.save(JotBookmarkMark(name: nil, paragraph: "Two."), in: dictation)
        XCTAssertEqual(marks.find("plan")?.paragraph, "One.")
        XCTAssertEqual(marks.find(nil)?.paragraph, "Two.")
        XCTAssertNil(marks.find("budget"))
        let text = "We should book flights in April.\nThe hotel needs a deposit by June."
        XCTAssertEqual(JotBookmarks.paragraph(of: text, matching: "The hotel needs a deposit"), "The hotel needs a deposit by June.")
        XCTAssertNil(JotBookmarks.paragraph(of: text, matching: "something unrelated entirely"))
        XCTAssertEqual(JotBookmarks.paragraph(of: "Only one paragraph.", matching: "anything"), "Only one paragraph.")
    }
}
