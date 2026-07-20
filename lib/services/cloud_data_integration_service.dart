import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:crypto/crypto.dart' as crypto;
import 'cloud_data_mapping_service.dart';
import 'google_oauth2_account_manager.dart';
import 'hash_util.dart';
import 'dart:io';
import '../models/google_account.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'device_mapping_notification_service.dart';

/// Configuration for content-based fingerprinting (Google Photos).
abstract class _ContentFingerprintConfig {
  static const int chunkBytes = 128 * 1024; // 128 KB head + 128 KB tail
  static const Duration requestTimeout = Duration(seconds: 30);
  static const int maxConcurrentFetches = 4;
}

/// Service to integrate cloud data mapping with Google APIs
class CloudDataIntegrationService {
  static final CloudDataIntegrationService _instance = CloudDataIntegrationService._internal();
  factory CloudDataIntegrationService() => _instance;
  CloudDataIntegrationService._internal();

  final CloudDataMappingService _mappingService = CloudDataMappingService();
  final GoogleOAuth2AccountManager _accountManager = GoogleOAuth2AccountManager();

  /// Map all cloud data for all accounts
  ///
  /// When [cancelRequested] is provided, the mapping loop will periodically
  /// check it and abort early when set to true. This is used when running
  /// manual mapping in the foreground so the task can be handed off to
  /// WorkManager if the app is backgrounded.
  ///
  /// Returns `true` only when all accounts are processed and duplicate
  /// cleanup/detection complete without cancellation or a fatal error.
  /// Returns `false` when the run is cancelled early or aborted.
  Future<bool> mapAllCloudData({
    bool showNotifications = false,
    ValueNotifier<bool>? cancelRequested,
  }) async {
    await _mappingService.init();
    await _accountManager.loadAccounts();

    if (showNotifications) {
      await DeviceMappingNotificationService.startCloudMapping();
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('cloud_mapping_cancel_requested', false);

    bool _internalCancelled = false;
    Future<void> _updateCancelStatus() async {
      if (_internalCancelled) return;
      if (cancelRequested?.value == true) {
        _internalCancelled = true;
        return;
      }
      try {
        final p = await SharedPreferences.getInstance();
        final cancelled = p.getBool('cloud_mapping_cancel_requested') ?? false;
        if (cancelled) {
          debugPrint('[CLOUD_INTEGRATION] Cancel requested via SharedPreferences');
          _internalCancelled = true;
          return;
        }
      } catch (_) {}
    }

    bool cancelled() => _internalCancelled;

    debugPrint('[CLOUD_INTEGRATION] Starting cloud data mapping for ${_accountManager.accounts.length} accounts');

    if (cancelRequested?.value == true) {
      debugPrint('[CLOUD_INTEGRATION] Mapping cancelled before start');
      return false;
    }

    int accountIndex = 0;
    final totalAccounts = _accountManager.accounts.length;

    for (final account in _accountManager.accounts) {
      accountIndex++;
      await _updateCancelStatus();
      if (cancelled()) {
        debugPrint('[CLOUD_INTEGRATION] Mapping cancelled before account ${account.email}');
        return false;
      }
      try {
        debugPrint('[CLOUD_INTEGRATION] Mapping data for account: ${account.email}');
        
        if (showNotifications) {
          await DeviceMappingNotificationService.updateCloudMappingProgress(
            accountEmail: account.email,
            step: 'Fetching Google Photos...',
            current: accountIndex,
            total: totalAccounts,
          );
        }

        // Map Google Photos data
        await _mapGooglePhotosData(account, 
          onProgress: (step, current, total) async {
            await _updateCancelStatus();
            if (showNotifications && !cancelled()) {
              await DeviceMappingNotificationService.updateCloudMappingProgress(
                accountEmail: account.email,
                step: step,
                current: accountIndex, // Keep it as account index or update based on item?
                total: totalAccounts,
              );
            }
          }
        );
        
        await _updateCancelStatus();
        if (cancelled()) return false;

        if (showNotifications) {
          await DeviceMappingNotificationService.updateCloudMappingProgress(
            accountEmail: account.email,
            step: 'Fetching Google Drive...',
            current: accountIndex,
            total: totalAccounts,
          );
        }

        await _updateCancelStatus();
        if (cancelled()) {
          debugPrint('[CLOUD_INTEGRATION] Mapping cancelled while processing account ${account.email}');
          return false;
        }

        await _mapGoogleDriveData(account,
          onProgress: (step, current, total) async {
            await _updateCancelStatus();
            if (showNotifications && !cancelled()) {
              await DeviceMappingNotificationService.updateCloudMappingProgress(
                accountEmail: account.email,
                step: step,
                current: accountIndex,
                total: totalAccounts,
              );
            }
          }
        );
        
        debugPrint('[CLOUD_INTEGRATION] Completed mapping for account: ${account.email}');
      } catch (e) {
        debugPrint('[ERROR] Failed to map data for account ${account.email}: $e');
      }
    }

    if (showNotifications) {
      await DeviceMappingNotificationService.updateCloudMappingProgress(
        accountEmail: 'All Accounts',
        step: 'Optimizing duplicate detection...',
      );
    }

    if (cancelRequested?.value == true) {
      debugPrint('[CLOUD_INTEGRATION] Mapping cancelled before duplicate cleanup');
      return false;
    }

    await _mappingService.cleanupOrphanedDuplicateGroups();
    
    // Run FULL duplicate detection after all accounts are mapped
    // This is critical to detect cross-account duplicates (e.g., device file uploaded to Drive)
    debugPrint('[CLOUD_INTEGRATION] Running full duplicate detection across all accounts...');
    await _mappingService.runFullDuplicateDetection();
    debugPrint('[CLOUD_INTEGRATION] Full duplicate detection completed');
    
    if (showNotifications) {
      await DeviceMappingNotificationService.showCloudMappingCompletion(
        totalAccounts: _accountManager.accounts.length,
      );
    }

    debugPrint('[CLOUD_INTEGRATION] Cloud data mapping completed');
    return true;
  }

  /// Map Google Photos data for a specific account (content-based fingerprint when possible).
  Future<void> _mapGooglePhotosData(
    GoogleAccount account, {
    required Future<void> Function(String step, int current, int total) onProgress,
  }) async {
    try {
      final photos = await _fetchGooglePhotos(account);
      final mappedItems = <Map<String, dynamic>>[];

      // Process in batches to limit concurrent network requests
      const batchSize = _ContentFingerprintConfig.maxConcurrentFetches;
      for (var i = 0; i < photos.length; i += batchSize) {
        final batch = photos.skip(i).take(batchSize).toList();
        final results = await Future.wait(
          batch.map((photo) => _processGooglePhotoItem(photo, account)),
        );
        for (final item in results) {
          if (item != null) mappedItems.add(item);
        }

        // Update progress
        await onProgress(
          'Processing ${mappedItems.length} of ${photos.length} photos',
          mappedItems.length,
          photos.length,
        );
      }

      if (mappedItems.isNotEmpty) {
        await _mappingService.mapAccountData(
          accountId: account.email,
          provider: 'photos',
          cloudItems: mappedItems,
        );
        debugPrint('[CLOUD_INTEGRATION] Mapped ${mappedItems.length} Google Photos items for ${account.email}');
      }
      await _removePhotosEntriesGoneFromCloud(account, mappedItems);
    } catch (e) {
      debugPrint('[ERROR] Failed to map Google Photos data for ${account.email}: $e');
    }
  }

  /// Remove from SQL any Photos entries that are no longer in the cloud (optimized timestamp-based cleanup).
  Future<void> _removePhotosEntriesGoneFromCloud(
    GoogleAccount account,
    List<Map<String, dynamic>> mappedItems,
  ) async {
    final db = _mappingService.database;
    if (db == null) return;
    
    final syncStartTime = DateTime.now().millisecondsSinceEpoch;
    
    // Batch delete entries not verified in this sync
    final toDelete = await db.query(
      'account_data_mapping',
      where: 'account_id = ? AND provider = ? AND last_verified_at_ms < ?',
      whereArgs: [account.email, 'photos', syncStartTime - 60000],
    );
    
    if (toDelete.isNotEmpty) {
      debugPrint('[CLOUD_INTEGRATION] Removing ${toDelete.length} Photos entries (gone from cloud)');
      
      final deletedCount = await db.delete(
        'account_data_mapping',
        where: 'account_id = ? AND provider = ? AND last_verified_at_ms < ?',
        whereArgs: [account.email, 'photos', syncStartTime - 60000],
      );
      
      debugPrint('[CLOUD_INTEGRATION] Deleted $deletedCount stale Photos entries');
    }
  }

  /// Map Google Drive data for a specific account
  Future<void> _mapGoogleDriveData(
    GoogleAccount account, {
    required Future<void> Function(String step, int current, int total) onProgress,
  }) async {
    try {
      final driveFiles = await _fetchGoogleDriveFiles(account);
      final mappedItems = <Map<String, dynamic>>[];

      for (var i = 0; i < driveFiles.length; i++) {
        final file = driveFiles[i];
        try {
          final item = await _processGoogleDriveItem(file, account);
          if (item != null) {
            mappedItems.add(item);
          }
        } catch (e) {
          debugPrint('[ERROR] Failed to process drive item: $e');
        }

        // Update progress every 10 items or at the end
        if (i % 10 == 0 || i == driveFiles.length - 1) {
          await onProgress(
            'Processing ${i + 1} of ${driveFiles.length} files',
            i + 1,
            driveFiles.length,
          );
        }
      }

      if (mappedItems.isNotEmpty) {
        await _mappingService.mapAccountData(
          accountId: account.email,
          provider: 'drive',
          cloudItems: mappedItems,
        );
        debugPrint('[CLOUD_INTEGRATION] Mapped ${mappedItems.length} Google Drive items for ${account.email}');
      }
      await _removeDriveEntriesGoneFromCloud(account, mappedItems);
    } catch (e) {
      debugPrint('[ERROR] Failed to map Google Drive data for ${account.email}: $e');
    }
  }

  /// Remove from SQL any Drive entries that are no longer in the cloud (optimized timestamp-based cleanup).
  Future<void> _removeDriveEntriesGoneFromCloud(
    GoogleAccount account,
    List<Map<String, dynamic>> mappedItems,
  ) async {
    final db = _mappingService.database;
    if (db == null) return;
    
    final syncStartTime = DateTime.now().millisecondsSinceEpoch;
    
    // Batch delete entries not verified in this sync
    final toDelete = await db.query(
      'account_data_mapping',
      where: 'account_id = ? AND provider = ? AND last_verified_at_ms < ?',
      whereArgs: [account.email, 'drive', syncStartTime - 60000],
    );
    
    if (toDelete.isNotEmpty) {
      debugPrint('[CLOUD_INTEGRATION] Removing ${toDelete.length} Drive entries (gone from cloud)');
      
      final deletedCount = await db.delete(
        'account_data_mapping',
        where: 'account_id = ? AND provider = ? AND last_verified_at_ms < ?',
        whereArgs: [account.email, 'drive', syncStartTime - 60000],
      );
      
      debugPrint('[CLOUD_INTEGRATION] Deleted $deletedCount stale Drive entries');
    }
  }

  /// Recheck once: does this Photos media item still exist? (GET mediaItems/{id})
  /// Returns false only when API says 404/410 (gone); on error returns true so we don't delete.
  Future<bool> _recheckPhotosMediaItemExists(GoogleAccount account, String mediaItemId) async {
    try {
      final url = Uri.https('photoslibrary.googleapis.com', '/v1/mediaItems/$mediaItemId');
      final response = await http.get(
        url,
        headers: {'Authorization': 'Bearer ${account.accessToken}'},
      );
      if (response.statusCode == 404 || response.statusCode == 410) return false;
      return true;
    } catch (_) {
      return true;
    }
  }

  /// Recheck once: does this Drive file still exist? (GET files/{id})
  /// Returns false only when API says 404 (gone); on error returns true so we don't delete.
  Future<bool> _recheckDriveFileExists(GoogleAccount account, String fileId) async {
    try {
      final url = Uri.https('www.googleapis.com', '/drive/v3/files/$fileId', {'fields': 'id'});
      final response = await http.get(
        url,
        headers: {'Authorization': 'Bearer ${account.accessToken}'},
      );
      if (response.statusCode == 404 || response.statusCode == 410) return false;
      return true;
    } catch (_) {
      return true;
    }
  }

  /// Fetch Google Photos for an account
  Future<List<Map<String, dynamic>>> _fetchGooglePhotos(GoogleAccount account) async {
    final List<Map<String, dynamic>> allPhotos = [];
    String? nextPageToken;

    do {
      final url = Uri.https('photoslibrary.googleapis.com', '/v1/mediaItems', {
        'pageSize': '100',
        if (nextPageToken != null) 'pageToken': nextPageToken,
      });

      final response = await http.get(
        url,
        headers: {
          'Authorization': 'Bearer ${account.accessToken}',
          'Content-Type': 'application/json',
        },
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final mediaItems = data['mediaItems'] as List<dynamic>? ?? [];
        
        for (final item in mediaItems) {
          allPhotos.add(Map<String, dynamic>.from(item));
        }
        
        nextPageToken = data['nextPageToken'];
      } else {
        debugPrint('[ERROR] Failed to fetch Google Photos: ${response.statusCode} - ${response.body}');
        break;
      }
    } while (nextPageToken != null);

    return allPhotos;
  }

  /// Fetch Google Drive files for an account
  Future<List<Map<String, dynamic>>> _fetchGoogleDriveFiles(GoogleAccount account) async {
    final List<Map<String, dynamic>> allFiles = [];
    String? nextPageToken;

    do {
      final url = Uri.https('www.googleapis.com', '/drive/v3/files', {
        'pageSize': '100',
        'fields': 'files(id,name,mimeType,size,modifiedTime,parents,webViewLink,md5Checksum)',
        if (nextPageToken != null) 'pageToken': nextPageToken,
      });

      final response = await http.get(
        url,
        headers: {
          'Authorization': 'Bearer ${account.accessToken}',
          'Content-Type': 'application/json',
        },
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final files = data['files'] as List<dynamic>? ?? [];
        
        for (final file in files) {
          allFiles.add(Map<String, dynamic>.from(file));
        }
        
        nextPageToken = data['nextPageToken'];
      } else {
        debugPrint('[ERROR] Failed to fetch Google Drive files: ${response.statusCode} - ${response.body}');
        break;
      }
    } while (nextPageToken != null);

    return allFiles;
  }

  /// Public method to fetch Google Drive files (for testing/debugging)
  Future<List<Map<String, dynamic>>> fetchGoogleDriveFiles(GoogleAccount account) async {
    return await _fetchGoogleDriveFiles(account);
  }

  /// Process a Google Photos item and create mapping entry.
  /// Uses content-based fingerprint (partial download + hash) when possible so the same
  /// photo with a different filename on another account is still detected as a duplicate.
  /// OPTIMIZED: Skips re-hashing if size and modifiedTime are unchanged.
  Future<Map<String, dynamic>?> _processGooglePhotoItem(
    Map<String, dynamic> photo,
    GoogleAccount account,
  ) async {
    try {
      final mediaItemId = photo['id'] as String?;
      final filename = photo['filename'] as String?;
      final mimeType = photo['mimeType'] as String?;
      final size = photo['size'] as String?;
      final creationTime = photo['creationTime'] as String?;
      final baseUrl = photo['baseUrl'] as String?;

      if (mediaItemId == null || filename == null || baseUrl == null) {
        return null;
      }

      // Determine media type
      String mediaType = 'other';
      if (mimeType?.startsWith('image/') == true) {
        mediaType = 'photo';
      } else if (mimeType?.startsWith('video/') == true) {
        mediaType = 'video';
      }

      // Parse size (0 if unknown)
      final sizeBytes = size != null ? int.tryParse(size) ?? 0 : 0;

      // Parse creation time
      final lastModifiedMs = creationTime != null
          ? DateTime.parse(creationTime).millisecondsSinceEpoch
          : DateTime.now().millisecondsSinceEpoch;
      
      final now = DateTime.now().millisecondsSinceEpoch;

      // OPTIMIZATION: Check if file metadata is unchanged
      final db = _mappingService.database;
      if (db != null) {
        final existing = await db.query(
          'account_data_mapping',
          where: 'account_id = ? AND cloud_item_id = ?',
          whereArgs: [account.email, mediaItemId],
          limit: 1,
        );
        
        if (existing.isNotEmpty) {
          final oldSizeBytes = existing.first['size_bytes'] as int;
          final oldModifiedMs = existing.first['last_modified_ms'] as int;
          final existingFingerprint = existing.first['file_fingerprint'] as String;
          
          // File unchanged - skip expensive content download/hashing
          if (oldSizeBytes == sizeBytes && oldModifiedMs == lastModifiedMs) {
            await db.update(
              'account_data_mapping',
              {'last_verified_at_ms': now},
              where: 'account_id = ? AND cloud_item_id = ?',
              whereArgs: [account.email, mediaItemId],
            );
            
            // Return existing entry (no need to re-process)
            return {
              'file_fingerprint': existingFingerprint,
              'cloud_item_id': mediaItemId,
              'path_relative': filename,
              'size_bytes': sizeBytes,
              'media_type': mediaType,
              'last_modified_ms': lastModifiedMs,
            };
          }
        }
      }

      // File is new or changed - compute content-based fingerprint
      String fileFingerprint;
      final contentFingerprint = await _fetchPhotosContentFingerprint(
        baseUrl: baseUrl,
        accessToken: account.accessToken,
        sizeBytes: sizeBytes,
      );
      if (contentFingerprint != null) {
        fileFingerprint = contentFingerprint;
      } else {
        // Fallback: metadata-based (same name+size+type only)
        fileFingerprint = _stableHash('photos|$filename|$sizeBytes|$mediaType');
      }

      return {
        'file_fingerprint': fileFingerprint,
        'cloud_item_id': mediaItemId,
        'path_relative': filename,
        'size_bytes': sizeBytes,
        'media_type': mediaType,
        'last_modified_ms': lastModifiedMs,
      };
    } catch (e) {
      debugPrint('[ERROR] Failed to process Google Photos item: $e');
      return null;
    }
  }

  /// Fetches a content-based fingerprint for a Google Photos media item by downloading
  /// partial content (first + last 128KB) and hashing. Returns null on any failure
  /// (network, timeout, unsupported) so caller can fall back to metadata fingerprint.
  Future<String?> _fetchPhotosContentFingerprint({
    required String baseUrl,
    required String accessToken,
    required int sizeBytes,
  }) async {
    const chunkSize = _ContentFingerprintConfig.chunkBytes;
    final timeout = _ContentFingerprintConfig.requestTimeout;

    HttpClient? client;
    try {
      client = HttpClient()
        ..connectionTimeout = timeout
        ..idleTimeout = timeout;

      List<int> firstChunk;
      List<int> lastChunk;

      final uri = Uri.parse(baseUrl);

      if (sizeBytes > 0 && sizeBytes <= chunkSize * 2) {
        // Small file: fetch full body (one request), then split for hash
        firstChunk = await _fetchBytes(
          client: client!,
          uri: uri,
          accessToken: accessToken,
          range: 'bytes=0-${sizeBytes - 1}',
          maxBytes: sizeBytes,
          timeout: timeout,
        );
        if (firstChunk.isEmpty) return null;
        if (firstChunk.length <= chunkSize) {
          lastChunk = firstChunk;
        } else {
          lastChunk = firstChunk.sublist(firstChunk.length - chunkSize);
          firstChunk = firstChunk.sublist(0, chunkSize);
        }
      } else if (sizeBytes > chunkSize * 2) {
        // Large file: fetch first and last chunks (two requests)
        firstChunk = await _fetchBytes(
          client: client!,
          uri: uri,
          accessToken: accessToken,
          range: 'bytes=0-${chunkSize - 1}',
          maxBytes: chunkSize,
          timeout: timeout,
        );
        if (firstChunk.isEmpty) return null;

        lastChunk = await _fetchBytes(
          client: client,
          uri: uri,
          accessToken: accessToken,
          range: 'bytes=-$chunkSize',
          maxBytes: chunkSize,
          timeout: timeout,
        );
        if (lastChunk.isEmpty) return null;
      } else {
        // Unknown or zero size: fetch first chunk only
        firstChunk = await _fetchBytes(
          client: client!,
          uri: uri,
          accessToken: accessToken,
          range: 'bytes=0-${chunkSize - 1}',
          maxBytes: chunkSize,
          timeout: timeout,
        );
        if (firstChunk.isEmpty) return null;
        lastChunk = firstChunk;
      }

      // Same format as device (HashUtil.contentFingerprintFromChunks) so device-vs-cloud duplicates match
      return HashUtil.contentFingerprintFromChunks(sizeBytes, firstChunk, lastChunk);
    } catch (e) {
      // Log only at debug level; caller falls back to metadata fingerprint
      return null;
    } finally {
      client?.close(force: true);
    }
  }

  /// Fetches up to [maxBytes] from [uri] with optional [range] and [accessToken].
  /// Returns empty list on failure or if no bytes read.
  Future<List<int>> _fetchBytes({
    required HttpClient client,
    required Uri uri,
    required String accessToken,
    String? range,
    required int maxBytes,
    required Duration timeout,
  }) async {
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      request.headers.set('Authorization', 'Bearer $accessToken');
      if (range != null) request.headers.set('Range', range);

      final response = await request.close().timeout(timeout);
      if (response.statusCode != 200 && response.statusCode != 206) {
        return [];
      }

      final bytes = <int>[];
      await for (final chunk in response) {
        bytes.addAll(chunk);
        if (bytes.length >= maxBytes) break;
      }
      return bytes.length > maxBytes ? bytes.sublist(0, maxBytes) : bytes;
    } catch (_) {
      return [];
    }
  }

