package com.tabletopsiege.tabletop_siege

import android.app.ActivityManager
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorManager
import android.net.wifi.WifiManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null
    private var visionController: NativeVisionController? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        visionController = try { NativeVisionController(this, engine) } catch (_: Throwable) { null }
        val prefs = getSharedPreferences("controls", MODE_PRIVATE)
        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager

        MethodChannel(engine.dartExecutor.binaryMessenger, "siege/local")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "read" -> {
                        val all = prefs.all
                        result.success(if (all.isEmpty()) null else all)
                    }
                    "save" -> {
                        val args = call.arguments as? Map<*, *>
                        if (args == null) {
                            result.error("INVALID_ARGS", "Expected a Map", null)
                            return@setMethodCallHandler
                        }
                        val edit = prefs.edit()
                        args.forEach { (key, value) ->
                            val k = key as? String ?: return@forEach
                            when (value) {
                                is Boolean -> edit.putBoolean(k, value)
                                is String -> edit.putString(k, value)
                                is Number -> edit.putFloat(k, value.toFloat())
                            }
                        }
                        edit.apply()
                        result.success(null)
                    }
                    "multicast" -> {
                        val enable = (call.arguments as? Boolean) ?: false
                        try {
                            if (enable) {
                                if (multicastLock == null && wifi != null) {
                                    multicastLock = wifi.createMulticastLock("tabletop_siege_lan").apply {
                                        setReferenceCounted(false)
                                    }
                                }
                                if (multicastLock?.isHeld == false) {
                                    multicastLock?.acquire()
                                }
                            } else if (multicastLock?.isHeld == true) {
                                multicastLock?.release()
                            }
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "deviceInfo" -> result.success(readDeviceInfo())
                    else -> result.notImplemented()
                }
            }
    }

    private fun readDeviceInfo(): Map<String, Any> {
        val am = getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
        val memInfo = ActivityManager.MemoryInfo()
        am?.getMemoryInfo(memInfo)
        val totalRamMb = (memInfo.totalMem / (1024L * 1024L)).toInt()
        val availRamMb = (memInfo.availMem / (1024L * 1024L)).toInt()
        val lowRam = am?.isLowRamDevice ?: false
        val glesVersion = am?.deviceConfigurationInfo?.glEsVersion ?: "unknown"

        val sm = getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        val pm = packageManager

        val arCoreInstalled = try {
            pm.getPackageInfo("com.google.ar.core", 0)
            true
        } catch (_: PackageManager.NameNotFoundException) {
            false
        } catch (_: Exception) {
            false
        }

        return mapOf(
            "manufacturer" to Build.MANUFACTURER,
            "model" to Build.MODEL,
            "sdkInt" to Build.VERSION.SDK_INT,
            "cpuCores" to Runtime.getRuntime().availableProcessors(),
            "totalRamMb" to totalRamMb,
            "availRamMb" to availRamMb,
            "lowRamDevice" to lowRam,
            "glesVersion" to glesVersion,
            "hasBackCamera" to pm.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY),
            "hasGyroscope" to (sm?.getDefaultSensor(Sensor.TYPE_GYROSCOPE) != null),
            "hasAccelerometer" to (sm?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) != null),
            "hasMagnetometer" to (sm?.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD) != null),
            "hasMicrophone" to pm.hasSystemFeature(PackageManager.FEATURE_MICROPHONE),
            "arCoreInstalled" to arCoreInstalled,
        )
    }

    override fun onDestroy() {
        try { visionController?.dispose() } catch (_: Throwable) {}
        visionController = null
        try {
            if (multicastLock?.isHeld == true) {
                multicastLock?.release()
            }
        } catch (_: Exception) {
        }
        multicastLock = null
        super.onDestroy()
    }
}
