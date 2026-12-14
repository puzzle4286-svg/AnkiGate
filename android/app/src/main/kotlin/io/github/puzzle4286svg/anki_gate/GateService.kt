package io.github.puzzle4286svg.anki_gate

import android.accessibilityservice.AccessibilityService
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.MediaStore
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityWindowInfo
import java.util.Calendar
import java.util.concurrent.Executors

/**
 * The gate.
 *
 * Whenever a blocked app is visible on screen (launched, switched to from Recents,
 * returned to with Back, in split screen...) and it isn't unlocked, it is replaced by
 * AnkiDroid's reviewer on the chosen deck. Taps on AnkiDroid's answer buttons are
 * counted; once enough count, the app is unlocked for the chosen unlock period, counted
 * from the moment of unlocking. Within it the app can be left and reopened freely; it
 * is never closed while in use, but once the period is over, leaving it locks it
 * (0: locked again as soon as it leaves). Changing the period applies to apps already
 * unlocked, counted from when they unlocked. Each app is unlocked on its own: unlocking
 * one doesn't open the others, nor lock one that is already unlocked.
 *
 * Pulling down the notifications, the share sheet, photo and file pickers and other
 * system screens on top of an app don't count as leaving it. Turning the screen off does.
 *
 * Every time a blocked app is opened is a fresh attempt: answers from an earlier,
 * abandoned attempt don't carry over.
 *
 * If the deck has nothing to study right now, the app is let through. Outside the
 * blocking hours (if set), nothing is gated.
 */
class GateService : AccessibilityService() {

    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()
    private lateinit var prefs: GatePrefs

    private var lastRedirect = 0L
    /**
     * Right after unlocking, an app takes a moment to come up. Until it has appeared (or
     * its [SystemClock.elapsedRealtime] time here passes), not seeing it doesn't count as
     * having left.
     */
    private val unlockLaunchUntil = mutableMapOf<String, Long>()
    private val unlockAppeared = mutableSetOf<String>()
    private val banner by lazy { Banner(this, prefs) }

    private val recheck = Runnable { evaluate() }
    /** Looks again when the blocking hours start, in case a blocked app is already open. */
    private val scheduleStart = Runnable { evaluate() }
    private val relock = Runnable { evaluate() }
    private val endAttempt = Runnable {
        val visible = visibleApps()
        if (visible.isNotEmpty() && AnkiApi.PACKAGE !in visible) {
            prefs.gatePkg = null
            prefs.answered = 0
        }
    }

    /** Whether AnkiDroid has come up for the current attempt. */
    private var ankiAppeared = false

    /** Apps that open on top of another one to pick or take a photo, video or file. */
    private var pickers = emptySet<String>()

