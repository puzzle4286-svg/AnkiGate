package io.github.puzzle4286svg.anki_gate

import android.content.Context

/** Which AnkiDroid answers count towards unlocking. */
enum class CountRule(val minEase: Int) {
    EASY(4), GOOD_OR_EASY(3), ANY(1);

    fun counts(ease: Int) = ease >= minEase
}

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
    var rule: CountRule
        get() = runCatching { CountRule.valueOf(p.getString("rule", null) ?: "EASY") }
            .getOrDefault(CountRule.EASY)
        set(v) = p.edit().putString("rule", v.name).apply()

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
