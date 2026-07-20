import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import 'package:photo_manager/photo_manager.dart';
import 'cloud_data_integration_service.dart';
import 'device_data_mapping_service.dart';
import 'google_oauth2_account_manager.dart';
import 'smart_clean_queue_service.dart';
import 'cloud_data_mapping_service.dart';
import 'cloud_backup_service.dart';
import 'device_mapping_notification_service.dart';
import '../auto_backup_manager.dart';
import '../models/backup_config.dart';
import '../permission_handler.dart';
import 'settings_service.dart';
import 'index_service.dart';

/// Keys for last run timestamps (ms since epoch)
const String _keyLastCloudMappingMs = 'data_mapping_last_cloud_at_ms';
const String _keyLastDeviceMappingMs = 'data_mapping_last_device_at_ms';
const String _keyLastDeviceCustomMappingMs = 'data_mapping_last_device_custom_at_ms';

/// Storage for when data mapping last ran (used by UI and background)
class DataMappingLastRun {
  /// Get when cloud mapping last ran, or null if never.
  static Future<DateTime?> getLastCloudMappingTime() async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_keyLastCloudMappingMs);
    return ms != null ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
  }

  /// Get when device mapping last ran, or null if never.
  static Future<DateTime?> getLastDeviceMappingTime() async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_keyLastDeviceMappingMs);
    return ms != null ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
  }

  /// Get when a selective (custom) device scan last ran, or null if never.
  static Future<DateTime?> getLastDeviceCustomMappingTime() async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_keyLastDeviceCustomMappingMs);
    return ms != null ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
  }

  /// Save last cloud mapping time (call after cloud mapping completes).
  static Future<void> saveLastCloudMappingTime() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyLastCloudMappingMs, DateTime.now().millisecondsSinceEpoch);
  }

  /// Save last device mapping time (call after device mapping completes).
  static Future<void> saveLastDeviceMappingTime() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyLastDeviceMappingMs, DateTime.now().millisecondsSinceEpoch);
  }

  /// Save last selective/custom device mapping time (call after custom scan completes).
  static Future<void> saveLastDeviceCustomMappingTime() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyLastDeviceCustomMappingMs, DateTime.now().millisecondsSinceEpoch);
  }
}

/// Background service for automatically mapping cloud and device data
class CloudDataBackgroundService {
  static const String _taskName = 'cloudDataMapping';
  static const String _uniqueTaskName = 'cloudDataMappingTask';

  /// Task that runs only device mapping (used when user taps "Continue in background")
  static const String deviceMappingOnlyTaskName = 'deviceMappingOnly';
  static const String _deviceMappingOnlyUniqueName = 'deviceMappingOnlyTask';
  
  /// Task that runs only cloud mapping with notifications (manual trigger)
  static const String manualCloudMappingTaskName = 'manualCloudMapping';
  static const String _manualCloudMappingUniqueName = 'manualCloudMappingTask';

  /// Task that runs only device mapping with notifications (manual trigger)
  static const String manualDeviceMappingTaskName = 'manualDeviceMapping';
  static const String _manualDeviceMappingUniqueName = 'manualDeviceMappingTask';
  
  /// Task for Smart Clean background processing
  static const String smartCleanTaskName = 'smartCleanTask';
  static const String _smartCleanUniqueName = 'smartCleanWorker';
  
  /// Task for Auto Backup background processing
  static const String autoBackupTaskName = 'autoBackupTask';
  static const String _autoBackupUniqueName = 'autoBackupWorker';

  /// Lightweight dispatcher tasks that periodically check which BackupConfig
  /// schedules are due and trigger uploads accordingly.
  static const String hourlyBackupDispatcherTask = 'hourlyBackupDispatcherTask';
  static const String _hourlyBackupDispatcherUniqueName = 'hourlyBackupDispatcherWorker';
  static const String dailyBackupDispatcherTask = 'dailyBackupDispatcherTask';
  static const String _dailyBackupDispatcherUniqueName = 'dailyBackupDispatcherWorker';

  /// Task for per-config scheduled backup (one-off, re-registered after each run)
  static const String scheduledBackupTaskName = 'scheduledBackupTask';

  /// Initialize the background service
  static Future<void> initialize() async {
    await Workmanager().initialize(
      callbackDispatcher,
      isInDebugMode: kDebugMode,
    );
    await log('Background WorkManager initialized');

    // Ensure periodic dispatcher workers are running when there are any
    // enabled, scheduled backup configs. They are cheap and only trigger
    // real work when a schedule is actually due.
    await scheduleBackupDispatchers();
  }

  /// Run mapping task as a one-off background task (cloud + device)
  static Future<void> scheduleMappingTask({bool requiresCharging = false}) async {
    await Workmanager().registerOneOffTask(
      '${_taskName}_oneoff_${DateTime.now().millisecondsSinceEpoch}',
      _taskName,
      constraints: Constraints(
        networkType: NetworkType.connected,
        requiresBatteryNotLow: true,
        requiresCharging: requiresCharging,
        requiresDeviceIdle: false,
        requiresStorageNotLow: false,
      ),
    );
    debugPrint('[BACKGROUND] One-off mapping task scheduled (Charging: $requiresCharging)');
  }

  /// Run cloud mapping task immediately with notifications (called from UI)
  static Future<void> scheduleManualCloudMappingImmediate() async {
    await Workmanager().registerOneOffTask(
      _manualCloudMappingUniqueName,
      manualCloudMappingTaskName,
      constraints: Constraints(
        networkType: NetworkType.connected,
        requiresBatteryNotLow: false,
        requiresCharging: false,
        requiresDeviceIdle: false,
        requiresStorageNotLow: false,
      ),
    );
    debugPrint('[BACKGROUND] Manual cloud mapping task scheduled');
  }

  /// Run device mapping task immediately with notifications (called from UI)
  static Future<void> scheduleManualDeviceMappingImmediate({
    bool includePhotos = true,
    bool includeVideos = true,
    bool includeDocuments = true,
    bool mapHiddenFiles = false,
  }) async {
    await Workmanager().registerOneOffTask(
      _manualDeviceMappingUniqueName,
      manualDeviceMappingTaskName,
      inputData: {
        'includePhotos': includePhotos,
        'includeVideos': includeVideos,
        'includeDocuments': includeDocuments,
        'mapHiddenFiles': mapHiddenFiles,
      },
      constraints: Constraints(
        networkType: NetworkType.notRequired,
        requiresBatteryNotLow: false,
        requiresCharging: false,
        requiresDeviceIdle: false,
        requiresStorageNotLow: false,
      ),
    );
    debugPrint('[BACKGROUND] Manual device mapping task scheduled');
  }

