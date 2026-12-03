package io.github.puzzle4286svg.anki_gate

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityWindowInfo
import java.util.concurrent.Executors

/**
 * The gate.
 *
 * Whenever a blocked app is visible on screen (launched, switched to from Recents,
 * returned to with Back, in split screen...) and it isn't unlocked, it is replaced by
 * AnkiDroid's reviewer on the chosen deck. Taps on AnkiDroid's answer buttons are
 * counted; once enough count, the app is unlocked until it leaves the screen.
 *
 * If the deck has nothing to study right now, the app is let through.
 */
class GateService : AccessibilityService() {

    private val main = Handler(Looper.getMainLooper())
    private val io = Executors.newSingleThreadExecutor()
    private lateinit var prefs: GatePrefs

    private var lastRedirect = 0L
    /** Until this time, an unlocked app that isn't on screen yet keeps its unlock. */
    private var unlockGraceUntil = 0L
    private val banner by lazy { Banner(this) }

    private val recheck = Runnable { evaluate() }
    private val relock = Runnable { relockIfGone() }

    override fun onServiceConnected() {
        prefs = GatePrefs(this)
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
        banner.remove()
        return super.onUnbind(intent)
    }

    // ---- Seeing what's on screen ------------------------------------------------------

    /** Packages of every app window currently on screen (covers split screen too). */
    private fun visibleApps(): Set<String> {
        val out = mutableSetOf<String>()
        for (w in runCatching { windows }.getOrDefault(emptyList())) {
            if (w.type != AccessibilityWindowInfo.TYPE_APPLICATION) continue
            w.root?.packageName?.toString()?.let(out::add)
        }
        return out
    }

    private fun evaluate() {
        val blocked = prefs.blocked
        if (blocked.isEmpty() || prefs.deckId == 0L) return
        val visible = visibleApps()

        val unlocked = prefs.unlockedPkg
        if (unlocked != null && unlocked !in visible) {
            main.removeCallbacks(relock)
            main.postDelayed(relock, RELOCK_DELAY_MS)
        }

        val target = visible.firstOrNull { it in blocked && it != prefs.unlockedPkg } ?: return
        gate(target, ankiAlsoVisible = AnkiApi.PACKAGE in visible)
    }

    private fun relockIfGone() {
        val unlocked = prefs.unlockedPkg ?: return
        val now = SystemClock.uptimeMillis()
        if (now < unlockGraceUntil) {
            main.postDelayed(relock, unlockGraceUntil - now)
            return
        }
        if (unlocked !in visibleApps()) prefs.unlockedPkg = null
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

        if (prefs.gatePkg != pkg) {
            prefs.gatePkg = pkg
            prefs.answered = 0
        }

        val deckId = prefs.deckId
        val openAnki = {
            runCatching { startActivity(AnkiApi.reviewIntent(deckId)) }
                .onFailure { say("Could not open AnkiDroid: ${it.message}") }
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
        prefs.unlockedPkg = pkg
        prefs.gatePkg = null
        prefs.answered = 0
        unlockGraceUntil = SystemClock.uptimeMillis() + UNLOCK_GRACE_MS
        say(message)
        packageManager.getLaunchIntentForPackage(pkg)?.let {
            it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            runCatching { startActivity(it) }
        }
    }

    // ---- Helpers ------------------------------------------------------------------------

    /** e.g. `4 "Easy" cards left`, shown after every answer. */
    private fun progressText(pkg: String): String {
        val left = (prefs.required - prefs.answered).coerceAtLeast(1)
        val ratings = if (left == 1) "rating" else "ratings"
        val name = RATING_NAMES[prefs.minEase] ?: "Easy"
        // Easy is the top rating, so "or higher" would be meaningless there.
        val rating = if (prefs.minEase >= 4) name else "$name or higher"
        return "$left $rating $ratings left to unlock ${label(pkg)}"
    }

    private fun label(pkg: String): String = runCatching {
        packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, 0)).toString()
    }.getOrDefault(pkg)

    private fun say(text: String) {
        main.post { runCatching { banner.show(text) }.onFailure { Log.w(TAG, "banner", it) } }
    }

    companion object {
        private val RATING_NAMES = mapOf(1 to "Again", 2 to "Hard", 3 to "Good", 4 to "Easy")
        private const val TAG = "AnkiGate"
        private const val REDIRECT_COOLDOWN_MS = 700L
        private const val RELOCK_DELAY_MS = 800L
        private const val UNLOCK_GRACE_MS = 4000L
        private const val SPLIT_EXIT_DELAY_MS = 450L
        private const val LEARN_LABELS_DELAY_MS = 400L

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