  /// Process a Google Drive item and create mapping entry (optimized with incremental sync)
  Future<Map<String, dynamic>?> _processGoogleDriveItem(
    Map<String, dynamic> file,
    GoogleAccount account,
  ) async {
    final accountId = account.email;
    try {
      final fileId = file['id'] as String?;
      final filename = file['name'] as String?;
      final mimeType = file['mimeType'] as String?;
      final size = file['size'] as String?;
      final modifiedTime = file['modifiedTime'] as String?;
      final md5Checksum = file['md5Checksum'] as String?;

      if (fileId == null || filename == null) {
        return null;
      }

      // Determine media type
      String mediaType = 'other';
      if (mimeType?.startsWith('image/') == true) {
        mediaType = 'photo';
      } else if (mimeType?.startsWith('video/') == true) {
        mediaType = 'video';
      } else if (mimeType?.contains('document') == true || 
                 mimeType?.contains('text') == true ||
                 mimeType?.contains('pdf') == true) {
        mediaType = 'doc';
      }

      // Parse size
      final sizeBytes = file['size'] != null ? int.tryParse(file['size'].toString()) ?? 0 : 0;

      // Parse modified time
      final lastModifiedMs = file['modifiedTime'] != null
          ? DateTime.parse(file['modifiedTime']).millisecondsSinceEpoch
          : DateTime.now().millisecondsSinceEpoch;
      
      // DEBUG: Log MD5 availability
      if (md5Checksum != null && md5Checksum.isNotEmpty) {
        debugPrint('[DRIVE_MD5] File: $filename, MD5: ${md5Checksum.substring(0, 8)}..., Size: $sizeBytes');
      } else {
        debugPrint('[DRIVE_MD5] File: $filename, NO MD5 (type: $mediaType), Size: $sizeBytes');
      }
      
      final now = DateTime.now().millisecondsSinceEpoch;

      // OPTIMIZATION: Check if file metadata is unchanged
      final db = _mappingService.database;
      if (db != null) {
        final existing = await db.query(
          'account_data_mapping',
          where: 'account_id = ? AND cloud_item_id = ?',
          whereArgs: [accountId, fileId],
          limit: 1,
        );
        
        if (existing.isNotEmpty) {
          final oldSizeBytes = existing.first['size_bytes'] as int;
          final oldModifiedMs = existing.first['last_modified_ms'] as int;
          final existingFingerprint = existing.first['file_fingerprint'] as String;
          
          // File unchanged - skip fingerprint computation
          if (oldSizeBytes == sizeBytes && oldModifiedMs == lastModifiedMs) {
            await db.update(
              'account_data_mapping',
              {'last_verified_at_ms': now},
              where: 'account_id = ? AND cloud_item_id = ?',
              whereArgs: [accountId, fileId],
            );
            
            // Return existing entry
            return {
              'file_fingerprint': existingFingerprint,
              'cloud_item_id': fileId,
              'path_relative': filename,
              'size_bytes': sizeBytes,
              'media_type': mediaType,
              'last_modified_ms': lastModifiedMs,
            };
          }
        }
      }

      // File is new or changed - compute content-based fingerprint
      String fileFingerprint;
      
      // For regular files with size, try to get consistent content fingerprint (chunks-based)
      // This allows matching with Google Photos and Local Device
      if (sizeBytes > 0 && md5Checksum != null && md5Checksum.isNotEmpty) {
        final contentFingerprint = await _fetchDriveContentFingerprint(
          fileId: fileId,
          account: account,
          sizeBytes: sizeBytes,
        );
        if (contentFingerprint != null) {
          fileFingerprint = contentFingerprint;
        } else {
          fileFingerprint = _stableHash('drive_md5|$md5Checksum');
        }
      } else {
        // Fallback for Docs etc.
        fileFingerprint = _stableHash('drive_meta|$filename|$sizeBytes|$mediaType');
      }

      return {
        'file_fingerprint': fileFingerprint,
        'md5_checksum': md5Checksum ?? '',  // Use Drive's MD5 directly!
        'cloud_item_id': fileId,
        'path_relative': filename,
        'size_bytes': sizeBytes,
        'media_type': mediaType,
        'last_modified_ms': lastModifiedMs,
      };
    } catch (e) {
      debugPrint('[ERROR] Failed to process Google Drive item: $e');
      return null;
    }
  }