  /// Run mapping task immediately (cloud + device)
  static Future<void> runMappingTaskImmediately() async {
    await Workmanager().registerOneOffTask(
      '${_taskName}_immediate',
      _taskName,
      constraints: Constraints(
        networkType: NetworkType.connected,
        requiresBatteryNotLow: false,
        requiresCharging: false,
        requiresDeviceIdle: false,
        requiresStorageNotLow: false,
      ),
    );
  }

  /// Schedule device mapping to run in background (survives app backgrounding).
  /// Call when user taps "Continue in background" or when the app is paused
  /// mid-mapping to automatically hand the task off to WorkManager.
  ///
  /// The [includePhotos], [includeVideos], [includeDocuments], and
  /// [mapHiddenFiles] options are forwarded as WorkManager inputData so the
  /// background task runs with exactly the same scope the user selected.
  static Future<void> scheduleDeviceMappingInBackground({
    bool includePhotos = true,
    bool includeVideos = true,
    bool includeDocuments = true,
    bool mapHiddenFiles = false,
  }) async {
    await Workmanager().registerOneOffTask(
      _deviceMappingOnlyUniqueName,
      deviceMappingOnlyTaskName,
      inputData: {
        'includePhotos': includePhotos,
        'includeVideos': includeVideos,
        'includeDocuments': includeDocuments,
        'mapHiddenFiles': mapHiddenFiles,
      },
      constraints: Constraints(
        networkType: NetworkType.notRequired,
        requiresBatteryNotLow: false,
        requiresCharging: false,
        requiresDeviceIdle: false,
        requiresStorageNotLow: false,
      ),
    );
    debugPrint('[BACKGROUND] Device-mapping task scheduled '
        '(photos: $includePhotos, videos: $includeVideos, '
        'documents: $includeDocuments, hidden: $mapHiddenFiles)');
  }
  
  /// Schedule Smart Clean task to process queue in background
  static Future<void> scheduleSmartCleanTask() async {
    await Workmanager().registerOneOffTask(
      _smartCleanUniqueName,
      smartCleanTaskName,
      constraints: Constraints(
        networkType: NetworkType.connected,
        requiresBatteryNotLow: false,
        requiresCharging: false,
        requiresDeviceIdle: false,
        requiresStorageNotLow: false,
      ),
    );
    debugPrint('[BACKGROUND] Smart Clean task scheduled');
  }
  
  /// Trigger a one-off auto backup task.
  /// Network constraint derived from backup configs: if any config allows mobile → connected, else WiFi only.
  static Future<void> triggerAutoBackupTask() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('backup_configs');
    bool anyAllowsMobile = false;
    if (raw != null && raw.isNotEmpty) {
      final configs = BackupConfigService.decodeList(raw);
      anyAllowsMobile = configs
          .where((c) => c.isEnabled && c.frequency != 'manual')
          .any((c) => !c.wifiOnly);
    }
    final networkType = anyAllowsMobile ? NetworkType.connected : NetworkType.unmetered;

