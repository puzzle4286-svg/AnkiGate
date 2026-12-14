package io.github.puzzle4286svg.anki_gate

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.TextView

/**
 * A short, one-line message pill near the top of the screen, drawn as an accessibility overlay.
 *
 * Used instead of Toasts: Android 13+ hides an app's background Toasts when its
 * notifications are off, while an accessibility overlay needs no extra permission.
 * It never takes touches, so it can't get in the way of answering.
 */
class Banner(private val service: AccessibilityService, private val prefs: GatePrefs) {

    private val main = Handler(Looper.getMainLooper())
    private val wm = service.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private var view: TextView? = null
    private var params: WindowManager.LayoutParams? = null
    private val hide = Runnable { remove() }

    fun show(text: String) {
        val v = view ?: create().also { view = it }
        v.text = text
        // In the colours of AnkiGate's theme, slightly see-through.
        v.setTextColor(prefs.bannerText)
        (v.background as GradientDrawable).setColor(
            (prefs.bannerBackground and 0x00FFFFFF) or (0xF5 shl 24)
        )
        place(v)
        main.removeCallbacks(hide)
        main.postDelayed(hide, SHOW_MS)
    }

    fun remove() {
        main.removeCallbacks(hide)
        view?.let { runCatching { wm.removeView(it) } }
        view = null
        params = null
    }

    private fun create(): TextView {
        val dp = { v: Float ->
            TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, service.resources.displayMetrics
            ).toInt()
        }
        val v = TextView(service).apply {
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            // Always one line: too long a message is cut off with "…" rather than wrapped.
            isSingleLine = true
            ellipsize = TextUtils.TruncateAt.END
            maxWidth = service.resources.displayMetrics.widthPixels - dp(32f)
            setPadding(dp(12f), dp(5f), dp(12f), dp(5f))
            background = GradientDrawable().apply {
                cornerRadius = dp(14f).toFloat()
            }
            elevation = dp(6f).toFloat()
        }
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
        }
        this.params = params
        wm.addView(v, params)
        return v
    }

    /**
     * Puts the popup's centre where the user chose in Settings (fractions of the
     * screen), keeping it [MARGIN_DP] clear of the edges.
     */
    private fun place(v: TextView) {
        val p = params ?: return
        val metrics = service.resources.displayMetrics
        val w = metrics.widthPixels
        val h = metrics.heightPixels
        val margin = TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP, MARGIN_DP, metrics
        ).toInt()
        v.measure(
            View.MeasureSpec.makeMeasureSpec(w - 2 * margin, View.MeasureSpec.AT_MOST),
            View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED),
        )
        fun edge(fraction: Float, size: Int, screen: Int): Int {
            val max = screen - size - margin
            return if (max < margin) (screen - size) / 2
            else (fraction * screen - size / 2f).toInt().coerceIn(margin, max)
        }
        p.x = edge(prefs.popupX, v.measuredWidth, w)
        p.y = edge(prefs.popupY, v.measuredHeight, h)
        runCatching { wm.updateViewLayout(v, p) }
    }

    private companion object {
        const val SHOW_MS = 2500L
        const val MARGIN_DP = 16f
    }
}
