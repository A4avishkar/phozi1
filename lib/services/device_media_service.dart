import 'package:flutter/foundation.dart';
import 'package:photo_manager/photo_manager.dart';
import '../models/photo_item.dart';
import 'dart:typed_data';
import '../models/video_album.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path/path.dart' as p;

class DeviceMediaService {
  static Future<bool> requestPermissions() async {
    try {
      debugPrint('🔐 Requesting photo permissions...');
      final permission = await PhotoManager.requestPermissionExtend();
      debugPrint('🔐 Permission result: ${permission.isAuth}');
      return permission.isAuth;
    } catch (e) {
      debugPrint('❌ Error requesting photo permissions: $e');
      return false;
    }
  }

  // Get videos organized by folders/albums
  static Future<Map<String, List<PhotoItem>>> getDeviceVideosByFolders() async {
    try {
      debugPrint('🎥 Starting to fetch device videos by folders...');
      final hasPermission = await requestPermissions();
      if (!hasPermission) {
        debugPrint('❌ No permission to access device media');
        return {};
      }

      debugPrint('✅ Permission granted, fetching video albums...');
      // Get all video albums
      final albums = await PhotoManager.getAssetPathList(type: RequestType.video);
      debugPrint('📁 Found ${albums.length} video albums');
      
      if (albums.isEmpty) {
        debugPrint('⚠️ No video albums found');
        return {};
      }

      final videosByFolder = <String, List<PhotoItem>>{};
      
      for (final album in albums) {
        try {
          debugPrint('📁 Processing album: ${album.name}');
          final videos = await album.getAssetListRange(start: 0, end: 1000);
          debugPrint('🎥 Found ${videos.length} items in album ${album.name}');
          
          final folderVideos = <PhotoItem>[];
          
          for (final video in videos) {
            if (video.type == AssetType.video) {
              debugPrint('🎥 Processing video: ${video.title} (${video.width}x${video.height})');
              final file = await video.file;
              if (file != null) {
                final stat = await file.stat();
                debugPrint('📁 Video file: ${file.path}, size: ${stat.size} bytes');
                
                // Get thumbnail
                String thumbnailUrl = '';
                try {
                  debugPrint('🖼️ Getting thumbnail for video: ${video.title}');
                  final thumbnail = await video.thumbnailData;
                  if (thumbnail != null) {
                    debugPrint('✅ Thumbnail obtained for video: ${video.title}');
                    thumbnailUrl = 'placeholder_thumbnail';
                  } else {
                    debugPrint('⚠️ No thumbnail available for video: ${video.title}');
                  }
                } catch (e) {
                  debugPrint('❌ Error getting thumbnail for video ${video.title}: $e');
                }
                
                final photoItem = PhotoItem(
                  id: video.id,
                  name: video.title ?? 'Unknown Video',
                  url: file.path,
                  thumbnailUrl: thumbnailUrl,
                  size: stat.size / (1024 * 1024), // Convert to MB
                  width: video.width,
                  height: video.height,
                  mediaType: 'VIDEO',
                  createdAt: video.createDateTime,
                  fileSize: stat.size,
                  filename: video.title ?? 'Unknown Video',
                  isVideo: true,
                );
                
                folderVideos.add(photoItem);
                debugPrint('✅ Added video: ${video.title}');
              } else {
                debugPrint('⚠️ Could not get file for video: ${video.title}');
              }
            } else {
              debugPrint('⚠️ Item is not a video: ${video.title} (type: ${video.type})');
            }
          }
          
          if (folderVideos.isNotEmpty) {
            videosByFolder[album.name] = folderVideos;
            debugPrint('📁 Added ${folderVideos.length} videos to folder: ${album.name}');
          }
        } catch (e) {
          debugPrint('❌ Error accessing album ${album.name}: $e');
        }
      }

      debugPrint('🎉 Successfully found videos in ${videosByFolder.length} folders');
      return videosByFolder;
    } catch (e) {
      debugPrint('❌ Error getting device videos by folders: $e');
      return {};
    }
  }

