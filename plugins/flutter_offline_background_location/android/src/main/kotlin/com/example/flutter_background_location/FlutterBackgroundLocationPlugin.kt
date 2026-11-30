package com.example.flutter_background_location

import android.content.Context
import android.content.Intent
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

class FlutterBackgroundLocationPlugin : FlutterPlugin, MethodCallHandler {

    private lateinit var channel: MethodChannel
    private var applicationContext: Context? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        applicationContext = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL_NAME)
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        applicationContext = null
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        val ctx = applicationContext ?: run {
            result.error("UNAVAILABLE", "Application context not available", null)
            return
        }
        when (call.method) {
            "configure" -> {
                // Store config for service; service will read from intent extras on start
                result.success(null)
            }
            "initialize" -> {
                result.success(null)
            }
            "startLocationService" -> {
                val dbPath = call.argument<String>("dbPath")
                val sessionId = call.argument<String>("sessionId")
                val intervalMinutes = call.argument<Int>("intervalMinutes") ?: 1
                val accuracy = call.argument<String>("accuracy") ?: "high"
                val notificationChannelId = call.argument<String>("notificationChannelId") ?: "flutter_background_location_channel"
                val notificationTitle = call.argument<String>("notificationTitle") ?: "Location tracking"
                val notificationBody = call.argument<String>("notificationBody") ?: "Recording your position."
                if (dbPath.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "dbPath is required", null)
                    return
                }
                val intent = Intent(ctx, LocationTrackingService::class.java).apply {
                    action = LocationTrackingService.ACTION_START
                    putExtra(LocationTrackingService.EXTRA_DB_PATH, dbPath)
                    putExtra(LocationTrackingService.EXTRA_SESSION_ID, sessionId)
                    putExtra(LocationTrackingService.EXTRA_INTERVAL_MS, intervalMinutes * 60_000L)
                    putExtra(LocationTrackingService.EXTRA_ACCURACY, accuracy)
                    putExtra(LocationTrackingService.EXTRA_NOTIFICATION_CHANNEL_ID, notificationChannelId)
                    putExtra(LocationTrackingService.EXTRA_NOTIFICATION_TITLE, notificationTitle)
                    putExtra(LocationTrackingService.EXTRA_NOTIFICATION_BODY, notificationBody)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    ctx.startForegroundService(intent)
                } else {
                    ctx.startService(intent)
                }
                result.success(null)
            }
            "stopLocationService" -> {
                val intent = Intent(ctx, LocationTrackingService::class.java).apply {
                    action = LocationTrackingService.ACTION_STOP
                }
                ctx.startService(intent)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    companion object {
        private const val CHANNEL_NAME = "com.example.flutter_background_location/service"
    }
}