    await Workmanager().registerOneOffTask(
      '${_autoBackupUniqueName}_oneoff_${DateTime.now().millisecondsSinceEpoch}',
      autoBackupTaskName,
      constraints: Constraints(
        networkType: networkType,
        requiresBatteryNotLow: true,
        requiresCharging: false,
        requiresDeviceIdle: false,
        requiresStorageNotLow: false,
      ),
    );
    debugPrint('[BACKGROUND] One-off auto backup task triggered (network: ${anyAllowsMobile ? "any" : "wifi"})');
  }

  /// Register or cancel the hourly / daily dispatcher workers based on
  /// currently saved backup configs. Hourly dispatcher checks daily/hourly
  /// configs; daily dispatcher checks weekly/monthly ones.
  static Future<void> scheduleBackupDispatchers() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('backup_configs');
    if (raw == null || raw.isEmpty) {
      await Workmanager().cancelByUniqueName(_hourlyBackupDispatcherUniqueName);
      await Workmanager().cancelByUniqueName(_dailyBackupDispatcherUniqueName);
      debugPrint('[SCHEDULED_BACKUP] No configs – cancelled dispatcher workers');
      return;
    }

    final configs = BackupConfigService.decodeList(raw);
    final enabledConfigs =
        configs.where((c) => c.isEnabled && c.frequency != 'manual').toList();

    if (enabledConfigs.isEmpty) {
      await Workmanager().cancelByUniqueName(_hourlyBackupDispatcherUniqueName);
      await Workmanager().cancelByUniqueName(_dailyBackupDispatcherUniqueName);
      debugPrint('[SCHEDULED_BACKUP] No enabled configs – cancelled dispatcher workers');
      return;
    }

    bool anyAllowsMobile = enabledConfigs.any((c) => !c.wifiOnly);
    final networkType =
        anyAllowsMobile ? NetworkType.connected : NetworkType.unmetered;

    final hasDailyLike = enabledConfigs.any(
        (c) => c.frequency == 'daily' || c.frequency == 'hourly');
    final hasLongInterval = enabledConfigs
        .any((c) => c.frequency == 'weekly' || c.frequency == 'monthly');

    if (hasDailyLike) {
      await Workmanager().registerPeriodicTask(
        _hourlyBackupDispatcherUniqueName,
        hourlyBackupDispatcherTask,
        frequency: const Duration(hours: 1),
        constraints: Constraints(
          networkType: networkType,
          requiresBatteryNotLow: true,
          requiresCharging: false,
          requiresDeviceIdle: false,
          requiresStorageNotLow: false,
        ),
      );
      debugPrint('[SCHEDULED_BACKUP] Hourly dispatcher scheduled');
    } else {
      await Workmanager().cancelByUniqueName(_hourlyBackupDispatcherUniqueName);
      debugPrint('[SCHEDULED_BACKUP] Hourly dispatcher cancelled (no daily/hourly configs)');
    }

    if (hasLongInterval) {
      await Workmanager().registerPeriodicTask(
        _dailyBackupDispatcherUniqueName,
        dailyBackupDispatcherTask,
        frequency: const Duration(days: 1),
        constraints: Constraints(
          networkType: networkType,
          requiresBatteryNotLow: true,
          requiresCharging: false,
          requiresDeviceIdle: false,
          requiresStorageNotLow: false,
        ),
      );
      debugPrint('[SCHEDULED_BACKUP] Daily dispatcher scheduled');
    } else {
      await Workmanager().cancelByUniqueName(_dailyBackupDispatcherUniqueName);
      debugPrint('[SCHEDULED_BACKUP] Daily dispatcher cancelled (no weekly/monthly configs)');
    }
  }

  // ── Per-config scheduled backup ──────────────────────────────────────────

  /// Unique WorkManager task name for a given config ID.
  static String _scheduledUniqueName(String configId) =>
      'scheduled_backup_$configId';

  /// Compute how long from [now] until the next occurrence of [backupTime]
  /// given [frequency]. Returns null for 'manual' configs.
  static Duration? _delayUntilNextRun(
      String frequency, String backupTime, DateTime now) {
    final parts = backupTime.split(':');
    final hour = int.tryParse(parts[0]) ?? 2;
    final minute = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;

    // Today's scheduled time
    var next = DateTime(now.year, now.month, now.day, hour, minute);

    // If that time has already passed today, move to the next cycle
    if (!next.isAfter(now)) {
      switch (frequency) {
        case 'daily':
          next = next.add(const Duration(days: 1));
          break;
        case 'weekly':
          next = next.add(const Duration(days: 7));
          break;
        case 'monthly':
          next = next.add(const Duration(days: 30));
          break;
        default:
          return null; // 'manual' or unknown
      }
    }

    return next.difference(now);
  }

  /// Returns the next scheduled [DateTime] for [config], or null if manual.
  static DateTime? nextScheduledRunTime(BackupConfig config) {
    if (config.frequency == 'manual') return null;
    final now = DateTime.now();
    final delay = _delayUntilNextRun(config.frequency, config.backupTime, now);
    if (delay == null) return null;
    return now.add(delay);
  }

  /// Schedule (or re-schedule) the one-off WorkManager task for [config].
  /// Safe to call when the config is already scheduled — WorkManager replaces
  /// the existing task with the same unique name.
  static Future<void> scheduleBackupConfig(BackupConfig config) async {
    if (!config.isEnabled) return;
    if (config.frequency == 'manual') return;

    // Skip configs that have no content selected
    final hasContent = config.includePhotos ||
        config.includeVideos ||
        config.includeDocuments ||
        config.includeOtherFiles ||
        config.specificFolderPaths.isNotEmpty ||
        config.specificFilePaths.isNotEmpty ||
        config.selectedPhotoFolders.values.any((v) => v) ||
        config.selectedVideoFolders.values.any((v) => v);
    if (!hasContent) {
      debugPrint('[SCHEDULED_BACKUP] Config "${config.name}" has no content – skip scheduling');
      return;
    }

    // With dispatcher workers, we no longer register a dedicated one-off
    // WorkManager task per config. Instead, we rely on periodic dispatcher
    // tasks to call `_runDueBackupConfigs` and trigger uploads when due.
    final next = nextScheduledRunTime(config);
    if (next != null) {
      final delay = next.difference(DateTime.now());
      final delayDisplay = '${delay.inMinutes}m ${delay.inSeconds % 60}s';
      final logMsg =
          'Config "${config.name}" will be considered by dispatcher at ${next.toString().split('.').first} (~$delayDisplay)';
      debugPrint('[SCHEDULED_BACKUP] $logMsg');
      await CloudDataBackgroundService.log(logMsg);
    }
  }


  /// Cancel any pending scheduled task for [configId].
  static Future<void> cancelBackupConfig(String configId) async {
    await Workmanager().cancelByUniqueName(_scheduledUniqueName(configId));
    debugPrint('[SCHEDULED_BACKUP] Cancelled schedule for config $configId');
  }

  /// (Re-)schedule all enabled, non-manual configs. Call this on app start
  /// and after any config list change (save / toggle / delete).
  static Future<void> rescheduleAllBackupConfigs(
      List<BackupConfig> configs) async {
    for (final config in configs) {
      if (config.isEnabled && config.frequency != 'manual') {
        await scheduleBackupConfig(config);
      } else {
        await cancelBackupConfig(config.id);
      }
    }
    debugPrint('[SCHEDULED_BACKUP] Rescheduled ${configs.length} config(s)');

    // Also update dispatcher workers whenever the config list changes.
    await scheduleBackupDispatchers();
  }

  // ── Manual Backup Task ─────────────────────────────────────────────────────
  /// Task name for one-off manual backup (survives app close)
  static const String manualBackupTaskName = 'manualBackupTask';
  static const String _manualBackupUniqueName = 'manualBackupWorker';

  /// SharedPreferences keys used by the manual backup task
  static const String manualBackupPathsKey = 'manual_backup_pending_paths';
  static const String manualBackupConfigNameKey = 'manual_backup_config_name';
  static const String manualBackupCancelKey = 'manual_backup_cancel_requested';
  static const String manualBackupAutoDeleteKey = 'manual_backup_auto_delete';
  static const String backgroundLogKey = 'background_backup_log_v2';

  /// Add a log entry for background tasks
  static Future<void> log(String message, {bool isError = false}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final currentLogs = prefs.getStringList(backgroundLogKey) ?? [];
      final timestamp = DateTime.now().toString().split('.').first;
      final prefix = isError ? '[ERROR] ' : '';
      currentLogs.insert(0, '[$timestamp] $prefix$message');
      
      // Keep only last 100 logs
      if (currentLogs.length > 100) {
        currentLogs.removeRange(100, currentLogs.length);
      }
      await prefs.setStringList(backgroundLogKey, currentLogs);
      debugPrint('[LOG] $prefix$message');
    } catch (_) {}
  }

  /// Queue [filePaths] and schedule a one-off WorkManager task to back them up.
  /// The task shows a persistent notification and survives app closure.
  static Future<void> scheduleManualBackupTask({
    required List<String> filePaths,
    required String configName,
    bool autoDeleteAfterBackup = false,
    bool wifiOnly = true,
    String destination = 'google_drive',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    
    // 1. Add tasks to DB queue for robustness
    final indexService = IndexService();
    await indexService.init();
    
    // We'll use the first account for simplicity in this version of the background service, 
    // or we could look up specifically if needed.
    final accountManager = GoogleOAuth2AccountManager();
    await accountManager.loadAccounts();
    final accountId = accountManager.accounts.isNotEmpty ? accountManager.accounts.first.email : 'unknown';

    for (final path in filePaths) {
      await indexService.addTask(
        'upload',
        path,
        accountId,
        destination == 'google_photos' ? 'photos' : 'drive',
        metadata: '{"configName": "$configName", "autoDelete": $autoDeleteAfterBackup}'
      );
    }

    // Keep the old keys for backward compatibility/trigger mechanism for now
    await prefs.setStringList(manualBackupPathsKey, filePaths);
    await prefs.setString(manualBackupConfigNameKey, configName);
    await prefs.setBool(manualBackupCancelKey, false);
    await prefs.setBool(manualBackupAutoDeleteKey, autoDeleteAfterBackup);
    await prefs.setString('manual_backup_destination', destination);

    await Workmanager().registerOneOffTask(
      _manualBackupUniqueName,
      manualBackupTaskName,
      constraints: Constraints(
        networkType: wifiOnly ? NetworkType.unmetered : NetworkType.connected,
        requiresBatteryNotLow: false,
        requiresCharging: false,
        requiresDeviceIdle: false,
        requiresStorageNotLow: false,
      ),
    );
    debugPrint('[BACKGROUND] Manual backup task scheduled for ${filePaths.length} files (WiFi Only: $wifiOnly)');
  }

  /// Request cancellation of the running manual backup task.
  static Future<void> cancelManualBackupTask() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(manualBackupCancelKey, true);
    debugPrint('[BACKGROUND] Manual backup cancel requested');
  }

  /// Core backup execution logic used by both scheduled and manual tasks.
  ///
  /// [skipDbQueue] — when true, skip the IndexService pending task queue and
  /// only process the explicitly supplied [filePaths]. Use this for scheduled
  /// backups so that stale manual-backup DB rows don't hijack the session.
  static Future<void> _runBackupCore({
    required List<String> filePaths,
    required String configName,
    bool autoDelete = false,
    String destination = 'google_drive',
    bool skipDbQueue = false,
  }) async {
    final indexService = IndexService();
    await indexService.init();

    // Decide whether to use the DB queue or the explicit file list.
    final List<Map<String, dynamic>> pendingTasks =
        skipDbQueue ? [] : await indexService.getPendingTasks();

    if (pendingTasks.isEmpty && filePaths.isEmpty) {
      debugPrint('[BACKGROUND] No tasks in DB and no explicit paths - finishing');
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    // Ensure we aren't blocked by a previous manual backup cancellation
    await prefs.setBool(manualBackupCancelKey, false);

    final total = pendingTasks.isNotEmpty ? pendingTasks.length : filePaths.length;
    debugPrint('[BACKGROUND] Backup core starting: $total tasks for "$configName" (skipDbQueue: $skipDbQueue)');

    await DeviceMappingNotificationService.startBackup(
      configName: configName,
      totalFiles: total,
    );

    int uploaded = 0;
    int failed = 0;
    final backupService = CloudBackupService();

    // If we have DB tasks, process them. Otherwise use explicit paths.
    if (pendingTasks.isNotEmpty) {
      for (int i = 0; i < pendingTasks.length; i++) {
        final task = pendingTasks[i];
        final taskId = task['id'] as String;
        final localPath = task['local_path'] as String;
        final taskDest = task['provider'] as String;
        
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getBool(manualBackupCancelKey) ?? false) {
          debugPrint('[BACKGROUND] Backup core cancelled');
          await DeviceMappingNotificationService.cancelBackup();
          return;
        }

        try {
          await indexService.updateTaskStatus(taskId, 'processing');
          final file = File(localPath);
          if (await file.exists()) {
            final folderName = file.parent.path.split('/').last;
            final success = await backupService.backupFile(
              file,
              subfolderName: folderName,
              destination: taskDest == 'photos' ? 'google_photos' : 'google_drive',
            );
            
            if (success) {
              uploaded++;
              await indexService.updateTaskStatus(taskId, 'completed');
              if (autoDelete) {
                try { await file.delete(); } catch (_) {}
              }
            } else {
              failed++;
              await indexService.updateTaskStatus(taskId, 'failed', error: 'Upload failed', incrementRetry: true);
            }
          } else {
            failed++;
            await indexService.updateTaskStatus(taskId, 'failed', error: 'File not found');
          }
        } catch (e) {
          failed++;
          await indexService.updateTaskStatus(taskId, 'failed', error: e.toString(), incrementRetry: true);
        }

        if (i % 5 == 0 || i == pendingTasks.length - 1) {
          await DeviceMappingNotificationService.updateBackupProgress(
            configName: configName,
            current: uploaded,
            total: total,
          );
        }
      }
    } else {
      // Process the explicit file paths (used by scheduled backups and legacy manual path)
      for (int i = 0; i < filePaths.length; i++) {
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getBool(manualBackupCancelKey) ?? false) break;

        try {
          final file = File(filePaths[i]);
          if (await file.exists()) {
            final folderName = file.parent.path.split('/').last;
            final success = await backupService.backupFile(
              file,
              subfolderName: folderName,
              destination: destination,
            );
            if (success) {
              uploaded++;
              if (autoDelete) try { await file.delete(); } catch (_) {}
            } else {
              failed++;
            }
          }
        } catch (_) {
          failed++;
        }

        if (i % 5 == 0 || i == total - 1) {
          await DeviceMappingNotificationService.updateBackupProgress(
            configName: configName,
            current: uploaded,
            total: total,
          );
        }
      }
    }

    await DeviceMappingNotificationService.showBackupCompletion(
      configName: configName,
      uploaded: uploaded,
      failed: failed,
    );

    await prefs.remove(manualBackupPathsKey);
    await indexService.clearCompletedTasks();
    
    final resultMsg = 'Backup core complete: $uploaded uploaded, $failed failed';
    await CloudDataBackgroundService.log(resultMsg, isError: failed > 0);
  }
}

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    // ── ISOLATION CHECK: Log and notify immediately when any task starts ────
    await CloudDataBackgroundService.log('WorkManager task fired: "$task"');
    
    final initialPrefs = await SharedPreferences.getInstance();
    final filePaths = initialPrefs.getStringList(CloudDataBackgroundService.manualBackupPathsKey) ?? [];
    
    // Initialize IndexService for all background tasks
    final indexService = IndexService();
    await indexService.init();

    // ── CRITICAL: Initialize notification service in this background isolate ──
    // callbackDispatcher runs in its own Dart isolate. main() is NOT called,
    // so DeviceMappingNotificationService.initialize() must be called here
    // before any notification is posted, or all notification calls silently fail.
    try {
      await DeviceMappingNotificationService.initialize();
    } catch (e) {
      debugPrint('[BACKGROUND] Notification init failed (non-fatal): $e');
    }

    // ── Dispatcher tasks for tiered backup scheduling ──────────────────────
    if (task == CloudDataBackgroundService.hourlyBackupDispatcherTask) {
      // Check hourly for daily / hourly configs
      await _runDueBackupConfigs(
          allowedFrequencies: {'hourly', 'daily'});
      return Future.value(true);
    }

    if (task == CloudDataBackgroundService.dailyBackupDispatcherTask) {
      // Check once a day for weekly / monthly configs
      await _runDueBackupConfigs(
          allowedFrequencies: {'weekly', 'monthly'});
      return Future.value(true);
    }

    // ── Handle Scheduled Backup task (legacy per-config, one-off) ──────────
    if (task == CloudDataBackgroundService.scheduledBackupTaskName) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString('backup_configs');
        if (raw == null || raw.isEmpty) return Future.value(true);

        final configId = inputData?['configId'] as String?;
        if (configId == null) return Future.value(true);

        final configs = BackupConfigService.decodeList(raw);
        final config = configs.cast<BackupConfig?>().firstWhere(
            (c) => c?.id == configId,
            orElse: () => null);

        if (config == null) {
          await CloudDataBackgroundService.log('Scheduled task for $configId ignored (not found)');
          return Future.value(true);
        }

        if (!config.isEnabled) {
          await CloudDataBackgroundService.log('Scheduled task for $configId ignored (disabled)');
          return Future.value(true);
        }

        await CloudDataBackgroundService.log('Firing scheduled backup for "${config.name}" (ID: $configId)');
        
        // Immediate notification to show the task is active
        await DeviceMappingNotificationService.startBackup(
          configName: config.name,
          totalFiles: 0, // Indeterminate while scanning
        );

        // Collect files
        final collectedPaths = await _collectFilePathsForConfig(config);
        if (collectedPaths.isNotEmpty) {
          await CloudDataBackgroundService.log('Found ${collectedPaths.length} files for "${config.name}". Starting upload...');
          
          // Run backup inline – bypass DB queue so stale tasks don't interfere
          await CloudDataBackgroundService._runBackupCore(
            filePaths: collectedPaths.toList(),
            configName: config.name,
            autoDelete: config.autoDeleteAfterBackup,
            destination: config.destination,
            skipDbQueue: true,
          );
          await CloudDataBackgroundService.log('Background upload core finished for "${config.name}"');
        } else {
          await CloudDataBackgroundService.log('No files found to backup for "${config.name}"');
          await DeviceMappingNotificationService.cancelBackup();
        }

        // Update lastRun and persist
        config.lastRun = DateTime.now();
        final updated = BackupConfigService.encodeList(configs);
        await prefs.setString('backup_configs', updated);

        return Future.value(true);
      } catch (e) {
        final errMsg = 'Error in scheduled backup task ($task): $e';
        debugPrint('[SCHEDULED_BACKUP] $errMsg');
        await CloudDataBackgroundService.log(errMsg, isError: true);
        await DeviceMappingNotificationService.cancelBackup();
        return Future.value(false);
      }
    }

    // ── Handle Manual Backup task ──────────────────────────────────────────
    if (task == CloudDataBackgroundService.manualBackupTaskName) {
      try {
        final configName = initialPrefs.getString(CloudDataBackgroundService.manualBackupConfigNameKey) ?? 'Backup';
        final autoDelete = initialPrefs.getBool(CloudDataBackgroundService.manualBackupAutoDeleteKey) ?? false;
        final destination = initialPrefs.getString('manual_backup_destination') ?? 'google_drive';
        
        if (filePaths.isEmpty) {
          debugPrint('[BACKGROUND] Manual backup task fired with no pending paths');
          return Future.value(true);
        }

        await CloudDataBackgroundService._runBackupCore(
          filePaths: filePaths,
          configName: configName,
          autoDelete: autoDelete,
          destination: destination,
        );

        return Future.value(true);
      } catch (e) {
        final errMsg = 'Manual backup task failed: $e';
        debugPrint('[BACKGROUND] $errMsg');
        await CloudDataBackgroundService.log(errMsg, isError: true);
        return Future.value(false);
      }
    }

    // Handle Auto Backup task
    if (task == CloudDataBackgroundService.autoBackupTaskName) {
      try {
        await CloudDataBackgroundService.log('Auto-backup fallback task triggered');
        final shouldRun = await AutoBackupManager.shouldRunScheduledBackup();
        
        if (shouldRun) {
          debugPrint('[BACKGROUND] Backup conditions met, running global auto-backup...');
          await AutoBackupManager.checkForNewMedia();
          debugPrint('[BACKGROUND] Global auto backup completed successfully');
        } else {
          debugPrint('[BACKGROUND] Global auto backup not needed at this time');
        }

        // Additionally, evaluate and run any due BackupConfig schedules.
        await _runDueBackupConfigs();
        
        return Future.value(true);
      } catch (e) {
        final errMsg = 'Auto backup fallback task failed: $e';
        debugPrint('[BACKGROUND] $errMsg');
        await CloudDataBackgroundService.log(errMsg, isError: true);
        return Future.value(false);
      }
    }
    
    // Handle Smart Clean task
    if (task == CloudDataBackgroundService.smartCleanTaskName) {
      try {
        debugPrint('[BACKGROUND] Starting Smart Clean queue processing');
        await processSmartCleanQueue();
        debugPrint('[BACKGROUND] Smart Clean queue processing completed');
        return Future.value(true);
      } catch (e) {
        debugPrint('[BACKGROUND] Smart Clean processing failed: $e');
        return Future.value(false);
      }
    }
    
    // Handle device mapping only task
    // Triggered automatically when app is paused mid-mapping, or by user
    // tapping "Continue in background". inputData carries the user's
    // mapping options so the background run matches the foreground selection.
    if (task == CloudDataBackgroundService.deviceMappingOnlyTaskName) {
      final includePhotos    = inputData?['includePhotos']    as bool? ?? true;
      final includeVideos    = inputData?['includeVideos']    as bool? ?? true;
      final includeDocuments = inputData?['includeDocuments'] as bool? ?? true;
      final mapHiddenFiles   = inputData?['mapHiddenFiles']   as bool? ?? false;
      debugPrint('[BACKGROUND] Starting device-only mapping task '
          '(photos: $includePhotos, videos: $includeVideos, '
          'documents: $includeDocuments, hidden: $mapHiddenFiles)');
      // Show start notification immediately so the user sees activity
      await DeviceMappingNotificationService.startMapping();
      try {
        final deviceService = DeviceDataMappingService();
        final completed = await deviceService.mapDeviceData(
          fromBackground: true,
          showNotifications: true,  // ← show progress & completion notifications
          includePhotos: includePhotos,
          includeVideos: includeVideos,
          includeDocuments: includeDocuments,
          mapHiddenFiles: mapHiddenFiles,
        );
        if (completed) {
          await DataMappingLastRun.saveLastDeviceMappingTime();
          debugPrint('[BACKGROUND] Device data mapping task completed');
        } else {
          // Cancelled or error — cancel any lingering notification
          await DeviceMappingNotificationService.cancel();
          debugPrint('[BACKGROUND] Device data mapping task exited before completion (cancel or error)');
        }
      } catch (e) {
        // Always return true so WorkManager does not retry endlessly.
        // The mapping will be retried on the next scheduled run or app open.
        await DeviceMappingNotificationService.cancel();
        debugPrint('[BACKGROUND] Device data mapping failed (non-fatal): $e');
      }
      return Future.value(true);
    }

    // Handle manual cloud mapping task
    if (task == CloudDataBackgroundService.manualCloudMappingTaskName) {
      try {
        debugPrint('[BACKGROUND] Starting manual cloud data mapping task');
        final integrationService = CloudDataIntegrationService();
        final completed = await integrationService.mapAllCloudData(showNotifications: true);
        if (completed) {
          await DataMappingLastRun.saveLastCloudMappingTime();
          debugPrint('[BACKGROUND] Manual cloud data mapping task completed');
        } else {
          debugPrint('[BACKGROUND] Manual cloud data mapping task exited before completion (cancel or error)');
        }
        return Future.value(completed);
      } catch (e) {
        await DeviceMappingNotificationService.cancelCloudMapping();
        return Future.value(false);
      }
    }

    // Handle manual device mapping task (with notifications)
    if (task == CloudDataBackgroundService.manualDeviceMappingTaskName) {
      final includePhotos    = inputData?['includePhotos']    as bool? ?? true;
      final includeVideos    = inputData?['includeVideos']    as bool? ?? true;
      final includeDocuments = inputData?['includeDocuments'] as bool? ?? true;
      final mapHiddenFiles   = inputData?['mapHiddenFiles']   as bool? ?? false;
      debugPrint('[BACKGROUND] Starting manual device mapping task with notifications '
          '(photos: $includePhotos, videos: $includeVideos, '
          'documents: $includeDocuments, hidden: $mapHiddenFiles)');
      try {
        final deviceService = DeviceDataMappingService();
        final completed = await deviceService.mapDeviceData(
          fromBackground: true,
          showNotifications: true, // This is the key change!
          includePhotos: includePhotos,
          includeVideos: includeVideos,
          includeDocuments: includeDocuments,
          mapHiddenFiles: mapHiddenFiles,
        );
        if (completed) {
          await DataMappingLastRun.saveLastDeviceMappingTime();
          debugPrint('[BACKGROUND] Manual device mapping task completed');
        } else {
          debugPrint('[BACKGROUND] Manual device mapping task exited before completion (cancel or error)');
        }
        return Future.value(true);
      } catch (e) {
        debugPrint('[BACKGROUND] Manual device mapping task failed: $e');
        await DeviceMappingNotificationService.cancel();
        return Future.value(false);
      }
    }

    // Handle general mapping task (Cloud + Device)
    if (task == CloudDataBackgroundService._taskName) {
      try {
        // 1. Cloud data mapping
        final settings = SettingsService();
        final isAutoMappingEnabled = await settings.getAutomaticCloudMappingEnabled();
        
        if (isAutoMappingEnabled) {
          debugPrint('[BACKGROUND] Starting cloud data mapping task');
          final integrationService = CloudDataIntegrationService();
          final completed = await integrationService.mapAllCloudData();
          if (completed) {
            await DataMappingLastRun.saveLastCloudMappingTime();
            debugPrint('[BACKGROUND] Cloud data mapping task completed');
          } else {
            debugPrint('[BACKGROUND] Cloud data mapping task exited before completion (cancel or error)');
          }
        } else {
          debugPrint('[BACKGROUND] Cloud data mapping task skipped (disabled in settings)');
        }

        // 2. Device data mapping
        final isDeviceMappingEnabled = await settings.getAutomaticDeviceMappingEnabled();
        if (isDeviceMappingEnabled) {
          try {
            debugPrint('[BACKGROUND] Starting device data mapping task');
            final deviceService = DeviceDataMappingService();
            final completed = await deviceService.mapDeviceData(fromBackground: true);
            if (completed) {
              await DataMappingLastRun.saveLastDeviceMappingTime();
              debugPrint('[BACKGROUND] Device data mapping task completed');
            } else {
              debugPrint('[BACKGROUND] Device data mapping task exited before completion (cancel or error)');
            }
          } catch (e) {
            debugPrint('[BACKGROUND] Device data mapping failed (may need app open for permissions): $e');
          }
        } else {
          debugPrint('[BACKGROUND] Device data mapping task skipped (disabled in settings)');
        }

        return Future.value(true);
      } catch (e) {
        debugPrint('[BACKGROUND] Cloud data mapping task failed: $e');
        return Future.value(false);
      }
    }

    debugPrint('[BACKGROUND] Unhandled task type: "$task"');
    return Future.value(true);
  });
}