  // Get all videos (for backward compatibility)
  static Future<List<PhotoItem>> getDeviceVideos() async {
    try {
      final videosByFolder = await getDeviceVideosByFolders();
      final allVideos = <PhotoItem>[];
      
      for (final folder in videosByFolder.values) {
        allVideos.addAll(folder);
      }
      
      debugPrint('🎉 Total videos found: ${allVideos.length}');
      return allVideos;
    } catch (e) {
      debugPrint('❌ Error getting all device videos: $e');
      return [];
    }
  }

  static Future<Map<String, dynamic>> checkDeviceMediaAvailability() async {
    try {
      debugPrint('🔍 Checking device media availability...');
      
      final hasPermission = await requestPermissions();
      if (!hasPermission) {
        return {
          'hasPermission': false,
          'error': 'Permission denied',
          'videoCount': 0,
          'photoCount': 0,
          'albumCount': 0,
        };
      }

      // Check video albums
      final videoAlbums = await PhotoManager.getAssetPathList(type: RequestType.video);
      debugPrint('📁 Found ${videoAlbums.length} video albums');
      
      // Check image albums
      final imageAlbums = await PhotoManager.getAssetPathList(type: RequestType.image);
      debugPrint('📁 Found ${imageAlbums.length} image albums');
      
      // Check common media albums
      final commonAlbums = await PhotoManager.getAssetPathList(type: RequestType.common);
      debugPrint('📁 Found ${commonAlbums.length} common media albums');

      int totalVideos = 0;
      int totalPhotos = 0;

      // Count videos
      for (final album in videoAlbums) {
        try {
          final videos = await album.getAssetListRange(start: 0, end: 1000);
          totalVideos += videos.where((v) => v.type == AssetType.video).length;
        } catch (e) {
          debugPrint('❌ Error counting videos in album ${album.name}: $e');
        }
      }

      // Count photos
      for (final album in imageAlbums) {
        try {
          final photos = await album.getAssetListRange(start: 0, end: 1000);
          totalPhotos += photos.where((p) => p.type == AssetType.image).length;
        } catch (e) {
          debugPrint('❌ Error counting photos in album ${album.name}: $e');
        }
      }

      debugPrint('📊 Media counts - Videos: $totalVideos, Photos: $totalPhotos');
      
      return {
        'hasPermission': true,
        'error': null,
        'videoCount': totalVideos,
        'photoCount': totalPhotos,
        'albumCount': videoAlbums.length + imageAlbums.length,
        'videoAlbums': videoAlbums.length,
        'imageAlbums': imageAlbums.length,
        'commonAlbums': commonAlbums.length,
      };
    } catch (e) {
      debugPrint('❌ Error checking device media availability: $e');
      return {
        'hasPermission': false,
        'error': 'Error: $e',
        'videoCount': 0,
        'photoCount': 0,
        'albumCount': 0,
      };
    }
  }

  // Get thumbnail bytes for an asset id (photo/video)
  static Future<Uint8List?> getThumbnailBytes(
    String assetId, {
    int width = 200,
    int height = 200,
  }) async {
    try {
      final entity = await AssetEntity.fromId(assetId);
      if (entity == null) return null;
      // Some OEMs/devices may return non-image/video assets; guard to avoid runtime errors
      if (entity.type != AssetType.video && entity.type != AssetType.image) {
        return null;
      }
      final thumb = await entity.thumbnailDataWithSize(ThumbnailSize(width, height));
      return thumb;
    } catch (e) {
      debugPrint('❌ Error fetching thumbnail for asset $assetId: $e');
      return null;
    }
  }

