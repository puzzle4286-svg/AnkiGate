package io.github.puzzle4286svg.anki_gate

import android.content.Context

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

    fun counts(ease: Int) = ease >= minEase

    // Gate state
    /** The blocked app the user is currently earning access to, if any. */
    var gatePkg: String?
        get() = p.getString("gatePkg", null)
        set(v) = p.edit().putString("gatePkg", v).commit().let { }
    /** Counted answers towards unlocking [gatePkg]. */
    var answered: Int
        get() = p.getInt("answered", 0)
        set(v) = p.edit().putInt("answered", v).commit().let { }
    /** The app that is unlocked until it leaves the screen. */
    var unlockedPkg: String?
        get() = p.getString("unlockedPkg", null)
        set(v) = p.edit().putString("unlockedPkg", v).commit().let { }
}