/// Process Smart Clean queue (called by WorkManager in background)
Future<void> processSmartCleanQueue() async {
  final queueService = SmartCleanQueueService();
  final queue = await queueService.getQueue();
  
  if (queue.isEmpty) {
    debugPrint('[SMART_CLEAN_BG] Queue is empty, nothing to process');
    return;
  }
  
  debugPrint('[SMART_CLEAN_BG] Processing ${queue.length} items from queue');
  
  final accountManager = GoogleOAuth2AccountManager();
  await accountManager.loadAccounts();
  
  if (accountManager.accounts.isEmpty) {
    debugPrint('[SMART_CLEAN_BG] No accounts connected, cannot process queue');
    return;
  }
  
  final currentAccount = accountManager.accounts.first;
  final deviceMappingService = DeviceDataMappingService();
  final cloudMappingService = CloudDataMappingService();
  final cloudBackupService = CloudBackupService();
  
  for (final item in queue) {
    try {
      if (item.status == 'completed' || item.status == 'failed') {
        continue; // Skip already processed items
      }
      
      final file = File(item.filePath);
      if (!file.existsSync()) {
        await queueService.markFailed(item.id, 'File no longer exists');
        continue;
      }
      
      // Step 1: Update status to fingerprinting
      await queueService.updateStatus(item.id, 'fingerprinting');
      
      // Ensure fingerprint exists
      final fingerprint = await deviceMappingService.ensureFingerprintExists(file);
      await queueService.updateFingerprint(item.id, fingerprint);
      
      // Step 2: Check if file exists in cloud
      final existsInCloud = await cloudMappingService.checkCloudFingerprintExists(
        fingerprint: fingerprint,
        accountId: currentAccount.email,
      );
      
      if (!existsInCloud) {
        // Step 3: Upload to cloud
        await queueService.updateStatus(item.id, 'uploading');
        await queueService.updateProgress(item.id, 30);
        
        final folderName = file.parent.path.split('/').last;
        final uploadSuccess = await cloudBackupService.backupFile(
          file,
          subfolderName: folderName,
        );
        if (!uploadSuccess) {
          await queueService.markFailed(item.id, 'Upload failed');
          continue;
        }
        
        await queueService.updateProgress(item.id, 70);
      }
      
      // Step 4: Delete file
      await queueService.updateStatus(item.id, 'deleting');
      await queueService.updateProgress(item.id, 90);
      
      await file.delete();
      
      // Step 5: Mark as completed
      await queueService.updateProgress(item.id, 100);
      await queueService.markCompleted(item.id);
      
      debugPrint('[SMART_CLEAN_BG] Successfully processed: ${item.filePath}');
    } catch (e) {
      debugPrint('[SMART_CLEAN_BG] Failed to process ${item.filePath}: $e');
      await queueService.markFailed(item.id, e.toString());
    }
  }
  
  debugPrint('[SMART_CLEAN_BG] Queue processing completed');
}

