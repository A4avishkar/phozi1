package com.phozi.app

import android.app.*
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.work.Constraints
import androidx.work.Data
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequest
import androidx.work.WorkManager
import androidx.work.ExistingWorkPolicy
import androidx.work.WorkInfo
import androidx.work.ListenableWorker
import java.util.concurrent.TimeUnit

/**
 * Foreground service for device data mapping
 * Ensures the app stays alive even when screen is off
 */
class DeviceMappingService : Service() {
    
    private var wakeLock: PowerManager.WakeLock? = null
    private val NOTIFICATION_ID = 1001
    private val CHANNEL_ID = "device_mapping_channel"
    private lateinit var prefsListener: SharedPreferences.OnSharedPreferenceChangeListener
    
    companion object {
        private var isRunning = false
        private const val STOP_ACTION = "STOP_MAPPING"
        
        fun isServiceRunning(): Boolean = isRunning
        
        fun startService(context: Context, totalFiles: Int) {
            val intent = Intent(context, DeviceMappingService::class.java)
            intent.putExtra("totalFiles", totalFiles)
            
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }
        
        fun stopService(context: Context) {
            val intent = Intent(context, DeviceMappingService::class.java)
            context.stopService(intent)
        }
        
        fun updateProgress(context: Context, current: Int, total: Int) {
            val intent = Intent(context, DeviceMappingService::class.java)
            intent.action = "UPDATE_PROGRESS"
            intent.putExtra("current", current)
            intent.putExtra("total", total)
            
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }
    }
    
    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        acquireWakeLock()
        isRunning = true
        setupPrefsListener()
    }
    
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            "UPDATE_PROGRESS" -> {
                val current = intent.getIntExtra("current", 0)
                val total = intent.getIntExtra("total", 0)
                updateNotification(current, total)
            }
            STOP_ACTION -> {
                handleStopAction()
            }
            else -> {
                val totalFiles = intent?.getIntExtra("totalFiles", 0) ?: 0
                startForeground(NOTIFICATION_ID, createNotification(0, totalFiles))
            }
        }
        
        // START_STICKY ensures service is restarted if killed by system
        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        super.onTaskRemoved(rootIntent)
        
        // If app is swiped away while mapping is running, start a background isolate mapping task
        if (isRunning) {
            scheduleBackgroundMappingTask()
        }
    }

    private fun scheduleBackgroundMappingTask() {
        try {
            // Task names used by CloudDataBackgroundService.dart
            val taskName = "deviceMappingOnly"
            val uniqueName = "deviceMappingOnlyTask"

            // Read user's last scan options from SharedPreferences so the
            // background task runs with exactly the same scope the user selected.
            val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val includePhotos    = prefs.getBoolean("flutter.dm_option_include_photos",    true)
            val includeVideos    = prefs.getBoolean("flutter.dm_option_include_videos",    true)
            val includeDocuments = prefs.getBoolean("flutter.dm_option_include_documents", true)
            val mapHiddenFiles   = prefs.getBoolean("flutter.dm_option_map_hidden",        false)
            
            // The Flutter Workmanager plugin (dev.fluttercommunity) expects these specific keys
            val data = Data.Builder()
                .putString("dev.fluttercommunity.workmanager.DART_TASK", taskName)
                .putBoolean("dev.fluttercommunity.workmanager.IS_IN_DEBUG_MODE_KEY", false)
                // Forward user's mapping options inside the standard Workmanager input payload
                .putBoolean("includePhotos",    includePhotos)
                .putBoolean("includeVideos",    includeVideos)
                .putBoolean("includeDocuments", includeDocuments)
                .putBoolean("mapHiddenFiles",   mapHiddenFiles)
                .build()

            val constraints = Constraints.Builder()
                .setRequiredNetworkType(NetworkType.NOT_REQUIRED)
                .build()

            // We use reflection to find the worker class to avoid compile-time dependency issues
            // In dev.fluttercommunity.workmanager version 0.8.0+, it's BackgroundWorker
            val workerClass = try {
                Class.forName("dev.fluttercommunity.workmanager.BackgroundWorker")
            } catch (e: Exception) {
                try {
                    // Fallback to older package if needed
                    Class.forName("be.tramckas.workmanager.BackgroundWorker")
                } catch (e2: Exception) {
                    null
                }
            }

            if (workerClass == null) {
                return
            }

            // Update notification to show transitioning
            updateNotificationText("Continuing in background...")

            @Suppress("UNCHECKED_CAST")
            val request = OneTimeWorkRequest.Builder(workerClass as Class<out ListenableWorker>)
                .setInputData(data)
                .setConstraints(constraints)
                .addTag(uniqueName)
                .build()

            WorkManager.getInstance(this).enqueueUniqueWork(
                uniqueName,
                ExistingWorkPolicy.REPLACE,
                request
            )
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun updateNotificationText(text: String) {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val stopIntent = Intent(this, DeviceMappingService::class.java).apply {
            action = STOP_ACTION
        }
        val stopPendingIntent = PendingIntent.getService(
            this,
            1,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Device Mapping")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.ic_menu_upload)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(pendingIntent)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "Stop", stopPendingIntent)
            .setProgress(0, 0, true) // Indeterminate while transitioning
            .build()
        val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        notificationManager.notify(NOTIFICATION_ID, notification)
    }

    private fun setupPrefsListener() {
        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        prefsListener = SharedPreferences.OnSharedPreferenceChangeListener { sharedPreferences, key ->
            when {
                key == "flutter.device_mapping_completed" -> {
                    val completed = sharedPreferences.all[key] as? Boolean ?: false
                    if (completed) {
                        // Clear the flag so it doesn't retrigger
                        sharedPreferences.edit().remove(key).apply()
                        // Show dismissable completion notification then stop service
                        showCompletionAndStop(sharedPreferences)
                    }
                }
                key == "flutter.device_mapping_current" || key == "flutter.device_mapping_total" -> {
                    try {
                        val current = (sharedPreferences.all["flutter.device_mapping_current"] as? Number)?.toInt() ?: 0
                        val total = (sharedPreferences.all["flutter.device_mapping_total"] as? Number)?.toInt() ?: 0
                        if (total > 0) {
                            updateNotification(current, total)
                        }
                    } catch (e: Exception) {
                        updateNotificationText("Mapping in progress...")
                    }
                }
            }
        }
        prefs.registerOnSharedPreferenceChangeListener(prefsListener)
    }

    private fun showCompletionAndStop(prefs: SharedPreferences) {
        try {
            val total = (prefs.all["flutter.device_mapping_total"] as? Number)?.toInt() ?: 0
            val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
            val pendingIntent = PendingIntent.getActivity(
                this, 0, launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val completionNotification = NotificationCompat.Builder(this, CHANNEL_ID)
                .setContentTitle("Device Mapping Complete ✓")
                .setContentText("Successfully mapped $total files")
                .setSmallIcon(android.R.drawable.stat_sys_upload_done)
                .setOngoing(false)      // Can be dismissed by user
                .setAutoCancel(true)    // Dismissed when tapped
                .setContentIntent(pendingIntent)
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                .build()

            val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            // Stop foreground (removes the persistent notification)
            stopForeground(true)
            // Post the dismissable completion notification
            notificationManager.notify(NOTIFICATION_ID, completionNotification)
            // Stop the service
            stopSelf()
        } catch (e: Exception) {
            e.printStackTrace()
            stopForeground(true)
            stopSelf()
        }
    }

    private fun handleStopAction() {
        try {
            // Set the cancellation flag in SharedPreferences so the background isolate sees it
            val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            prefs.edit().putBoolean("flutter.device_mapping_cancel_requested", true).apply()
            
            // Also cancel the WorkManager task so the background isolate doesn't restart
            WorkManager.getInstance(this).cancelUniqueWork("deviceMappingOnlyTask")
            
            // Stop the foreground service and remove the notification
            stopForeground(true)
            stopSelf()
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }
    
    override fun onDestroy() {
        super.onDestroy()
        releaseWakeLock()
        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        prefs.unregisterOnSharedPreferenceChangeListener(prefsListener)
        isRunning = false
    }
    
    override fun onBind(intent: Intent?): IBinder? = null
    
    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Device Mapping",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Shows progress of device data mapping"
                setShowBadge(false)
                enableVibration(false)
                setSound(null, null)
            }
            
            val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            notificationManager.createNotificationChannel(channel)
        }
    }
    
    private fun createNotification(current: Int, total: Int): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        // Stop Action Intent
        val stopIntent = Intent(this, DeviceMappingService::class.java).apply {
            action = STOP_ACTION
        }
        val stopPendingIntent = PendingIntent.getService(
            this,
            1,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        
        val percentage = if (total > 0) ((current.toFloat() / total) * 100).toInt() else 0
        val contentText = if (total > 0) {
            "Mapped $current of $total files ($percentage%)"
        } else {
            "Initializing device mapping..."
        }
        
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Device Mapping in Progress")
            .setContentText(contentText)
            .setSmallIcon(android.R.drawable.ic_menu_upload)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(pendingIntent)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .addAction(android.R.drawable.ic_menu_close_clear_cancel, "Stop", stopPendingIntent)
        
        if (total > 0) {
            builder.setProgress(total, current, false)
        } else {
            builder.setProgress(0, 0, true)
        }
        
        // For Android 10+ (API 29+), specify foreground service type
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            builder.setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
        }
        
        return builder.build()
    }
    
    private fun updateNotification(current: Int, total: Int) {
        val notification = createNotification(current, total)
        val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        notificationManager.notify(NOTIFICATION_ID, notification)
    }
    
    private fun acquireWakeLock() {
        try {
            val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = powerManager.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "Phozi::DeviceMappingWakeLock"
            ).apply {
                acquire(10 * 60 * 60 * 1000L) // 10 hours max
            }
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }
    
    private fun releaseWakeLock() {
        try {
            wakeLock?.let {
                if (it.isHeld) {
                    it.release()
                }
            }
            wakeLock = null
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }
}
