package ly.anoma.hex.gari

import android.view.inputmethod.ExtractedTextRequest
import android.view.inputmethod.InputConnection

/** A bounded snapshot of the exact selected occurrence, including the complete editor state around it. */
internal class GariTarget private constructor(
    private val snapshot: Snapshot,
    private val start: Int,
    private val end: Int,
) {
    val text: String get() = snapshot.content.substring(start, end)
    fun matches(connection: InputConnection) = Snapshot.read(connection) == snapshot

    data class Applied(val undo: GariTarget?)

    fun replace(connection: InputConnection, replacement: String): Applied? {
        connection.beginBatchEdit()
        val accepted = try {
            if (!matches(connection) || !connection.setSelection(snapshot.offset + start, snapshot.offset + end)) {
                return null
            }
            // A batch groups editor notifications. The app can still change its own text
            // while Android delivers the selection request, so check the selected occurrence again.
            val selected = Snapshot.read(connection)
            if (selected == null || selected.offset != snapshot.offset || selected.content != snapshot.content ||
                selected.selectionStart != start || selected.selectionEnd != end ||
                (start != end && connection.getSelectedText(0)?.toString() != text)) return null
            connection.commitText(replacement, 1)
        } finally {
            connection.endBatchEdit()
        }
        if (!accepted) return null
        val expected = snapshot.content.replaceRange(start, end, replacement)
        val current = Snapshot.read(connection)
        val after = current?.takeIf { it.offset == snapshot.offset && it.content == expected }
        return Applied(after?.let { GariTarget(it, start, start + replacement.length) })
    }

    private data class Snapshot(val offset: Int, val content: String, val selectionStart: Int, val selectionEnd: Int) {
        companion object {
            fun read(connection: InputConnection): Snapshot? {
                val data = connection.getExtractedText(ExtractedTextRequest().apply { hintMaxChars = 8192 }, 0)
                    ?: return null
                val content = data.text?.toString()?.takeIf { it.length <= 8192 } ?: return null
                if (data.startOffset < 0 || data.partialStartOffset >= 0 ||
                    data.selectionStart !in 0..content.length || data.selectionEnd !in 0..content.length) return null
                return Snapshot(data.startOffset, content, data.selectionStart, data.selectionEnd)
            }
        }
    }

    companion object {
        fun selection(connection: InputConnection): GariTarget? {
            val snapshot = Snapshot.read(connection) ?: return null
            val start = minOf(snapshot.selectionStart, snapshot.selectionEnd)
            val end = maxOf(snapshot.selectionStart, snapshot.selectionEnd)
            if (start == end) return null
            val target = GariTarget(snapshot, start, end)
            return target.takeIf { connection.getSelectedText(0)?.toString() == it.text }
        }

        /** The editor must still contain the exact recorded insertion at the cursor. */
        fun insertion(connection: InputConnection, inserted: String): GariTarget? {
            val snapshot = Snapshot.read(connection) ?: return null
            val end = snapshot.selectionEnd
            val start = end - inserted.length
            if (snapshot.selectionStart != end || start < 0 || inserted.isBlank()) return null
            return GariTarget(snapshot, start, end).takeIf { it.text == inserted }
        }
    }
}
