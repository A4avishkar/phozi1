import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'google_oauth2_account_manager.dart';
import '../models/google_account.dart';
import 'google_drive_service.dart';
import '../models/drive_file.dart';

class DriveUploadService {
  bool _isCanceled = false;

  void cancelUpload() {
    _isCanceled = true;
  }

  /// Uploads a single file to Google Drive.
  Future<String?> uploadFile({
    required GoogleAccount account,
    required File file,
    String? parentId,
  }) async {
    return await GoogleDriveService().uploadDriveFile(
      account,
      file,
      parentId: parentId,
      mimeType: null,
    );
  }

  /// Uploads a folder and all its contents to Google Drive recursively.
  /// Reports progress via callbacks.
  Future<void> uploadFolder({
    required String folderPath,
    required GoogleAccount account,
    required String? currentFolderId,
    required Function(int totalFiles) onScanComplete,
    required Function(int current, int total, String fileName, bool success) onProgress,
    required Function(int uploaded, int failed, int total, bool wasCanceled) onComplete,
    required Function(String error) onError,
  }) async {
    _isCanceled = false;
    try {
      final directory = Directory(folderPath);
      final List<FileSystemEntity> allEntities = [];
      
      await for (final entity in directory.list(recursive: true)) {
        if (entity is File) {
          allEntities.add(entity);
        }
      }
      
      onScanComplete(allEntities.length);
      
      if (allEntities.isEmpty) {
        onComplete(0, 0, 0, false);
        return;
      }

      int uploadedCount = 0;
      int failedCount = 0;
      Map<String, String> folderIdMap = {};
      folderIdMap[''] = currentFolderId ?? 'root';

      for (int i = 0; i < allEntities.length; i++) {
        if (_isCanceled) {
          break;
        }

        final file = allEntities[i] as File;
        final relativePath = path.relative(file.path, from: folderPath);
        final fileName = path.basename(file.path);
        final folderRelativePath = path.dirname(relativePath);
        
        try {
          String parentFolderId = await _ensureFolderPath(
            folderRelativePath,
            folderIdMap,
            account,
          );

          final cloudId = await GoogleDriveService().uploadDriveFile(
            account,
            file,
            parentId: parentFolderId,
            mimeType: null,
          );
          
          if (cloudId != null) {
            uploadedCount++;
            onProgress(i + 1, allEntities.length, fileName, true);
          } else {
            failedCount++;
            onProgress(i + 1, allEntities.length, fileName, false);
          }
        } catch (e) {
          debugPrint('[DRIVE_UPLOAD_SERVICE] Failed to upload $relativePath: $e');
          failedCount++;
          onProgress(i + 1, allEntities.length, fileName, false);
        }
      }

      onComplete(uploadedCount, failedCount, allEntities.length, _isCanceled);
    } catch (e) {
      debugPrint('[DRIVE_UPLOAD_SERVICE] Error during folder upload: $e');
      onError(e.toString());
    }
  }

  Future<String> _ensureFolderPath(
    String relativePath,
    Map<String, String> folderIdMap,
    GoogleAccount account,
  ) async {
    if (relativePath == '.' || relativePath.isEmpty) {
      return folderIdMap['']!;
    }

    if (folderIdMap.containsKey(relativePath)) {
      return folderIdMap[relativePath]!;
    }

    final parts = path.split(relativePath);
    String currentPath = '';
    String parentId = folderIdMap['']!;

    for (final part in parts) {
      currentPath = currentPath.isEmpty ? part : path.join(currentPath, part);
      
      if (!folderIdMap.containsKey(currentPath)) {
        final created = await GoogleDriveService().createDriveFolder(
          account,
          part,
          parentId: parentId,
        );
        
        if (created) {
          final folderId = await _getFolderIdByName(account, part, parentId);
          if (folderId != null) {
            folderIdMap[currentPath] = folderId;
            parentId = folderId;
          } else {
            folderIdMap[currentPath] = parentId;
          }
        }
      } else {
        parentId = folderIdMap[currentPath]!;
      }
    }

    return parentId;
  }

  Future<String?> _getFolderIdByName(GoogleAccount account, String folderName, String parentId) async {
    try {
      final files = await GoogleDriveService().getDriveFiles(account, maxPages: 1, pageSize: 100);
      for (final fileJson in files) {
        final file = DriveFile.fromJson(fileJson, account.email);
        if (file.name == folderName && 
            file.isFolderLike && 
            (file.parents?.contains(parentId) ?? false)) {
          return file.id;
        }
      }
    } catch (e) {
      debugPrint('[DRIVE_UPLOAD_SERVICE] Error getting folder ID: $e');
    }
    return null;
  }
}
