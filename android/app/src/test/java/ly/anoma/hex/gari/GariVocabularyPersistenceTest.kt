package ly.anoma.hex.gari

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class GariVocabularyPersistenceTest {
    @Test fun nearLimitSnapshotRetainsItsBodyAndVersionTagOffline() {
        val terms = (1..5_000).joinToString(",") { n ->
            """{"term":"${n.toString().padStart(36, 'a')}"}"""
        }
        val body = """{"version":1,"entries":[$terms],"corrections":[]}"""
        assertTrue(body.length in 230_000..256_000)
        val etag = "\"vocabulary-version\""
        val saved = GariVocabularySync.pack(body, etag)
        assertEquals(body to etag, GariVocabularySync.unpack(saved))
    }
}
