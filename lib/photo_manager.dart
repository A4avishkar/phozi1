import 'package:flutter/foundation.dart';
import 'dart:io';
import 'models/photo_item.dart';
import 'services/google_oauth2_account_manager.dart';
import 'services/google_photos_service.dart';

class PhotoManager {
  static Future<List<PhotoItem>> getPhotos() async {
    try {
      final accountManager = GoogleOAuth2AccountManager();
      final accounts = accountManager.accounts;
      
      if (accounts.isEmpty) {
        debugPrint('📸 No Google accounts available for photo fetching');
        return [];
      }
      
      final allPhotos = <PhotoItem>[];
      
      for (final account in accounts) {
        try {
          final googleApiService = GooglePhotosService();
          final photos = await googleApiService.getPhotos(account);
          
          // Convert Google Photos API response to PhotoItem objects
          for (final photo in photos) {
            final creationTime = photo['mediaMetadata']?['creationTime'] != null 
              ? DateTime.parse(photo['mediaMetadata']['creationTime']) 
              : DateTime.now();
            final fileSize = photo['mediaMetadata']?['size'] != null 
              ? int.tryParse(photo['mediaMetadata']['size'].toString()) 
              : null;
            final sizeInMB = fileSize != null ? fileSize / (1024 * 1024) : 0.0;
            
            final photoItem = PhotoItem(
              id: photo['id'] ?? '',
              url: photo['baseUrl'] ?? '',
              name: photo['filename'] ?? 'Unknown',
              size: sizeInMB,
              width: photo['mediaMetadata']?['width'] ?? 0,
              height: photo['mediaMetadata']?['height'] ?? 0,
              mediaType: photo['mimeType']?.toString().startsWith('video/') == true ? 'VIDEO' : 'PHOTO',
              createdAt: creationTime,
              thumbnailUrl: photo['baseUrl'] ?? '',
              isVideo: photo['mimeType']?.toString().startsWith('video/') == true,
              fileSize: fileSize,
              filename: photo['filename'] ?? 'Unknown',
              accountEmail: account.email,
              sizeInMB: sizeInMB,
              date: creationTime,
            );
            allPhotos.add(photoItem);
          }
          
          debugPrint('📸 Fetched ${photos.length} photos from ${account.email}');
        } catch (e) {
          debugPrint('❌ Error fetching photos from ${account.email}: $e');
        }
      }
      
      return allPhotos;
    } catch (e) {
      debugPrint('❌ Error in PhotoManager.getPhotos(): $e');
      return [];
    }
  }

  static Future<List<PhotoItem>> getVideos() async {
    // For now, return all media and filter videos in the calling code
    final allMedia = await getAllMedia();
    return allMedia.where((item) => 
      item.mediaType == 'VIDEO'
    ).toList();
  }

  static Future<List<PhotoItem>> getAllMedia() async {
    // This will fetch both photos and videos
    return await getPhotos();
  }

  // Detect duplicates across all accounts
  static Future<List<DuplicateGroup>> detectDuplicates() async {
    try {
      final allPhotos = await getAllMedia();
      debugPrint('🔍 Detecting duplicates among ${allPhotos.length} photos...');
      
      final duplicateMap = <String, List<PhotoItem>>{};
      
      for (final photo in allPhotos) {
        // Create a hash based on filename, size, and creation time
        final hash = _generatePhotoHash(photo);
        
        if (duplicateMap.containsKey(hash)) {
          duplicateMap[hash]!.add(photo);
        } else {
          duplicateMap[hash] = [photo];
        }
      }
      
      final duplicateGroups = <DuplicateGroup>[];
      
      for (final entry in duplicateMap.entries) {
        if (entry.value.length > 1) {
          final group = DuplicateGroup(
            hash: entry.key,
            photos: entry.value,
            accountEmails: entry.value.map((p) => p.accountEmail).toSet().toList(),
          );
          duplicateGroups.add(group);
        }
      }
      
      debugPrint('🔍 Found ${duplicateGroups.length} duplicate photo groups');
      return duplicateGroups;
    } catch (e) {
      debugPrint('❌ Error detecting photo duplicates: $e');
      return [];
    }
  }
  
  // Generate hash for duplicate detection
  static String _generatePhotoHash(PhotoItem photo) {
    final data = '${photo.filename.toLowerCase()}_${photo.fileSize ?? 0}_${photo.createdAt.millisecondsSinceEpoch}';
    return data.hashCode.toString();
  }

  // Optional: types referenced elsewhere
  static List<DuplicateGroup> get duplicateGroups => const <DuplicateGroup>[];
}

// Minimal duplicate group used by duplicates_screen
class DuplicateGroup {
  final String hash;
  final List<PhotoItem> photos;
  final List<String> accountEmails;
  const DuplicateGroup({required this.hash, required this.photos, this.accountEmails = const []});
}
