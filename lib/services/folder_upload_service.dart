import 'package:flutter/foundation.dart';
import 'dart:io';
import 'package:path/path.dart' as path;

/// Service for handling folder uploads
/// Scans folders recursively and identifies media files for upload
class FolderUploadService {
  // Supported media extensions
  static const List<String> supportedImageExtensions = [
    '.jpg',
    '.jpeg',
    '.png',
    '.gif',
    '.bmp',
    '.webp',
    '.heic',
    '.heif'
  ];

  static const List<String> supportedVideoExtensions = [
    '.mp4',
    '.mov',
    '.avi',
    '.mkv',
    '.wmv',
    '.flv',
    '.m4v',
    '.3gp'
  ];

  static List<String> get supportedExtensions =>
      [...supportedImageExtensions, ...supportedVideoExtensions];

  /// Scan folder and return all media files with their relative paths
  static Future<List<FileInfo>> scanFolder(String folderPath) async {
    final List<FileInfo> mediaFiles = [];
    final Directory directory = Directory(folderPath);

    if (!await directory.exists()) {
      throw Exception('Folder does not exist: $folderPath');
    }

    debugPrint('[FOLDER_SCAN] Starting scan of: $folderPath');
    await _scanDirectoryRecursive(directory, folderPath, mediaFiles);
    debugPrint('[FOLDER_SCAN] Scan complete. Found ${mediaFiles.length} media files');

    return mediaFiles;
  }

  static Future<void> _scanDirectoryRecursive(
    Directory directory,
    String rootPath,
    List<FileInfo> mediaFiles,
  ) async {
    try {
      await for (final entity in directory.list()) {
        if (entity is File) {
          // Check if file is a supported media type
          final extension = path.extension(entity.path).toLowerCase();
          if (supportedExtensions.contains(extension)) {
            final relativePath = path.relative(entity.path, from: rootPath);
            final folderPath = path.dirname(relativePath);

            // Determine if it's an image or video
            final isImage = supportedImageExtensions.contains(extension);
            final isVideo = supportedVideoExtensions.contains(extension);

            mediaFiles.add(FileInfo(
              file: entity,
              relativePath: relativePath,
              folderPath: folderPath == '.' ? '' : folderPath,
              isImage: isImage,
              isVideo: isVideo,
            ));

            debugPrint('[FOLDER_SCAN] Found: $relativePath');
          }
        } else if (entity is Directory) {
          // Skip hidden directories
          final dirName = path.basename(entity.path);
          if (!dirName.startsWith('.')) {
            // Recursively scan subdirectories
            await _scanDirectoryRecursive(entity, rootPath, mediaFiles);
          }
        }
      }
    } catch (e) {
      debugPrint('[FOLDER_SCAN] Error scanning ${directory.path}: $e');
    }
  }

  /// Get folder statistics
  static Future<FolderStats> getFolderStats(String folderPath) async {
    final mediaFiles = await scanFolder(folderPath);

    int imageCount = 0;
    int videoCount = 0;
    int totalSize = 0;
    Set<String> uniqueFolders = {};

    for (final fileInfo in mediaFiles) {
      if (fileInfo.isImage) imageCount++;
      if (fileInfo.isVideo) videoCount++;

      try {
        final stat = await fileInfo.file.stat();
        totalSize += stat.size;
      } catch (e) {
        debugPrint('[FOLDER_SCAN] Error getting file size: $e');
      }

      if (fileInfo.folderPath.isNotEmpty) {
        uniqueFolders.add(fileInfo.folderPath);
      }
    }

    return FolderStats(
      totalFiles: mediaFiles.length,
      imageCount: imageCount,
      videoCount: videoCount,
      totalSizeBytes: totalSize,
      subfolderCount: uniqueFolders.length,
      folderName: path.basename(folderPath),
    );
  }
}

/// Information about a file found during folder scan
class FileInfo {
  final File file;
  final String relativePath;
  final String folderPath;
  final bool isImage;
  final bool isVideo;

  FileInfo({
    required this.file,
    required this.relativePath,
    required this.folderPath,
    required this.isImage,
    required this.isVideo,
  });

  String get fileName => path.basename(file.path);

  String get extension => path.extension(file.path).toLowerCase();

  Future<int> get fileSize async {
    try {
      final stat = await file.stat();
      return stat.size;
    } catch (e) {
      return 0;
    }
  }
}

/// Statistics about a scanned folder
class FolderStats {
  final int totalFiles;
  final int imageCount;
  final int videoCount;
  final int totalSizeBytes;
  final int subfolderCount;
  final String folderName;

  FolderStats({
    required this.totalFiles,
    required this.imageCount,
    required this.videoCount,
    required this.totalSizeBytes,
    required this.subfolderCount,
    required this.folderName,
  });

  String get formattedSize {
    if (totalSizeBytes < 1024) return '$totalSizeBytes B';
    if (totalSizeBytes < 1024 * 1024) {
      return '${(totalSizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    if (totalSizeBytes < 1024 * 1024 * 1024) {
      return '${(totalSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(totalSizeBytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}
