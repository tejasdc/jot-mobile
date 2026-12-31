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
}