  /// Fetches a content-based fingerprint for a Google Drive file by downloading
  /// partial content (first + last 128KB) and hashing.
  Future<String?> _fetchDriveContentFingerprint({
    required String fileId,
    required GoogleAccount account,
    required int sizeBytes,
  }) async {
    const chunkSize = _ContentFingerprintConfig.chunkBytes;
    final timeout = _ContentFingerprintConfig.requestTimeout;
    final accessToken = account.accessToken;

    HttpClient? client;
    try {
      client = HttpClient()
        ..connectionTimeout = timeout
        ..idleTimeout = timeout;

      List<int> firstChunk;
      List<int> lastChunk;

      final uri = Uri.https('www.googleapis.com', '/drive/v3/files/$fileId', {'alt': 'media'});

      if (sizeBytes > 0 && sizeBytes <= chunkSize * 2) {
        firstChunk = await _fetchBytes(
          client: client!,
          uri: uri,
          accessToken: accessToken,
          range: 'bytes=0-${sizeBytes - 1}',
          maxBytes: sizeBytes,
          timeout: timeout,
        );
        if (firstChunk.isEmpty) return null;
        if (firstChunk.length <= chunkSize) {
          lastChunk = firstChunk;
        } else {
          lastChunk = firstChunk.sublist(firstChunk.length - chunkSize);
          firstChunk = firstChunk.sublist(0, chunkSize);
        }
      } else if (sizeBytes > chunkSize * 2) {
        firstChunk = await _fetchBytes(
          client: client!,
          uri: uri,
          accessToken: accessToken,
          range: 'bytes=0-${chunkSize - 1}',
          maxBytes: chunkSize,
          timeout: timeout,
        );
        if (firstChunk.isEmpty) return null;

        lastChunk = await _fetchBytes(
          client: client,
          uri: uri,
          accessToken: accessToken,
          range: 'bytes=${sizeBytes - chunkSize}-${sizeBytes - 1}',
          maxBytes: chunkSize,
          timeout: timeout,
        );
        if (lastChunk.isEmpty) return null;
      } else {
        return null;
      }

      return HashUtil.contentFingerprintFromChunks(sizeBytes, firstChunk, lastChunk);
    } catch (e) {
      return null;
    } finally {
      client?.close(force: true);
    }
  }