// ─────────────────────────────────────────────────────────────────────────────
// BackupConfig schedule runner (invoked from autoBackupTask)
// ─────────────────────────────────────────────────────────────────────────────

Future<void> _runDueBackupConfigs({Set<String>? allowedFrequencies}) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('backup_configs');
    if (raw == null || raw.isEmpty) {
      debugPrint('[SCHEDULED_BACKUP] No backup configs found');
      return;
    }

    final configs = BackupConfigService.decodeList(raw);
    if (configs.isEmpty) {
      debugPrint('[SCHEDULED_BACKUP] Config list is empty');
      return;
    }

    final now = DateTime.now();
    bool changed = false;

    for (var config in configs) {
      if (!config.isEnabled) continue;
      if (config.frequency == 'manual') continue;

      if (allowedFrequencies != null &&
          !allowedFrequencies.contains(config.frequency)) {
        continue;
      }

      // Skip configs that have nothing selected
      final hasContent = config.includePhotos ||
          config.includeVideos ||
          config.includeDocuments ||
          config.includeOtherFiles ||
          config.specificFolderPaths.isNotEmpty ||
          config.specificFilePaths.isNotEmpty ||
          config.selectedPhotoFolders.values.any((v) => v) ||
          config.selectedVideoFolders.values.any((v) => v);
      if (!hasContent) continue;

      if (!_isConfigDue(config, now)) continue;

      debugPrint('[SCHEDULED_BACKUP] Config "${config.name}" is due, collecting files...');
      final filePaths = await _collectFilePathsForConfig(config);
      if (filePaths.isEmpty) {
        debugPrint('[SCHEDULED_BACKUP] No files found for "${config.name}"');
        continue;
      }

      await CloudDataBackgroundService.log(
          'Fallback task running due backup for "${config.name}" (${filePaths.length} files)');

      // Run backup inline – bypass DB queue so stale tasks don't interfere
      await CloudDataBackgroundService._runBackupCore(
        filePaths: filePaths.toList(),
        configName: config.name,
        autoDelete: config.autoDeleteAfterBackup,
        destination: config.destination,
        skipDbQueue: true,
      );

      config.lastRun = now;
      changed = true;
      debugPrint('[SCHEDULED_BACKUP] Inline backup finished for "${config.name}"');
    }
    if (changed) {
      final updated = BackupConfigService.encodeList(configs);
      await prefs.setString('backup_configs', updated);
    }
  } catch (e) {
    debugPrint('[SCHEDULED_BACKUP] Error running scheduled backups: $e');
  }
}

