import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:convert';
import '../models/google_account.dart';
import 'google_drive_service.dart';

/// Service responsible for initializing folder structure in Google Drive
/// when a new account is added.
///
/// Creates the following structure:
/// - phozi/
///   - files/
///   - photos/
///   - backup/
///     - photos/
///     - files/
///     - documents/
///     - folders/
///
/// Also handles auto-recreation of deleted folders.
class AccountFolderInitializer {
  static final AccountFolderInitializer _instance = AccountFolderInitializer._internal();
  factory AccountFolderInitializer() => _instance;
  AccountFolderInitializer._internal();

  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  final GoogleDriveService _apiService = GoogleDriveService();

  static const String _folderInitPrefix = 'folder_initialized_';
  
  /// Main entry point: Initialize folders for an account if not already done
  Future<void> initializeFoldersForAccount(GoogleAccount account) async {
    try {
      debugPrint('[FOLDER_INIT] Checking initialization status for ${account.email}');
      
      // Step 1: Check if already initialized in secure storage
      if (await _isAccountInitialized(account.email)) {
        debugPrint('[FOLDER_INIT] Account ${account.email} already initialized, skipping');
        return;
      }
      
      // Step 2: Double-check if folder already exists in Drive
      final existingFolderId = await _getFolderIdByName(account, 'phozi');
      if (existingFolderId != null) {
        debugPrint('[FOLDER_INIT] Found existing "phozi" folder in Drive, marking as initialized');
        await _markAccountAsInitialized(account.email);
        return;
      }
      
      // Step 3: Create the folder structure
      debugPrint('[FOLDER_INIT] Creating folder structure for ${account.email}');
      await _createFolderStructure(account);
      
      // Step 4: Mark as initialized
      await _markAccountAsInitialized(account.email);
      debugPrint('[FOLDER_INIT] Successfully initialized folders for ${account.email}');
      
    } catch (e) {
      debugPrint('[FOLDER_INIT] Error initializing folders for ${account.email}: $e');
      // Don't mark as initialized if creation failed - will retry next time
      rethrow;
    }
  }
  
  /// Create the folder structure: phozi with subfolders including backup hierarchy
  Future<void> _createFolderStructure(GoogleAccount account) async {
    try {
      // Create root "phozi" folder
      debugPrint('[FOLDER_INIT] Creating "phozi" folder');
      final phoziId = await _apiService.createDriveFolderWithId(account, 'phozi');
      
      if (phoziId == null) {
        throw Exception('Failed to create phozi folder');
      }
      
      debugPrint('[FOLDER_INIT] Created "phozi" folder with ID: $phoziId');
      
      // Create "files" subfolder
      debugPrint('[FOLDER_INIT] Creating "files" subfolder');
      final filesId = await _apiService.createDriveFolderWithId(
        account, 
        'files',
        parentId: phoziId,
      );
      
      if (filesId == null) {
        throw Exception('Failed to create files subfolder');
      }
      
      debugPrint('[FOLDER_INIT] Created "files" subfolder with ID: $filesId');
      
      // Create "photos" subfolder
      debugPrint('[FOLDER_INIT] Creating "photos" subfolder');
      final photosId = await _apiService.createDriveFolderWithId(
        account,
        'photos',
        parentId: phoziId,
      );
      
      if (photosId == null) {
        throw Exception('Failed to create photos subfolder');
      }
      
      debugPrint('[FOLDER_INIT] Created "photos" subfolder with ID: $photosId');
      
      // Create "backup" folder
      debugPrint('[FOLDER_INIT] Creating "backup" folder');
      final backupId = await _apiService.createDriveFolderWithId(
        account,
        'backup',
        parentId: phoziId,
      );
      
      if (backupId == null) {
        throw Exception('Failed to create backup folder');
      }
      
      debugPrint('[FOLDER_INIT] Created "backup" folder with ID: $backupId');
      
      // Create backup subfolders
      final backupSubfolders = ['photos', 'files', 'documents', 'folders'];
      for (final subfolder in backupSubfolders) {
        debugPrint('[FOLDER_INIT] Creating "backup/$subfolder" subfolder');
        final subfolderId = await _apiService.createDriveFolderWithId(
          account,
          subfolder,
          parentId: backupId,
        );
        
        if (subfolderId == null) {
          throw Exception('Failed to create backup/$subfolder subfolder');
        }
        
        debugPrint('[FOLDER_INIT] Created "backup/$subfolder" subfolder with ID: $subfolderId');
      }
      
      debugPrint('[FOLDER_INIT] Folder structure created successfully');
      
      // Cache folder IDs for quick access
      await _cacheBackupFolderIds(account);
      
    } catch (e) {
      debugPrint('[FOLDER_INIT] Error creating folder structure: $e');
      rethrow;
    }
  }
  
