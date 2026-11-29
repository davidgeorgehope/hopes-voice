package com.davidgeorgehope.hopesvoice.data

import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.IOException
import java.util.concurrent.TimeUnit

interface BoardRepository {
    suspend fun fetchBoard(folderId: String? = null): BoardResponse
}

class ApiBoardRepository(
    private val baseUrl: String,
    private val client: OkHttpClient = defaultClient(),
) : BoardRepository {
    override suspend fun fetchBoard(folderId: String?): BoardResponse {
        val url = baseUrl.toHttpUrl().newBuilder()
            .addPathSegment("v1")
            .addPathSegment("board")
            .apply {
                if (!folderId.isNullOrBlank()) {
                    addQueryParameter("folder_id", folderId)
                }
            }
            .build()
        val request = Request.Builder().url(url).get().build()
        client.newCall(request).execute().use { response ->
            val body = response.body?.string().orEmpty()
            if (!response.isSuccessful) {
                throw IOException("GET /v1/board failed: ${response.code}")
            }
            return BoardJson.decodeBoard(body)
        }
    }

    companion object {
        const val PRODUCTION_BASE_URL = "https://hopesvoice.davidgeorgehope.com"
        const val GET_TIMEOUT_SECONDS = 8L

        fun defaultClient(): OkHttpClient = OkHttpClient.Builder()
            .connectTimeout(GET_TIMEOUT_SECONDS, TimeUnit.SECONDS)
            .readTimeout(GET_TIMEOUT_SECONDS, TimeUnit.SECONDS)
            .callTimeout(GET_TIMEOUT_SECONDS, TimeUnit.SECONDS)
            .followRedirects(true)
            .build()
    }
}

class FixtureBoardRepository(
    private val rootJson: String,
    private val folders: Map<String, String> = emptyMap(),
) : BoardRepository {
    override suspend fun fetchBoard(folderId: String?): BoardResponse {
        val text = if (folderId.isNullOrBlank()) {
            rootJson
        } else {
            folders[folderId] ?: throw IOException("No fixture for folder $folderId")
        }
        return BoardJson.decodeBoard(text)
    }
}

/**
 * Tries the live API first, then the last board saved on this device, then
 * a bundled public fixture so the board still opens on a cold start offline.
 */
class FallbackBoardRepository(
    private val api: BoardRepository,
    private val fixture: BoardRepository,
    private val store: AssetStore? = null,
) : BoardRepository {
    var lastSource: BoardSource = BoardSource.FIXTURE
        private set

    override suspend fun fetchBoard(folderId: String?): BoardResponse {
        return try {
            val board = api.fetchBoard(folderId)
            store?.saveBoard(board)
            lastSource = BoardSource.API
            board
        } catch (_: Exception) {
            val cached = store?.loadBoard(folderId)
            if (cached != null) {
                lastSource = BoardSource.CACHE
                cached
            } else {
                lastSource = BoardSource.FIXTURE
                fixture.fetchBoard(folderId)
            }
        }
    }
}

object BundledFixtures {
    val ROOT_JSON: String = """
        {
          "items": [
            {
              "kind": "folder",
              "word": "Food",
              "slug": "food",
              "name": "Food",
              "image_url": "/system/folder.png",
              "folder_id": null,
              "children": ["juice", "ice-cream"]
            },
            {
              "kind": "word",
              "word": "want",
              "slug": "want",
              "image_url": "/assets/want/image.png",
              "audio_url": "/assets/want/audio.mp3",
              "folder_id": null
            }
          ],
          "folder_id": null,
          "count": 2
        }
    """.trimIndent()

    val FOOD_JSON: String = """
        {
          "items": [
            {
              "word": "juice",
              "slug": "juice",
              "image_url": "/assets/juice/image.png",
              "audio_url": "/assets/juice/audio.mp3",
              "kind": "word",
              "folder_id": "food"
            },
            {
              "word": "ice cream",
              "slug": "ice-cream",
              "image_url": "/assets/ice-cream/image.png",
              "audio_url": "/assets/ice-cream/audio.mp3",
              "kind": "word",
              "folder_id": "food"
            }
          ],
          "folder_id": "food",
          "count": 2
        }
    """.trimIndent()

    fun repository(): FixtureBoardRepository = FixtureBoardRepository(
        rootJson = ROOT_JSON,
        folders = mapOf("food" to FOOD_JSON),
    )
}
