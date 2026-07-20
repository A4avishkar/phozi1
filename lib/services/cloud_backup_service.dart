import 'package:flutter/foundation.dart';
import 'dart:io';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import '../models/google_account.dart';
import 'google_oauth2_account_manager.dart';
import 'google_api_service.dart';
import 'google_photos_service.dart';
import 'google_drive_service.dart';
import 'account_folder_initializer.dart';
import 'hash_util.dart';
import 'index_service.dart';

class CloudBackupService {
  static final CloudBackupService _instance = CloudBackupService._internal();
  factory CloudBackupService() => _instance;
  CloudBackupService._internal();

  /// Upload a file to Google Photos
  Future<bool> uploadToGooglePhotos(File file, GoogleAccount account) async {
    try {
      final bytes = await file.readAsBytes();
      final uploadResult = await GooglePhotosService().uploadMedia(
        account,
        bytes,
        file.path.split('/').last,
        _getMimeType(file.path),
        source: 'Phozi App',
      );

      if (uploadResult != null) {
        debugPrint('Successfully uploaded ${file.path} to Google Photos');
        // Write to local index (strong entry)
        try {
          await IndexService().init();
          final fullFp = await HashUtil.computeFullFingerprint(file);
          final fastFp = await HashUtil.computeFastFingerprint(file);
          final md5Fp = await HashUtil.computeMD5(file);
          final stat = await file.stat();
          final entry = CloudIndexEntry(
            fileFingerprint: fullFp,
            fastFingerprint: fastFp,
            md5Checksum: md5Fp,
            sizeBytes: stat.size,
            lastModifiedMs: stat.modified.millisecondsSinceEpoch,
            mediaType: _inferMediaType(file.path),
            pathRelative: _relativeLabel(file.path),
            provider: 'photos',
            accountId: account.email,
            cloudItemId: null, // unknown here; could parse response if needed
            firstBackedUpAtMs: DateTime.now().millisecondsSinceEpoch,
            lastConfirmedAtMs: DateTime.now().millisecondsSinceEpoch,
            confidence: 'strong',
          );
          await IndexService().upsert(entry);
        } catch (e) {
          debugPrint('Index write failed (Photos): $e');
        }
        return true;
      } else {
        return false;
      }
    } catch (e) {
      debugPrint('Error uploading to Google Photos: $e');
      return false;
    }
  }

  /// Upload a file to Google Drive using multipart/related (required by Drive API)
  Future<bool> uploadToGoogleDrive(File file, GoogleAccount account, {String? folderId}) async {
    try {
      final fileName = file.path.split(Platform.pathSeparator).last;
      
      // Pre-upload check: Does this file already exist in this folder?
      String? cloudItemId = await GoogleDriveService().findFileInFolder(
        account, 
        fileName, 
        parentId: folderId
      );

      if (cloudItemId != null) {
        debugPrint('[DRIVE] File $fileName already exists in Drive folder (ID: $cloudItemId). Skipping upload.');
      } else {
        cloudItemId = await GoogleDriveService().uploadDriveFile(
          account,
          file,
          parentId: folderId,
          mimeType: _getMimeType(file.path),
        );
      }

      if (cloudItemId != null) {

        debugPrint('Successfully uploaded $fileName to Google Drive');
        // Write to local index
        try {
          await IndexService().init();
          final fullFp = await HashUtil.computeFullFingerprint(file);
          final fastFp = await HashUtil.computeFastFingerprint(file);
          final md5Fp = await HashUtil.computeMD5(file);
          final stat = await file.stat();
          final entry = CloudIndexEntry(
            fileFingerprint: fullFp,
            fastFingerprint: fastFp,
            md5Checksum: md5Fp,
            sizeBytes: stat.size,
            lastModifiedMs: stat.modified.millisecondsSinceEpoch,
            mediaType: _inferMediaType(file.path),
            pathRelative: _relativeLabel(file.path),
            provider: 'drive',
            accountId: account.email,
            cloudItemId: cloudItemId,
            firstBackedUpAtMs: DateTime.now().millisecondsSinceEpoch,
            lastConfirmedAtMs: DateTime.now().millisecondsSinceEpoch,
            confidence: 'strong',
          );
          await IndexService().upsert(entry);
        } catch (e) {
          debugPrint('Index write failed (Drive): $e');
        }
        return true;
      } else {
        debugPrint('Failed to upload to Google Drive: $fileName');
        return false;
      }
    } catch (e) {
      debugPrint('Error uploading to Google Drive: $e');
      return false;
    }
  }


