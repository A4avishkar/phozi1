import 'package:flutter/foundation.dart';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:battery_plus/battery_plus.dart';
import 'permission_handler.dart';
import 'services/cloud_backup_service.dart';

class AutoBackupManager {
  static final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();
  static bool _isInitialized = false;

  // Initialize notifications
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
    
    await _notifications.initialize(initializationSettings);
    
    // Request notification permission (Android 13+ and iOS)
    await _requestNotificationPermission();
    
    _isInitialized = true;
  }

  // Request notification permission (Android 13+ and iOS)
  static Future<void> _requestNotificationPermission() async {
    if (Platform.isAndroid) {
      final androidImplementation = _notifications.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      
      if (androidImplementation != null) {
        // Create notification channel first
        const AndroidNotificationChannel channel = AndroidNotificationChannel(
          'backup_channel',
          'Photo Backup',
          description: 'Notifications for photo auto-backup',
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
        );
        
        await androidImplementation.createNotificationChannel(channel);
        
        // Request notification permission
        final bool? granted = await androidImplementation.requestNotificationsPermission();
        debugPrint('Android notification permission granted: $granted');
      }
    } else if (Platform.isIOS) {
      final iosImplementation = _notifications.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      
      if (iosImplementation != null) {
        final bool? granted = await iosImplementation.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        );
        debugPrint('iOS notification permission granted: $granted');
      }
    }
  }

  // Check if it's time for scheduled backup
  static Future<bool> shouldRunScheduledBackup() async {
    final prefs = await SharedPreferences.getInstance();
    final isEnabled = prefs.getBool('auto_backup_enabled') ?? false;
    if (!isEnabled) return false;

    final frequency = prefs.getString('backup_frequency') ?? 'daily';
    if (frequency == 'on_detection') return true;

    final lastBackupTime = prefs.getString('last_backup_time');
    if (lastBackupTime == null) return true;

    final lastBackup = DateTime.tryParse(lastBackupTime);
    if (lastBackup == null) return true;

    final now = DateTime.now();
    final backupHour = prefs.getInt('backup_hour') ?? 2;
    final backupMinute = prefs.getInt('backup_minute') ?? 0;

    if (frequency == 'daily') {
      // Check if it's been more than 24 hours since last backup
      final timeSinceLastBackup = now.difference(lastBackup);
      if (timeSinceLastBackup.inHours >= 24) {
        // Check if current time is after the scheduled backup time
        final scheduledTime = DateTime(now.year, now.month, now.day, backupHour, backupMinute);
        return now.isAfter(scheduledTime);
      }
    } else if (frequency == 'weekly') {
      // Check if it's been more than 7 days since last backup
      final timeSinceLastBackup = now.difference(lastBackup);
      if (timeSinceLastBackup.inDays >= 7) {
        // Check if current time is after the scheduled backup time
        final scheduledTime = DateTime(now.year, now.month, now.day, backupHour, backupMinute);
        return now.isAfter(scheduledTime);
      }
    }

    return false;
  }

  // Run auto backup based on settings
  static Future<Map<String, dynamic>> runAutoBackup() async {
    await initialize();
    
    try {
      final prefs = await SharedPreferences.getInstance();
      
      // Get backup settings
      final targetAccount = prefs.getString('backup_target_account');
      final backupPhotos = prefs.getBool('backup_photos') ?? true;
      final backupVideos = prefs.getBool('backup_videos') ?? true;
      final backupOnlyOnWifi = prefs.getBool('backup_only_wifi') ?? true;
      final backupOnlyWhenCharging = prefs.getBool('backup_only_charging') ?? false;
      final backupAllFolders = prefs.getBool('backup_all_folders') ?? true;
      final selectedFolderIds = prefs.getStringList('selected_folder_ids') ?? [];
      final autoDeleteAfterBackup = prefs.getBool('auto_delete') ?? false;

      if (targetAccount == null) {
        return {
          'success': false,
          'message': 'No backup account selected',
          'uploadedCount': 0,
          'failedCount': 0,
        };
      }

      // Check network conditions
      if (backupOnlyOnWifi) {
        final connectivityResult = await Connectivity().checkConnectivity();
        final List<ConnectivityResult> results = connectivityResult is List<ConnectivityResult> 
            ? connectivityResult as List<ConnectivityResult>
            : [connectivityResult as ConnectivityResult];
            
        if (!results.contains(ConnectivityResult.wifi) && !results.contains(ConnectivityResult.ethernet)) {
          return {
            'success': false,
            'message': 'WiFi check failed: Not connected to WiFi',
            'uploadedCount': 0,
            'failedCount': 0,
          };
        }
      }

      // Check charging condition
      if (backupOnlyWhenCharging) {
        final battery = Battery();
        final state = await battery.batteryState;
        if (state != BatteryState.charging && state != BatteryState.full) {
          return {
            'success': false,
            'message': 'Charging check failed: Device is not charging',
            'uploadedCount': 0,
            'failedCount': 0,
          };
        }
      }

      // Request permissions - use background safe check if possible
      bool granted = false;
      try {
        granted = await PermissionService.checkPhotoPermissionOnly();
        if (granted) {
          await PhotoManager.setIgnorePermissionCheck(true);
        } else {
          // If not granted, and we might be in foreground, try requesting (though usually runAutoBackup is background)
          granted = await PermissionService.requestPhotoPermission();
        }
      } catch (e) {
        debugPrint('⚠️ Error checking permissions in AutoBackupManager: $e');
      }

      if (!granted) {
        return {
          'success': false,
          'message': 'Photo permission denied',
          'uploadedCount': 0,
          'failedCount': 0,
        };
      }

      // Get media assets based on settings
      final List<AssetPathEntity> allAlbums =
          await PhotoManager.getAssetPathList(
        type: backupPhotos && backupVideos
            ? RequestType.all
            : backupPhotos
                ? RequestType.image
                : RequestType.video,
      );

      // Filter albums based on folder selection
      final List<AssetPathEntity> albums = backupAllFolders
          ? allAlbums
          : allAlbums
              .where((album) => selectedFolderIds.contains(album.id))
              .toList();

      debugPrint(
        '📁 Backup folders: ${albums.length} selected out of ${allAlbums.length} total',
      );

      // Load uploaded media IDs from SharedPreferences
      final uploadedIds = prefs.getStringList('uploaded_media_ids') ?? [];
      int uploadedCount = 0;
      int failedCount = 0;
      List<String> uploadedFiles = [];
      List<String> failedFiles = [];
      
      // Iterate per album so we can preserve folder/album name in Drive
      for (final album in albums) {
        final albumName = album.name; // e.g. "Camera"
        final mediaList = await album.getAssetListPaged(page: 0, size: 100);
        debugPrint('📁 Folder "$albumName": ${mediaList.length} items');

        for (final media in mediaList) {
          if (uploadedIds.contains(media.id)) continue;

          final file = await media.file;
          if (file == null) continue;

          try {
            // Upload to cloud using CloudBackupService, under backup/photos/<albumName>
            final title = media.title ?? media.id;
            debugPrint('📤 Uploading: $title from $albumName');
            final success = await CloudBackupService().backupFile(
              file,
              subfolderName: albumName,
            );

            if (success) {
              uploadedIds.add(media.id);
              uploadedCount++;
              uploadedFiles.add(title);
              debugPrint('✅ Uploaded: $title to $albumName');

              // Incremental persistence: Save progress after each successful upload
              // This prevents re-uploading the same files if the process is interrupted
              try {
                await prefs.setStringList('uploaded_media_ids', uploadedIds);
                final currentPending = prefs.getInt('pending_backups') ?? 0;
                if (currentPending > 0) {
                  await prefs.setInt('pending_backups', currentPending - 1);
                }
              } catch (e) {
                debugPrint('⚠️ Failed to save incremental backup progress: $e');
              }

              // Optionally delete from device after successful backup

              if (autoDeleteAfterBackup) {
                try {
                  final deletedIds =
                      await PhotoManager.editor.deleteWithIds(<String>[media.id]);
                  final deletedOk = deletedIds.isNotEmpty;
                  debugPrint(
                    deletedOk
                        ? '🗑️ Auto-deleted local copy of $title'
                        : '⚠️ Failed to auto-delete local copy of $title',
                  );
                } catch (e) {
                  debugPrint('⚠️ Error auto-deleting local copy of $title: $e');
                }
              }
            } else {
              failedCount++;
              failedFiles.add(title);
              debugPrint('❌ Failed to upload: $title');
            }
          } catch (e) {
            final title = media.title ?? media.id;
            debugPrint('❌ Upload error for $title: $e');
            failedCount++;
            failedFiles.add(title);
          }
        }
      }

      // Update last backup time
      await prefs.setString('last_backup_time', DateTime.now().toString());

      // Show notification

      if (uploadedCount > 0) {
        await _showNotification(
          'Auto-backup complete', 
          'Uploaded $uploadedCount new items to $targetAccount'
        );
      }

      debugPrint('🔄 Auto backup completed: $uploadedCount uploaded, $failedCount failed');
      
      return {
        'success': uploadedCount > 0,
        'message': 'Backup completed',
        'uploadedCount': uploadedCount,
        'failedCount': failedCount,
        'uploadedFiles': uploadedFiles,
        'failedFiles': failedFiles,
        'targetAccount': targetAccount,
      };
    } catch (e) {
      debugPrint('❌ Auto backup failed: $e');
      return {
        'success': false,
        'message': 'Backup failed: $e',
        'uploadedCount': 0,
        'failedCount': 0,
      };
    }
  }

  // Check for new media and run backup if needed
  static Future<void> checkForNewMedia() async {
    final prefs = await SharedPreferences.getInstance();
    final frequency = prefs.getString('backup_frequency') ?? 'daily';
    
    if (frequency == 'on_detection') {
      // For on_detection mode, we'll run backup when this is called
      await runAutoBackup();
    } else if (await shouldRunScheduledBackup()) {
      // For scheduled backups, check if it's time
      await runAutoBackup();
    }
  }

  // Manual backup
  static Future<Map<String, dynamic>> runManualBackup() async {
    return await runAutoBackup();
  }

  // Get backup status
  static Future<Map<String, dynamic>> getBackupStatus() async {
    final prefs = await SharedPreferences.getInstance();
    
    final isEnabled = prefs.getBool('auto_backup_enabled') ?? false;
    final frequency = prefs.getString('backup_frequency') ?? 'daily';
    final lastBackupTime = prefs.getString('last_backup_time') ?? 'Never';
    final pendingBackups = prefs.getInt('pending_backups') ?? 0;
    final targetAccount = prefs.getString('backup_target_account');
    final backupAllFolders = prefs.getBool('backup_all_folders') ?? true;
    final selectedFolderIds = prefs.getStringList('selected_folder_ids') ?? [];
    
    String nextBackupTime = 'Not scheduled';
    if (isEnabled && frequency != 'on_detection') {
      final backupHour = prefs.getInt('backup_hour') ?? 2;
      final backupMinute = prefs.getInt('backup_minute') ?? 0;
      final now = DateTime.now();
      
      if (frequency == 'daily') {
        final next = DateTime(now.year, now.month, now.day + 1, backupHour, backupMinute);
        nextBackupTime = '${next.day}/${next.month}/${next.year} at ${backupHour.toString().padLeft(2, '0')}:${backupMinute.toString().padLeft(2, '0')}';
      } else if (frequency == 'weekly') {
        final next = DateTime(now.year, now.month, now.day + 7, backupHour, backupMinute);
        nextBackupTime = '${next.day}/${next.month}/${next.year} at ${backupHour.toString().padLeft(2, '0')}:${backupMinute.toString().padLeft(2, '0')}';
      }
    }

    return {
      'isEnabled': isEnabled,
      'frequency': frequency,
      'lastBackupTime': lastBackupTime,
      'nextBackupTime': nextBackupTime,
      'pendingBackups': pendingBackups,
      'targetAccount': targetAccount,
      'backupAllFolders': backupAllFolders,
      'selectedFolderCount': selectedFolderIds.length,
    };
  }

  static Future<bool> isAutoBackupEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('auto_backup_enabled') ?? false;
  }

  static Future<void> setAutoBackupEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('auto_backup_enabled', enabled);
  }

  // Show notification
  static Future<void> _showNotification(String title, String body) async {
    try {
      const AndroidNotificationDetails androidPlatformChannelSpecifics = AndroidNotificationDetails(
        'backup_channel',
        'Photo Backup',
        channelDescription: 'Notifications for photo auto-backup',
        importance: Importance.max,
        priority: Priority.high,
        showWhen: false,
      );
      
      const DarwinNotificationDetails iosPlatformChannelSpecifics = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
      );
      
      const NotificationDetails platformChannelSpecifics = NotificationDetails(
        android: androidPlatformChannelSpecifics,
        iOS: iosPlatformChannelSpecifics,
      );
      
      await _notifications.show(0, title, body, platformChannelSpecifics);
    } catch (e) {
      debugPrint('❌ Failed to show notification: $e');
    }
  }
}