  // Fast path: list video albums without materializing all assets
  static Future<List<VideoAlbum>> listVideoAlbumsQuick() async {
    try {
      final hasPermission = await requestPermissions();
      if (!hasPermission) return [];
      final albums = await PhotoManager.getAssetPathList(type: RequestType.video);
      final result = <VideoAlbum>[];
      for (final album in albums) {
        final count = await album.assetCountAsync;
        String? coverId;
        try {
          final first = await album.getAssetListRange(start: 0, end: 1);
          if (first.isNotEmpty) coverId = first.first.id;
        } catch (_) {}
        result.add(VideoAlbum(id: album.id, name: album.name, count: count, coverAssetId: coverId));
      }
      return result;
    } catch (e) {
      debugPrint('❌ Error listing video albums quick: $e');
      return [];
    }
  }

  // Compute total size in bytes for all videos in an album
  static Future<int> albumTotalSizeBytes(String albumId) async {
    try {
      final paths = await PhotoManager.getAssetPathList(type: RequestType.video);
      final album = paths.firstWhere((p) => p.id == albumId);
      final totalCount = await album.assetCountAsync;
      int total = 0;
      const int pageSize = 200;
      for (int offset = 0; offset < totalCount; offset += pageSize) {
        final assets = await album.getAssetListRange(start: offset, end: (offset + pageSize));
        for (final a in assets) {
          if (a.type != AssetType.video) continue;
          final file = await a.file;
          if (file == null) continue;
          final stat = await file.stat();
          total += stat.size;
        }
      }
      return total;
    } catch (e) {
      debugPrint('❌ Error calculating album size for $albumId: $e');
      return 0;
    }
  }

  // Get the most recent modified/created time among videos in an album
  static Future<DateTime?> albumLatestModified(String albumId) async {
    try {
      final paths = await PhotoManager.getAssetPathList(type: RequestType.video);
      final album = paths.firstWhere((p) => p.id == albumId);
      final totalCount = await album.assetCountAsync;
      DateTime? latest;
      const int pageSize = 200;
      for (int offset = 0; offset < totalCount; offset += pageSize) {
        final assets = await album.getAssetListRange(start: offset, end: (offset + pageSize));
        for (final a in assets) {
          if (a.type != AssetType.video) continue;
          final dt = a.modifiedDateTime.isAfter(a.createDateTime) ? a.modifiedDateTime : a.createDateTime;
          if (latest == null || dt.isAfter(latest!)) latest = dt;
        }
      }
      return latest;
    } catch (e) {
      debugPrint('❌ Error calculating latest modified for $albumId: $e');
      return null;
    }
  }

  // Paged load of videos from a specific album
  static Future<List<PhotoItem>> loadAlbumVideosPage({
    required String albumId,
    required int page,
    int pageSize = 60,
  }) async {
    try {
      final paths = await PhotoManager.getAssetPathList(type: RequestType.video);
      final album = paths.firstWhere((p) => p.id == albumId);
      final assets = await album.getAssetListPaged(page: page, size: pageSize);
      final items = <PhotoItem>[];
      for (final video in assets) {
        if (video.type != AssetType.video) continue;
        final file = await video.file;
        if (file == null) continue;
        final stat = await file.stat();
        items.add(PhotoItem(
          id: video.id,
          name: video.title ?? 'Unknown Video',
          url: file.path,
          thumbnailUrl: '',
          size: stat.size / (1024 * 1024),
          width: video.width,
          height: video.height,
          mediaType: 'VIDEO',
          createdAt: video.createDateTime,
          fileSize: stat.size,
          filename: video.title ?? 'Unknown Video',
          isVideo: true,
          duration: video.videoDuration,
        ));
      }
      return items;
    } catch (e) {
      debugPrint('❌ Error loading album $albumId page $page: $e');
      return [];
    }
  }

