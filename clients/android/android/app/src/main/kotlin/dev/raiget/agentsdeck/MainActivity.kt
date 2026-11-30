package dev.raiget.agentsdeck

import android.app.ActivityManager
import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.BatteryManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.os.Build
import android.os.Bundle
import android.util.Base64
import android.util.Log
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// The deck, full screen and always on, and the tablet's home screen.
///
/// Kiosk mode: once the app is device owner (see AdminReceiver), it pins
/// itself (lock task): no notification shade, no Home or Recents, no power
/// menu. Nothing on the screen leaves it.
///
/// Controlled from the Mac over USB with intent extras
/// (`adb shell am start -n dev.raiget.agentsdeck/.MainActivity --es <k> <v>`):
///  - bundle <base64 of agents.json>: the pairing, saved to files/agents.json
///  - host <ip>: the Mac's Wi-Fi address (sent by usb-link.sh)
///  - tunnel <deck-host>,<extras-host>: the Mac's Cloudflare Tunnel, the
///    way in away from home
///  - kiosk off | on: leave kiosk mode (to use the tablet's settings) or
///    go back to it
///  - owner clear: give up device owner (before uninstalling the app)
class MainActivity : FlutterActivity() {
    private val dpm by lazy { getSystemService(DevicePolicyManager::class.java) }
    private val admin by lazy { ComponentName(this, AdminReceiver::class.java) }
    private val prefs by lazy { getSharedPreferences("kiosk", MODE_PRIVATE) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        handle(intent)
    }

    /// The tablet's battery for the Claude panel's footer
    /// (`agentsdeck/battery` → `read`): level, charging, and what it takes to
    /// tell the time left (charge counter µAh, current µA, charge time ms).
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "agentsdeck/alert")
            .setMethodCallHandler { call, result ->
                if (call.method == "done") { alertDone(); result.success(null) } else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "agentsdeck/battery")
            .setMethodCallHandler { call, result ->
                if (call.method != "read") return@setMethodCallHandler result.notImplemented()
                val bm = getSystemService(BatteryManager::class.java)
                val sticky = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
                val status = sticky?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
                val plugged = (sticky?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0) != 0
                val chargeMs = if (Build.VERSION.SDK_INT >= 28) bm.computeChargeTimeRemaining() else -1L
                result.success(mapOf(
                    "level" to bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY),
                    "charging" to (status == BatteryManager.BATTERY_STATUS_CHARGING),
                    "full" to (status == BatteryManager.BATTERY_STATUS_FULL),
                    "plugged" to plugged,
                    "chargeMs" to chargeMs,
                    "counter" to bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER),
                    "current" to bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW),
                ))
            }
    }

    /// An agent finished (`agentsdeck/alert` → `done`): the notification
    /// sound, at the notification volume, and a short double buzz.
    private fun alertDone() {
        try {
            RingtoneManager.getRingtone(this, RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION))
                ?.apply {
                    audioAttributes = AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                }
                ?.play()
        } catch (e: Exception) {
            Log.w("agentsdeck", "alert sound: $e")
        }
        try {
            val vib = if (Build.VERSION.SDK_INT >= 31) {
                getSystemService(VibratorManager::class.java).defaultVibrator
            } else {
                @Suppress("DEPRECATION") getSystemService(Vibrator::class.java)
            }
            if (vib.hasVibrator()) {
                vib.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 80, 90, 80), -1))
            }
        } catch (e: Exception) {
            Log.w("agentsdeck", "alert buzz: $e")
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handle(intent)
    }

    override fun onResume() {
        super.onResume()
        applyKiosk()
    }

    private fun handle(intent: Intent?) {
        if (intent == null) return
        intent.getStringExtra("host")?.let { h ->
            intent.removeExtra("host")
            if (Regex("^[A-Za-z0-9.:-]{1,253}$").matches(h)) {
                File(filesDir, "host.txt").writeText(h)
            }
        }
        intent.getStringExtra("tunnel")?.let { t ->
            intent.removeExtra("tunnel")
            if (Regex("^[A-Za-z0-9.-]{1,253},[A-Za-z0-9.-]{1,253}$").matches(t)) {
                File(filesDir, "tunnel.txt").writeText(t)
            }
        }
        intent.getStringExtra("kiosk")?.let { k ->
            intent.removeExtra("kiosk")
            prefs.edit().putBoolean("on", k != "off").apply()
            applyKiosk()
        }
        intent.getStringExtra("owner")?.let { o ->
            intent.removeExtra("owner")
            if (o == "clear" && dpm.isDeviceOwnerApp(packageName)) {
                prefs.edit().putBoolean("on", false).apply()
                applyKiosk()
                dpm.clearPackagePersistentPreferredActivities(admin, packageName)
                dpm.clearDeviceOwnerApp(packageName)
            }
        }
        intent.getStringExtra("bundle")?.let { b64 ->
            intent.removeExtra("bundle")
            val json = try {
                String(Base64.decode(b64, Base64.DEFAULT), Charsets.UTF_8)
            } catch (_: IllegalArgumentException) {
                return@let
            }
            val tmp = File(filesDir, "agents.json.tmp")
            tmp.writeText(json)
            tmp.setReadable(false, false)
            tmp.setReadable(true, true)
            tmp.renameTo(File(filesDir, "agents.json"))
        }
    }

    private fun applyKiosk() {
        if (!dpm.isDeviceOwnerApp(packageName)) return
        val on = prefs.getBoolean("on", true)
        try {
            dpm.setLockTaskPackages(admin, if (on) arrayOf(packageName) else arrayOf())
            // Nothing but the app: no Home, Recents, notifications, status
            // bar info or power menu while pinned.
            dpm.setLockTaskFeatures(admin, DevicePolicyManager.LOCK_TASK_FEATURE_NONE)
            dpm.setStatusBarDisabled(admin, on)
            dpm.setKeyguardDisabled(admin, on)
            if (on) {
                val home = IntentFilter(Intent.ACTION_MAIN).apply {
                    addCategory(Intent.CATEGORY_HOME)
                    addCategory(Intent.CATEGORY_DEFAULT)
                }
                dpm.addPersistentPreferredActivity(
                    admin, home, ComponentName(this, MainActivity::class.java),
                )
                val am = getSystemService(ActivityManager::class.java)
                if (am.lockTaskModeState == ActivityManager.LOCK_TASK_MODE_NONE) {
                    startLockTask()
                }
            } else {
                stopLockTask()
            }
        } catch (e: Exception) {
            Log.w("agentsdeck", "kiosk: $e")
        }
    }

    // Home screen: Back does nothing.
    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {}
}