  /// Check if an account has already been initialized
  Future<bool> _isAccountInitialized(String email) async {
    final key = _folderInitPrefix + email;
    final value = await _storage.read(key: key);
    return value == 'true';
  }
  
  /// Mark an account as initialized
  Future<void> _markAccountAsInitialized(String email) async {
    final key = _folderInitPrefix + email;
    await _storage.write(key: key, value: 'true');
    debugPrint('[FOLDER_INIT] Marked $email as initialized');
  }
  
  /// Reset initialization status for an account (for debugging/testing)
  Future<void> resetInitializationStatus(String email) async {
    final key = _folderInitPrefix + email;
    await _storage.delete(key: key);
    debugPrint('[FOLDER_INIT] Reset initialization status for $email');
  }
  
  /// Ensure all backup folders exist for an account, recreate if deleted
  /// This should be called before each backup operation
  Future<Map<String, String>> ensureBackupFoldersExist(GoogleAccount account) async {
    try {
      debugPrint('[FOLDER_INIT] Ensuring backup folders exist for ${account.email}');
      
      // Try to get cached folder IDs first
      final cachedIds = await _getCachedBackupFolderIds(account.email);
      if (cachedIds != null && cachedIds.isNotEmpty) {
        // Verify cached folders still exist
        final allExist = await _verifyFoldersExist(account, cachedIds);
        if (allExist) {
          debugPrint('[FOLDER_INIT] All cached folders exist');
          return cachedIds;
        }
        debugPrint('[FOLDER_INIT] Some cached folders missing, recreating...');
      }
      
      // Folders don't exist or cache is invalid, recreate structure
      await _recreateBackupStructure(account);
      
      // Get fresh folder IDs
      final folderIds = await _cacheBackupFolderIds(account);
      return folderIds;
    } catch (e) {
      debugPrint('[FOLDER_INIT] Error ensuring backup folders exist: $e');
      rethrow;
    }
  }
  
  /// Cache backup folder IDs for quick access
  Future<Map<String, String>> _cacheBackupFolderIds(GoogleAccount account) async {
    try {
      debugPrint('[FOLDER_INIT] Caching backup folder IDs for ${account.email}');
      
      final folderIds = <String, String>{};
      
      // Get phozi folder ID
      final phoziId = await _getFolderIdByName(account, 'phozi');
      if (phoziId != null) {
        folderIds['phozi'] = phoziId;
        
        // Get backup folder ID
        final backupId = await _getFolderIdByName(account, 'backup', parentId: phoziId);
        if (backupId != null) {
          folderIds['backup'] = backupId;
          
          // Get backup subfolders
          final subfolders = ['photos', 'files', 'documents', 'folders'];
          for (final subfolder in subfolders) {
            final subfolderId = await _getFolderIdByName(account, subfolder, parentId: backupId);
            if (subfolderId != null) {
              folderIds['backup_$subfolder'] = subfolderId;
            }
          }
        }
      }
      
      // Save to secure storage
      final key = 'backup_folders_${account.email}';
      await _storage.write(key: key, value: json.encode(folderIds));
      
      debugPrint('[FOLDER_INIT] Cached ${folderIds.length} folder IDs');
      return folderIds;
      
    } catch (e) {
      debugPrint('[FOLDER_INIT] Error caching folder IDs: $e');
      return {};
    }
  }
  
  /// Get cached backup folder IDs
  Future<Map<String, String>?> _getCachedBackupFolderIds(String email) async {
    try {
      final key = 'backup_folders_$email';
      final value = await _storage.read(key: key);
      if (value != null) {
        final Map<String, dynamic> decoded = json.decode(value);
        return decoded.map((k, v) => MapEntry(k, v.toString()));
      }
      return null;
    } catch (e) {
      debugPrint('[FOLDER_INIT] Error reading cached folder IDs: $e');
      return null;
    }
  }
  
