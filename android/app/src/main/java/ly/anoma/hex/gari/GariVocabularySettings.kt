package ly.anoma.hex.gari

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import ly.anoma.hex.Card
import ly.anoma.hex.Entry
import ly.anoma.hex.R

/** The credential is imported directly into protected storage; it never becomes a text field. */
@Composable
internal fun GariVocabularySettings() {
    val context = LocalContext.current
    val store = remember(context) { GariVocabularySync(context) }
    val scope = rememberCoroutineScope()
    var connected by remember { mutableStateOf(false) }
    var snapshot by remember { mutableStateOf<GariVocabularySnapshot?>(null) }
    var busy by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<Int?>(null) }

    fun sync() {
        scope.launch {
            busy = true
            val result = withContext(Dispatchers.IO) { store.sync() }
            if (result != null) snapshot = result
            error = if (result == null) R.string.gari_vocab_offline else null
            busy = false
        }
    }

    val importer = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) scope.launch {
            busy = true
            val result = withContext(Dispatchers.IO) {
                runCatching {
                    val token = context.contentResolver.openInputStream(uri)?.use { input ->
                        input.readNBytes(129).takeIf { it.size <= 128 }?.toString(Charsets.US_ASCII)
                    } ?: kotlin.error("Credential file unavailable")
                    store.connect(token)
                    if (store.sync() == null) {
                        store.disconnect()
                        kotlin.error("Credential could not be verified")
                    }
                    store.current()
                }
            }
            snapshot = result.getOrNull()
            connected = withContext(Dispatchers.IO) { store.configured() }
            error = if (result.isSuccess) null else R.string.gari_vocab_rejected
            busy = false
        }
    }

    LaunchedEffect(store) {
        val existing = withContext(Dispatchers.IO) { store.configured() to store.current() }
        connected = existing.first
        snapshot = existing.second
        busy = false
        if (connected) sync()
    }

    val size = snapshot?.entries?.size
    Card {
        Entry(
            stringResource(R.string.gari_vocab_title),
            when {
                busy -> stringResource(R.string.gari_vocab_syncing)
                error != null -> stringResource(error!!)
                size != null -> pluralStringResource(R.plurals.gari_vocab_count, size, size)
                !connected -> stringResource(R.string.gari_vocab_import_hint)
                else -> null
            },
            value = "",
        )
        if (!busy && connected) {
            Entry(stringResource(R.string.gari_vocab_sync), value = "", action = ::sync)
            Entry(stringResource(R.string.gari_vocab_disconnect), value = "", action = {
                scope.launch {
                    busy = true
                    val disconnected = withContext(Dispatchers.IO) { runCatching(store::disconnect).isSuccess }
                    if (disconnected) { connected = false; snapshot = null; error = null }
                    busy = false
                }
            })
        }
        if (!busy && !connected) {
            Entry(stringResource(R.string.gari_vocab_connect), value = "", action = { importer.launch(arrayOf("*/*")) })
        }
    }
}
