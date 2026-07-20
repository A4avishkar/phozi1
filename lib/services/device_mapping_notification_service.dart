import 'package:flutter/foundation.dart';
import 'dart:io';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Service to manage foreground notifications for device mapping
/// Keeps the app alive even when screen is off
class DeviceMappingNotificationService {
  static final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();
  static bool _isInitialized = false;
  static const int _notificationId = 1001; // Unique ID for device mapping notifications
  static const String _channelId = 'device_mapping_channel';
  static const String _channelName = 'Device Mapping';
  static const String _mappingCancelFlagKey = 'device_mapping_cancel_requested';

  // ── Backup-specific constants ──────────────────────────────────────────────
  static const int _backupNotificationId = 1002;
  static const String _backupChannelId = 'manual_backup_channel';
  static const String _backupChannelName = 'Manual Backup';
  static const String _cancelFlagKey = 'manual_backup_cancel_requested';
  
  // ── Cloud Mapping constants ────────────────────────────────────────────────
  static const int _cloudNotificationId = 1003;
  static const String _cloudChannelId = 'cloud_mapping_channel';
  static const String _cloudChannelName = 'Cloud Mapping';
  static const String _cloudCancelFlagKey = 'cloud_mapping_cancel_requested';

  /// Initialize notification service
  static Future<void> initialize() async {
    if (_isInitialized) return;

    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('launcher_icon');

    const DarwinInitializationSettings initializationSettingsIOS =
        DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    const InitializationSettings initializationSettings =
        InitializationSettings(
      android: initializationSettingsAndroid,
      iOS: initializationSettingsIOS,
    );

    await _notifications.initialize(
      initializationSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) async {
        // Handle "Stop" action for manual backup notifications
        if (response.actionId == 'manual_backup_stop') {
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setBool(_cancelFlagKey, true);
            await cancelBackup();
            debugPrint('[BACKUP_NOTIF] Stop action received from notification');
          } catch (e) {
            debugPrint('[BACKUP_NOTIF] Failed to handle stop action: $e');
          }
        }
        
        // Handle "Stop" action for device mapping notifications
        if (response.actionId == 'device_mapping_stop') {
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setBool(_mappingCancelFlagKey, true);
            await cancel();
            debugPrint('[NOTIFICATION] Stop action received from device mapping notification');
          } catch (e) {
            debugPrint('[NOTIFICATION] Failed to handle stop action: $e');
          }
        }