bool _isConfigDue(BackupConfig config, DateTime now) {
  final last = config.lastRun;

  // Parse backupTime "HH:mm"
  final parts = config.backupTime.split(':');
  final backupHour = int.tryParse(parts[0]) ?? 2;
  final backupMinute = int.tryParse(parts[1]) ?? 0;
  
  // scheduledToday is the target time on the current date
  final scheduledToday =
      DateTime(now.year, now.month, now.day, backupHour, backupMinute);

  switch (config.frequency) {
    case 'hourly':
      if (last == null) return true;
      return now.difference(last) >= const Duration(hours: 1);
    case 'daily':
      // If never run, it's due if we are past today's scheduled time
      if (last == null) return now.isAfter(scheduledToday);
      
      // Target is today's schedule. If we already ran today AFTER today's schedule, not due.
      if (last.isAfter(scheduledToday)) return false;
      
      // Due if we are now past today's schedule
      return now.isAfter(scheduledToday);

    case 'weekly':
      if (last == null) return now.isAfter(scheduledToday);
      final daysSince = now.difference(last).inDays;
      return daysSince >= 7 && now.isAfter(scheduledToday);

    case 'monthly':
      if (last == null) return now.isAfter(scheduledToday);
      final daysSince = now.difference(last).inDays;
      return daysSince >= 30 && now.isAfter(scheduledToday);

    default:
      return false;
  }
}

