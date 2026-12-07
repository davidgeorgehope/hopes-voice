package com.davidgeorgehope.hopesvoice

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.davidgeorgehope.hopesvoice.data.VoiceSettings
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** tests/shared/cases/voice-settings.json on a device or emulator: rate and pitch clamp and snap as on iOS (#1). */
@RunWith(AndroidJUnit4::class)
class VoiceSettingsCasesTest {
    @Test
    fun sharedVoiceCases() {
        val text = InstrumentationRegistry.getInstrumentation().context.assets.open("cases/voice-settings.json")
            .bufferedReader(Charsets.UTF_8).use { it.readText() }
        val shared = Json.parseToJsonElement(text).jsonObject
        assertEquals(shared["step"]!!.jsonPrimitive.double, VoiceSettings.STEP, 0.0)
        val cases = shared["cases"]!!.jsonArray.map { it.jsonObject }
        assertTrue(cases.isNotEmpty())
        for (c in cases) {
            val id = c["id"]!!.jsonPrimitive.content
            val v = VoiceSettings("", c["rate"]!!.jsonPrimitive.double, c["pitch"]!!.jsonPrimitive.double).clamped()
            val want = c["expect"]!!.jsonObject
            assertEquals(id, want["rate"]!!.jsonPrimitive.double, v.rate, 1e-9)
            assertEquals(id, want["pitch"]!!.jsonPrimitive.double, v.pitch, 1e-9)
        }
    }
}
