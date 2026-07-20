import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'cloud_data_mapping_service.dart';
import 'hash_util.dart';
import 'device_mapping_notification_service.dart';
import 'foreground_service_manager.dart';
import 'package:path_provider/path_provider.dart';
import '../models/photo_folder_info.dart';

/// Service to map local device data with hash indexing
class DeviceDataMappingService {
  static final DeviceDataMappingService _instance = DeviceDataMappingService._internal();
  factory DeviceDataMappingService() => _instance;
  DeviceDataMappingService._internal();

  final CloudDataMappingService _cloudMappingService = CloudDataMappingService();
  
  // Document file extensions to scan
  static const documentExtensions = [
    'pdf',
    'doc', 'docx',
    'xls', 'xlsx',
    'ppt', 'pptx',
    'txt',
    'zip', 'rar', '7z',
    'epub', 'mobi',
  ];
  
  /// Map all device data (photos, videos, documents) with SHA-256 hashing.
  ///
  /// - [includePhotos]: whether to include images from the system media library.
  /// - [includeVideos]: whether to include videos from the system media library.
  /// - [includeDocuments]: whether to include documents scanned from common folders.
  ///
  /// Uses photo_manager like Smart Clean to avoid permission issues.
  /// When [cancelRequested] is set to true, mapping stops at the next checkpoint.
  /// When [fromBackground] is true (e.g. WorkManager), do not call requestPermissionExtend
  /// (it needs Activity context and throws NPE on Android). Instead check via permission_handler
  /// and use setIgnorePermissionCheck; if permission not granted, return without throwing.
  ///
  /// Returns `true` only when mapping runs to completion without a cancellation
  /// request and without hitting a fatal error. Returns `false` when the run
  /// is cancelled early or aborted by an unrecoverable error.
  Future<bool> mapDeviceData({
    ValueNotifier<bool>? cancelRequested,
    bool fromBackground = false,
    bool showNotifications = false,
    bool includePhotos = true,
    bool includeVideos = true,
    bool includeDocuments = true,
    bool mapHiddenFiles = false,
  }) async {
    await _cloudMappingService.init();
    debugPrint('[DEVICE_MAPPING] Starting device data mapping... (fromBackground: $fromBackground)');

    final prefs = await SharedPreferences.getInstance();
    // Clear flag when starting a new run
    await prefs.setBool('device_mapping_cancel_requested', false);

    bool _internalCancelled = false;
    Future<void> _updateCancelStatus() async {
      if (_internalCancelled) return;
      if (cancelRequested?.value == true) {
        _internalCancelled = true;
        return;
      }
      try {
        final p = await SharedPreferences.getInstance();
        final cancelled = p.getBool('device_mapping_cancel_requested') ?? false;
        if (cancelled) {
          debugPrint('[DEVICE_MAPPING] Cancel requested via SharedPreferences');
          _internalCancelled = true;
          return;
        }
      } catch (_) {
        // If we can't read the flag, just fall back to the current in-memory state.
      }
    }

    bool cancelled() => _internalCancelled;
    // Enable WakeLock to prevent Android from killing the app when user switches apps
    bool wakelockEnabled = false;
    bool notificationStarted = false;
    bool completed = false;

    try {
      // Enable WakeLock only if NOT in background (it requires an Activity context)
      if (!fromBackground) {
        await WakelockPlus.enable();
        wakelockEnabled = true;
        debugPrint('[DEVICE_MAPPING] WakeLock enabled - app will stay alive during mapping');
      }
      if (fromBackground) {
        // In background (WorkManager) there is no Activity context; requestPermissionExtend
        // throws NPE in photo_manager's getAuthValue. Check permission without requesting.
        var status = await Permission.photos.status;
        if (!status.isGranted) {
          status = await Permission.storage.status;
        }
        if (!status.isGranted) {
          debugPrint('[DEVICE_MAPPING] Skipping device mapping in background: photo permission not granted');
          return false;
        }
        await PhotoManager.setIgnorePermissionCheck(true);
      } else {
        final permission = await PhotoManager.requestPermissionExtend();
        if (!permission.isAuth) {
          debugPrint('[ERROR] Photo permission not granted');
          throw Exception('Photo permissions required for device mapping.');
        }
      }
      if (cancelled()) return false;

      // Request storage permission for document scanning (Android 11+)
      if (!fromBackground) {
        final storageStatus = await Permission.manageExternalStorage.request();
        if (!storageStatus.isGranted) {
          debugPrint('[DEVICE_MAPPING] Storage permission not granted, will skip documents');
        } else {
          debugPrint('[DEVICE_MAPPING] Storage permission granted for document scanning');
        }
      }

      debugPrint('[DEVICE_MAPPING] Photo permission granted');
      final List<AssetPathEntity> albums = await PhotoManager.getAssetPathList(
        type: RequestType.common,
      );
      if (cancelled()) return false;

      debugPrint('[DEVICE_MAPPING] Found ${albums.length} albums');
      
      // Count total files first (approximate – actual mapped subset depends on media-type filters)
      int totalFiles = 0;
      for (final album in albums) {
        totalFiles += await album.assetCountAsync;
      }
      
      
      // In foreground: start native service + Flutter notification
      // In background: MethodChannel is dead after swipe, so ONLY write to SharedPreferences
      // (the native service's SharedPreferences listener will update the notification automatically)
      if (!fromBackground || showNotifications) {
        // When running in a WorkManager background isolate with showNotifications:true,
        // the notification plugin must be explicitly initialized in THIS isolate.
        if (fromBackground && showNotifications) {
          try {
            await DeviceMappingNotificationService.initialize();
          } catch (e) {
            debugPrint('[DEVICE_MAPPING] Background notification init failed: $e');
          }
        }
        try {
          if (!fromBackground) {
            await ForegroundServiceManager.startService(totalFiles: totalFiles);
            debugPrint('[DEVICE_MAPPING] Started foreground service for $totalFiles files');
          }
        } catch (e) {
          debugPrint('[DEVICE_MAPPING] Failed to start foreground service: $e');
        }
        try {
          await DeviceMappingNotificationService.startMapping(totalFiles: totalFiles);
        } catch (_) {}
      }
      
      if (fromBackground) {
        // Write initial progress to SharedPreferences so the native notification shows the total
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setInt('device_mapping_current', 0);
          await prefs.setInt('device_mapping_total', totalFiles);
          debugPrint('[DEVICE_MAPPING] Background: wrote initial progress to prefs (total=$totalFiles)');
        } catch (e) {
          debugPrint('[DEVICE_MAPPING] Background: failed to write initial prefs: $e');
        }
      }
      
      int totalFilesMapped = 0;
      final currentAssetIds = <String>{};
      final List<Map<String, dynamic>> batchItems = []; // Batch buffer
      const int batchSize = 20; // Reduced to 20 for more frequent updates
      const int parallelProcessingLimit = 5; 

      for (final album in albums) {
        await _updateCancelStatus();
        if (cancelled()) break;
        
        if (!mapHiddenFiles && album.name.startsWith('.')) {
          continue;
        }
        
        final assetCount = await album.assetCountAsync;
        if (assetCount == 0) continue;

        debugPrint('[DEVICE_MAPPING] Album: ${album.name}, $assetCount assets. Fetching in chunks...');
        
        // Paginate asset fetching to avoid memory issues with large albums (e.g. 23k files)
        const int pageSize = 500;
        for (int start = 0; start < assetCount; start += pageSize) {
          await _updateCancelStatus();
          if (cancelled()) break;

          final end = (start + pageSize > assetCount) ? assetCount : start + pageSize;
          final List<AssetEntity> assets = await album.getAssetListRange(
            start: start,
            end: end,
          );
          
          final assetsToProcess = <AssetEntity>[];
          for (final asset in assets) {
            // Respect filters
            final fileName = asset.title ?? '';
            if (!mapHiddenFiles && fileName.startsWith('.')) continue;
            if ((asset.type == AssetType.image && !includePhotos) ||
                (asset.type == AssetType.video && !includeVideos)) {
              continue;
            }
            assetsToProcess.add(asset);
            currentAssetIds.add(asset.id);
          }

          // Process the chunk in parallel batches
          for (int i = 0; i < assetsToProcess.length; i += parallelProcessingLimit) {
            await _updateCancelStatus();
            if (cancelled()) break;
            
            final batch = assetsToProcess.skip(i).take(parallelProcessingLimit).toList();
            final results = await Future.wait(
              batch.map((asset) async {
                try {
                  return await _prepareAssetMapping(asset);
                } catch (e) {
                  debugPrint('[ERROR] Failed to map asset ${asset.id}: $e');
                  return null;
                }
              }),
            );
            
            for (final mappingEntry in results) {
              if (mappingEntry != null) {
                batchItems.add(mappingEntry);
              }
              totalFilesMapped++;
            }
            
            if (batchItems.length >= batchSize) {
              await _flushBatch(batchItems);
              
              if (!fromBackground) {
                // Foreground: update via MethodChannel + Flutter notification
                await DeviceMappingNotificationService.updateProgress(
                  current: totalFilesMapped,
                  total: totalFiles,
                );
                try {
                  await ForegroundServiceManager.updateProgress(
                    current: totalFilesMapped,
                    total: totalFiles,
                  );
                } catch (_) {}
              } else {
                // Background: only write to SharedPreferences (native service reads and updates notification)
                try {
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setInt('device_mapping_current', totalFilesMapped);
                  await prefs.setInt('device_mapping_total', totalFiles);
                } catch (_) {}
              }
              
              if (showNotifications) {
                await DeviceMappingNotificationService.updateProgress(
                  current: totalFilesMapped,
                  total: totalFiles,
                );
              }
              debugPrint('[DEVICE_MAPPING] Progress: $totalFilesMapped/$totalFiles');
            }
          }
        }
      }
      
      // Flush any remaining items
      if (batchItems.isNotEmpty && !cancelled()) {
        await _flushBatch(batchItems);
      }
      
      // Scan documents...
      if (!fromBackground && !cancelled() && includeDocuments) {
        final documents = await _scanDocuments(mapHiddenFiles: mapHiddenFiles);
        for (final doc in documents) {
          await _updateCancelStatus();
          if (cancelled()) break;
          
          try {
            final mappingEntry = await _prepareDocumentMapping(doc);
            if (mappingEntry != null) batchItems.add(mappingEntry);
            totalFilesMapped++;
            
            if (batchItems.length >= batchSize) {
              await _flushBatch(batchItems);
              final totalWithDocs = (totalFiles + documents.length).toInt();
              if (showNotifications) {
                await DeviceMappingNotificationService.updateProgress(
                  current: totalFilesMapped,
                  total: totalWithDocs,
                );
              }
              await ForegroundServiceManager.updateProgress(
                current: totalFilesMapped,
                total: totalWithDocs,
              );
            }
          } catch (_) {}
        }
        if (batchItems.isNotEmpty && !cancelled()) {
          await _flushBatch(batchItems);
        }
      }

      if (cancelled()) {
        await ForegroundServiceManager.stopService();
        await DeviceMappingNotificationService.cancel();
        return false;
      }

      await _removeDeviceEntriesGoneFromDevice(currentAssetIds);
      await _cloudMappingService.cleanupOrphanedDuplicateGroups();
      
      // Stop foreground service and show completion
      if (!fromBackground || showNotifications) {
        try { if (!fromBackground) await ForegroundServiceManager.stopService(); } catch (_) {}
        await DeviceMappingNotificationService.showCompletion(
          totalMapped: totalFilesMapped,
          totalFiles: totalFiles,
        );
      }
      
      if (fromBackground) {
        // Signal native service to stop and dismiss notification
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setInt('device_mapping_current', totalFilesMapped);
          await prefs.setInt('device_mapping_total', totalFilesMapped);
          await prefs.setBool('device_mapping_completed', true); // triggers native stop
          debugPrint('[DEVICE_MAPPING] Background mapping completed: $totalFilesMapped files');
        } catch (_) {}
      }
      