Future<Set<String>> _collectFilePathsForConfig(BackupConfig config) async {
  final filePaths = <String>{};

  // 1. Media files via photo_manager (photos/videos)
  final hasSelectedPhotoFolders =
      config.selectedPhotoFolders.values.any((v) => v);
  final hasSelectedVideoFolders =
      config.selectedVideoFolders.values.any((v) => v);
  final wantsMedia = config.includePhotos ||
      config.includeVideos ||
      hasSelectedPhotoFolders ||
      hasSelectedVideoFolders;

  if (wantsMedia) {
    await CloudDataBackgroundService.log('Scanning media for "${config.name}"...');
    try {
      // Use background-safe permission check
      final isGranted = await PermissionService.checkPhotoPermissionOnly();
      if (isGranted) {
        await PhotoManager.setIgnorePermissionCheck(true);
        final wantPhotos = config.includePhotos || hasSelectedPhotoFolders;
        final wantVideos = config.includeVideos || hasSelectedVideoFolders;
        final requestType = (wantPhotos && wantVideos)
            ? RequestType.all
            : wantPhotos
                ? RequestType.image
                : RequestType.video;

        final allAlbums = await PhotoManager.getAssetPathList(type: requestType);
        debugPrint('[SCHEDULED_BACKUP] Albums found: ${allAlbums.length}');

        final selectedNames = <String>{
          ...config.selectedPhotoFolders.entries
              .where((e) => e.value)
              .map((e) => e.key),
          ...config.selectedVideoFolders.entries
              .where((e) => e.value)
              .map((e) => e.key),
        };
        final albums = selectedNames.isEmpty
            ? allAlbums
            : allAlbums.where((a) => selectedNames.contains(a.name)).toList();

        debugPrint('[SCHEDULED_BACKUP] Backing up ${albums.length} media album(s): '
            '${albums.map((a) => a.name).join(', ')}');

        int mediaCount = 0;
        for (final album in albums) {
          final assets = await album.getAssetListPaged(page: 0, size: 10000);
          for (final asset in assets) {
            final file = await asset.file;
            if (file != null) {
              filePaths.add(file.path);
              mediaCount++;
            }
          }
        }
        await CloudDataBackgroundService.log('Media scan complete: $mediaCount files found');
      } else {
        await CloudDataBackgroundService.log('Photo permission denied in background', isError: true);
        debugPrint('[SCHEDULED_BACKUP] photo_manager permission denied in background');
      }
    } catch (e) {
      final errMsg = 'Photo manager error during scan: $e';
      await CloudDataBackgroundService.log(errMsg, isError: true);
      debugPrint('[SCHEDULED_BACKUP] $errMsg');
    } finally {
      await PhotoManager.setIgnorePermissionCheck(false);
    }
  }

  // 2. Documents (same rules as in BackupConfigsScreen)
  if (config.includeDocuments) {
    const docExtensions = {
      '.pdf', '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx',
      '.txt', '.csv',
    };
    final scanRoots = <String>[
      '/storage/emulated/0/Documents',
      '/storage/emulated/0/Download',
      '/storage/emulated/0/Downloads',
    ];
    final selectedDocFolders = config.selectedDocumentFolders.entries
        .where((e) => e.value)
        .map((e) => e.key)
        .toSet();

    await CloudDataBackgroundService.log('Scanning documents for "${config.name}"...');
    int docCount = 0;
    for (final root in scanRoots) {
      final dir = Directory(root);
      if (!await dir.exists()) continue;
      try {
        await for (final entity
            in dir.list(recursive: true, followLinks: false)) {
          if (entity is! File) continue;
          final lowerPath = entity.path.toLowerCase();
          final dotIndex = lowerPath.lastIndexOf('.');
          if (dotIndex == -1) continue;
          final ext = lowerPath.substring(dotIndex);
          if (!docExtensions.contains(ext)) continue;

          if (selectedDocFolders.isNotEmpty) {
            final parentName = entity.parent.path.split('/').last;
            if (!selectedDocFolders.contains(parentName)) continue;
          }
          filePaths.add(entity.path);
          docCount++;
        }
      } catch (_) {}
    }
    await CloudDataBackgroundService.log('Document scan complete: $docCount files found');
  }

  // 3. Other files (same as BackupConfigsScreen)
  if (config.includeOtherFiles) {
    const otherExtensions = {
      '.zip', '.rar', '.7z', '.tar', '.gz',
      '.apk', '.mp3', '.wav', '.aac', '.flac',
    };
    final scanRoots = <String>[
      '/storage/emulated/0/Documents',
      '/storage/emulated/0/Download',
      '/storage/emulated/0/Downloads',
    ];
    for (final root in scanRoots) {
      final dir = Directory(root);
      if (!await dir.exists()) continue;
      try {
        await for (final entity
            in dir.list(recursive: true, followLinks: false)) {
          if (entity is! File) continue;
          final lowerPath = entity.path.toLowerCase();
          final dotIndex = lowerPath.lastIndexOf('.');
          if (dotIndex == -1) continue;
          final ext = lowerPath.substring(dotIndex);
          if (otherExtensions.contains(ext)) {
            filePaths.add(entity.path);
          }
        }
      } catch (_) {}
    }
  }

  // 4. Explicit custom folder paths
  for (final folderPath in config.specificFolderPaths) {
    final dir = Directory(folderPath);
    if (!await dir.exists()) continue;
    try {
      await for (final entity
          in dir.list(recursive: true, followLinks: false)) {
        if (entity is File) filePaths.add(entity.path);
      }
    } catch (_) {}
  }
  // 5. Individual file paths
  for (final filePath in config.specificFilePaths) {
    if (await File(filePath).exists()) {
      filePaths.add(filePath);
    }
  }

  return filePaths;
}

