package com.tabletopsiege.tabletop_siege

import android.content.Context
import android.net.wifi.WifiManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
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
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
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
