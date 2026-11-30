package com.davidgeorgehope.hopesvoice.data

import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.IOException
import java.util.concurrent.TimeUnit

/**
 * Live `POST /v1/cards`. The app may use this after a caregiver taps Add;
 * unit tests inject [MemoryCardApi] instead and never call production.
 */
class HttpCardApi(
    private val baseUrl: String,
    private val client: OkHttpClient,
) : CardApi {
    private val json = Json { ignoreUnknownKeys = true }

    override fun create(word: String, folderId: String?): CardCreateResult {
        val trimmed = word.trim()
        if (trimmed.isEmpty()) return CardCreateResult.Failed("empty")
        val contents = mutableMapOf<String, kotlinx.serialization.json.JsonElement>(
            "word" to JsonPrimitive(trimmed),
        )
        if (!folderId.isNullOrBlank()) contents["folder_id"] = JsonPrimitive(folderId)
        val body = JsonObject(contents).toString().toRequestBody(JSON)
        val url = baseUrl.toHttpUrl().newBuilder()
            .addPathSegment("v1")
            .addPathSegment("cards")
            .build()
        val request = Request.Builder().url(url).post(body).build()
        return try {
            client.newCall(request).execute().use { response ->
                if (!response.isSuccessful) {
                    return if (response.code in 500..599) CardCreateResult.Offline
                    else CardCreateResult.Failed("server ${response.code}")
                }
                val text = response.body?.string().orEmpty()
                val item = BoardJson.decodeItem(text)
                CardCreateResult.Created(
                    WordCard(
                        word = item.word,
                        slug = item.slug,
                        imageUrl = item.imageUrl,
                        audioUrl = item.audioUrl.orEmpty(),
                        createdAt = item.createdAt,
                    ),
                )
            }
        } catch (_: IOException) {
            CardCreateResult.Offline
        } catch (error: Exception) {
            CardCreateResult.Failed(error.message ?: "failed")
        }
    }

    companion object {
        private val JSON = "application/json; charset=utf-8".toMediaType()
    }
}

/**
 * Live `/v1/sync` client. Constructed only when a caregiver has pasted a token.
 * Unit tests use [MemorySyncServer] and never point this at production.
 */
class HttpSyncClient(
    private val baseUrl: String,
    private val token: String,
    client: OkHttpClient,
) : SyncClient {
    private val json = Json { ignoreUnknownKeys = true }
    private val http = client.newBuilder()
        .connectTimeout(10, TimeUnit.SECONDS)
        .readTimeout(10, TimeUnit.SECONDS)
        .writeTimeout(60, TimeUnit.SECONDS)
        .build()

    private fun url(vararg path: String) = baseUrl.toHttpUrl().newBuilder().apply {
        path.forEach { addPathSegment(it) }
    }.build()

    private fun request(method: String, url: okhttp3.HttpUrl, etag: String? = null, ifMatch: String? = null, body: okhttp3.RequestBody? = null): Request {
        val builder = Request.Builder().url(url).method(method, body)
        builder.header("Authorization", "Bearer $token")
        if (etag != null) builder.header("If-None-Match", etag)
        if (ifMatch != null) builder.header("If-Match", ifMatch)
        return builder.build()
    }

    private fun send(request: Request): Pair<Int, ByteArray> {
        return try {
            http.newCall(request).execute().use { response ->
                if (response.code == 401 || response.code == 403) throw SyncError.Unauthorized()
                val bytes = response.body?.bytes() ?: ByteArray(0)
                response.code to bytes
            }
        } catch (error: SyncError) {
            throw error
        } catch (_: IOException) {
            throw SyncError.Offline()
        }
    }

    private fun failure(code: Int, body: ByteArray): SyncError {
        val text = body.toString(Charsets.UTF_8)
        val obj = try { json.parseToJsonElement(text).jsonObject } catch (_: Exception) { null }
        if (code == 412) {
            val current = obj?.get("current_version")?.jsonPrimitive?.intOrNull ?: 0
            return SyncError.Conflict(current)
        }
        if (code == 404) return SyncError.NotFound()
        val detail = obj?.get("detail")?.jsonPrimitive?.contentOrNull.orEmpty()
        return SyncError.Failed(code, detail.ifEmpty { "Sync server error ($code)." })
    }

    override fun fetch(profile: String, haveVersion: Int?): SyncRecord? {
        val tag = haveVersion?.let { "\"$it\"" }
        val (code, body) = send(request("GET", url("v1", "sync", "profiles", profile), etag = tag))
        if (code == 304) return null
        if (code != 200) throw failure(code, body)
        return decodeRecord(body)
    }

    override fun push(profile: String, doc: SyncDoc, expectedVersion: Int, note: String): SyncRecord {
        val payload = JsonObject(
            mapOf(
                "doc" to json.parseToJsonElement(SyncDoc.encode(doc)),
                "note" to JsonPrimitive(note),
            ),
        ).toString().toRequestBody(JSON)
        val (code, body) = send(
            request("PUT", url("v1", "sync", "profiles", profile), ifMatch = "\"$expectedVersion\"", body = payload),
        )
        if (code != 200) throw failure(code, body)
        return decodeRecord(body)
    }

    override fun hasBlob(sha: String): Boolean {
        val (code, body) = send(request("HEAD", url("v1", "sync", "blobs", sha)))
        if (code == 200) return true
        if (code == 404) return false
        throw failure(code, body)
    }

    override fun putBlob(sha: String, data: ByteArray) {
        val (code, body) = send(
            request("PUT", url("v1", "sync", "blobs", sha), body = data.toRequestBody("image/png".toMediaType())),
        )
        if (code != 200) throw failure(code, body)
    }

    override fun getBlob(sha: String): ByteArray {
        val (code, body) = send(request("GET", url("v1", "sync", "blobs", sha)))
        if (code != 200) throw failure(code, body)
        return body
    }

    private fun decodeRecord(body: ByteArray): SyncRecord {
        val obj = json.parseToJsonElement(body.toString(Charsets.UTF_8)).jsonObject
        val docEl = obj["doc"]
        val doc = if (docEl == null || docEl is kotlinx.serialization.json.JsonNull) null else SyncDoc.decodeElement(docEl)
        return SyncRecord(
            profileId = obj["profile_id"]?.jsonPrimitive?.contentOrNull.orEmpty(),
            version = obj["version"]?.jsonPrimitive?.intOrNull ?: 0,
            updatedAt = obj["updated_at"]?.jsonPrimitive?.contentOrNull.orEmpty(),
            author = obj["author"]?.jsonPrimitive?.contentOrNull.orEmpty(),
            note = obj["note"]?.jsonPrimitive?.contentOrNull.orEmpty(),
            doc = doc,
        )
    }

    companion object {
        private val JSON = "application/json; charset=utf-8".toMediaType()
    }
}