    private val screenOff = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            // The screen going off counts as leaving every unlocked app.
            if (::prefs.isInitialized) trackUnlocked(emptySet())
            // Apps may have been installed or removed meanwhile.
            pickers = findPickers()
        }
    }

    override fun onServiceConnected() {
        prefs = GatePrefs(this)
        pickers = findPickers()
        registerReceiver(screenOff, IntentFilter(Intent.ACTION_SCREEN_OFF))
        // A new unlock period applies to apps already unlocked: shortened below the time
        // they've been unlocked, they lock right away (once off screen).
        // New blocking hours take effect at once too.
        prefs.onTimingChanged { main.post { evaluate() } }
        evaluate()
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if (!::prefs.isInitialized) return
        if (event.eventType == AccessibilityEvent.TYPE_VIEW_CLICKED) {
            if (event.packageName == AnkiApi.PACKAGE) onAnkiClick(event)
            return
        }
        evaluate()
    }

    override fun onInterrupt() {}

    override fun onUnbind(intent: Intent?): Boolean {
        runCatching { unregisterReceiver(screenOff) }
        banner.remove()
        return super.onUnbind(intent)
    }

    // ---- Seeing what's on screen ------------------------------------------------------

    /**
     * Packages of every app window currently on screen (covers split screen too), leaving
     * out system screens that sit on top of an app, like the notification shade, the
     * share sheet or a photo picker.
     *
     * A picker is a separate app, but opening one from Discord isn't leaving Discord.
     * Really leaving goes through the home screen or Recents, which are seen as such. A
     * picker the user chose to block is still gated.
     */
    private fun visibleApps(): Set<String> {
        val out = mutableSetOf<String>()
        val blocked = prefs.blocked
        for (w in runCatching { windows }.getOrDefault(emptyList())) {
            if (w.type != AccessibilityWindowInfo.TYPE_APPLICATION) continue
            val pkg = w.root?.packageName?.toString() ?: continue
            if (pkg in OVERLAY_PACKAGES) continue
            if (pkg in pickers && pkg !in blocked) continue
            out += pkg
        }
        return out
    }

    private fun findPickers(): Set<String> {
        val intents = listOf("image/*", "video/*").flatMap { type ->
            listOf(
                Intent(MediaStore.ACTION_PICK_IMAGES).setType(type),
                Intent(Intent.ACTION_PICK).setType(type),
                Intent(Intent.ACTION_GET_CONTENT).setType(type),
                Intent(Intent.ACTION_OPEN_DOCUMENT).setType(type),
            )
        } + listOf(
            Intent(MediaStore.ACTION_PICK_IMAGES),
            Intent(MediaStore.ACTION_IMAGE_CAPTURE),
            Intent(MediaStore.ACTION_VIDEO_CAPTURE),
        )
        val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        val found = intents.flatMap(::handlers).toSet()
        val never = handlers(home) + AnkiApi.PACKAGE + packageName
        return found + PICKER_PACKAGES - never.toSet()
    }

    private fun handlers(intent: Intent): List<String> = runCatching {
        packageManager.queryIntentActivities(intent, 0).map { it.activityInfo.packageName }
    }.getOrDefault(emptyList())

    private fun evaluate() {
        val blocked = prefs.blocked
        if (blocked.isEmpty() || prefs.deckId == 0L) return
        if (!scheduleAllowsBlocking()) return
        val visible = visibleApps()
        // Only system screens (notifications, share sheet, lock screen...): nobody has
        // left anything, and nothing new has opened.
        if (visible.isEmpty()) return

        val unlocked = trackUnlocked(visible)
        trackAttempt(visible)

        val target = visible.firstOrNull { it in blocked && it !in unlocked } ?: return
        gate(target, ankiAlsoVisible = AnkiApi.PACKAGE in visible)
    }

    /**
     * Whether now is within the blocking hours. Outside them nothing is gated; a check is
     * set up for when they start again.
     */
    private fun scheduleAllowsBlocking(): Boolean {
        main.removeCallbacks(scheduleStart)
        val now = Calendar.getInstance()
        val minute = now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE)
        if (prefs.blockingAt(minute)) return true
        val untilStart = (prefs.scheduleStart - minute + GatePrefs.MINUTES_PER_DAY) %
            GatePrefs.MINUTES_PER_DAY
        val ms = untilStart * 60_000L - now.get(Calendar.SECOND) * 1000L -
            now.get(Calendar.MILLISECOND) + 500L
        main.postDelayed(scheduleStart, ms.coerceAtLeast(1000L))
        return false
    }

    /**
     * Keeps each unlocked app unlocked while it is on screen, and locks it once it has
     * been off screen and its unlock period (counted from unlocking) is over. Returns the
     * apps still unlocked.
     */
    private fun trackUnlocked(visible: Set<String>): Set<String> {
        main.removeCallbacks(relock)
        val unlocks = prefs.unlocks
        if (unlocks.isEmpty()) return emptySet()
        val now = SystemClock.elapsedRealtime()
        val period = prefs.unlockSeconds * 1000L
        val blocked = prefs.blocked
        val kept = mutableMapOf<String, GatePrefs.Unlock>()
        var next = Long.MAX_VALUE

        for ((pkg, u) in unlocks) {
            if (pkg !in blocked) continue
            // Times in the future mean the phone restarted since: the unlock is over.
            val over = u.at > now || u.leftAt > now ||
                (u.leftAt != 0L && now >= lockAt(u, u.leftAt, period))
            if (!over && pkg in visible) {
                unlockAppeared += pkg
                kept[pkg] = u.copy(leftAt = 0L)
                continue
            }
            val launchUntil = unlockLaunchUntil[pkg] ?: 0L
            if (!over && pkg !in unlockAppeared && now < launchUntil) {
                kept[pkg] = u
                next = minOf(next, launchUntil)
                continue
            }
            if (u.leftAt == 0L) Log.d(TAG, "$pkg left the screen, now showing $visible")
            val leftAt = if (u.leftAt == 0L) now else u.leftAt
            val lockAt = lockAt(u, leftAt, period)
            if (over || now >= lockAt) {
                unlockAppeared -= pkg
                unlockLaunchUntil -= pkg
                Log.d(TAG, "$pkg locked again")
            } else {
                kept[pkg] = u.copy(leftAt = leftAt)
                next = minOf(next, lockAt)
            }
        }
        if (kept != unlocks) prefs.unlocks = kept
        if (next != Long.MAX_VALUE) main.postDelayed(relock, next - now)
        return kept.keys
    }

    /**
     * A brief gap in the window list (e.g. during a screen change) isn't leaving, so the
     * app has to stay gone for a moment before it is locked.
     */
    private fun lockAt(u: GatePrefs.Unlock, leftAt: Long, period: Long) =
        maxOf(leftAt + CONFIRM_GONE_MS, u.at + period)

    /** Leaving AnkiDroid abandons the attempt, so its answers don't count later. */
    private fun trackAttempt(visible: Set<String>) {
        if (prefs.gatePkg == null) return
        if (AnkiApi.PACKAGE in visible) {
            ankiAppeared = true
            main.removeCallbacks(endAttempt)
        } else if (ankiAppeared) {
            main.removeCallbacks(endAttempt)
            main.postDelayed(endAttempt, CONFIRM_GONE_MS)
        }
    }

    // ---- Gating -------------------------------------------------------------------------

    private fun gate(pkg: String, ankiAlsoVisible: Boolean) {
        val now = SystemClock.uptimeMillis()
        if (now - lastRedirect < REDIRECT_COOLDOWN_MS) {
            // Anki is still opening; look again shortly so the app can't slip through.
            main.removeCallbacks(recheck)
            main.postDelayed(recheck, REDIRECT_COOLDOWN_MS)
            return
        }
        lastRedirect = now

        // Each time the app is opened is a new attempt, starting from zero.
        prefs.gatePkg = pkg
        prefs.answered = 0
        ankiAppeared = false
        main.removeCallbacks(endAttempt)

        val deckId = prefs.deckId
        val openAnki = {
            runCatching { startActivity(AnkiApi.reviewIntent(deckId)) }
                .onFailure { say("Could not open AnkiDroid: ${it.message}", always = true) }
        }
        if (ankiAlsoVisible) {
            // Split screen with Anki on the other side: leave split screen first, and only
            // then open Anki, or going home would cover it again.
            performGlobalAction(GLOBAL_ACTION_HOME)
            main.postDelayed({ openAnki() }, SPLIT_EXIT_DELAY_MS)
        } else {
            openAnki()
        }
        say(progressText(pkg))
        main.removeCallbacks(recheck)
        main.postDelayed(recheck, REDIRECT_COOLDOWN_MS + 100)

        // Meanwhile check whether there is anything to study at all.
        io.execute {
            val due = AnkiApi.hasCardDueNow(this, deckId)
            if (!due) main.post {
                if (prefs.gatePkg == pkg) unlock(pkg, "No cards due. ${label(pkg)} unlocked.")
            }
        }
    }

    // ---- Counting answers -------------------------------------------------------------

    /**
     * Answer-button label (first line, lower case) -> ease. Starts with English and is
     * refreshed from AnkiDroid's own buttons, so other app languages work too.
     */
    private val labelEase = mutableMapOf("again" to 1, "hard" to 2, "good" to 3, "easy" to 4)

    private fun onAnkiClick(event: AccessibilityEvent) {
        // After any tap (e.g. Show answer), learn the labels of the answer buttons.
        main.postDelayed({ learnAnswerLabels() }, LEARN_LABELS_DELAY_MS)

        val ease = easeOf(event)
        Log.d(TAG, "AnkiDroid tap: ${event.className} ${event.text} -> ease=$ease")
        val pkg = prefs.gatePkg ?: return
        if (ease == null) return
        if (!prefs.counts(ease)) {
            say(progressText(pkg))
            return
        }
        prefs.answered = prefs.answered + 1
        if (prefs.answered >= prefs.required) {
            unlock(pkg, "${label(pkg)} unlocked.")
        } else {
            say(progressText(pkg))
        }
    }

    /**
     * Which answer a tap was, or null if it wasn't an answer button.
     *
     * The tapped button is usually gone by the time we see the event (Anki moves on to the
     * next card), so its view id often can't be read. The event still carries the
     * button's class and label, which is what we match on.
     */
    private fun easeOf(event: AccessibilityEvent): Int? {
        val id = runCatching { event.source?.viewIdResourceName }.getOrNull()
            ?.substringAfter(":id/")
        if (id != null) return ANSWER_BUTTONS[id]
        if (event.className?.toString()?.endsWith("Button") != true) return null
        val label = event.text.firstOrNull()?.toString()?.lineSequence()?.firstOrNull()
            ?.trim()?.lowercase() ?: return null
        return labelEase[label]
    }

    private fun learnAnswerLabels() {
        val root = runCatching { rootInActiveWindow }.getOrNull() ?: return
        if (root.packageName != AnkiApi.PACKAGE) return
        for ((id, ease) in ANSWER_BUTTONS) {
            for (node in root.findAccessibilityNodeInfosByViewId("${AnkiApi.PACKAGE}:id/$id")) {
                val label = node.text?.toString()?.lineSequence()?.firstOrNull()
                    ?.trim()?.lowercase()
                if (!label.isNullOrEmpty()) labelEase[label] = ease
            }
        }
    }

    private fun unlock(pkg: String, message: String) {
        val now = SystemClock.elapsedRealtime()
        prefs.unlocks = prefs.unlocks + (pkg to GatePrefs.Unlock(at = now))
        prefs.gatePkg = null
        prefs.answered = 0
        unlockAppeared -= pkg
        unlockLaunchUntil[pkg] = now + UNLOCK_LAUNCH_MS
        say(message)
        packageManager.getLaunchIntentForPackage(pkg)?.let {
            it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            runCatching { startActivity(it) }
        }
    }

    // ---- Helpers ------------------------------------------------------------------------

    /** e.g. `5 Good+ ratings left to unlock Discord.`, shown after every answer. Keep in step with progressText in gate_model.dart. */
    private fun progressText(pkg: String): String {
        val left = (prefs.required - prefs.answered).coerceAtLeast(1)
        val ratings = if (left == 1) "rating" else "ratings"
        val name = RATING_NAMES[prefs.minEase] ?: "Easy"
        // Easy is the top rating, so "or higher" would be meaningless there.
        val rating = if (prefs.minEase >= 4) name else "$name+"
        return "$left $rating $ratings left to unlock ${label(pkg)}."
    }

    private fun label(pkg: String): String = runCatching {
        packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, 0)).toString()
    }.getOrDefault(pkg)

    /** Shows [text] in the popup, if it is turned on; errors ([always]) show regardless. */
    private fun say(text: String, always: Boolean = false) {
        if (!always && !prefs.showPopup) return
        main.post { runCatching { banner.show(text) }.onFailure { Log.w(TAG, "banner", it) } }
    }

    companion object {
        private val RATING_NAMES = mapOf(1 to "Again", 2 to "Hard", 3 to "Good", 4 to "Easy")
        private const val TAG = "AnkiGate"
        private const val REDIRECT_COOLDOWN_MS = 700L
        private const val CONFIRM_GONE_MS = 300L
        private const val UNLOCK_LAUNCH_MS = 4000L
        private const val SPLIT_EXIT_DELAY_MS = 450L
        private const val LEARN_LABELS_DELAY_MS = 400L

        /**
         * System screens that open on top of an app without leaving it: notification
         * shade, lock screen, share sheet / app chooser, permission prompts.
         */
        private val OVERLAY_PACKAGES = setOf(
            "com.android.systemui",
            "android",
            "com.android.intentresolver",
            "com.google.android.intentresolver",
            "com.android.permissioncontroller",
            "com.google.android.permissioncontroller",
        )

        /** The usual system pickers, in case looking them up misses one. */
        private val PICKER_PACKAGES = setOf(
            "com.android.providers.media.module",
            "com.google.android.providers.media.module",
            "com.android.photopicker",
            "com.google.android.photopicker",
            "com.android.documentsui",
            "com.google.android.documentsui",
        )

        /** AnkiDroid answer button ids -> ease (1 Again, 2 Hard, 3 Good, 4 Easy). */
        private val ANSWER_BUTTONS = mapOf(
            // New study screen
            "again_button" to 1, "hard_button" to 2, "good_button" to 3, "easy_button" to 4,
            // Legacy study screen
            "flashcard_layout_ease1" to 1, "flashcard_layout_ease2" to 2,
            "flashcard_layout_ease3" to 3, "flashcard_layout_ease4" to 4,
        )
    }
}