  // Search videos by name across all video albums (case-insensitive)
  static Future<List<PhotoItem>> searchVideosByName(String query, {int limit = 200}) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return [];
    try {
      final hasPermission = await requestPermissions();
      if (!hasPermission) return [];
      final albums = await PhotoManager.getAssetPathList(type: RequestType.video);
      final results = <PhotoItem>[];
      for (final album in albums) {
        if (results.length >= limit) break;
        final count = await album.assetCountAsync;
        const int pageSize = 200;
        for (int offset = 0; offset < count; offset += pageSize) {
          if (results.length >= limit) break;
          final assets = await album.getAssetListRange(start: offset, end: (offset + pageSize));
          for (final a in assets) {
            if (a.type != AssetType.video) continue;
            final title = (a.title ?? '').toLowerCase();
            if (!title.contains(q)) continue;
            final file = await a.file;
            if (file == null) continue;
            final stat = await file.stat();
            results.add(PhotoItem(
              id: a.id,
              name: a.title ?? 'Unknown Video',
              url: file.path,
              thumbnailUrl: '',
              size: stat.size / (1024 * 1024),
              width: a.width,
              height: a.height,
              mediaType: 'VIDEO',
              createdAt: a.createDateTime,
              fileSize: stat.size,
              filename: a.title ?? 'Unknown Video',
              isVideo: true,
              duration: a.videoDuration,
            ));
            if (results.length >= limit) break;
          }
        }
      }
      return results;
    } catch (e) {
      debugPrint('❌ Error searching videos by name "$query": $e');
      return [];
    }
  }

  // Delete assets by their PhotoManager asset IDs
  static Future<bool> deleteAssetsByIds(List<String> assetIds) async {
    try {
      if (assetIds.isEmpty) return true;
      final entities = <AssetEntity>[];
      for (final id in assetIds) {
        final e = await AssetEntity.fromId(id);
        if (e != null) entities.add(e);
      }
      if (entities.isEmpty) return true;
      final result = await PhotoManager.editor.deleteWithIds(entities.map((e) => e.id).toList());
      return result.isNotEmpty;
    } catch (e) {
      debugPrint('❌ Error deleting assets: $e');
      return false;
    }
  }

  // List all asset IDs for an album (videos only)
  static Future<List<String>> listAlbumVideoIds(String albumId) async {
    try {
      final paths = await PhotoManager.getAssetPathList(type: RequestType.video);
      final album = paths.firstWhere((p) => p.id == albumId);
      final count = await album.assetCountAsync;
      final pageSize = 200;
      final ids = <String>[];
      for (int offset = 0; offset < count; offset += pageSize) {
        final assets = await album.getAssetListRange(start: offset, end: (offset + pageSize));
        ids.addAll(assets.where((a) => a.type == AssetType.video).map((a) => a.id));
      }
      return ids;
    } catch (e) {
      debugPrint('❌ Error listing album video ids: $e');
      return [];
    }
  }

  // Resolve a local File for a given asset id
  static Future<File?> fileForAssetId(String assetId) async {
    try {
      final entity = await AssetEntity.fromId(assetId);
      if (entity == null) return null;
      // Prefer the original file if available to avoid temp/null issues on some devices
      File? file = await entity.originFile;
      file ??= await entity.file;
      return file;
    } catch (e) {
      debugPrint('❌ Error resolving file for asset $assetId: $e');
      return null;
    }
  }

  // Create a new folder under Movies (or app external directory fallback)
  static Future<Directory?> createVideoFolder(String folderName) async {
    try {
      Directory? baseDir = await getExternalStorageDirectory();
      if (baseDir == null) return null;
      // Prefer Movies directory if exists
      final moviesDir = Directory('${baseDir.parent.parent.parent.parent.path}/Movies');
      final targetBase = await moviesDir.exists() ? moviesDir : baseDir;
      final dir = Directory('${targetBase.path}/$folderName');
      if (!(await dir.exists())) {
        await dir.create(recursive: true);
      }
      // Record custom folder so it shows even when empty
      await _recordCustomFolder(dir.path, folderName);
      return dir;
    } catch (e) {
      debugPrint('❌ Error creating video folder $folderName: $e');
      return null;
    }
  }

  static String _androidRelativePathForFolder(String folderName) {
    // Place under Movies/<folderName>
    return 'Movies/$folderName';
  }

  // Move asset files to a given folder (by name) under Movies/base dir
  static Future<Map<String, bool>> moveAssetsToFolder(List<String> assetIds, String folderName) async {
    final results = <String, bool>{};
    try {
      await createVideoFolder(folderName);
      for (final id in assetIds) {
        try {
          final file = await fileForAssetId(id);
          if (file == null) {
            results[id] = false;
            continue;
          }
          // Save into target relative path in MediaStore
          final relativePath = _androidRelativePathForFolder(folderName);
          // Provide a stable title to help MediaStore on some OEMs
          final title = (await AssetEntity.fromId(id))?.title ?? p.basename(file.path);
          if (!(await file.exists())) {
            throw 'Source file does not exist: ${file.path}';
          }
          final length = await file.length();
          if (length == 0) {
            throw 'Source file is empty: ${file.path}';
          }
          final saved = await PhotoManager.editor.saveVideo(
            file,
            relativePath: relativePath,
            title: title,
          );
          if (saved == null) {
            results[id] = false;
            continue;
          }
          // Delete original from MediaStore so it disappears from old album
          try {
            await PhotoManager.editor.deleteWithIds([id]);
          } catch (_) {}
          results[id] = true;
        } catch (e) {
          debugPrint('❌ Error moving asset $id: $e');
          results[id] = false;
        }
      }
      return results;
    } catch (e) {
      debugPrint('❌ Error in moveAssetsToFolder: $e');
      return {for (final id in assetIds) id: false};
    }
  }

  // Copy assets to a given folder (alias to move without deletion semantics)
  static Future<Map<String, bool>> copyAssetsToFolder(List<String> assetIds, String folderName) async {
    final results = <String, bool>{};
    try {
      await createVideoFolder(folderName);
      for (final id in assetIds) {
        try {
          final file = await fileForAssetId(id);
          if (file == null) { results[id] = false; continue; }
          final relativePath = _androidRelativePathForFolder(folderName);
          final saved = await PhotoManager.editor.saveVideo(file, relativePath: relativePath);
          if (saved == null) { results[id] = false; continue; }
          results[id] = true;
        } catch (e) {
          debugPrint('❌ Error copying asset $id: $e');
          results[id] = false;
        }
      }
      return results;
    } catch (e) {
      debugPrint('❌ Error in copyAssetsToFolder: $e');
      return {for (final id in assetIds) id: false};
    }
  }

  // Persist custom folders so UI can display them even if empty
  static const String _customFoldersKey = 'phozi_custom_video_folders_v1';

  static Future<void> _recordCustomFolder(String path, String name) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_customFoldersKey) ?? <String>[];
      final entry = '$name|$path';
      if (!list.contains(entry)) {
        list.add(entry);
        await prefs.setStringList(_customFoldersKey, list);
      }
    } catch (e) {
      debugPrint('❌ Error recording custom folder: $e');
    }
  }

  static Future<List<Map<String, String>>> loadCustomFolders() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_customFoldersKey) ?? <String>[];
      final parsed = <Map<String, String>>[];
      for (final s in list) {
        final parts = s.split('|');
        if (parts.length >= 2) {
          parsed.add({'name': parts[0], 'path': parts[1]});
        }
      }
      return parsed;
    } catch (e) {
      debugPrint('❌ Error loading custom folders: $e');
      return [];
    }
  }

  static Future<List<PhotoItem>> getDevicePhotos() async {
    try {
      final hasPermission = await requestPermissions();
      if (!hasPermission) {
        debugPrint('No permission to access device media');
        return [];
      }

      // Get all image albums
      final albums = await PhotoManager.getAssetPathList(type: RequestType.image);
      if (albums.isEmpty) {
        debugPrint('No image albums found');
        return [];
      }

      final allPhotos = <PhotoItem>[];
      
      for (final album in albums) {
        try {
          // Get photos from each album
          final photos = await album.getAssetListRange(start: 0, end: 1000);
          
          for (final photo in photos) {
            if (photo.type == AssetType.image) {
              final file = await photo.file;
              if (file != null) {
                final stat = await file.stat();
                // Get thumbnail
                String thumbnailUrl = '';
                try {
                  final thumbnail = await photo.thumbnailData;
                  if (thumbnail != null) {
                    // For now, we'll use a placeholder since PhotoItem expects a URL
                    // In a real app, you might want to save thumbnails locally
                    thumbnailUrl = 'placeholder_thumbnail';
                  }
                } catch (e) {
                  debugPrint('Error getting thumbnail for photo ${photo.title}: $e');
                }
                
                final photoItem = PhotoItem(
                  id: photo.id,
                  name: photo.title ?? 'Unknown Photo',
                  url: file.path,
                  thumbnailUrl: thumbnailUrl,
                  size: stat.size / (1024 * 1024), // Convert to MB
                  width: photo.width,
                  height: photo.height,
                  mediaType: 'PHOTO',
                  createdAt: photo.createDateTime,
                  fileSize: stat.size,
                  filename: photo.title ?? 'Unknown Photo',
                  isVideo: false,
                );
                
                allPhotos.add(photoItem);
              }
            }
          }
        } catch (e) {
          debugPrint('Error accessing album ${album.name}: $e');
        }
      }

      debugPrint('Found ${allPhotos.length} device photos');
      return allPhotos;
    } catch (e) {
      debugPrint('Error getting device photos: $e');
      return [];
    }
  }

  static Future<List<PhotoItem>> getAllDeviceMedia() async {
    try {
      final hasPermission = await requestPermissions();
      if (!hasPermission) {
        debugPrint('No permission to access device media');
        return [];
      }

      // Get all media albums
      final albums = await PhotoManager.getAssetPathList(type: RequestType.common);
      if (albums.isEmpty) {
        debugPrint('No media albums found');
        return [];
      }

      final allMedia = <PhotoItem>[];
      
      for (final album in albums) {
        try {
          // Get media from each album
          final media = await album.getAssetListRange(start: 0, end: 1000);
          
          for (final item in media) {
            final file = await item.file;
            if (file != null) {
              final stat = await file.stat();
              final isVideo = item.type == AssetType.video;
              
              // Get thumbnail
              String thumbnailUrl = '';
              try {
                final thumbnail = await item.thumbnailData;
                if (thumbnail != null) {
                  // For now, we'll use a placeholder since PhotoItem expects a URL
                  // In a real app, you might want to save thumbnails locally
                  thumbnailUrl = 'placeholder_thumbnail';
                }
              } catch (e) {
                debugPrint('Error getting thumbnail for media ${item.title}: $e');
              }
              
              final photoItem = PhotoItem(
                id: item.id,
                name: item.title ?? 'Unknown Media',
                url: file.path,
                thumbnailUrl: thumbnailUrl,
                size: stat.size / (1024 * 1024), // Convert to MB
                width: item.width,
                height: item.height,
                mediaType: isVideo ? 'VIDEO' : 'PHOTO',
                createdAt: item.createDateTime,
                fileSize: stat.size,
                filename: item.title ?? 'Unknown Media',
                isVideo: isVideo,
              );
              
              allMedia.add(photoItem);
            }
          }
        } catch (e) {
          debugPrint('Error accessing album ${album.name}: $e');
        }
      }

      debugPrint('Found ${allMedia.length} device media items');
      return allMedia;
    } catch (e) {
      debugPrint('Error getting device media: $e');
      return [];
    }
  }
}