/// Service to manage cloud data mapping lifecycle
class CloudDataMappingManager {
  static final CloudDataMappingManager _instance = CloudDataMappingManager._internal();
  factory CloudDataMappingManager() => _instance;
  CloudDataMappingManager._internal();

  final CloudDataIntegrationService _integrationService = CloudDataIntegrationService();
  final GoogleOAuth2AccountManager _accountManager = GoogleOAuth2AccountManager();
  
  bool _isMapping = false;

  /// Start automatic cloud data mapping (only if enabled in settings)
  /// This no longer uses an in-app timer; it's triggered from the UI or WorkManager.
  Future<void> startAutomaticMapping() async {
    if (_isMapping) return;
    
    // Check if automatic mapping (either cloud or device) is enabled in settings
    final settings = SettingsService();
    final isCloudEnabled = await settings.getAutomaticCloudMappingEnabled();
    final isDeviceEnabled = await settings.getAutomaticDeviceMappingEnabled();
    
    if (!isCloudEnabled && !isDeviceEnabled) {
      debugPrint('[MAPPING_MANAGER] Automatic mapping is disabled in settings (both cloud & device)');
      return;
    }
    
    _isMapping = true;
    
    // Run mapping once on start if needed, but no longer periodic in-app
    await _runMappingTask();
    
    _isMapping = false;
    debugPrint('[MAPPING_MANAGER] One-time cloud data mapping finished');
  }

  /// Stop automatic cloud data mapping
  void stopAutomaticMapping() {
    _isMapping = false;
    debugPrint('[MAPPING_MANAGER] Mapping manager status reset');
  }

  /// Run mapping task manually
  Future<void> runMappingTask() async {
    await _runMappingTask();
  }

  /// Internal method to run the mapping task
  Future<void> _runMappingTask() async {
    if (_isMapping) {
      final settings = SettingsService();
      final isCloudEnabled = await settings.getAutomaticCloudMappingEnabled();
      final isDeviceEnabled = await settings.getAutomaticDeviceMappingEnabled();

      // Cloud Mapping
      if (isCloudEnabled) {
        try {
          debugPrint('[MAPPING_MANAGER] Running cloud data mapping task');
          await _integrationService.mapAllCloudData();
          await DataMappingLastRun.saveLastCloudMappingTime();
          debugPrint('[MAPPING_MANAGER] Cloud data mapping task completed');
        } catch (e) {
          debugPrint('[MAPPING_MANAGER] Cloud data mapping task failed: $e');
        }
      }

      // Device Mapping
      if (isDeviceEnabled) {
        try {
          debugPrint('[MAPPING_MANAGER] Running device data mapping task');
          final deviceService = DeviceDataMappingService();
          await deviceService.mapDeviceData(fromBackground: true);
          await DataMappingLastRun.saveLastDeviceMappingTime();
          debugPrint('[MAPPING_MANAGER] Device data mapping task completed');
        } catch (e) {
          debugPrint('[MAPPING_MANAGER] Device data mapping task failed: $e');
        }
      }
    }
  }

  /// Check if mapping is currently running
  bool get isMapping => _isMapping;

  /// Get mapping status
  Future<MappingStatus> getMappingStatus() async {
    await _accountManager.loadAccounts();
    final accounts = _accountManager.accounts;
    
    if (accounts.isEmpty) {
      return MappingStatus.noAccounts;
    }
    
    if (_isMapping) {
      return MappingStatus.mapping;
    }
    
    return MappingStatus.ready;
  }
}

/// Status of cloud data mapping
enum MappingStatus {
  noAccounts,
  ready,
  mapping,
  error,
}

/// Extension to get user-friendly status messages
extension MappingStatusExtension on MappingStatus {
  String get message {
    switch (this) {
      case MappingStatus.noAccounts:
        return 'No accounts connected. Please add an account to start mapping.';
      case MappingStatus.ready:
        return 'Ready to map cloud data. Tap to start.';
      case MappingStatus.mapping:
        return 'Mapping cloud data in progress...';
      case MappingStatus.error:
        return 'Error occurred during mapping. Please try again.';
    }
  }
  
  bool get canStart => this == MappingStatus.ready;
  bool get isActive => this == MappingStatus.mapping;
}
