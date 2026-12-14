package io.github.puzzle4286svg.anki_gate

import android.content.Context
import android.content.SharedPreferences
import org.json.JSONObject

/**
 * Settings and gate state, stored in SharedPreferences so the lock survives the
 * service or the whole phone restarting.
 */
class GatePrefs(ctx: Context) {
    private val p = ctx.getSharedPreferences("anki_gate", Context.MODE_PRIVATE)

    // Settings
    var deckId: Long
        get() = p.getLong("deckId", 0L)
        set(v) = p.edit().putLong("deckId", v).apply()
    var deckName: String
        get() = p.getString("deckName", "") ?: ""
        set(v) = p.edit().putString("deckName", v).apply()
    var blocked: Set<String>
        get() = p.getStringSet("blocked", emptySet())?.toSet() ?: emptySet()
        set(v) = p.edit().putStringSet("blocked", v).apply()
    var required: Int
        get() = p.getInt("required", 5)
        set(v) = p.edit().putInt("required", v.coerceIn(1, 50)).apply()

    /**
     * Lowest AnkiDroid rating that counts: 1 Again, 2 Hard, 3 Good, 4 Easy.
     * Older versions stored a "rule" name instead; that is read once as a fallback.
     */
    var minEase: Int
        get() = when {
            p.contains("minEase") -> p.getInt("minEase", 4)
            else -> when (p.getString("rule", null)) {
                "ANY" -> 1
                "GOOD_OR_EASY" -> 3
                else -> 4
            }
        }
        set(v) = p.edit().putInt("minEase", v.coerceIn(1, 4)).remove("rule").apply()

    /**
     * How long after unlocking an app can be left and reopened without cards. Once it
     * is over, the app locks when it leaves the screen; 0 locks it as soon as it leaves.
     */
    var unlockSeconds: Int
        get() = p.getInt("unlockSeconds", DEFAULT_UNLOCK_SECONDS)
        set(v) = p.edit().putInt("unlockSeconds", v.coerceIn(0, MAX_UNLOCK_SECONDS)).apply()

    /**
     * Blocking hours: off blocks all day. Start and end are minutes after midnight; an end
     * before the start runs past midnight, equal times block all day.
     */
    var scheduleOn: Boolean
        get() = p.getBoolean("scheduleOn", false)
        set(v) = p.edit().putBoolean("scheduleOn", v).apply()
    var scheduleStart: Int
        get() = p.getInt("scheduleStart", 9 * 60)
        set(v) = p.edit().putInt("scheduleStart", v.coerceIn(0, MINUTES_PER_DAY - 1)).apply()
    var scheduleEnd: Int
        get() = p.getInt("scheduleEnd", 17 * 60)
        set(v) = p.edit().putInt("scheduleEnd", v.coerceIn(0, MINUTES_PER_DAY - 1)).apply()

    /** Whether the progress / unlocked popup is shown. */
    var showPopup: Boolean
        get() = p.getBoolean("showPopup", true)
        set(v) = p.edit().putBoolean("showPopup", v).apply()

    /**
     * Where the popup's centre sits, as a fraction of the screen's width and height
     * (0, 0 top left). Keep the defaults in step with gate_model.dart.
     */
    var popupX: Float
        get() = p.getFloat("popupX", 0.5f)
        set(v) = p.edit().putFloat("popupX", v.coerceIn(0f, 1f)).apply()
    var popupY: Float
        get() = p.getFloat("popupY", 0.12f)
        set(v) = p.edit().putFloat("popupY", v.coerceIn(0f, 1f)).apply()

    /** The popup's colours (ARGB), from the app's theme. */
    var bannerBackground: Int
        get() = p.getInt("bannerBackground", 0xFF00796B.toInt())
        set(v) = p.edit().putInt("bannerBackground", v).apply()
    var bannerText: Int
        get() = p.getInt("bannerText", 0xFFFFFFFF.toInt())
        set(v) = p.edit().putInt("bannerText", v).apply()

    fun counts(ease: Int) = ease >= minEase

    /** Whether apps are blocked at [minuteOfDay] (0 = midnight). */
    fun blockingAt(minuteOfDay: Int): Boolean {
        val start = scheduleStart
        val end = scheduleEnd
        if (!scheduleOn || start == end) return true
        return if (start < end) minuteOfDay in start until end
        else minuteOfDay >= start || minuteOfDay < end
    }

    /** Kept here: SharedPreferences only holds its listeners weakly. */
    private var periodListener: SharedPreferences.OnSharedPreferenceChangeListener? = null

    /** Calls [block] whenever the unlock period or the hours change (from the settings screen). */
    fun onTimingChanged(block: () -> Unit) {
        periodListener?.let(p::unregisterOnSharedPreferenceChangeListener)
        periodListener = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
            if (key in WATCHED_KEYS) block()
        }.also(p::registerOnSharedPreferenceChangeListener)
    }

    // Gate state
    /** The blocked app the user is currently earning access to, if any. */
    var gatePkg: String?
        get() = p.getString("gatePkg", null)
        set(v) = p.edit().putString("gatePkg", v).commit().let { }
    /** Counted answers towards unlocking [gatePkg]. */
    var answered: Int
        get() = p.getInt("answered", 0)
        set(v) = p.edit().putInt("answered", v).commit().let { }
    /** When an app was unlocked and when it left the screen, in elapsedRealtime millis. */
    data class Unlock(val at: Long, val leftAt: Long = 0L)

    /**
     * Every app that is unlocked right now, each on its own: for [unlockSeconds] from
     * [Unlock.at], and while on screen. [Unlock.leftAt] is 0 while the app is on screen
     * (or hasn't appeared yet after unlocking).
     */
    var unlocks: Map<String, Unlock>
        get() {
            val out = mutableMapOf<String, Unlock>()
            runCatching {
                val o = JSONObject(p.getString("unlocks", null) ?: "{}")
                for (pkg in o.keys()) {
                    val u = o.getJSONObject(pkg)
                    out[pkg] = Unlock(u.getLong("at"), u.optLong("leftAt", 0L))
                }
            }
            // Before 0.5.0 only one app could be unlocked at a time.
            p.getString("unlockedPkg", null)?.let {
                out.putIfAbsent(it, Unlock(p.getLong("unlockedAt", 0L), p.getLong("unlockedLeftAt", 0L)))
            }
            return out
        }
        set(v) {
            val o = JSONObject()
            for ((pkg, u) in v) o.put(pkg, JSONObject().put("at", u.at).put("leftAt", u.leftAt))
            p.edit().putString("unlocks", o.toString())
                .remove("unlockedPkg").remove("unlockedAt").remove("unlockedLeftAt")
                .commit()
        }

    companion object {
        const val DEFAULT_UNLOCK_SECONDS = 5 * 60
        const val MINUTES_PER_DAY = 24 * 60
        private val WATCHED_KEYS = setOf("unlockSeconds", "scheduleOn", "scheduleStart", "scheduleEnd")

        /** 99h 59m 59s, the most the h/m/s picker can show. */
        const val MAX_UNLOCK_SECONDS = 99 * 3600 + 59 * 60 + 59
    }
}
