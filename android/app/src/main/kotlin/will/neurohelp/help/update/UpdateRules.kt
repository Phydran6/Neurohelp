package will.neurohelp.help.update

import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.TimeZone

/** Eine APK im Release: für alle Geräte oder für einen Prozessortyp. */
data class ApkAsset(
    val name: String,
    val url: String,
    val size: Long,
    val sha256: String?,
) {
    /** Prozessortyp aus dem Dateinamen, `null` = passt überall. */
    val abi: String?
        get() = ABI.find(name)?.groupValues?.get(1)

    private companion object {
        val ABI = Regex("""\.(arm64-v8a|armeabi-v7a|x86_64)\.apk$""")
    }
}

/** Ein Release auf GitHub, mit den APKs in der installierten Variante. */
data class Release(
    val version: String,
    val notes: String,
    val pageUrl: String,
    val published: String?,
    val apks: List<ApkAsset>,
) {
    fun toJson(): JSONObject = JSONObject()
        .put("version", version)
        .put("notes", notes)
        .put("page", pageUrl)
        .put("published", published)
        .put(
            "apks",
            JSONArray(
                apks.map {
                    JSONObject()
                        .put("name", it.name)
                        .put("url", it.url)
                        .put("size", it.size)
                        .put("sha256", it.sha256)
                },
            ),
        )

    companion object {
        fun fromJson(json: JSONObject): Release {
            val list = json.getJSONArray("apks")
            return Release(
                version = json.getString("version"),
                notes = json.optString("notes"),
                pageUrl = json.getString("page"),
                published = json.optString("published").ifEmpty { null },
                apks = (0 until list.length()).map { i ->
                    val apk = list.getJSONObject(i)
                    ApkAsset(
                        apk.getString("name"),
                        apk.getString("url"),
                        apk.optLong("size"),
                        apk.optString("sha256").ifEmpty { null },
                    )
                },
            )
        }
    }
}

/**
 * Die Entscheidungen rund ums App-Update, ohne Android – deshalb als
 * einziger Teil mit normalen Unit-Tests prüfbar (UpdateRulesTest).
 */
object UpdateRules {
    private const val REPO = "https://github.com/Phydran6/Neurohelp"

    /** Namensteil der APK mit "Aufgaben aus anderen Apps" (release.yml). */
    private const val APP_INPUT_SUFFIX = "mit-app-eingang"

    /** Marke in den Release-Notizen, siehe release.yml. */
    private const val NOTES_END = "<!-- android-dateien -->"

    const val CHECK_INTERVAL_MS = 24 * 60 * 60 * 1000L

    /** Erinnerungen im Hintergrund nur tagsüber (Ortszeit). */
    private const val REMINDER_FROM_HOUR = 8
    private const val REMINDER_UNTIL_HOUR = 21

    /**
     * Liest die Antwort von `/releases/latest`.
     *
     * Es gibt zwei Varianten (docs/APP-EINGANG.md). Genommen wird nur die
     * installierte: Ein Update soll "Aufgaben aus anderen Apps" weder still
     * dazuholen noch still wegnehmen. Fehlt sie, zählt das Release nicht.
     */
    fun parseRelease(json: JSONObject, withAppInput: Boolean): Release? {
        if (json.optBoolean("draft") || json.optBoolean("prerelease")) return null
        val version = json.optString("tag_name").removePrefix("v")
        if (parseVersion(version) == null) return null

        val variant = if (withAppInput) "-$APP_INPUT_SUFFIX" else ""
        val base = "Neurohelp-$version-android$variant"
        val assets = json.optJSONArray("assets") ?: return null
        val apks = (0 until assets.length()).map { assets.getJSONObject(it) }.mapNotNull { asset ->
            val apk = ApkAsset(
                name = asset.optString("name"),
                url = asset.optString("browser_download_url"),
                size = asset.optLong("size"),
                sha256 = asset.optString("digest").takeIf { it.startsWith("sha256:") }
                    ?.removePrefix("sha256:")?.lowercase(),
            )
            val expected = if (apk.abi == null) "$base.apk" else "$base.${apk.abi}.apk"
            // Nur von GitHub selbst laden. Eine manipulierte Antwort könnte
            // sonst auf einen beliebigen Server zeigen.
            apk.takeIf { it.name == expected && it.url.startsWith("$REPO/releases/download/") }
        }
        if (apks.isEmpty()) return null

        return Release(
            version = version,
            // Ab der Marke folgt die Anleitung für die Downloadseite
            // (scripts/release_notes_android.md) – in der App überflüssig.
            notes = json.optString("body").substringBefore(NOTES_END).trim().take(4000),
            pageUrl = json.optString("html_url").takeIf { it.startsWith("$REPO/") }
                ?: "$REPO/releases/latest",
            published = json.optString("published_at").ifEmpty { null },
            apks = apks,
        )
    }

    /**
     * Die passende APK: die erste, die zu einem Prozessortyp des Geräts
     * passt (bevorzugter zuerst, wie Build.SUPPORTED_ABIS), sonst die für
     * alle Geräte.
     */
    fun pickApk(apks: List<ApkAsset>, abis: List<String>): ApkAsset? =
        abis.firstNotNullOfOrNull { abi -> apks.firstOrNull { it.abi == abi } }
            ?: apks.firstOrNull { it.abi == null }

    /** Vergleicht zwei Versionen nach Semantic Versioning. */
    fun isNewer(candidate: String, current: String): Boolean {
        val a = parseVersion(candidate) ?: return false
        val b = parseVersion(current) ?: return true
        for (i in 0 until 3) {
            if (a[i] != b[i]) return a[i] > b[i]
        }
        // Gleiche Nummern: Eine fertige Version ist neuer als ihre
        // Vorabversion (0.3.0 > 0.3.0-beta.1).
        return !candidate.contains('-') && current.contains('-')
    }

    /** Ist die letzte Prüfung länger als einen Tag her (oder in der Zukunft)? */
    fun checkDue(lastCheck: Long, now: Long): Boolean =
        lastCheck <= 0 || now < lastCheck || now - lastCheck >= CHECK_INTERVAL_MS

    fun isQuietTime(now: Long, zone: TimeZone = TimeZone.getDefault()): Boolean =
        calendar(now, zone).get(Calendar.HOUR_OF_DAY) !in REMINDER_FROM_HOUR until REMINDER_UNTIL_HOUR

    /**
     * Ist heute eine Meldung fällig? Eine neue Version sofort, dieselbe
     * Version wieder an jedem neuen Kalendertag.
     */
    fun reminderDue(
        version: String,
        now: Long,
        notifiedVersion: String?,
        notifiedAt: Long,
        zone: TimeZone = TimeZone.getDefault(),
    ): Boolean {
        if (version != notifiedVersion || notifiedAt <= 0) return true
        val a = calendar(notifiedAt, zone)
        val b = calendar(now, zone)
        return a.get(Calendar.YEAR) != b.get(Calendar.YEAR) ||
            a.get(Calendar.DAY_OF_YEAR) != b.get(Calendar.DAY_OF_YEAR)
    }

    private fun calendar(millis: Long, zone: TimeZone) =
        Calendar.getInstance(zone).apply { timeInMillis = millis }

    private fun parseVersion(text: String): List<Int>? =
        Regex("""^v?(\d{1,9})\.(\d{1,9})\.(\d{1,9})""").find(text.trim())
            ?.groupValues?.drop(1)?.map { it.toInt() }
}
