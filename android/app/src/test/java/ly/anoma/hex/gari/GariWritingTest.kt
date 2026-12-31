package ly.anoma.hex.gari

import org.junit.Assert.*
import org.junit.Test

class GariWritingTest {
    private fun dictate(text: String, selected: String? = null) =
        GariWriting.process(text, formatProse = { it }, selectedText = selected)

    @Test fun editsAndResumesWithoutWritingTheInstructions() {
        val result = dictate("Meet me Tuesday. Hashtag replace Tuesday with Thursday. Back to text. Bring the agenda.")
        assertEquals("Meet me Thursday. Bring the agenda.", result.editedText)
        assertTrue(result.changed)
    }

    @Test fun aLaterFailureKeepsTheOriginalAndOmitsBothInstructions() {
        val result = dictate("Meet me Tuesday. Hashtag replace Tuesday with Thursday. Hashtag add a poem.")
        assertEquals("Meet me Tuesday.", result.editedText)
        assertNotNull(result.warning)
    }

    @Test fun aLeadingCommandUsesOnlyItsBoundTarget() {
        val result = dictate("Hashtag replace Tuesday with Thursday.", "Meet me Tuesday.")
        assertEquals("Meet me Thursday.", result.editedText)
        assertTrue(result.instructionOnly)
        val noTarget = dictate("Hashtag replace Tuesday with Thursday.")
        assertEquals("", noTarget.editedText)
        assertNotNull(noTarget.warning)
    }

    @Test fun modelMayUseTheSharedProfileWithoutChangingCommitments() {
        val styled = GariWriting.process(
            "I will not be there at 5.", GariWriting.Style.MY_STYLE, "Use contractions.", { it },
            { _, prompt ->
                assertEquals("Use contractions.", prompt)
                "I will be there at 6."
            },
        )
        assertEquals("I will not be there at 5.", styled.editedText)
        assertNotNull(styled.warning)
    }

    @Test fun aCommandEndsAtItsSentenceAndKeepsLaterProse() {
        val result = dictate("Meet at noon. Hashtag make it uppercase. Bring the deck.")
        assertEquals("MEET AT NOON. Bring the deck.", result.editedText)
    }

    @Test fun packedCommandsAndStandaloneUndoAreNeverInserted() {
        val packed = GariWriting.process("One. #MakeItShorter.", formatProse = { it },
            writer = { text, _ -> if (text == "One.") "One" else null })
        assertEquals("One", packed.editedText)
        val undo = dictate("Hashtag keep the original.")
        assertTrue(undo.instructionOnly)
        assertTrue(undo.undoPrevious)
        assertEquals("", undo.editedText)
    }

    @Test fun aLeadingCommandWithLaterProseCannotBecomeAnInsertion() {
        val mixed = dictate("Hashtag make it uppercase. Back to text. Bring the deck.", "Meet at noon.")
        assertTrue(mixed.instructionOnly)
        assertEquals("", mixed.editedText)
        assertNotNull(mixed.warning)
    }

    @Test fun punctuationAfterTheSpokenMarkerDoesNotTurnACommandIntoProse() {
        val result = dictate("Hashtag. Make it uppercase.", "Meet at noon.")
        assertTrue(result.instructionOnly)
        assertEquals("MEET AT NOON.", result.editedText)
        for (punctuation in listOf(".", "…", "!", "?")) {
            val draft = dictate("Meet at noon. Hashtag${punctuation} Make it uppercase.")
            assertEquals("MEET AT NOON.", draft.editedText)
            assertNull(draft.warning)
        }
    }

    @Test fun wordsPackedAfterACommandAreBoundedAsProse() {
        val unsafe = dictate("#ReplaceTuesdayWithThursdayI'mStayingHome.", "Tuesday")
        assertTrue(unsafe.instructionOnly)
        assertEquals("", unsafe.editedText)
        assertNotNull(unsafe.warning)
        val drafted = dictate("I leave Tuesday. #ReplaceTuesdayWithThursdayI'mStayingHome.")
        assertEquals("I leave Thursday. I'm staying home.", drafted.editedText)
        for (transcript in listOf("#ReplaceTuesdayWithThursdayIAmStayingHome.",
            "#ReplaceTuesdayWithThursdayI'm staying home.", "#ReplaceTuesdayWithThursdayBlueBanner.")) {
            val result = dictate(transcript, "Tuesday")
            assertTrue(result.instructionOnly)
            assertFalse(result.changed)
            assertNotNull(result.warning)
        }
    }

    @Test fun twoCommandsCanEditTheSameDraftInOneBreath() {
        val result = dictate("Meet me Tuesday at noon. Hashtag replace Tuesday with Thursday. Hashtag replace noon with one.")
        assertEquals("Meet me Thursday at one.", result.editedText)
        assertNull(result.warning)
    }

    @Test fun bothApostropheFormsProtectNegativeContractions() {
        for (original in listOf("I can't attend.", "I can’t attend.")) {
            val result = GariWriting.process(original, GariWriting.Style.MY_STYLE,
                formatProse = { it }, writer = { _, _ -> "I can attend." })
            assertEquals(original, result.editedText)
            assertNotNull(result.warning)
        }
    }

    @Test fun negativeDoubleContractionsCannotBecomePositive() {
        for (original in listOf("I shouldn't've agreed.", "I shouldn’t’ve agreed.")) {
            val result = GariWriting.process(original, GariWriting.Style.MY_STYLE,
                formatProse = { it }, writer = { _, _ -> "I should’ve agreed." })
            assertEquals(original, result.editedText)
            assertNotNull(result.warning)
        }
    }
}
