package ly.anoma.hex.gari

import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyStore
import java.util.Locale
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Values from the private thnkr.ing vocabulary snapshot. Entries are spelling hints only.
 * Corrections have their own replay-governed authority and must never be inferred from entries. */
internal data class GariVocabularyEntry(val term: String, val heard: List<String>)
internal data class GariVocabularyCorrection(val term: String, val heard: List<String>, val skipWhenFollowedBy: List<String>)
internal data class GariSpeechWord(val term: String, val heard: List<String>)
internal data class GariVocabularySnapshot(
    val etag: String,
    val entries: List<GariVocabularyEntry>,
    val corrections: List<GariVocabularyCorrection>,
    val speechList: List<GariSpeechWord>,
    val rewritePrompt: String?,
) {
    private data class Rule(val pattern: Regex, val term: String, val skipped: Set<String>)
    private data class Hit(val range: IntRange, val term: String)
    private val rules by lazy {
        corrections.flatMap { entry ->
            val skipped = entry.skipWhenFollowedBy.map { it.lowercase(Locale.ROOT) }.toSet()
            (listOf(entry.term) + entry.heard).distinct().map { heard ->
                val match = heard.split(Regex("""\s+""")).joinToString("""\s+""") { Regex.escape(it) }
                Rule(Regex("""(?iu)(?<![\p{L}\p{N}])$match(?![\p{L}\p{N}])"""), entry.term, skipped)
            }
        }
    }

    fun correct(text: String): String {
        val nextWord = Regex("""[\p{L}']+""")
        val hits = rules.flatMap { rule ->
            rule.pattern.findAll(text).filter { match ->
                match.value != rule.term &&
                    (rule.skipped.isEmpty() || nextWord.find(text, match.range.last + 1)
                        ?.value?.lowercase(Locale.ROOT) !in rule.skipped)
            }.map { Hit(it.range, rule.term) }.toList()
        }.sortedWith(compareByDescending<Hit> { it.range.last - it.range.first }.thenBy { it.range.first })
        val accepted = mutableListOf<Hit>()
        for (hit in hits) {
            if (accepted.none { it.range.first <= hit.range.last && hit.range.first <= it.range.last }) accepted.add(hit)
        }
        return accepted.sortedByDescending { it.range.first }.fold(text) { result, hit ->
            result.replaceRange(hit.range, hit.term)
        }
    }
}

/** Credential custody is separately provisioned. No token is embedded in the app, source or URL. */
internal class GariVocabularyCredential(context: Context) {
    private val prefs = context.applicationContext.getSharedPreferences("gari_vocabulary_credential", Context.MODE_PRIVATE)

    fun store(token: String) {
        require(TOKEN.matches(token)) { "Invalid vocabulary credential" }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key()) }
        val sealed = cipher.iv + cipher.doFinal(token.toByteArray(Charsets.US_ASCII))
        check(prefs.edit().putString("sealed", android.util.Base64.encodeToString(sealed, android.util.Base64.NO_WRAP)).commit())
    }

    fun read(): String? = prefs.getString("sealed", null)?.let { encoded ->
        runCatching {
            val sealed = android.util.Base64.decode(encoded, android.util.Base64.NO_WRAP)
            require(sealed.size > IV_BYTES)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, sealed.copyOfRange(0, IV_BYTES)))
            cipher.doFinal(sealed.copyOfRange(IV_BYTES, sealed.size)).toString(Charsets.US_ASCII)
                .also { require(TOKEN.matches(it)) }
        }.getOrNull()
    }

    fun clear() { check(prefs.edit().remove("sealed").commit()) }

    private fun key(): SecretKey {
        val keys = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (keys.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true).build())
            generateKey()
        }
    }

    private companion object {
        const val KEY_ALIAS = "gari-vocabulary-token-v1"
        const val IV_BYTES = 12
        val TOKEN = Regex("[0-9a-f]{64}")
    }
}

/** Call sync on a worker thread. A response is validated completely before replacing the last-good private snapshot. */
internal class GariVocabularySync(context: Context, private val credential: GariVocabularyCredential = GariVocabularyCredential(context)) {
    private val prefs = context.applicationContext.getSharedPreferences("gari_vocabulary_snapshot", Context.MODE_PRIVATE)
    fun configured() = credential.read() != null

    fun listen(listener: SharedPreferences.OnSharedPreferenceChangeListener) =
        prefs.registerOnSharedPreferenceChangeListener(listener)

    fun unlisten(listener: SharedPreferences.OnSharedPreferenceChangeListener) =
        prefs.unregisterOnSharedPreferenceChangeListener(listener)

    fun connect(token: String) = synchronized(lock) {
        credential.store(token.trim())
        clearSnapshot()
    }

    fun disconnect() = synchronized(lock) {
        credential.clear()
        clearSnapshot()
    }

    private fun clearSnapshot() = synchronized(snapshotLock) {
        decoded = null
        nextRefresh = 0L
        check(prefs.edit().remove(SNAPSHOT).commit())
    }

    fun refreshIfDue(): Boolean = synchronized(lock) {
        val now = android.os.SystemClock.elapsedRealtime()
        if (now < nextRefresh || !configured()) return@synchronized false
        nextRefresh = now + 10 * 60_000
        val prior = current()?.etag
        sync()?.etag?.let { it != prior } ?: false
    }