  /// Stable SHA-256 hash so same content always yields same fingerprint across accounts.
  String _stableHash(String data) {
    final bytes = utf8.encode(data);
    return crypto.sha256.convert(bytes).toString();
  }

  /// Get comprehensive cloud data analysis
  Future<CloudDataAnalysis> getCloudDataAnalysis() async {
    await _mappingService.init();
    await _accountManager.loadAccounts();

    final crossAccountAnalysis = await _mappingService.getCrossAccountAnalysis();
    final duplicateGroups = await _mappingService.getDuplicateGroups();
    
    final accountStats = <AccountDataStats>[];
    for (final account in _accountManager.accounts) {
      final stats = await _mappingService.getAccountStats(account.email);
      accountStats.add(stats);
    }

    return CloudDataAnalysis(
      crossAccountAnalysis: crossAccountAnalysis,
      accountStats: accountStats,
      duplicateGroups: duplicateGroups,
      totalAccounts: _accountManager.accounts.length,
    );
  }

  /// Get duplicate recommendations for cleanup
  Future<List<DuplicateRecommendation>> getDuplicateRecommendations() async {
    final duplicateGroups = await _mappingService.getDuplicateGroups();
    final recommendations = <DuplicateRecommendation>[];

    for (final group in duplicateGroups) {
      final entries = await _mappingService.getDuplicateEntries(group.groupId);
      
      if (entries.length > 1) {
        // Find the "best" copy to keep (e.g., highest quality, most recent)
        final bestEntry = _findBestEntry(entries);
        final entriesToDelete = entries.where((e) => e != bestEntry).toList();
        
        recommendations.add(DuplicateRecommendation(
          groupId: group.groupId,
          keepEntry: bestEntry,
          deleteEntries: entriesToDelete,
          potentialSavings: entriesToDelete.fold<int>(0, (sum, e) => sum + e.sizeBytes),
        ));
      }
    }

    return recommendations;
  }