        // Handle "Stop" action for cloud mapping notifications
        if (response.actionId == 'cloud_mapping_stop') {
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setBool(_cloudCancelFlagKey, true);
            await cancelCloudMapping();
            debugPrint('[CLOUD_NOTIF] Stop action received from notification');
          } catch (e) {
            debugPrint('[CLOUD_NOTIF] Failed to handle stop action: $e');
          }
        }
      },
    );

    // Create notification channels for Android
    if (Platform.isAndroid) {
      final androidImplementation = _notifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

      if (androidImplementation != null) {
        const AndroidNotificationChannel mappingChannel = AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: 'Notifications for device data mapping progress',
          importance: Importance.high,
          playSound: false,
          enableVibration: false,
          showBadge: false,
        );
        const AndroidNotificationChannel backupChannel = AndroidNotificationChannel(
          _backupChannelId,
          _backupChannelName,
          description: 'Notifications for manual backup progress',
          importance: Importance.high,
          playSound: false,
          enableVibration: false,
          showBadge: false,
        );
        const AndroidNotificationChannel cloudChannel = AndroidNotificationChannel(
          _cloudChannelId,
          _cloudChannelName,
          description: 'Notifications for cloud data mapping progress',
          importance: Importance.high,
          playSound: false,
          enableVibration: false,
          showBadge: false,
        );
        await androidImplementation.createNotificationChannel(mappingChannel);
        await androidImplementation.createNotificationChannel(backupChannel);
        await androidImplementation.createNotificationChannel(cloudChannel);
      }
    }

    _isInitialized = true;
    debugPrint('[NOTIFICATION] Device mapping notification service initialized');
  }

  /// Start foreground service notification
  static Future<void> startMapping({int totalFiles = 0}) async {
    await initialize();

    try {
      final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: 'Notifications for device data mapping progress',
        importance: Importance.high,
        priority: Priority.high,
        showWhen: true,
        ongoing: true, // Cannot be dismissed
        autoCancel: false,
        playSound: false,
        enableVibration: false,
        showProgress: true,
        maxProgress: totalFiles > 0 ? totalFiles : 100,
        progress: 0,
        indeterminate: totalFiles == 0,
        icon: 'launcher_icon',
        largeIcon: const DrawableResourceAndroidBitmap('launcher_icon'),
        actions: const <AndroidNotificationAction>[
          AndroidNotificationAction(
            'device_mapping_stop',
            'Stop',
            showsUserInterface: false,
            cancelNotification: true,
          ),
        ],
      );

      const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: false,
      );

      final NotificationDetails details = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      final String body = totalFiles > 0
          ? 'Mapping 0 of $totalFiles files...'
          : 'Initializing device mapping...';

      await _notifications.show(
        _notificationId,
        'Device Mapping in Progress',
        body,
        details,
      );

      // Also write to SharedPreferences for native service to pick up in background
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('device_mapping_current', 0);
      await prefs.setInt('device_mapping_total', totalFiles);

      debugPrint('[NOTIFICATION] Started device mapping notification (total: $totalFiles)');
    } catch (e) {
      debugPrint('[NOTIFICATION] Failed to start notification: $e');
    }
  }

  /// Update mapping progress
  static Future<void> updateProgress({
    required int current,
    required int total,
  }) async {
    if (!_isInitialized) await initialize();

    try {
      final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: 'Notifications for device data mapping progress',
        importance: Importance.high,
        priority: Priority.high,
        showWhen: true,
        ongoing: true,
        autoCancel: false,
        playSound: false,
        enableVibration: false,
        showProgress: true,
        maxProgress: total,
        progress: current,
        indeterminate: false,
        icon: 'launcher_icon',
        largeIcon: const DrawableResourceAndroidBitmap('launcher_icon'),
        actions: const <AndroidNotificationAction>[
          AndroidNotificationAction(
            'device_mapping_stop',
            'Stop',
            showsUserInterface: false,
            cancelNotification: true,
          ),
        ],
      );

      const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
        presentAlert: false, // Don't show alert on updates
        presentBadge: true,
        presentSound: false,
      );

      final NotificationDetails details = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      final percentage = total > 0 ? ((current / total) * 100).toStringAsFixed(0) : '0';
      final body = 'Mapped $current of $total files ($percentage%)';

      await _notifications.show(
        _notificationId,
        'Device Mapping in Progress',
        body,
        details,
      );

      // Also write to SharedPreferences for native service to pick up in background
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('device_mapping_current', current);
      await prefs.setInt('device_mapping_total', total);

      // Only log every 100 files to avoid spam
      if (current % 100 == 0 || current == total) {
        debugPrint('[NOTIFICATION] Updated progress: $current/$total ($percentage%)');
      }
    } catch (e) {
      debugPrint('[NOTIFICATION] Failed to update progress: $e');
    }
  }

  /// Show completion notification
  static Future<void> showCompletion({
    required int totalMapped,
    required int totalFiles,
  }) async {
    if (!_isInitialized) await initialize();

    try {
      const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: 'Notifications for device data mapping progress',
        importance: Importance.high,
        priority: Priority.high,
        showWhen: true,
        ongoing: false, // Can be dismissed
        autoCancel: true,
        playSound: false,
        enableVibration: false,
        icon: 'launcher_icon',
        largeIcon: const DrawableResourceAndroidBitmap('launcher_icon'),
      );

      const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: false,
      );

      final NotificationDetails details = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      await _notifications.show(
        _notificationId,
        'Device Mapping Complete',
        'Successfully mapped $totalMapped files',
        details,
      );

      debugPrint('[NOTIFICATION] Showed completion notification: $totalMapped files');
    } catch (e) {
      debugPrint('[NOTIFICATION] Failed to show completion: $e');
    }
  }

  /// Show error notification
  static Future<void> showError(String errorMessage) async {
    if (!_isInitialized) await initialize();

    try {
      const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: 'Notifications for device data mapping progress',
        importance: Importance.high,
        priority: Priority.high,
        showWhen: true,
        ongoing: false,
        autoCancel: true,
        playSound: true,
        enableVibration: true,
        icon: 'launcher_icon',
        largeIcon: const DrawableResourceAndroidBitmap('launcher_icon'),
      );

      const DarwinNotificationDetails iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );

      final NotificationDetails details = NotificationDetails(
        android: androidDetails,
        iOS: iosDetails,
      );

      await _notifications.show(
        _notificationId,
        'Device Mapping Failed',
        errorMessage,
        details,
      );

      debugPrint('[NOTIFICATION] Showed error notification: $errorMessage');
    } catch (e) {
      debugPrint('[NOTIFICATION] Failed to show error: $e');
    }
  }

  /// Cancel/dismiss notification
  static Future<void> cancel() async {
    try {
      await _notifications.cancel(_notificationId);
      
      // Clear progress keys
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('device_mapping_current');
      await prefs.remove('device_mapping_total');
      
      debugPrint('[NOTIFICATION] Cancelled device mapping notification');
    } catch (e) {
      debugPrint('[NOTIFICATION] Failed to cancel notification: $e');
    }
  }

  // ── Manual Backup Notification Methods ────────────────────────────────────

  /// Show persistent backup-in-progress notification
  static Future<void> startBackup({required String configName, int totalFiles = 0}) async {
    await initialize();
    try {
      final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        _backupChannelId,
        _backupChannelName,
        channelDescription: 'Notifications for manual backup progress',
        importance: Importance.high,
        priority: Priority.high,
        showWhen: true,
        ongoing: true,
        autoCancel: false,
        playSound: false,
        enableVibration: false,
        showProgress: true,
        progress: 0,
        indeterminate: totalFiles == 0,
        icon: 'launcher_icon',
        largeIcon: const DrawableResourceAndroidBitmap('launcher_icon'),
        actions: const <AndroidNotificationAction>[
          AndroidNotificationAction(
            'manual_backup_stop',
            'Stop',
            showsUserInterface: false,
            cancelNotification: true,
          ),
        ],
      );
      final details = NotificationDetails(android: androidDetails);
      final body = totalFiles > 0 ? 'Backing up 0 of $totalFiles files...' : 'Starting backup...';
      await _notifications.show(_backupNotificationId, 'Backing up "$configName"', body, details);
      debugPrint('[BACKUP_NOTIF] Started backup notification for "$configName"');
    } catch (e) {
      debugPrint('[BACKUP_NOTIF] Failed to start: $e');
    }
  }

  /// Update backup progress notification
  static Future<void> updateBackupProgress({
    required String configName,
    required int current,
    required int total,
  }) async {
    if (!_isInitialized) await initialize();
    try {
      final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        _backupChannelId,
        _backupChannelName,
        channelDescription: 'Notifications for manual backup progress',
        importance: Importance.high,
        priority: Priority.high,
        showWhen: true,
        ongoing: true,
        autoCancel: false,
        playSound: false,
        enableVibration: false,
        showProgress: true,
        progress: current,
        indeterminate: false,
        icon: 'launcher_icon',
        largeIcon: const DrawableResourceAndroidBitmap('launcher_icon'),
        actions: const <AndroidNotificationAction>[
          AndroidNotificationAction(
            'manual_backup_stop',
            'Stop',
            showsUserInterface: false,
            cancelNotification: true,
          ),
        ],
      );
      final details = NotificationDetails(android: androidDetails);
      final pct = total > 0 ? ((current / total) * 100).toStringAsFixed(0) : '0';
      await _notifications.show(
        _backupNotificationId,
        'Backing up "$configName"',
        'Uploaded $current of $total files ($pct%)',
        details,
      );
    } catch (e) {
      debugPrint('[BACKUP_NOTIF] Failed to update progress: $e');
    }
  }

  /// Show backup completion notification (dismissible)
  static Future<void> showBackupCompletion({
    required String configName,
    required int uploaded,
    required int failed,
  }) async {
    if (!_isInitialized) await initialize();
    try {
      const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        _backupChannelId,
        _backupChannelName,
        channelDescription: 'Notifications for manual backup progress',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        showWhen: true,
        ongoing: false,
        autoCancel: true,
        playSound: true,
        icon: 'launcher_icon',
        largeIcon: const DrawableResourceAndroidBitmap('launcher_icon'),
      );
      final details = NotificationDetails(android: androidDetails);
      final title = failed == 0
          ? '✅ Backup complete — "$configName"'
          : '⚠️ Backup done — "$configName"';
      final body = failed == 0
          ? '$uploaded files uploaded successfully'
          : '$uploaded uploaded, $failed failed';
      await _notifications.show(_backupNotificationId, title, body, details);
      debugPrint('[BACKUP_NOTIF] Showed completion: $uploaded uploaded, $failed failed');
    } catch (e) {
      debugPrint('[BACKUP_NOTIF] Failed to show completion: $e');
    }
  }

  /// Cancel the backup notification
  static Future<void> cancelBackup() async {
    try {
      await _notifications.cancel(_backupNotificationId);
      debugPrint('[BACKUP_NOTIF] Cancelled backup notification');
    } catch (e) {
      debugPrint('[BACKUP_NOTIF] Failed to cancel: $e');
    }
  }

  /// Show a persistent notification when device mapping is automatically
  /// handed off to WorkManager because the user switched away from the app.
  static Future<void> showBackgroundHandoffNotification() async {
    if (!_isInitialized) await initialize();
    try {
      const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: 'Notifications for device data mapping progress',
        importance: Importance.high,
        priority: Priority.high,
        showWhen: true,
        ongoing: true,
        autoCancel: false,
        playSound: false,
        enableVibration: false,
        indeterminate: true,
        icon: 'launcher_icon',
        largeIcon: const DrawableResourceAndroidBitmap('launcher_icon'),
      );
      const NotificationDetails details = NotificationDetails(android: androidDetails);
      await _notifications.show(
        _notificationId,
        'Device Mapping Running in Background',
        'Phozi is continuing to map your device files. You can safely use other apps.',
        details,
      );
      debugPrint('[NOTIFICATION] Showed background handoff notification');
    } catch (e) {
      debugPrint('[NOTIFICATION] Failed to show handoff notification: $e');
    }
  }

  /// Show a simple notification for debugging background task triggers
  static Future<void> showDebugNotification(String title, String body) async {
    if (!_isInitialized) await initialize();
    try {
      const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: 'Debug notifications',
        importance: Importance.high,
        priority: Priority.high,
        icon: 'launcher_icon',
        largeIcon: const DrawableResourceAndroidBitmap('launcher_icon'),
      );
      const NotificationDetails details = NotificationDetails(android: androidDetails);
      await _notifications.show(999, title, body, details);
      debugPrint('[DEBUG_NOTIF] $title: $body');
    } catch (e) {
      debugPrint('[DEBUG_NOTIF] Failed: $e');
    }
  }

  // ── Cloud Mapping Notification Methods ──────────────────────────────────────

  /// Start cloud mapping notification
  static Future<void> startCloudMapping() async {
    await initialize();
    try {
      const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        _cloudChannelId,
        _cloudChannelName,
        channelDescription: 'Notifications for cloud data mapping progress',
        importance: Importance.high,
        priority: Priority.high,
        showWhen: true,
        ongoing: true,
        autoCancel: false,
        playSound: false,
        enableVibration: false,
        indeterminate: true,
        icon: 'launcher_icon',
        largeIcon: const DrawableResourceAndroidBitmap('launcher_icon'),
        actions: const <AndroidNotificationAction>[
          AndroidNotificationAction(
            'cloud_mapping_stop',
            'Stop',
            showsUserInterface: false,
            cancelNotification: true,
          ),
        ],
      );
      const details = NotificationDetails(android: androidDetails);
      await _notifications.show(
        _cloudNotificationId,
        'Cloud Mapping in Progress',
        'Phozi is mapping your cloud accounts...',
        details,
      );
      debugPrint('[CLOUD_NOTIF] Started cloud mapping notification');
    } catch (e) {
      debugPrint('[CLOUD_NOTIF] Failed to start: $e');
    }
  }

  /// Update cloud mapping progress
  static Future<void> updateCloudMappingProgress({
    required String accountEmail,
    required String step,
    int? current,
    int? total,
  }) async {
    if (!_isInitialized) await initialize();
    try {
      final AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        _cloudChannelId,
        _cloudChannelName,
        channelDescription: 'Notifications for cloud data mapping progress',
        importance: Importance.high,
        priority: Priority.high,
        showWhen: true,
        ongoing: true,
        autoCancel: false,
        playSound: false,
        enableVibration: false,
        showProgress: current != null && total != null,
        maxProgress: total ?? 0,
        progress: current ?? 0,
        indeterminate: current == null || total == null,
        icon: 'launcher_icon',
        largeIcon: const DrawableResourceAndroidBitmap('launcher_icon'),
        actions: const <AndroidNotificationAction>[
          AndroidNotificationAction(
            'cloud_mapping_stop',
            'Stop',
            showsUserInterface: false,
            cancelNotification: true,
          ),
        ],
      );
      final details = NotificationDetails(android: androidDetails);
      
      String body = step;
      if (current != null && total != null && total > 0) {
        final pct = ((current / total) * 100).toStringAsFixed(0);
        body = '$step ($pct%)';
      }

      await _notifications.show(
        _cloudNotificationId,
        'Cloud Mapping: $accountEmail',
        body,
        details,
      );
    } catch (e) {
      debugPrint('[CLOUD_NOTIF] Failed to update: $e');
    }
  }

  /// Show cloud mapping completion
  static Future<void> showCloudMappingCompletion({int totalAccounts = 0}) async {
    if (!_isInitialized) await initialize();
    try {
      const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
        _cloudChannelId,
        _cloudChannelName,
        channelDescription: 'Notifications for cloud data mapping progress',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        showWhen: true,
        ongoing: false,
        autoCancel: true,
        playSound: true,
        icon: 'launcher_icon',
        largeIcon: const DrawableResourceAndroidBitmap('launcher_icon'),
      );
      const details = NotificationDetails(android: androidDetails);
      await _notifications.show(
        _cloudNotificationId,
        'Cloud Mapping Complete',
        'Successfully updated mapping for $totalAccounts accounts',
        details,
      );
      debugPrint('[CLOUD_NOTIF] Showed completion for $totalAccounts accounts');
    } catch (e) {
      debugPrint('[CLOUD_NOTIF] Failed to show completion: $e');
    }
  }

  /// Cancel cloud mapping notification
  static Future<void> cancelCloudMapping() async {
    try {
      await _notifications.cancel(_cloudNotificationId);
      debugPrint('[CLOUD_NOTIF] Cancelled cloud mapping notification');
    } catch (e) {
      debugPrint('[CLOUD_NOTIF] Failed to cancel: $e');
    }
  }
}
