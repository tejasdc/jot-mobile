package ly.anoma.hex.gari

import java.util.Locale

/** Parses the spoken edit boundary before punctuation and filler cleanup run. */
internal object GariWriting {
    enum class Style { POLISHED, MY_STYLE }

    data class Result(
        val formattedProse: String,
        val editedText: String,
        val warning: String? = null,
        val instructionOnly: Boolean = false,
        val changed: Boolean = false,
    )

    fun interface LocalWriter {
        fun rewrite(text: String, rewritePrompt: String?): String?
    }

    private val marker = Regex(
        """(?iu)(?<![\p{L}\p{N}_])(?:hashtag|hash[ -]?tag)(?![\p{L}\p{N}_])|(?<!\S)#(?=\s)"""
    )
    private val resume = Regex("""(?iu)\bback\s+to\s+text\b""")
    private val replace = Regex("""(?iu)^replace (.+?) with (.+)$""")
    private val undo = setOf("undo", "undo that", "keep the original", "keep original", "put it back")
    private val protected = Regex("""\b(?iu:no|not|never|cannot|won['’]t|don['’]t|must|\d[\d.,:/-]*)\b""")
    private val modelEdit = Regex("""(?iu)^(?:make (?:it|that|this) (?:softer|clearer|shorter|warmer|more (?:formal|casual))|fix (?:the )?grammar)$""")
    private const val unsupported = "Couldn’t apply the spoken edit."
    private const val unavailable = "My style unavailable. Used Polished."

    fun hasInstruction(text: String) = marker.containsMatchIn(text)

    fun process(
        transcript: String,
        style: Style = Style.POLISHED,
        rewritePrompt: String? = null,
        formatProse: (String) -> String,
        writer: LocalWriter? = null,
        selectedText: String? = null,
    ): Result {
        val parts = parse(transcript)
        val formatted = formatProse(parts.filterIsInstance<Part.Prose>().joinToString(" ") { it.text })
        val instructionOnly = formatted.isBlank() && parts.any { it is Part.Edit }
        val original = if (instructionOnly) selectedText.orEmpty() else formatted
        if (instructionOnly && original.isBlank()) return Result(formatted, "", "Select text to edit.", true)

        var warning: String? = null
        var output = ""
        var proseSoFar = ""
        for (part in parts) {
            when (part) {
                is Part.Prose -> {
                    val text = formatProse(part.text)
                    output = join(output, text)
                    proseSoFar = join(proseSoFar, text)
                }
                is Part.Edit -> {
                    val target = if (instructionOnly && output.isEmpty()) original else output
                    output = if (part.text.lowercase(Locale.ROOT) in undo) {
                        if (instructionOnly) original else proseSoFar
                    } else {
                        apply(part.text, target)
                            ?: rewriteEdit(part.text, target, writer)
                            ?: return Result(formatted, original, unsupported, instructionOnly)
                    }
                }
            }
        }
        if (parts.none { it is Part.Edit }) output = formatted

        if (style == Style.MY_STYLE && !instructionOnly && parts.none { it is Part.Edit } && output.isNotBlank()) {
            val rewritten = runCatching { writer?.rewrite(output, rewritePrompt)?.trim() }.getOrNull()
            if (rewritten.isNullOrBlank() || !safeRewrite(output, rewritten)) warning = unavailable else output = rewritten
        }
        return Result(formatted, output, warning, instructionOnly, output != original && parts.any { it is Part.Edit })
    }

    private sealed interface Part {
        data class Prose(val text: String) : Part
        data class Edit(val text: String) : Part
    }

    private fun parse(text: String): List<Part> = buildList {
        var offset = 0
        while (offset < text.length) {
            val mark = marker.find(text, offset)
            val prose = text.substring(offset, mark?.range?.first ?: text.length).trim()
            if (prose.isNotEmpty()) add(Part.Prose(prose))
            if (mark == null) break
            val start = mark.range.last + 1
            val next = marker.find(text, start)
            val boundary = resume.find(text, start)?.takeIf { it.range.first < (next?.range?.first ?: text.length) }
            val end = boundary?.range?.first ?: next?.range?.first ?: text.length
            val instruction = text.substring(start, end).trim { it.isWhitespace() || it in ".,:;!?" }
            if (instruction.isNotEmpty()) add(Part.Edit(instruction))
            offset = boundary?.range?.last?.plus(1)?.let { after ->
                var proseStart = after
                while (proseStart < text.length && (text[proseStart].isWhitespace() || text[proseStart] in ".,:;!?")) proseStart++
                proseStart
            } ?: end
        }
    }

    private fun join(a: String, b: String) = if (a.isEmpty() || b.isEmpty()) a + b else "$a $b"

    private fun apply(instruction: String, text: String): String? {
        if (text.isBlank()) return null
        return when (instruction.lowercase(Locale.ROOT)) {
            "delete the last sentence", "remove the last sentence" -> deleteLastSentence(text)
            "add a period", "put a period at the end" -> text.trimEnd().trimEnd('.', '!', '?') + "."
            "add a question mark", "put a question mark at the end" -> text.trimEnd().trimEnd('.', '!', '?') + "?"
            "make it uppercase", "make it upper case", "uppercase that" -> text.uppercase(Locale.ROOT)
            "make it lowercase", "make it lower case", "lowercase that" -> text.lowercase(Locale.ROOT)
            else -> replaceExact(instruction, text)
        }
    }

    private fun deleteLastSentence(text: String): String {
        val sentences = java.text.BreakIterator.getSentenceInstance(Locale.ENGLISH).apply { setText(text) }
        sentences.last()
        val previous = sentences.previous()
        return if (previous <= 0) "" else text.substring(0, previous).trimEnd()
    }

    private fun replaceExact(instruction: String, text: String): String? {
        val match = replace.matchEntire(instruction) ?: return null
        val old = match.groupValues[1].trim().trim('"', '“', '”', '‘', '’').trim()
        val new = match.groupValues[2].trim().trim('"', '“', '”', '‘', '’').trim()
        if (old.isEmpty() || new.isEmpty()) return null
        val target = Regex("""(?iu)(?<![\p{L}\p{N}_])${Regex.escape(old)}(?![\p{L}\p{N}_])""")
            .findAll(text).take(2).toList().singleOrNull() ?: return null
        return text.replaceRange(target.range, new)
    }

    private fun safeRewrite(original: String, rewritten: String): Boolean {
        if (rewritten.length !in (original.length / 2)..(original.length * 2 + 20)) return false
        if (marker.containsMatchIn(rewritten) || rewritten.any { it.isISOControl() && it !in "\n\t" }) return false
        fun terms(value: String) = protected.findAll(value).map { it.value.lowercase(Locale.ROOT) }.toList()
        return terms(original) == terms(rewritten)
    }

    private fun rewriteEdit(instruction: String, text: String, writer: LocalWriter?): String? {
        if (text.isBlank() || !modelEdit.matches(instruction)) return null
        val output = runCatching { writer?.rewrite(text, "Apply this instruction: $instruction.")?.trim() }.getOrNull()
        return output?.takeIf { it.isNotBlank() && safeRewrite(text, it) }
    }
}