  /// Find the best entry to keep from a duplicate group
  AccountDataEntry _findBestEntry(List<AccountDataEntry> entries) {
    // Simple heuristic: prefer photos over other types, then by size (larger is better)
    entries.sort((a, b) {
      // Prefer photos
      if (a.mediaType == 'photo' && b.mediaType != 'photo') return -1;
      if (b.mediaType == 'photo' && a.mediaType != 'photo') return 1;
      
      // Then by size (larger is better)
      return b.sizeBytes.compareTo(a.sizeBytes);
    });
    
    return entries.first;
  }

  /// Clean up duplicates based on recommendations
  /// NOTE: This function does NOT automatically delete anything
  /// It only shows recommendations - user must manually delete if desired
  Future<void> cleanupDuplicates(List<DuplicateRecommendation> recommendations) async {
    // DUPLICATE DETECTION ONLY - NO AUTOMATIC DELETION
    debugPrint('[CLOUD_INTEGRATION] Showing ${recommendations.length} duplicate groups (NO AUTO-DELETE)');
    
    for (final recommendation in recommendations) {
      debugPrint('[CLOUD_INTEGRATION] Keep: ${recommendation.keepEntry.pathRelative}');
      for (final entry in recommendation.deleteEntries) {
        debugPrint('[CLOUD_INTEGRATION] Could delete: ${entry.pathRelative} (${entry.accountId})');
      }
    }
    
    debugPrint('[CLOUD_INTEGRATION] NOTE: No files will be automatically deleted. This is for display only.');
  }
}

/// Comprehensive cloud data analysis
class CloudDataAnalysis {
  final CrossAccountAnalysis crossAccountAnalysis;
  final List<AccountDataStats> accountStats;
  final List<DuplicateGroup> duplicateGroups;
  final int totalAccounts;

  CloudDataAnalysis({
    required this.crossAccountAnalysis,
    required this.accountStats,
    required this.duplicateGroups,
    required this.totalAccounts,
  });
}

/// Duplicate cleanup recommendation
class DuplicateRecommendation {
  final String groupId;
  final AccountDataEntry keepEntry;
  final List<AccountDataEntry> deleteEntries;
  final int potentialSavings;

  DuplicateRecommendation({
    required this.groupId,
    required this.keepEntry,
    required this.deleteEntries,
    required this.potentialSavings,
  });
}