  /// Backup a file to cloud storage.
  ///
  /// [destination] can be 'google_drive' or 'google_photos'.
  ///
  /// [subfolderName] (optional) lets callers preserve the source folder/album
  /// name inside the backup hierarchy. For example, photos from the "Camera"
  /// album can be stored under `backup/photos/Camera` instead of just
  /// `backup/photos`.
  Future<bool> backupFile(File file, {String? subfolderName, String destination = 'google_drive'}) async {
    try {
      final accountManager = GoogleOAuth2AccountManager();
      // Always reload from secure storage — in-memory list is empty in a fresh
      // isolate (WorkManager) or after a cold start.
      await accountManager.loadAccounts();
      final accounts = accountManager.accounts;
      
      if (accounts.isEmpty) {
        debugPrint('No cloud accounts available for backup');
        return false;
      }

      // Professional Deduplication: Check if file already exists in cloud index
      // this ensures that even if local DB is cleared, we don't re-upload if we've mapped it.
      final fullFp = await HashUtil.computeFullFingerprint(file);
      final md5Fp = await HashUtil.computeMD5(file);
      final indexService = IndexService();
      await indexService.init();
      
      final isAlreadyBackedUp = await indexService.isFileBackedUpAcrossAnyAccount(
        fullFingerprint: fullFp,
        md5Checksum: md5Fp,
        providers: ['drive', 'photos'],
        accountIds: accounts.map((a) => a.email).toList(),
      );

      if (isAlreadyBackedUp) {
        debugPrint('[BACKUP] Skipping ${file.path} - already exists in cloud index');
        return true;
      }

      bool backupSuccess = false;

      for (final account in accounts) {
        try {
          if (destination == 'google_photos') {
            // Google Photos only supports media files
            if (!_isMediaFile(file.path)) {
              debugPrint('[BACKUP] Skipping ${file.path} - not a media file (destination: Photos)');
              return true; // Consider success as it was correctly filtered
            }

            final photosSuccess = await uploadToGooglePhotos(file, account);
            if (photosSuccess) {
              backupSuccess = true;
              debugPrint('[BACKUP] ✅ Saved ${path.basename(file.path)} to Google Photos');
              break;
            }
          } else {
            // Google Drive organizado (default)
            // Ensure backup folders exist before uploading
            final folderIds =
                await AccountFolderInitializer().ensureBackupFoldersExist(account);

          // Determine file category and get appropriate base folder ID
          final category = _determineFileCategory(file);
          String? folderId = folderIds['backup_$category'];

          // Optionally create/reuse a nested subfolder (e.g. Camera, WhatsApp)
          if (subfolderName != null &&
              subfolderName.isNotEmpty &&
              folderId != null) {
            folderId = await AccountFolderInitializer().getOrCreateSubfolder(
              account: account,
              parentId: folderId,
              name: subfolderName,
            );
          }

          final subfolderLabel =
              subfolderName != null && subfolderName.isNotEmpty
                  ? '/$subfolderName'
                  : '';

          debugPrint(
            '[BACKUP] Uploading ${path.basename(file.path)} to backup/$category$subfolderLabel folder',
          );

          // Upload to Google Drive with organized folder structure
          final driveSuccess = await uploadToGoogleDrive(
            file,
            account,
            folderId: folderId,
          );

          if (driveSuccess) {
            backupSuccess = true;
            debugPrint(
              '[BACKUP] ✅ Saved to backup/$category$subfolderLabel folder in Drive',
            );
            break;
          }
        }
      } catch (e) {
          debugPrint('Failed to backup to ${account.email}: $e');
          continue;
        }
      }

      return backupSuccess;
    } catch (e) {
      debugPrint('Error in backupFile: $e');
      return false;
    }
  }
  
  /// Determine file category based on extension
  String _determineFileCategory(File file) {
    final extension = path.extension(file.path).toLowerCase();
    
    // Photos/Videos
    if (['.jpg', '.jpeg', '.png', '.gif', '.webp', '.heic', '.heif',
         '.mp4', '.mov', '.avi', '.mkv', '.m4v', '.3gp'].contains(extension)) {
      return 'photos';
    }
    
    // Documents
    if (['.pdf', '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx',
         '.txt', '.rtf', '.odt', '.ods', '.odp'].contains(extension)) {
      return 'documents';
    }
    
    // Compressed folders
    if (['.zip', '.rar', '.7z', '.tar', '.gz', '.bz2'].contains(extension)) {
      return 'folders';
    }
    
    // Default to files
    return 'files';
  }

  /// Check if a file is a media file (photo/video)
  bool _isMediaFile(String filePath) {
    final extension = filePath.split('.').last.toLowerCase();
    return [
      'jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp', // Photos
      'mp4', 'avi', 'mov', 'mkv', 'wmv', 'flv', // Videos
      'mp3', 'wav', 'aac', 'flac', // Audio
    ].contains(extension);
  }

  /// Check if a folder and all its contents exist in Google Drive
  Future<bool> checkFolderInDrive(String folderPath, GoogleAccount account) async {
    try {
      final folderName = folderPath.split('/').last;
      
      // Search for the folder in Google Drive
      final searchResponse = await http.get(
        Uri.parse('https://www.googleapis.com/drive/v3/files?q=name="$folderName" and mimeType="application/vnd.google-apps.folder" and trashed=false'),
        headers: {
          'Authorization': 'Bearer ${account.accessToken}',
        },
      );

      if (searchResponse.statusCode != 200) {
        return false;
      }

      final data = json.decode(searchResponse.body);
      final folders = data['files'] as List;
      
      if (folders.isEmpty) {
        return false;
      }

      // Check each matching folder to see if it has the same structure
      for (final folder in folders) {
        final folderId = folder['id'];
        if (await _verifyFolderContents(folderPath, folderId, account)) {
          return true;
        }
      }
      
      return false;
    } catch (e) {
      debugPrint('Error checking folder in Drive: $e');
      return false;
    }
  }

