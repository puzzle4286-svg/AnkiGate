package io.github.puzzle4286svg.anki_gate

import android.content.ComponentName
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Build
import android.provider.Settings
import android.telecom.TelecomManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/** Hosts the Flutter settings UI and answers its questions over a method channel. */
class MainActivity : FlutterActivity() {

    private val io = Executors.newSingleThreadExecutor()
    private var pendingPermission: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val prefs = GatePrefs(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(
                        mapOf(
                            "serviceEnabled" to isServiceEnabled(),
                            "ankiInstalled" to AnkiApi.isInstalled(this),
                            "ankiPermission" to AnkiApi.hasPermission(this),
                        )
                    )

                    "requestAnkiPermission" -> {
                        if (AnkiApi.hasPermission(this)) {
                            result.success(true)
                        } else {
                            pendingPermission = result
                            requestPermissions(arrayOf(AnkiApi.PERMISSION), PERMISSION_REQUEST)
                        }
                    }

                    "setIconStyle" -> {
                        IconStyle.request(call.arguments as String)
                        result.success(null)
                    }

                    "setBannerColors" -> {
                        call.argument<Number>("background")?.let { prefs.bannerBackground = it.toInt() }
                        call.argument<Number>("text")?.let { prefs.bannerText = it.toInt() }
                        result.success(null)
                    }

                    "openAccessibilitySettings" -> {
                        startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                        result.success(null)
                    }

                    "decks" -> background(result) {
                        AnkiApi.decks(this).map {
                            mapOf("id" to it.id, "name" to it.name, "due" to it.due)
                        }
                    }

                    "apps" -> background(result) { launchableApps() }

                    "settings" -> result.success(
                        mapOf(
                            "deckId" to prefs.deckId,
                            "deckName" to prefs.deckName,
                            "blocked" to prefs.blocked.toList(),
                            "required" to prefs.required,
                            "minEase" to prefs.minEase,
                            "unlockSeconds" to prefs.unlockSeconds,
                            "scheduleOn" to prefs.scheduleOn,
                            "scheduleStart" to prefs.scheduleStart,
                            "scheduleEnd" to prefs.scheduleEnd,
                            "showPopup" to prefs.showPopup,
                            "popupX" to prefs.popupX.toDouble(),
                            "popupY" to prefs.popupY.toDouble(),
                        )
                    )

                    "saveSettings" -> {
                        call.argument<Number>("deckId")?.let { prefs.deckId = it.toLong() }
                        call.argument<String>("deckName")?.let { prefs.deckName = it }
                        call.argument<List<String>>("blocked")?.let { prefs.blocked = it.toSet() }
                        call.argument<Int>("required")?.let { prefs.required = it }
                        call.argument<Int>("minEase")?.let { prefs.minEase = it }
                        call.argument<Int>("unlockSeconds")?.let { prefs.unlockSeconds = it }
                        call.argument<Boolean>("scheduleOn")?.let { prefs.scheduleOn = it }
                        call.argument<Int>("scheduleStart")?.let { prefs.scheduleStart = it }
                        call.argument<Int>("scheduleEnd")?.let { prefs.scheduleEnd = it }
                        call.argument<Boolean>("showPopup")?.let { prefs.showPopup = it }
                        call.argument<Number>("popupX")?.let { prefs.popupX = it.toFloat() }
                        call.argument<Number>("popupY")?.let { prefs.popupY = it.toFloat() }
                        result.success(null)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onStop() {
        super.onStop()
        // Swap the launcher icon only once AnkiGate is off screen (see IconStyle).
        IconStyle.applyPending(this)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == PERMISSION_REQUEST) {
            pendingPermission?.success(
                grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
            )
            pendingPermission = null
        }
    }

    private fun isServiceEnabled(): Boolean {
        val enabled = Settings.Secure.getString(
            contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
        ) ?: return false
        val me = ComponentName(this, GateService::class.java)
        return enabled.split(':').any {
            ComponentName.unflattenFromString(it) == me
        }
    }

    private fun launchableApps(): List<Map<String, Any>> {
        val pm = packageManager
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val skip = setOf(packageName, AnkiApi.PACKAGE)
        val essential = essentialApps()
        return pm.queryIntentActivities(intent, 0)
            .map { it.activityInfo.packageName }
            .distinct()
            .filter { it !in skip }
            .mapNotNull { pkg ->
                runCatching {
                    val info = pm.getApplicationInfo(pkg, 0)
                    mapOf(
                        "package" to pkg,
                        "label" to pm.getApplicationLabel(info).toString(),
                        "icon" to iconPng(pm.getApplicationIcon(info)),
                        "essential" to (pkg in essential || isStockTool(info)),
                    )
                }.getOrNull()
            }
            .sortedBy { (it["label"] as String).lowercase() }
    }

    /**
     * A tool that came with the phone and was never updated, like the calculator, clock
     * or file manager: hidden from the list like the [essentialApps]. Apps such as Chrome
     * or YouTube get updates or have a category, so they still show.
     */
    private fun isStockTool(info: ApplicationInfo): Boolean {
        val stock = info.flags and ApplicationInfo.FLAG_SYSTEM != 0 &&
            info.flags and ApplicationInfo.FLAG_UPDATED_SYSTEM_APP == 0
        val category = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) info.category
        else ApplicationInfo.CATEGORY_UNDEFINED
        return stock && category in setOf(
            ApplicationInfo.CATEGORY_UNDEFINED,
            ApplicationInfo.CATEGORY_PRODUCTIVITY,
            ApplicationInfo.CATEGORY_ACCESSIBILITY,
        )
    }

    /** Apps "Select all" leaves alone: phone, settings and the home screen. */
    private fun essentialApps(): Set<String> {
        val out = mutableSetOf("com.android.settings")
        runCatching {
            (getSystemService(TELECOM_SERVICE) as TelecomManager).defaultDialerPackage
        }.getOrNull()?.let(out::add)
        val home = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        packageManager.resolveActivity(home, PackageManager.MATCH_DEFAULT_ONLY)
            ?.activityInfo?.packageName?.let(out::add)
        return out
    }

    private fun iconPng(drawable: android.graphics.drawable.Drawable): ByteArray {
        val size = 96
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        drawable.setBounds(0, 0, size, size)
        drawable.draw(canvas)
        return ByteArrayOutputStream().use {
            bmp.compress(Bitmap.CompressFormat.PNG, 100, it)
            it.toByteArray()
        }
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        io.execute {
            val outcome = runCatching(work)
            runOnUiThread {
                outcome.fold(
                    onSuccess = { result.success(it) },
                    onFailure = { result.error("failed", it.message, null) },
                )
            }
        }
    }

    companion object {
        private const val CHANNEL = "anki_gate/native"
        private const val PERMISSION_REQUEST = 41
    }
}
