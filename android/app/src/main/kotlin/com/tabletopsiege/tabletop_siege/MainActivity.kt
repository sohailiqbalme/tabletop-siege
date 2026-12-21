package com.tabletopsiege.tabletop_siege

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val prefs = getSharedPreferences("controls", MODE_PRIVATE)
        MethodChannel(engine.dartExecutor.binaryMessenger, "siege/local").setMethodCallHandler { call, result ->
            when (call.method) {
                "read" -> result.success(if (prefs.contains("mode")) prefs.all else null)
                "save" -> {
                    val edit = prefs.edit()
                    (call.arguments as Map<*, *>).forEach { (key, value) ->
                        when (value) {
                            is Boolean -> edit.putBoolean(key as String, value)
                            is String -> edit.putString(key as String, value)
                            is Number -> edit.putFloat(key as String, value.toFloat())
                        }
                    }
                    edit.apply()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