  /// Verify that a folder in Drive contains all the same files as the local folder
  Future<bool> _verifyFolderContents(String localFolderPath, String driveFolderId, GoogleAccount account) async {
    try {
      // Get local folder contents
      final localDir = Directory(localFolderPath);
      if (!await localDir.exists()) return false;
      
      final localFiles = await _getAllFilesInFolder(localDir);
      if (localFiles.isEmpty) return true; // Empty folder is always safe
      
      // Get Drive folder contents
      final driveResponse = await http.get(
        Uri.parse('https://www.googleapis.com/drive/v3/files?q="$driveFolderId" in parents and trashed=false'),
        headers: {
          'Authorization': 'Bearer ${account.accessToken}',
        },
      );

      if (driveResponse.statusCode != 200) {
        return false;
      }

      final driveData = json.decode(driveResponse.body);
      final driveFiles = driveData['files'] as List;
      
      // Check if all local files exist in Drive
      for (final localFile in localFiles) {
        final fileName = localFile.split('/').last;
        final hasFile = driveFiles.any((driveFile) => 
          driveFile['name'] == fileName && 
          driveFile['size'] != null &&
          (int.parse(driveFile['size'].toString()) - File(localFile).lengthSync()).abs() < 1024
        );
        
        if (!hasFile) {
          return false; // Missing file in Drive
        }
      }
      
      return true; // All files found in Drive
    } catch (e) {
      debugPrint('Error verifying folder contents: $e');
      return false;
    }
  }

  /// Get all files recursively in a folder
  Future<List<String>> _getAllFilesInFolder(Directory dir) async {
    List<String> files = [];
    try {
      final entities = await dir.list().toList();
      for (final entity in entities) {
        if (entity is File) {
          files.add(entity.path);
        } else if (entity is Directory) {
          final subFiles = await _getAllFilesInFolder(entity);
          files.addAll(subFiles);
        }
      }
    } catch (e) {
      debugPrint('Error reading folder: $e');
    }
    return files;
  }

  /// Get MIME type for a file
  String _getMimeType(String filePath) {
    final extension = filePath.split('.').last.toLowerCase();
    
    switch (extension) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'gif':
        return 'image/gif';
      case 'bmp':
        return 'image/bmp';
      case 'webp':
        return 'image/webp';
      case 'mp4':
        return 'video/mp4';
      case 'avi':
        return 'video/x-msvideo';
      case 'mov':
        return 'video/quicktime';
      case 'mkv':
        return 'video/x-matroska';
      case 'wmv':
        return 'video/x-ms-wmv';
      case 'flv':
        return 'video/x-flv';
      case 'mp3':
        return 'audio/mpeg';
      case 'wav':
        return 'audio/wav';
      case 'aac':
        return 'audio/aac';
      case 'flac':
        return 'audio/flac';
      case 'pdf':
        return 'application/pdf';
      case 'doc':
        return 'application/msword';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'txt':
        return 'text/plain';
      case 'rtf':
        return 'application/rtf';
      case 'zip':
        return 'application/zip';
      case 'rar':
        return 'application/x-rar-compressed';
      case '7z':
        return 'application/x-7z-compressed';
      default:
        return 'application/octet-stream';
    }
  }

  String _inferMediaType(String filePath) {
    final ext = filePath.split('.').last.toLowerCase();
    if (['jpg','jpeg','png','gif','bmp','webp'].contains(ext)) return 'photo';
    if (['mp4','avi','mov','mkv','wmv','flv'].contains(ext)) return 'video';
    if (['pdf','doc','docx','txt','rtf'].contains(ext)) return 'doc';
    return 'other';
  }

  String _relativeLabel(String filePath) {
    // Placeholder: store filename; could be made relative to storage root
    final parts = filePath.split('/');
    return parts.isNotEmpty ? parts.last : filePath;
  }

  /// Get available storage space for an account
  Future<Map<String, dynamic>?> getStorageInfo(GoogleAccount account) async {
    try {
      // Get Google Drive storage info
      final driveResponse = await http.get(
        Uri.parse('https://www.googleapis.com/drive/v3/about?fields=storageQuota'),
        headers: {
          'Authorization': 'Bearer ${account.accessToken}',
        },
      );

      if (driveResponse.statusCode == 200) {
        final data = json.decode(driveResponse.body);
        final quota = data['storageQuota'];
        
        return {
          'total': quota['limit'] ?? 0,
          'used': quota['usage'] ?? 0,
          'available': (quota['limit'] ?? 0) - (quota['usage'] ?? 0),
        };
      }
    } catch (e) {
      debugPrint('Error getting storage info: $e');
    }
    
    return null;
  }
}