  /// Verify that all folders in the cache still exist in Drive
  Future<bool> _verifyFoldersExist(GoogleAccount account, Map<String, String> folderIds) async {
    try {
      // Check a few key folders
      final keysToCheck = ['phozi', 'backup', 'backup_photos', 'backup_files'];
      for (final key in keysToCheck) {
        final folderId = folderIds[key];
        if (folderId == null) return false;
        
        // Try to get folder metadata
        final url = 'https://www.googleapis.com/drive/v3/files/$folderId?fields=id,name,trashed';
        final response = await _apiService.getBaseApi().makeApiCall(
          url,
          account,
          {'Authorization': 'Bearer ${account.accessToken}'},
        );
        
        if (response.statusCode != 200) {
          debugPrint('[FOLDER_INIT] Folder $key not found or inaccessible');
          return false;
        }
        
        final data = json.decode(response.body);
        if (data['trashed'] == true) {
          debugPrint('[FOLDER_INIT] Folder $key is trashed');
          return false;
        }
      }
      
      return true;
    } catch (e) {
      debugPrint('[FOLDER_INIT] Error verifying folders: $e');
      return false;
    }
  }
  
  /// Recreate the entire backup folder structure
  Future<void> _recreateBackupStructure(GoogleAccount account) async {
    debugPrint('[FOLDER_INIT] Recreating backup folder structure for ${account.email}');
    
    // Check if phozi folder exists
    final phoziId = await _getFolderIdByName(account, 'phozi');
    
    if (phoziId == null) {
      // Phozi folder doesn't exist, create entire structure
      debugPrint('[FOLDER_INIT] Phozi folder not found, creating full structure');
      await _createFolderStructure(account);
    } else {
      // Phozi exists, check and create backup folder if needed
      debugPrint('[FOLDER_INIT] Phozi folder exists, checking backup folder');
      final backupId = await _getFolderIdByName(account, 'backup', parentId: phoziId);
      
      if (backupId == null) {
        // Create backup folder and subfolders
        debugPrint('[FOLDER_INIT] Creating backup folder');
        final newBackupId = await _apiService.createDriveFolderWithId(
          account,
          'backup',
          parentId: phoziId,
        );
        
        if (newBackupId != null) {
          // Create subfolders
          final subfolders = ['photos', 'files', 'documents', 'folders'];
          for (final subfolder in subfolders) {
            await _apiService.createDriveFolderWithId(
              account,
              subfolder,
              parentId: newBackupId,
            );
          }
        }
      } else {
        // Backup folder exists, check subfolders
        final subfolders = ['photos', 'files', 'documents', 'folders'];
        for (final subfolder in subfolders) {
          final subfolderId = await _getFolderIdByName(account, subfolder, parentId: backupId);
          if (subfolderId == null) {
            debugPrint('[FOLDER_INIT] Creating missing subfolder: backup/$subfolder');
            await _apiService.createDriveFolderWithId(
              account,
              subfolder,
              parentId: backupId,
            );
          }
        }
      }
    }
  }

  /// Get or create a subfolder with [name] under [parentId].
  Future<String?> getOrCreateSubfolder({
    required GoogleAccount account,
    required String parentId,
    required String name,
  }) async {
    return _apiService.createDriveFolderWithId(account, name, parentId: parentId);
  }

  /// Get folder ID by name with optional parent folder
  Future<String?> _getFolderIdByName(GoogleAccount account, String folderName, {String? parentId}) async {
    try {
      final token = await _apiService.getBaseApi().getValidToken(account);
      if (token == null) return null;
      
      // Build query
      String query = "name='$folderName' and mimeType='application/vnd.google-apps.folder' and trashed=false";
      if (parentId != null) {
        query += " and '$parentId' in parents";
      } else {
        query += " and 'root' in parents";
      }
      
      final url = Uri.https(
        'www.googleapis.com',
        '/drive/v3/files',
        {
          'q': query,
          'fields': 'files(id,name)',
          'pageSize': '1',
        },
      );
      
      final response = await _apiService.getBaseApi().makeApiCall(
        url.toString(),
        account,
        {'Authorization': 'Bearer $token'},
      );
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final files = data['files'] as List?;
        if (files != null && files.isNotEmpty) {
          return files[0]['id'] as String;
        }
      }
      
      return null;
    } catch (e) {
      debugPrint('[FOLDER_INIT] Error checking for existing folder: $e');
      return null;
    }
  }
}
