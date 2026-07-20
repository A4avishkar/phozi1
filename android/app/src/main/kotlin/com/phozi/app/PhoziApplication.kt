package com.phozi.app

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build

/**
 * Custom Application to create notification channels at process start.
 * Ensures backup notifications show when WorkManager runs with app killed.
 */
class PhoziApplication : Application() {

    override fun onCreate() {
        super.onCreate()
        createNotificationChannels()
    }

    private fun createNotificationChannels() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val notificationManager = getSystemService(NotificationManager::class.java)

            // Device mapping channel
            val mappingChannel = NotificationChannel(
                "device_mapping_channel",
                "Device Mapping",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Notifications for device data mapping progress"
                setShowBadge(false)
                enableVibration(false)
                setSound(null, null)
            }
            notificationManager.createNotificationChannel(mappingChannel)

            // Backup progress channel - IMPORTANCE_HIGH so it shows when app is in background
            val backupChannel = NotificationChannel(
                "manual_backup_channel",
                "Manual Backup",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Notifications for manual backup progress"
                setShowBadge(true)
                enableVibration(false)
                setSound(null, null)
            }
            notificationManager.createNotificationChannel(backupChannel)
        }
    }
}
