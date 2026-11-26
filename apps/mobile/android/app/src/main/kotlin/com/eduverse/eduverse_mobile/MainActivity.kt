package com.eduverse.eduverse_mobile

import android.os.Build
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var workspaceArmed = false
    private var originallySecure = false
    private var foreground = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "eduverse/workspace_capture",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "arm" -> {
                    armWorkspace()
                    result.success(true)
                }
                "foregroundReady" -> {
                    if (workspaceArmed && foreground) result.success(true)
                    else result.error("capture_unavailable", null, null)
                }
                "disarm" -> {
                    if (foreground) {
                        disarmWorkspace()
                        result.success(true)
                    } else {
                        result.error("capture_unavailable", null, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onResume() {
        super.onResume()
        foreground = true
    }

    override fun onPause() {
        foreground = false
        super.onPause()
    }

    private fun armWorkspace() {
        val secure = WindowManager.LayoutParams.FLAG_SECURE
        if (!workspaceArmed) {
            originallySecure = (window.attributes.flags and secure) != 0
        }
        window.addFlags(secure)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(false)
        }
        workspaceArmed = true
    }

    private fun disarmWorkspace() {
        if (!workspaceArmed) return
        if (!originallySecure) {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(true)
        }
        workspaceArmed = false
    }
}
