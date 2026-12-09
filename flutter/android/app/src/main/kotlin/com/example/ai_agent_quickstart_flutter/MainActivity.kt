package com.example.ai_agent_quickstart_flutter

import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "quickstart/camera")
            .setMethodCallHandler { call, result ->
                if (call.method != "positions") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                result.success(
                    mapOf(
                        "front" to packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_FRONT),
                        "back" to packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA),
                    ),
                )
            }
    }
}
