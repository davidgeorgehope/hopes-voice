package com.davidgeorgehope.hopesvoice

import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/**
 * The board must turn right way up when the phone is held upside down (#204).
 * With no android:screenOrientation the activity is "unspecified", and Android does not follow
 * the sensor into reverse portrait for "unspecified" unless the device allows all rotations
 * (config_allowAllRotations, false by default). "fullUser" and "fullSensor" do.
 */
class OrientationSupportTest {
    private val androidNs = "http://schemas.android.com/apk/res/android"

    private fun mainActivityOrientation(): String? {
        val doc = DocumentBuilderFactory.newInstance()
            .apply { isNamespaceAware = true }
            .newDocumentBuilder()
            .parse(File("src/main/AndroidManifest.xml"))
        val activities = doc.getElementsByTagName("activity")
        for (i in 0 until activities.length) {
            val a = activities.item(i)
            val name = a.attributes.getNamedItemNS(androidNs, "name")?.nodeValue
            if (name == ".MainActivity") {
                return a.attributes.getNamedItemNS(androidNs, "screenOrientation")?.nodeValue
            }
        }
        throw AssertionError("MainActivity not found in src/main/AndroidManifest.xml")
    }

    @Test
    fun mainActivityCanRotateIntoReversePortrait() {
        val orientation = mainActivityOrientation()
        assertTrue(
            "MainActivity must allow reverse portrait (fullUser or fullSensor), got " + (orientation ?: "unspecified"),
            orientation == "fullUser" || orientation == "fullSensor",
        )
    }
}
