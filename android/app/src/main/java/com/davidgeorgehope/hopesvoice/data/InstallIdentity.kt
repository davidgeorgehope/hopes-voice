package com.davidgeorgehope.hopesvoice.data

import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.Interceptor
import okhttp3.Response
import java.io.File
import java.util.UUID

/**
 * Anonymous per-install ID the server uses to keep each install's board apart.
 * No account and nothing personal: a random UUID kept in app storage.
 *
 * An install that already had a board before this existed is marked [Seed.LEGACY], so the
 * server starts it from the shared board it was already showing instead of the starter words.
 */
data class InstallIdentity(val id: String, val seed: Seed) {
    enum class Seed(val wire: String) { LEGACY("legacy"), STARTER("starter") }

    val headers: Map<String, String>
        get() = buildMap {
            put(HEADER_ID, id)
            if (seed == Seed.LEGACY) put(HEADER_SEED, seed.wire)
        }

    companion object {
        const val HEADER_ID = "X-Install-ID"
        const val HEADER_SEED = "X-Board-Seed"
        private const val FILE_NAME = "install-id"
        private val VALID = Regex("^[A-Za-z0-9][A-Za-z0-9-]{15,63}$")

        /**
         * Read the saved identity, or make one. Call before anything else writes into [root],
         * because a brand-new install is recognised by [root] and [legacyCache] being empty.
         */
        fun resolve(root: File, legacyCache: File, newId: () -> String = { UUID.randomUUID().toString() }): InstallIdentity {
            val file = File(root, FILE_NAME)
            read(file)?.let { return it }
            val existing = hasContent(root) || hasContent(legacyCache)
            val identity = InstallIdentity(newId(), if (existing) Seed.LEGACY else Seed.STARTER)
            root.mkdirs()
            file.writeText("${identity.id}\n${identity.seed.wire}\n")
            return identity
        }

        private fun read(file: File): InstallIdentity? {
            if (!file.isFile) return null
            val lines = file.readLines().map { it.trim() }
            val id = lines.getOrNull(0)?.takeIf { VALID.matches(it) } ?: return null
            val seed = if (lines.getOrNull(1) == Seed.LEGACY.wire) Seed.LEGACY else Seed.STARTER
            return InstallIdentity(id, seed)
        }

        private fun hasContent(dir: File): Boolean =
            dir.isDirectory && dir.walkTopDown().any { it.isFile && !it.name.startsWith(".") }
    }
}

/** Adds the install headers to requests for the Hope's Voice server only. */
class InstallHeadersInterceptor(
    private val identity: InstallIdentity,
    baseUrl: String,
) : Interceptor {
    private val host = baseUrl.toHttpUrlOrNull()?.host

    override fun intercept(chain: Interceptor.Chain): Response {
        val request = chain.request()
        if (host == null || request.url.host != host) return chain.proceed(request)
        val builder = request.newBuilder()
        identity.headers.forEach { (name, value) -> builder.header(name, value) }
        return chain.proceed(builder.build())
    }
}
