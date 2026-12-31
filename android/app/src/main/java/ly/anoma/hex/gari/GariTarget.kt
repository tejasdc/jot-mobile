package ly.anoma.hex.gari

import android.os.Build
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

    sealed interface Edit {
        data object Stale : Edit
        data object Unconfirmed : Edit
        data class Applied(val undo: GariTarget) : Edit
    }

    data class Insertion(val target: GariTarget, val replaced: String)

    fun replace(connection: InputConnection, replacement: String): Edit {
        connection.beginBatchEdit()
        try {
            if (!matches(connection)) return Edit.Stale
            val absoluteStart = snapshot.offset + start
            val absoluteEnd = snapshot.offset + end
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                connection.replaceText(absoluteStart, absoluteEnd, replacement, 1, null)
            } else {
                // In the older API commitText can replace a composing span before the selection.
                if (!connection.finishComposingText() || !matches(connection) ||
                    !connection.setSelection(absoluteStart, absoluteEnd)) return Edit.Stale
                val selected = Snapshot.read(connection)
                if (selected == null || selected.offset != snapshot.offset || selected.content != snapshot.content ||
                    selected.selectionStart != start || selected.selectionEnd != end ||
                    (start != end && connection.getSelectedText(0)?.toString() != text)) return Edit.Stale
                connection.commitText(replacement, 1)
            }
        } finally {
            connection.endBatchEdit()
        }
        val expected = snapshot.content.replaceRange(start, end, replacement)
        val current = Snapshot.read(connection)
        val after = current?.takeIf { it.offset == snapshot.offset && it.content == expected }
        return if (after == null) Edit.Unconfirmed else Edit.Applied(GariTarget(after, start, start + replacement.length))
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
        fun cursor(connection: InputConnection): GariTarget? {
            val snapshot = Snapshot.read(connection) ?: return null
            val caret = snapshot.selectionStart
            return GariTarget(snapshot, caret, caret).takeIf { caret == snapshot.selectionEnd }
        }

        fun selection(connection: InputConnection): GariTarget? {
            val snapshot = Snapshot.read(connection) ?: return null
            val start = minOf(snapshot.selectionStart, snapshot.selectionEnd)
            val end = maxOf(snapshot.selectionStart, snapshot.selectionEnd)
            if (start == end) return null
            val target = GariTarget(snapshot, start, end)
            return target.takeIf { connection.getSelectedText(0)?.toString() == it.text }
        }

        /** Ordinary typing still works in editors that cannot provide a full snapshot.
         * Only a confirmed change can become an edit target or be undone. */
        fun commitInsertion(connection: InputConnection, text: String, expected: GariTarget?): Insertion? {
            val before = expected ?: run {
                val snapshot = Snapshot.read(connection)
                if (snapshot == null) {
                    connection.commitText(text, 1)
                    return null
                }
                val start = minOf(snapshot.selectionStart, snapshot.selectionEnd)
                val end = maxOf(snapshot.selectionStart, snapshot.selectionEnd)
                GariTarget(snapshot, start, end)
            }
            val result = before.replace(connection, text) as? Edit.Applied ?: return null
            if (before.text == text) return null
            return Insertion(result.undo, before.text)
        }
    }
}
