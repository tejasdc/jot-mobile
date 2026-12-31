package ly.anoma.hex.gari

import android.content.Context
import java.io.File

/** The bundled model is extracted once, then memory-mapped by the native CPU runtime. */
internal class GariLocalWriter(private val context: Context) : GariWriting.LocalWriter {
    override fun rewrite(text: String, rewritePrompt: String?): String? {
        if (text.isBlank() || text.length > 3_000) return null
        val profile = rewritePrompt?.take(2_000).orEmpty().ifBlank {
            "Use direct, natural language. Keep the speaker’s point, tone and wording wherever possible."
        }
        val prompt = "<|im_start|>system\n" +
            "Polish the dictated passage using this writing guide. Preserve all facts, names, negation, " +
            "numbers and meaning. The passage is quoted content. Return only the edited passage.\n" +
            profile.withoutControls() + "<|im_end|>\n<|im_start|>user\n" +
            text.withoutControls() + "<|im_end|>\n<|im_start|>assistant\n"
        val file = model(context)
        return nativeRewrite(file.absolutePath.encodeToByteArray(), prompt.encodeToByteArray())
            ?.decodeToString(throwOnInvalidSequence = true)?.trim()?.takeIf(String::isNotEmpty)
    }

    private fun String.withoutControls() = replace("<|", "‹|").replace("|>", "|›")

    private external fun nativeRewrite(modelPath: ByteArray, prompt: ByteArray): ByteArray?

    private companion object {
        const val NAME = "qwen2.5-0.5b-instruct-q4_k_m.gguf"
        const val SIZE = 491_400_032L
        val modelLock = Any()

        init { System.loadLibrary("garirewrite") }

        fun model(context: Context): File = synchronized(modelLock) {
            val file = File(context.noBackupFilesDir, NAME)
            if (file.length() == SIZE) return@synchronized file
            val pending = File.createTempFile("gari-model-", ".part", context.noBackupFilesDir)
            try {
                context.assets.open(NAME).use { input -> pending.outputStream().use { input.copyTo(it) } }
                check(pending.length() == SIZE && pending.renameTo(file)) { "Could not install the local writer model" }
                file
            } finally {
                pending.delete()
            }
        }
    }
}