    fun sync(): GariVocabularySnapshot? = synchronized(lock) {
        val token = credential.read() ?: return@synchronized null
        val prior = current()
        val connection = (URL(ENDPOINT).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = 12_000
            readTimeout = 20_000
            instanceFollowRedirects = false
            useCaches = false
            setRequestProperty("Authorization", "Bearer $token")
            setRequestProperty("Cache-Control", "no-store")
            prior?.etag?.let { setRequestProperty("If-None-Match", it) }
        }
        try {
            when (connection.responseCode) {
                HttpURLConnection.HTTP_NOT_MODIFIED -> prior
                HttpURLConnection.HTTP_OK -> {
                    val etag = connection.getHeaderField("ETag")?.takeIf { it.isNotBlank() } ?: return@synchronized null
                    val body = connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readTextBounded(MAX_BODY_CHARS) }
                    val snapshot = decode(body, etag) ?: return@synchronized null
                    synchronized(snapshotLock) {
                        decoded = null
                        if (prefs.edit().putString(SNAPSHOT, pack(body, etag)).commit()) snapshot else null
                    }
                }
                else -> null
            }
        } catch (_: Exception) {
            null
        } finally {
            connection.disconnect()
        }
    }

    fun current(): GariVocabularySnapshot? = synchronized(snapshotLock) {
        val saved = prefs.getString(SNAPSHOT, null) ?: return@synchronized null
        decoded?.let { if (it.first == saved) return@synchronized it.second }
        val snapshot = runCatching { decodeStored(saved) }.getOrNull() ?: return@synchronized null
        decoded = saved to snapshot
        snapshot
    }

    private fun decodeStored(raw: String): GariVocabularySnapshot {
        val (body, etag) = unpack(raw)
        return decode(body, etag) ?: error("Invalid cached vocabulary")
    }

    private fun decode(raw: String, etag: String): GariVocabularySnapshot? = runCatching {
        require(raw.length <= MAX_BODY_CHARS && etag.length <= 1_024)
        val json = JSONObject(raw)
        require(json.getInt("version") == 1)
        val entries = json.getJSONArray("entries").boundedObjects(MAX_ENTRIES) { obj ->
            GariVocabularyEntry(obj.getTerm(), obj.optionalWords("heard", MAX_REPLAY_FORMS))
        }
        val corrections = json.getJSONArray("corrections").boundedObjects(MAX_CORRECTIONS) { obj ->
            GariVocabularyCorrection(obj.getTerm(), obj.optionalWords("heard", MAX_REPLAY_FORMS),
                obj.optionalWords("skipWhenFollowedBy", MAX_REPLAY_FORMS))
        }
        val speechList = json.optJSONArray("speechList")?.boundedObjects(MAX_SPEECH_WORDS) { obj ->
            GariSpeechWord(obj.getTerm(), obj.optionalWords("heard", MAX_FORMS))
        }.orEmpty()
        val prompt = if (json.has("rewritePrompt") && !json.isNull("rewritePrompt")) json.getString("rewritePrompt").also {
            require(it.codePointCount(0, it.length) <= MAX_PROMPT_CODE_POINTS)
        } else null
        GariVocabularySnapshot(etag, entries, corrections, speechList, prompt)
    }.getOrNull()

    // The endpoint also returns names from saved notes and the thesaurus, which may contain
    // punctuation the device's submitted-spelling schema would reject.
    private fun JSONObject.getTerm() = getString("term").also(::requireReplayWord)

    private fun JSONObject.optionalWords(key: String, max: Int): List<String> {
        val array = optJSONArray(key) ?: return emptyList()
        require(array.length() <= max)
        return (0 until array.length()).map { array.getString(it).also(::requireReplayWord) }
    }

    private fun <T> JSONArray.boundedObjects(max: Int, parse: (JSONObject) -> T): List<T> {
        require(length() <= max)
        return (0 until length()).map { parse(getJSONObject(it)) }
    }

    private fun requireReplayWord(value: String) {
        require(value.isNotBlank() && value.length <= 80 && value == value.trim() && value.none { it.isISOControl() })
    }

    private fun java.io.Reader.readTextBounded(limit: Int): String {
        val out = StringBuilder()
        val buffer = CharArray(4_096)
        while (true) {
            val count = read(buffer)
            if (count < 0) return out.toString()
            require(out.length + count <= limit)
            out.append(buffer, 0, count)
        }
    }

    companion object {
        const val SNAPSHOT = "snapshot"
        // Keep the accepted inner body intact so the offline reader applies the same size limit.
        internal fun pack(body: String, etag: String): String =
            JSONObject().put("etag", etag).put("body", body).toString()
        internal fun unpack(raw: String): Pair<String, String> = JSONObject(raw).let {
            it.getString("body") to it.getString("etag")
        }

        private val snapshotLock = Any()
        const val ENDPOINT = "https://thnkr.ing/api/jot/v1/vocabulary"
        const val MAX_BODY_CHARS = 256_000
        const val MAX_ENTRIES = 10_000
        const val MAX_CORRECTIONS = 2_000
        const val MAX_SPEECH_WORDS = 100
        const val MAX_FORMS = 5
        const val MAX_REPLAY_FORMS = 80
        val lock = Any()
        private var decoded: Pair<String, GariVocabularySnapshot>? = null
        var nextRefresh = 0L
        const val MAX_PROMPT_CODE_POINTS = 1_500
    }
}