      debugPrint('[DEVICE_MAPPING] Device data mapping completed: $totalFilesMapped files');
      completed = true;
    } catch (e) {
      debugPrint('[ERROR] Failed to map device data: $e');
      
      // Cancel notification on error
      try {
        await DeviceMappingNotificationService.cancel();
      } catch (_) {}
    } finally {
      // Always disable WakeLock when done (if it was enabled)
      if (wakelockEnabled) {
        await WakelockPlus.disable();
        debugPrint('[DEVICE_MAPPING] WakeLock disabled');
      }
      
      if (fromBackground) {
        await PhotoManager.setIgnorePermissionCheck(false);
      }
    }

    return completed;
  }
  
  /// Prepare asset mapping entry without writing to database (for batching)
  Future<Map<String, dynamic>?> _prepareAssetMapping(AssetEntity asset) async {
    try {
      final title = asset.title ?? 'Unknown';
      final filePath = asset.relativePath ?? title;
      final fileRef = await asset.originFile;
      final sizeBytes = await fileRef?.length() ?? 0;
      final modifiedMs = asset.modifiedDateTime?.millisecondsSinceEpoch ?? DateTime.now().millisecondsSinceEpoch;
      final now = DateTime.now().millisecondsSinceEpoch;
      
      // Determine media type
      String mediaType = 'other';
      if (asset.type == AssetType.image) {
        mediaType = 'photo';
      } else if (asset.type == AssetType.video) {
        mediaType = 'video';
      }
      
      // OPTIMIZATION: Check if file is unchanged (size + lastModified same)
      final db = _cloudMappingService.database;
      if (db != null) {
        final existing = await db.query(
          'account_data_mapping',
          where: 'account_id = ? AND cloud_item_id = ?',
          whereArgs: ['device', asset.id],
          limit: 1,
        );
        
        if (existing.isNotEmpty) {
          final oldSizeBytes = existing.first['size_bytes'] as int;
          final oldModifiedMs = existing.first['last_modified_ms'] as int;
          
          // File unchanged - skip hashing
          if (oldSizeBytes == sizeBytes && oldModifiedMs == modifiedMs) {
            await db.update(
              'account_data_mapping',
              {'last_verified_at_ms': now},
              where: 'account_id = ? AND cloud_item_id = ?',
              whereArgs: ['device', asset.id],
            );
            return null;
          }
        }
      }
      
      // File is new or changed - compute fingerprints
      final fingerprintData = '${asset.id}-$title-$sizeBytes-$modifiedMs';
      String fileFingerprint;
      String md5Checksum = '';
      
      if (fileRef != null && sizeBytes > 0) {
        try {
          fileFingerprint = await HashUtil.contentFingerprintFromFile(fileRef);
          md5Checksum = await HashUtil.computeMD5(fileRef);
        } catch (_) {
          fileFingerprint = _generateHash(fingerprintData);
        }
      } else {
        fileFingerprint = _generateHash(fingerprintData);
      }
      
      return {
        'account_id': 'device',
        'file_fingerprint': fileFingerprint,
        'md5_checksum': md5Checksum,
        'provider': 'device',
        'cloud_item_id': asset.id,
        'path_relative': filePath,
        'size_bytes': sizeBytes,
        'media_type': mediaType,
        'last_modified_ms': modifiedMs,
        'first_seen_at_ms': now,
        'last_verified_at_ms': now,
        'is_duplicate': 0,
        'duplicate_group_id': null,
      };
    } catch (e) {
      debugPrint('[ERROR] Failed to prepare asset: $e');
      return null;
    }
  }
  
  /// Flush batch of mapping entries to database
  Future<void> _flushBatch(List<Map<String, dynamic>> batchItems) async {
    if (batchItems.isEmpty) return;
    
    try {
      await _cloudMappingService.mapAccountData(
        accountId: 'device',
        provider: 'device',
        cloudItems: batchItems,
      );
      
      debugPrint('[DEVICE_MAPPING] Flushed batch of ${batchItems.length} files');
      batchItems.clear();
    } catch (e) {
      debugPrint('[ERROR] Failed to flush batch: $e');
    }
  }
  
  /// Scan file system for documents (PDFs, Word, Excel, etc.)
  Future<List<File>> _scanDocuments({bool mapHiddenFiles = false}) async {
    final List<File> documents = [];
    
    try {
      // Common document directories on Android
      final basePath = '/storage/emulated/0';
      final directories = [
        Directory('$basePath/Download'),
        Directory('$basePath/Downloads'),
        Directory('$basePath/Documents'),
        Directory('$basePath/DCIM'),
      ];
      
      for (final dir in directories) {
        if (!await dir.exists()) continue;
        
        try {
          await for (final entity in dir.list(recursive: true, followLinks: false)) {
            if (entity is File) {
              final fileName = p.basename(entity.path);
              
              // Skip hidden files (starting with .) if mapHiddenFiles is false
              if (!mapHiddenFiles && fileName.startsWith('.')) {
                continue;
              }
              
              final ext = p.extension(entity.path).toLowerCase().replaceAll('.', '');
              if (documentExtensions.contains(ext)) {
                documents.add(entity);
              }
            }
          }
        } catch (e) {
          debugPrint('[DEVICE_MAPPING] Error scanning directory ${dir.path}: $e');
        }
      }
      
      debugPrint('[DEVICE_MAPPING] Document scan complete: found ${documents.length} documents');
    } catch (e) {
      debugPrint('[ERROR] Failed to scan documents: $e');
    }
    
    return documents;
  }
  
  /// Prepare document mapping entry
  Future<Map<String, dynamic>?> _prepareDocumentMapping(File file) async {
    try {
      final stat = await file.stat();
      final sizeBytes = stat.size;
      final modifiedMs = stat.modified.millisecondsSinceEpoch;
      final now = DateTime.now().millisecondsSinceEpoch;
      
      // Check if file is unchanged
      final db = _cloudMappingService.database;
      if (db != null) {
        final existing = await db.query(
          'account_data_mapping',
          where: 'account_id = ? AND cloud_item_id = ?',
          whereArgs: ['device', file.path],
          limit: 1,
        );
        
        if (existing.isNotEmpty) {
          final oldSizeBytes = existing.first['size_bytes'] as int;
          final oldModifiedMs = existing.first['last_modified_ms'] as int;
          
          if (oldSizeBytes == sizeBytes && oldModifiedMs == modifiedMs) {
            await db.update(
              'account_data_mapping',
              {'last_verified_at_ms': now},
              where: 'account_id = ? AND cloud_item_id = ?',
              whereArgs: ['device', file.path],
            );
            return null;
          }
        }
      }
      
      // Compute fingerprints
      final fileFingerprint = await HashUtil.contentFingerprintFromFile(file);
      final md5Checksum = await HashUtil.computeMD5(file);
      
      return {
        'account_id': 'device',
        'file_fingerprint': fileFingerprint,
        'md5_checksum': md5Checksum,
        'provider': 'device',
        'cloud_item_id': file.path,
        'path_relative': file.path,
        'size_bytes': sizeBytes,
        'media_type': 'document',
        'last_modified_ms': modifiedMs,
        'first_seen_at_ms': now,
        'last_verified_at_ms': now,
        'is_duplicate': 0,
        'duplicate_group_id': null,
      };
    } catch (e) {
      debugPrint('[ERROR] Failed to prepare document ${file.path}: $e');
      return null;
    }
  }
  
  /// Map a single asset using photo_manager (optimized with incremental sync)
  Future<void> _mapAsset(AssetEntity asset) async {
    try {
      final title = asset.title ?? 'Unknown';
      final filePath = asset.relativePath ?? title;
      final fileRef = await asset.originFile;
      final sizeBytes = await fileRef?.length() ?? 0;
      final modifiedMs = asset.modifiedDateTime?.millisecondsSinceEpoch ?? DateTime.now().millisecondsSinceEpoch;
      final now = DateTime.now().millisecondsSinceEpoch;
      
      // Determine media type
      String mediaType = 'other';
      if (asset.type == AssetType.image) {
        mediaType = 'photo';
      } else if (asset.type == AssetType.video) {
        mediaType = 'video';
      }
      
      // OPTIMIZATION: Check if file is unchanged (size + lastModified same)
      // If unchanged, skip expensive hashing and just update last_verified_at_ms
      final db = _cloudMappingService.database;
      if (db != null) {
        final existing = await db.query(
          'account_data_mapping',
          where: 'account_id = ? AND cloud_item_id = ?',
          whereArgs: ['device', asset.id],
          limit: 1,
        );
        
        if (existing.isNotEmpty) {
          final oldSizeBytes = existing.first['size_bytes'] as int;
          final oldModifiedMs = existing.first['last_modified_ms'] as int;
          
          // File unchanged - skip hashing, just update verification timestamp
          if (oldSizeBytes == sizeBytes && oldModifiedMs == modifiedMs) {
            await db.update(
              'account_data_mapping',
              {'last_verified_at_ms': now},
              where: 'account_id = ? AND cloud_item_id = ?',
              whereArgs: ['device', asset.id],
            );
            return; // Skip expensive hashing!
          }
        }
      }
      
      // File is new or changed - compute content-based fingerprint
      final fingerprintData = '${asset.id}-$title-$sizeBytes-$modifiedMs';
      String fileFingerprint;
      if (fileRef != null && sizeBytes > 0) {
        try {
          fileFingerprint = await HashUtil.contentFingerprintFromFile(fileRef);
        } catch (_) {
          fileFingerprint = _generateHash(fingerprintData);
        }
      } else {
        fileFingerprint = _generateHash(fingerprintData);
      }
      
      // Store in database
      final mappingEntry = {
        'account_id': 'device',
        'file_fingerprint': fileFingerprint,
        'provider': 'device',
        'cloud_item_id': asset.id,
        'path_relative': filePath,
        'size_bytes': sizeBytes,
        'media_type': mediaType,
        'last_modified_ms': modifiedMs,
        'first_seen_at_ms': now,
        'last_verified_at_ms': now,
        'is_duplicate': 0,
        'duplicate_group_id': null,
      };
      
      await _cloudMappingService.mapAccountData(
        accountId: 'device',
        provider: 'device',
        cloudItems: [mappingEntry],
      );
      
      final sizeMb = sizeBytes > 0 ? (sizeBytes / (1024 * 1024)).toStringAsFixed(2) : '0.00';
      debugPrint('[DEVICE_MAPPING] Mapped: $title (${sizeMb}MB)');
    } catch (e) {
      debugPrint('[ERROR] Failed to map asset: $e');
    }
  }
  
  /// Remove from SQL any device entries that are no longer on the device (optimized timestamp-based cleanup).
  /// Uses last_verified_at_ms to detect deletions without individual rechecks.
  Future<void> _removeDeviceEntriesGoneFromDevice(Set<String> currentAssetIds) async {
    final db = _cloudMappingService.database;
    if (db == null) return;
    
    // Get current sync timestamp (set at start of mapDeviceData)
    final syncStartTime = DateTime.now().millisecondsSinceEpoch;
    
    // All files found during this sync have last_verified_at_ms >= syncStartTime - 60000 (1 min buffer)
    // Files NOT found will have older last_verified_at_ms
    // Delete entries that weren't verified in this sync
    
    // First, get list of entries to delete for logging
    final toDelete = await db.query(
      'account_data_mapping',
      where: 'account_id = ? AND provider = ? AND last_verified_at_ms < ?',
      whereArgs: ['device', 'device', syncStartTime - 60000],
    );
    
    if (toDelete.isNotEmpty) {
      debugPrint('[DEVICE_MAPPING] Removing ${toDelete.length} device entries (gone from device)');
      
      // Batch delete - much faster than individual deletes
      final deletedCount = await db.delete(
        'account_data_mapping',
        where: 'account_id = ? AND provider = ? AND last_verified_at_ms < ?',
        whereArgs: ['device', 'device', syncStartTime - 60000],
      );
      
      debugPrint('[DEVICE_MAPPING] Deleted $deletedCount stale device entries');
    }
  }
  
  /// Generate hash for metadata-based fingerprinting
  String _generateHash(String data) {
    // Simple hash based on data
    return data.hashCode.toString();
  }
  
  /// Get device directories to scan
  /// Scans only accessible media directories (no permission issues)
  Future<List<String>> _getDeviceDirectories() async {
    final List<String> directories = [];
    
    try {
      // Android directories - only accessible ones
      if (Platform.isAndroid) {
        // Common accessible directories
        final directoriesToCheck = [
          '/storage/emulated/0/DCIM',
          '/storage/emulated/0/Download',
          '/storage/emulated/0/Pictures',
          '/storage/emulated/0/Documents',
          '/storage/emulated/0/Movies',
          '/storage/emulated/0/Music',
        ];
        
        for (final dirPath in directoriesToCheck) {
          try {
            final dir = Directory(dirPath);
            if (await dir.exists()) {
              // Test if we can list it
              await dir.listSync();
              directories.add(dirPath);
              debugPrint('[DEVICE_MAPPING] Adding accessible directory: $dirPath');
            }
          } catch (e) {
            debugPrint('[DEVICE_MAPPING] Cannot access $dirPath: $e');
          }
        }
        
        debugPrint('[DEVICE_MAPPING] Will scan ${directories.length} directories');
      }
      
      // iOS directories
      if (Platform.isIOS) {
        // iOS uses NSDocumentDirectory via path_provider
        // Implement iOS specific paths if needed
      }
    } catch (e) {
      debugPrint('[ERROR] Failed to get device directories: $e');
    }
    
    return directories;
  }
  
  /// Map a directory recursively
  Future<void> _mapDirectory(String directoryPath) async {
    try {
      final directory = Directory(directoryPath);
      
      if (!await directory.exists()) {
        debugPrint('[DEVICE_MAPPING] Directory not found: $directoryPath');
        return;
      }
      
      debugPrint('[DEVICE_MAPPING] Scanning directory: $directoryPath');
      
      int fileCount = 0;
      
      // Use async iteration to handle large directories better
      await for (final fileSystemEntity in directory.list(recursive: true)) {
        try {
          if (fileSystemEntity is File) {
            final file = fileSystemEntity;
            
            // Check if it's a supported file type
            if (_isSupportedFileType(file.path)) {
              try {
                await _mapFile(file);
                fileCount++;
                
                // Log progress every 100 files
                if (fileCount % 100 == 0) {
                  debugPrint('[DEVICE_MAPPING] Progress: $fileCount files mapped from $directoryPath');
                }
              } catch (e) {
                // Skip files that can't be mapped
                debugPrint('[ERROR] Failed to map file ${file.path}: $e');
              }
            }
          }
        } catch (e) {
          // Skip entities that can't be processed
          debugPrint('[ERROR] Failed to process entity in $directoryPath: $e');
        }
      }
      
      debugPrint('[DEVICE_MAPPING] Mapped $fileCount files from: $directoryPath');
    } catch (e) {
      if (e.toString().contains('Permission denied')) {
        debugPrint('[DEVICE_MAPPING] Permission denied for $directoryPath - skipping');
      } else {
        debugPrint('[ERROR] Failed to map directory $directoryPath: $e');
      }
    }
  }
  
  /// Map a single file with hash
  Future<void> _mapFile(File file) async {
    try {
      // Get file properties
      final stat = await file.stat();
      final sizeBytes = stat.size;
      final lastModifiedMs = stat.modified.millisecondsSinceEpoch;
      final fileName = p.basename(file.path);
      final relativePath = file.path;
      
      // Determine media type
      final mediaType = _getMediaType(file.path);
      
      // Content-based fingerprint (first+last 128KB) so same file on cloud with different name is detected as duplicate
      final fileFingerprint = await HashUtil.contentFingerprintFromFile(file);
      
      // Store in database with account_id as 'device'
      final mappingEntry = {
        'account_id': 'device',
        'file_fingerprint': fileFingerprint,
        'provider': 'device',
        'cloud_item_id': null,
        'path_relative': relativePath,
        'size_bytes': sizeBytes,
        'media_type': mediaType,
        'last_modified_ms': lastModifiedMs,
        'first_seen_at_ms': DateTime.now().millisecondsSinceEpoch,
        'last_verified_at_ms': DateTime.now().millisecondsSinceEpoch,
        'is_duplicate': 0,
        'duplicate_group_id': null,
      };
      
      // Use cloud mapping service to store
      await _cloudMappingService.mapAccountData(
        accountId: 'device',
        provider: 'device',
        cloudItems: [mappingEntry],
      );
      
      debugPrint('[DEVICE_MAPPING] Mapped: $fileName (Hash: ${fileFingerprint.substring(0, 8)}...)');
    } catch (e) {
      debugPrint('[ERROR] Failed to process file: $e');
    }
  }
  
  /// Check if file type is supported
  bool _isSupportedFileType(String filePath) {
    final extension = p.extension(filePath).toLowerCase();
    
    // Image files
    if (['.jpg', '.jpeg', '.png', '.gif', '.bmp', '.webp', '.heic'].contains(extension)) {
      return true;
    }
    
    // Video files
    if (['.mp4', '.mov', '.avi', '.mkv', '.webm', '.3gp'].contains(extension)) {
      return true;
    }
    
    // Document files
    if (['.pdf', '.doc', '.docx', '.txt', '.rtf'].contains(extension)) {
      return true;
    }
    
    return false;
  }
  
  
  /// Get media type from file extension
  String _getMediaType(String filePath) {
    final extension = p.extension(filePath).toLowerCase();
    
    // Images
    if (['.jpg', '.jpeg', '.png', '.gif', '.bmp', '.webp', '.heic'].contains(extension)) {
      return 'photo';
    }
    
    // Videos
    if (['.mp4', '.mov', '.avi', '.mkv', '.webm', '.3gp'].contains(extension)) {
      return 'video';
    }
    
    // Documents
    if (['.pdf', '.doc', '.docx', '.txt', '.rtf'].contains(extension)) {
      return 'doc';
    }
    
    return 'other';
  }
  
  /// Ensure a file's fingerprint exists in device mapping (for Smart Clean)
  /// If the file isn't mapped yet, compute its fingerprint and add it
  Future<String> ensureFingerprintExists(File file) async {
    await _cloudMappingService.init();
    final db = _cloudMappingService.database;
    if (db == null) throw Exception('Database not initialized');
    
    // Check if file is already mapped
    final existing = await db.query(
      'account_data_mapping',
      where: 'account_id = ? AND path_relative = ?',
      whereArgs: ['device', file.path],
      limit: 1,
    );
    
    if (existing.isNotEmpty) {
      // Return existing fingerprint (prefer MD5, fallback to SHA-256)
      final md5 = existing.first['md5_checksum'] as String?;
      if (md5 != null && md5.isNotEmpty) return md5;
      return existing.first['file_fingerprint'] as String;
    }
    
    // File not mapped, compute fingerprints and add it
    debugPrint('[DEVICE_MAPPING] Computing fingerprint for ${file.path}');
    final stat = await file.stat();
    final sizeBytes = stat.size;
    final modifiedMs = stat.modified.millisecondsSinceEpoch;
    final now = DateTime.now().millisecondsSinceEpoch;
    
    // Compute both fingerprints
    final fileFingerprint = await HashUtil.contentFingerprintFromFile(file);
    final md5Checksum = await HashUtil.computeMD5(file);
    
    // Determine media type
    final mediaType = _getMediaType(file.path);
    
    // Add to mapping
    final mappingEntry = {
      'account_id': 'device',
      'file_fingerprint': fileFingerprint,
      'md5_checksum': md5Checksum,
      'provider': 'device',
      'cloud_item_id': file.path,
      'path_relative': file.path,
      'size_bytes': sizeBytes,
      'media_type': mediaType,
      'last_modified_ms': modifiedMs,
      'first_seen_at_ms': now,
      'last_verified_at_ms': now,
      'is_duplicate': 0,
      'duplicate_group_id': null,
    };
    
    await _cloudMappingService.mapAccountData(
      accountId: 'device',
      provider: 'device',
      cloudItems: [mappingEntry],
    );
    
    debugPrint('[DEVICE_MAPPING] Added fingerprint for ${file.path}');
    return md5Checksum.isNotEmpty ? md5Checksum : fileFingerprint;
  }
  
  /// Get device data statistics
  Future<DeviceDataStats> getDeviceStats() async {
    await _cloudMappingService.init();
    final db = _cloudMappingService.database;
    
    if (db == null) {
      return DeviceDataStats(
        totalFiles: 0,
        totalSizeBytes: 0,
        photosCount: 0,
        videosCount: 0,
        documentsCount: 0,
      );
    }
    
    // Get total files
    final totalFilesResult = await db.rawQuery('''
      SELECT COUNT(*) as count FROM account_data_mapping WHERE account_id = 'device'
    ''');
    final totalFiles = totalFilesResult.first['count'] as int;
    
    // Get total size
    final totalSizeResult = await db.rawQuery('''
      SELECT SUM(size_bytes) as total_size FROM account_data_mapping WHERE account_id = 'device'
    ''');
    final totalSizeBytes = totalSizeResult.first['total_size'] as int? ?? 0;
    
    // Get media type breakdown
    final photosResult = await db.rawQuery('''
      SELECT COUNT(*) as count FROM account_data_mapping 
      WHERE account_id = 'device' AND media_type = 'photo'
    ''');
    final photosCount = photosResult.first['count'] as int;
    
    final videosResult = await db.rawQuery('''
      SELECT COUNT(*) as count FROM account_data_mapping 
      WHERE account_id = 'device' AND media_type = 'video'
    ''');
    final videosCount = videosResult.first['count'] as int;
    
    final docsResult = await db.rawQuery('''
      SELECT COUNT(*) as count FROM account_data_mapping 
      WHERE account_id = 'device' AND media_type = 'doc'
    ''');
    final documentsCount = docsResult.first['count'] as int;
    
    return DeviceDataStats(
      totalFiles: totalFiles,
      totalSizeBytes: totalSizeBytes,
      photosCount: photosCount,
      videosCount: videosCount,
      documentsCount: documentsCount,
    );
  }
  
  /// Find duplicates between device and cloud data
  Future<List<FileComparison>> compareDeviceAndCloud(String accountId) async {
    await _cloudMappingService.init();
    final db = _cloudMappingService.database;
    
    if (db == null) {
      return [];
    }
    
    // Find files with same hash in both device and cloud
    final duplicates = await db.rawQuery('''
      SELECT 
        device.file_fingerprint,
        device.path_relative as device_path,
        cloud.path_relative as cloud_path,
        device.size_bytes,
        device.media_type
      FROM account_data_mapping device
      INNER JOIN account_data_mapping cloud 
        ON device.file_fingerprint = cloud.file_fingerprint
      WHERE device.account_id = 'device' 
        AND cloud.account_id = ?
    ''', [accountId]);
    
    return duplicates.map((row) => FileComparison(
      hash: row['file_fingerprint'] as String,
      devicePath: row['device_path'] as String,
      cloudPath: row['cloud_path'] as String,
      sizeBytes: row['size_bytes'] as int,
      mediaType: row['media_type'] as String,
    )).toList();
  }
  
  /// Get all photo folders with counts for selective mapping
  Future<List<PhotoFolderInfo>> getPhotoFolders() async {
    try {
      final permission = await PhotoManager.requestPermissionExtend();
      if (!permission.isAuth) {
        debugPrint('[DEVICE_MAPPING] Photo permission denied');
        return [];
      }

      final List<AssetPathEntity> albums = await PhotoManager.getAssetPathList(
        type: RequestType.image,
      );
      
      final folders = <PhotoFolderInfo>[];
      
      for (final album in albums) {
        final count = await album.assetCountAsync;
        folders.add(PhotoFolderInfo(
          id: album.id,
          name: album.name,
          photoCount: count,
        ));
      }
      
      debugPrint('[DEVICE_MAPPING] Found ${folders.length} photo folders');
      return folders;
    } catch (e) {
      debugPrint('[ERROR] Failed to get photo folders: $e');
      return [];
    }
  }
  
  /// Map only selected photo folders
  Future<void> mapSelectedPhotoFolders(
    List<String> folderIds,
    Function(String folderName, int current, int total)? onProgress,
  ) async {
    try {
      await _cloudMappingService.init();
      
      final permission = await PhotoManager.requestPermissionExtend();
      if (!permission.isAuth) {
        debugPrint('[DEVICE_MAPPING] Photo permission denied');
        return;
      }

      // Get all albums
      final List<AssetPathEntity> allAlbums = await PhotoManager.getAssetPathList(
        type: RequestType.image,
      );
      
      // Filter to selected folders
      final selectedAlbums = allAlbums.where((album) => folderIds.contains(album.id)).toList();
      
      debugPrint('[DEVICE_MAPPING] Mapping ${selectedAlbums.length} selected folders');
      
      // Map each folder
      for (int i = 0; i < selectedAlbums.length; i++) {
        final album = selectedAlbums[i];
        
        // Notify progress
        onProgress?.call(album.name, i + 1, selectedAlbums.length);
        
        // Map this folder
        await _mapPhotoFolder(album);
      }
      
      // Run duplicate detection after mapping
      debugPrint('[DEVICE_MAPPING] Running duplicate detection...');
      await _cloudMappingService.runFullDuplicateDetection();
      debugPrint('[DEVICE_MAPPING] Selective folder mapping completed');
    } catch (e) {
      debugPrint('[ERROR] Failed to map selected folders: $e');
      rethrow;
    }
  }
  
  /// Map a single photo folder
  Future<void> _mapPhotoFolder(AssetPathEntity album) async {
    try {
      debugPrint('[DEVICE_MAPPING] Mapping folder: ${album.name}');
      
      final assetCount = await album.assetCountAsync;
      final assets = await album.getAssetListRange(start: 0, end: assetCount);
      
      final mappedItems = <Map<String, dynamic>>[];
      
      for (final asset in assets) {
        final mapping = await _prepareAssetMapping(asset);
        if (mapping != null) {
          mappedItems.add(mapping);
        }
      }
      
      if (mappedItems.isNotEmpty) {
        await _cloudMappingService.mapAccountData(
          accountId: 'device',
          provider: 'device',
          cloudItems: mappedItems,
        );
        debugPrint('[DEVICE_MAPPING] Mapped ${mappedItems.length} items from ${album.name}');
      }
    } catch (e) {
      debugPrint('[ERROR] Failed to map folder ${album.name}: $e');
    }
  }
}

/// Device data statistics
class DeviceDataStats {
  final int totalFiles;
  final int totalSizeBytes;
  final int photosCount;
  final int videosCount;
  final int documentsCount;
  
  DeviceDataStats({
    required this.totalFiles,
    required this.totalSizeBytes,
    required this.photosCount,
    required this.videosCount,
    required this.documentsCount,
  });
  
  String get formattedTotalSize {
    if (totalSizeBytes < 1024) return '${totalSizeBytes}B';
    if (totalSizeBytes < 1024 * 1024) return '${(totalSizeBytes / 1024).toStringAsFixed(1)}KB';
    if (totalSizeBytes < 1024 * 1024 * 1024) return '${(totalSizeBytes / (1024 * 1024)).toStringAsFixed(1)}MB';
    return '${(totalSizeBytes / (1024 * 1024 * 1024)).toStringAsFixed(1)}GB';
  }
}

/// File comparison result
class FileComparison {
  final String hash;
  final String devicePath;
  final String cloudPath;
  final int sizeBytes;
  final String mediaType;
  
  FileComparison({
    required this.hash,
    required this.devicePath,
    required this.cloudPath,
    required this.sizeBytes,
    required this.mediaType,
  });
}

