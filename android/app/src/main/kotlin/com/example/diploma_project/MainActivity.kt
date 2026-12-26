package com.example.diploma_project

import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: io.flutter.embedding.engine.FlutterEngine) {
        super.configureFlutterEngine(engine)
        io.flutter.plugin.common.MethodChannel(engine.dartExecutor.binaryMessenger, "movewell/lab")
            .setMethodCallHandler { call, result ->
                when {
                    call.method != "open" -> result.notImplemented()
                    android.os.Build.VERSION.SDK_INT < 34 -> result.error("API", "Android 14 required", null)
                    else -> {
                        startActivity(android.content.Intent(this, kz.movewell.MainActivity::class.java))
                        result.success(null)
                    }
                }
            }
    }
}
