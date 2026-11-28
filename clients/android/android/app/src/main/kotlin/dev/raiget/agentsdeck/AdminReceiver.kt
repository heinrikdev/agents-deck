package dev.raiget.agentsdeck

import android.app.admin.DeviceAdminReceiver

/// Makes the app the tablet's device owner, set once over USB:
/// `adb shell dpm set-device-owner dev.raiget.agentsdeck/.AdminReceiver`.
/// That is what allows kiosk mode (lock task) in MainActivity.
class AdminReceiver : DeviceAdminReceiver()
