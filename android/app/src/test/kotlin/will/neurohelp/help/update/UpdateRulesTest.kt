package will.neurohelp.help.update

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar
import java.util.TimeZone

class UpdateRulesTest {
    private val berlin = TimeZone.getTimeZone("Europe/Berlin")

    private fun at(day: Int, hour: Int, minute: Int = 0): Long =
        Calendar.getInstance(berlin).apply {
            clear()
            set(2026, Calendar.DECEMBER, day, hour, minute)
        }.timeInMillis

    private val downloads = "https://github.com/Phydran6/Neurohelp/releases/download/v0.9.0"

    private fun asset(name: String, url: String = "$downloads/$name") = JSONObject()
        .put("name", name)
        .put("browser_download_url", url)
        .put("size", 1000)
        .put("digest", "sha256:ABCD")

    /** So wie release.yml die Dateien ablegt. */
    private fun release(vararg extra: JSONObject) = JSONObject()
        .put("tag_name", "v0.9.0")
        .put("body", "Neu\n<!-- android-dateien -->\nAnleitung")
        .put("html_url", "https://github.com/Phydran6/Neurohelp/releases/tag/v0.9.0")
        .put("published_at", "2026-12-26T10:00:00Z")
        .put(
            "assets",
            JSONArray(
                listOf("", "-mit-app-eingang").flatMap { variant ->
                    listOf("", ".arm64-v8a", ".armeabi-v7a", ".x86_64").map { abi ->
                        asset("Neurohelp-0.9.0-android$variant$abi.apk")
                    } + asset("Neurohelp-android$variant.apk")
                } + asset("Neurohelp-0.9.0-android-playstore.aab") + extra,
            ),
        )

    @Test
    fun `nimmt nur die Variante, die installiert ist`() {
        val standard = UpdateRules.parseRelease(release(), withAppInput = false)!!
        assertEquals(
            listOf(
                "Neurohelp-0.9.0-android.apk",
                "Neurohelp-0.9.0-android.arm64-v8a.apk",
                "Neurohelp-0.9.0-android.armeabi-v7a.apk",
                "Neurohelp-0.9.0-android.x86_64.apk",
            ),
            standard.apks.map { it.name },
        )
        val withInput = UpdateRules.parseRelease(release(), withAppInput = true)!!
        assertEquals(4, withInput.apks.size)
        assertTrue(withInput.apks.all { it.name.contains("mit-app-eingang") })
    }

    @Test
    fun `liest Notizen ohne Anleitung und die Pruefsumme`() {
        val parsed = UpdateRules.parseRelease(release(), withAppInput = false)!!
        assertEquals("0.9.0", parsed.version)
        assertEquals("Neu", parsed.notes)
        assertEquals("abcd", parsed.apks.first().sha256)
        assertEquals(parsed, Release.fromJson(JSONObject(parsed.toJson().toString())))
    }

    @Test
    fun `fremde Adressen, Vorabversionen und fehlende Varianten zaehlen nicht`() {
        val foreign = release().put(
            "assets",
            JSONArray(listOf(asset("Neurohelp-0.9.0-android.apk", "https://example.com/x.apk"))),
        )
        assertNull(UpdateRules.parseRelease(foreign, withAppInput = false))
        assertNull(UpdateRules.parseRelease(release().put("prerelease", true), withAppInput = false))
        val onlyStandard = release().put("assets", JSONArray(listOf(asset("Neurohelp-0.9.0-android.apk"))))
        assertNull(UpdateRules.parseRelease(onlyStandard, withAppInput = true))
    }

    @Test
    fun `waehlt die APK fuer den Prozessor, sonst die fuer alle`() {
        val apks = UpdateRules.parseRelease(release(), withAppInput = false)!!.apks
        fun pick(vararg abis: String) = UpdateRules.pickApk(apks, abis.toList())?.abi
        assertEquals("arm64-v8a", pick("arm64-v8a", "armeabi-v7a", "armeabi"))
        assertEquals("armeabi-v7a", pick("armeabi-v7a", "armeabi"))
        assertEquals("Neurohelp-0.9.0-android.apk", UpdateRules.pickApk(apks, listOf("riscv64"))?.name)
        assertNull(UpdateRules.pickApk(emptyList(), listOf("arm64-v8a")))
    }

    @Test
    fun `vergleicht Versionen Zahl fuer Zahl`() {
        assertTrue(UpdateRules.isNewer("0.10.0", "0.9.3"))
        assertFalse(UpdateRules.isNewer("0.9.0", "0.9.0"))
        assertFalse(UpdateRules.isNewer("0.8.9", "0.9.0"))
        assertTrue(UpdateRules.isNewer("0.9.0", "0.9.0-beta.1"))
        assertFalse(UpdateRules.isNewer("kaputt", "0.9.0"))
    }

    @Test
    fun `fragt GitHub hoechstens einmal am Tag`() {
        assertTrue(UpdateRules.checkDue(0, at(26, 12)))
        assertFalse(UpdateRules.checkDue(at(26, 12), at(27, 11)))
        assertTrue(UpdateRules.checkDue(at(26, 12), at(27, 12)))
        // Uhr zurueckgestellt: lieber einmal zu viel fragen als nie mehr.
        assertTrue(UpdateRules.checkDue(at(27, 12), at(26, 12)))
    }

    @Test
    fun `erinnert je Version einmal am Kalendertag`() {
        assertTrue(UpdateRules.reminderDue("0.9.0", at(26, 12), null, 0, berlin))
        assertFalse(UpdateRules.reminderDue("0.9.0", at(26, 20), "0.9.0", at(26, 8), berlin))
        assertTrue(UpdateRules.reminderDue("0.9.0", at(27, 8), "0.9.0", at(26, 20), berlin))
        // Eine neuere Version meldet sich sofort.
        assertTrue(UpdateRules.reminderDue("0.9.1", at(26, 20), "0.9.0", at(26, 19), berlin))
    }

    @Test
    fun `im Hintergrund nur von 8 bis 21 Uhr`() {
        assertTrue(UpdateRules.isQuietTime(at(26, 7, 59), berlin))
        assertFalse(UpdateRules.isQuietTime(at(26, 8), berlin))
        assertFalse(UpdateRules.isQuietTime(at(26, 20, 59), berlin))
        assertTrue(UpdateRules.isQuietTime(at(26, 21), berlin))
    }
}
