package io.github.puzzle4286svg.anki_gate

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.util.Log

/**
 * Switches the launcher icon to match the app style (Flat, Neon, Grayscale) by enabling
 * one of the launcher aliases in the manifest and disabling the others.
 *
 * Changing the launcher entry while the app is on screen can make Android close it, so
 * [request] only remembers the style and [applyPending] switches once the app is in the
 * background.
 */
object IconStyle {
    private val ALIASES = mapOf(
        "flat" to ".LauncherFlat",
        "neon" to ".LauncherNeon",
        "grayscale" to ".LauncherGrayscale",
    )

    private var pending: String? = null

    fun request(style: String) {
        if (style in ALIASES) pending = style
    }

    /**
     * Never throws: a launcher icon that can't be switched must not take the app down,
     * and with it the gate, which runs in the same process.
     */
    fun applyPending(ctx: Context) {
        val style = pending ?: return
        pending = null
        runCatching { apply(ctx, style) }.onFailure { Log.w("AnkiGate", "icon style", it) }
    }

    private fun apply(ctx: Context, style: String) {
        val pm = ctx.packageManager
        // Enable the new entry first, so there is never a moment without a launcher icon.
        val order = ALIASES.entries.sortedBy { it.key != style }
        for ((name, alias) in order) {
            val c = component(ctx, alias)
            val state = if (name == style) {
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED
            } else {
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED
            }
            if (pm.getComponentEnabledSetting(c) != state) {
                pm.setComponentEnabledSetting(c, state, PackageManager.DONT_KILL_APP)
            }
        }
    }

    /**
     * The aliases are named in the manifest relative to the code's namespace, which stays
     * the same when the app id differs (dev builds). It is spelled out here: in release
     * builds R8 renames this class's package, so it can't be read from the class.
     */
    private const val NAMESPACE = "io.github.puzzle4286svg.anki_gate"

    private fun component(ctx: Context, alias: String) =
        ComponentName(ctx.packageName, NAMESPACE + alias)

}
