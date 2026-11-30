package com.davidgeorgehope.hopesvoice

import com.davidgeorgehope.hopesvoice.data.InstallHeadersInterceptor
import com.davidgeorgehope.hopesvoice.data.InstallIdentity
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class InstallIdentityTest {
    @get:Rule val tmp = TemporaryFolder()

    private fun dirs(): Pair<File, File> {
        val files = tmp.newFolder()
        return File(files, "hopesvoice") to File(files, "hopesvoice-cache")
    }

    @Test fun freshInstallStartsFromStarterWords() {
        val (root, legacy) = dirs()
        val identity = InstallIdentity.resolve(root, legacy) { "fresh-install-0000-0001" }
        assertEquals(InstallIdentity.Seed.STARTER, identity.seed)
        assertNull(identity.headers[InstallIdentity.HEADER_SEED])
    }

    @Test fun existingBoardKeepsTheSharedBoard() {
        val (root, legacy) = dirs()
        File(root, "profiles/child1").mkdirs()
        File(root, "profiles/child1/boards.json").writeText("{}")
        val identity = InstallIdentity.resolve(root, legacy) { "upgrade-install-0000-0001" }
        assertEquals(InstallIdentity.Seed.LEGACY, identity.seed)
        assertEquals("legacy", identity.headers[InstallIdentity.HEADER_SEED])
    }

    @Test fun oldSingleCacheCountsAsExisting() {
        val (root, legacy) = dirs()
        legacy.mkdirs(); File(legacy, "boards.json").writeText("{}")
        assertEquals(InstallIdentity.Seed.LEGACY, InstallIdentity.resolve(root, legacy).seed)
    }

    @Test fun identityIsStable() {
        val (root, legacy) = dirs()
        val first = InstallIdentity.resolve(root, legacy)
        File(root, "profiles").mkdirs(); File(root, "profiles/x.json").writeText("{}")
        val second = InstallIdentity.resolve(root, legacy) { "should-not-be-used-0001" }
        assertEquals(first, second)
        assertEquals(InstallIdentity.Seed.STARTER, second.seed)
    }

    @Test fun differentInstallsGetDifferentIds() {
        assertNotEquals(InstallIdentity.resolve(dirs().first, dirs().second).id, InstallIdentity.resolve(dirs().first, dirs().second).id)
    }

    @Test fun headersGoToTheServerOnly() {
        val server = MockWebServer().apply { enqueue(MockResponse()); enqueue(MockResponse()); start() }
        val other = MockWebServer().apply { enqueue(MockResponse()); start() }
        val identity = InstallIdentity("header-install-0000-0001", InstallIdentity.Seed.LEGACY)
        val base = server.url("/").toString()
        val client = OkHttpClient.Builder().addInterceptor(InstallHeadersInterceptor(identity, base)).build()
        client.newCall(Request.Builder().url(server.url("/v1/board")).build()).execute().close()
        val sync = client.newBuilder().build() // derived clients keep the interceptor
        sync.newCall(Request.Builder().url(server.url("/v1/cards")).build()).execute().close()
        val r1 = server.takeRequest(); val r2 = server.takeRequest()
        assertEquals("header-install-0000-0001", r1.getHeader("X-Install-ID"))
        assertEquals("legacy", r1.getHeader("X-Board-Seed"))
        assertEquals("header-install-0000-0001", r2.getHeader("X-Install-ID"))
        // Same host, different port still counts as the server host; use a different host name to check filtering.
        val foreign = OkHttpClient.Builder().addInterceptor(InstallHeadersInterceptor(identity, "https://example.invalid")).build()
        foreign.newCall(Request.Builder().url(other.url("/x")).build()).execute().close()
        assertNull(other.takeRequest().getHeader("X-Install-ID"))
        server.shutdown(); other.shutdown()
    }
}
