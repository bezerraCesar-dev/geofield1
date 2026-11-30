package com.example.flutter_background_location

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.database.sqlite.SQLiteDatabase
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import java.io.File

/**
 * Foreground service that records location to SQLite at a configurable interval.
 * Works when app is in background or closed. No network required.
 */
class LocationTrackingService : Service() {

    private var locationManager: LocationManager? = null
    private var db: SQLiteDatabase? = null
    private var dbPath: String? = null
    private var sessionId: String? = null
    private var intervalMs: Long = INTERVAL_MS_DEFAULT
    private var notificationChannelId: String = CHANNEL_ID_DEFAULT
    private var notificationTitle: String = "Location tracking"
    private var notificationBody: String = "Recording your position."

    private val locationListener = LocationListener { location ->
        insertLocation(location)
    }

    override fun onCreate() {
        super.onCreate()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                dbPath = intent.getStringExtra(EXTRA_DB_PATH)
                sessionId = intent.getStringExtra(EXTRA_SESSION_ID)
                intervalMs = intent.getLongExtra(EXTRA_INTERVAL_MS, INTERVAL_MS_DEFAULT)
                notificationChannelId = intent.getStringExtra(EXTRA_NOTIFICATION_CHANNEL_ID) ?: CHANNEL_ID_DEFAULT
                notificationTitle = intent.getStringExtra(EXTRA_NOTIFICATION_TITLE) ?: notificationTitle
                notificationBody = intent.getStringExtra(EXTRA_NOTIFICATION_BODY) ?: notificationBody
                val accuracyStr = intent.getStringExtra(EXTRA_ACCURACY) ?: "high"
                if (!dbPath.isNullOrBlank()) {
                    openDatabase()
                    createNotificationChannel()
                    startForeground(NOTIFICATION_ID, createNotification())
                    startLocationUpdates(accuracyStr)
                } else {
                    stopSelf()
                }
            }
            ACTION_STOP -> {
                stopLocationUpdates()
                closeDatabase()
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        stopLocationUpdates()
        closeDatabase()
        super.onDestroy()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                notificationChannelId,
                notificationTitle,
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = notificationBody
                setShowBadge(false)
            }
            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(channel)
        }
    }

    private fun createNotification(): Notification {
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            packageManager.getLaunchIntentForPackage(packageName),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return NotificationCompat.Builder(this, notificationChannelId)
            .setContentTitle(notificationTitle)
            .setContentText(notificationBody)
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setContentIntent(pendingIntent)
            .setOngoing(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .build()
    }

    private fun openDatabase() {
        try {
            val path = dbPath ?: return
            val file = File(path)
            if (file.parentFile?.exists() != true) {
                file.parentFile?.mkdirs()
            }
            db = SQLiteDatabase.openOrCreateDatabase(path, null)
            db?.execSQL(CREATE_TABLE_SQL)
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun closeDatabase() {
        try {
            db?.close()
        } catch (_: Exception) { }
        db = null
    }

    private fun insertLocation(location: Location) {
        try {
            val acc = if (location.hasAccuracy()) location.accuracy.toDouble() else null
            val alt = if (location.hasAltitude()) location.altitude else null
            val spd = if (location.hasSpeed()) location.speed.toDouble() else null
            val bear = if (location.hasBearing()) location.bearing.toDouble() else null
            val prov = location.provider
            db?.execSQL(
                """
                INSERT INTO locations (latitude, longitude, timestamp, accuracy, altitude, speed, bearing, provider, session_id)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """.trimIndent(),
                arrayOf<Any?>(
                    location.latitude,
                    location.longitude,
                    System.currentTimeMillis(),
                    acc,
                    alt,
                    spd,
                    bear,
                    prov,
                    sessionId
                )
            )
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun startLocationUpdates(accuracyStr: String) {
        locationManager = getSystemService(LOCATION_SERVICE) as LocationManager
        val hasGps = locationManager?.isProviderEnabled(LocationManager.GPS_PROVIDER) == true
        val provider = if (hasGps) LocationManager.GPS_PROVIDER else LocationManager.FUSED_PROVIDER
        val accuracy = when (accuracyStr) {
            "high" -> android.location.Criteria.ACCURACY_FINE
            "medium" -> android.location.Criteria.ACCURACY_COARSE
            else -> android.location.Criteria.ACCURACY_FINE
        }
        val minDistance = 0f
        try {
            locationManager?.requestLocationUpdates(
                provider,
                intervalMs,
                minDistance,
                locationListener,
                Looper.getMainLooper()
            )
        } catch (e: SecurityException) {
            e.printStackTrace()
        }
    }

    private fun stopLocationUpdates() {
        try {
            locationManager?.removeUpdates(locationListener)
        } catch (_: SecurityException) { }
        locationManager = null
    }

    companion object {
        private const val CHANNEL_ID_DEFAULT = "flutter_background_location_channel"
        private const val NOTIFICATION_ID = 1001
        private const val INTERVAL_MS_DEFAULT = 60_000L

        const val ACTION_START = "com.example.flutter_background_location.START"
        const val ACTION_STOP = "com.example.flutter_background_location.STOP"
        const val EXTRA_DB_PATH = "db_path"
        const val EXTRA_SESSION_ID = "session_id"
        const val EXTRA_INTERVAL_MS = "interval_ms"
        const val EXTRA_ACCURACY = "accuracy"
        const val EXTRA_NOTIFICATION_CHANNEL_ID = "notification_channel_id"
        const val EXTRA_NOTIFICATION_TITLE = "notification_title"
        const val EXTRA_NOTIFICATION_BODY = "notification_body"

        private const val CREATE_TABLE_SQL = """
            CREATE TABLE IF NOT EXISTS locations (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                latitude REAL NOT NULL,
                longitude REAL NOT NULL,
                timestamp INTEGER NOT NULL,
                accuracy REAL,
                altitude REAL,
                speed REAL,
                bearing REAL,
                provider TEXT,
                session_id TEXT
            )
        """
    }
}
