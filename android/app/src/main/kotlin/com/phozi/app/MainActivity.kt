package com.phozi.app

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterActivity() {
    private val CHANNEL = "com.phozi.app/foreground_service"
    
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "startService" -> {
                    val totalFiles = call.argument<Int>("totalFiles") ?: 0
                    DeviceMappingService.startService(this, totalFiles)
                    result.success(true)
                }
                "updateProgress" -> {
                    val current = call.argument<Int>("current") ?: 0
                    val total = call.argument<Int>("total") ?: 0
                    DeviceMappingService.updateProgress(this, current, total)
                    result.success(null)
                }
                "stopService" -> {
                    DeviceMappingService.stopService(this)
                    result.success(null)
                }
                "isServiceRunning" -> {
                    result.success(DeviceMappingService.isServiceRunning())
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }
}
