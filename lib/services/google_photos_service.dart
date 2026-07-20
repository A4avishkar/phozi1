import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/google_account.dart';
import '../models/photo_item.dart';
import 'google_api_service.dart';

/// Custom exception for Google Photos API errors
class GooglePhotosApiException implements Exception {
  final String title;
  final String message;
  
  GooglePhotosApiException(this.title, this.message);
  
  @override
  String toString() => '$title: $message';
}

/// Specialized service for Google Photos API
class GooglePhotosService {
  static final GooglePhotosService _instance = GooglePhotosService._internal();
  factory GooglePhotosService() => _instance;
  GooglePhotosService._internal();

  final GoogleApiService _baseApi = GoogleApiService();
  GoogleApiService getBaseApi() => _baseApi;

  static Map<String, String> getApiLimitationsInfo() {
    return {
      'title': 'Google Photos API Restrictions',
      'description': 'Due to Google\'s API changes, only photos uploaded by this app are fully accessible.',
      'limitations': 'Existing library photos cannot be deleted or modified by third-party apps.',
      'userGuidance': 'To permanently delete photos, please use the Google Photos website or mobile app.',
    };
  }

  static const List<String> photosScopes = [
    'https://www.googleapis.com/auth/photoslibrary.readonly.appcreateddata',
    'https://www.googleapis.com/auth/photoslibrary.appendonly',
    'https://www.googleapis.com/auth/photoslibrary.edit.appcreateddata',
  ];

  /// Fetch Google Photos uploaded by this app (app-created data only)
  Future<List<dynamic>> getPhotos(GoogleAccount account) async {
    try {
      final response = await _baseApi.makeApiCall(
        'https://photoslibrary.googleapis.com/v1/mediaItems',
        account,
        {'Authorization': 'Bearer ${account.accessToken}'},
      );
      
      debugPrint('[PHOTOS_API] Google Photos API response: ${response.statusCode}');
      
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return data['mediaItems'] ?? [];
      } else if (response.statusCode == 403) {
        final errorData = json.decode(response.body);
        final errorMessage = errorData['error']?['message'] ?? 'Access forbidden due to API restrictions';
        throw GooglePhotosApiException(
          'Google Photos API Restrictions',
          'Due to Google\'s API changes (March 2025), only photos uploaded by this app are accessible. $errorMessage'
        );
      } else {
        final errorData = json.decode(response.body);
        final errorMessage = errorData['error']?['message'] ?? 'Unknown error';
        throw GooglePhotosApiException('API Error ${response.statusCode}', errorMessage);
      }
    } catch (e) {
      if (e is GooglePhotosApiException) rethrow;
      throw GooglePhotosApiException('Network Error', 'Failed to connect: $e');
    }
  }

  /// Google Photos: Upload media with source tracking
  Future<Map<String, dynamic>?> uploadMedia(
    GoogleAccount account,
    List<int> mediaBytes,
    String fileName,
    String mimeType, {
    String? source,
    Map<String, dynamic>? metadata,
  }) async {
    try {
      final token = await _baseApi.getValidToken(account);
      if (token == null) throw Exception('Failed to get valid token');

      // Step 1: Album logic
      String? albumId;
      if (source != null && source.isNotEmpty) {
        albumId = await _getOrCreateSourceAlbum(account, source);
      }

      // Step 2: raw upload
      final uploadResponse = await http.post(
        Uri.parse('https://photoslibrary.googleapis.com/v1/uploads'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/octet-stream',
          'X-Goog-Upload-File-Name': fileName,
          'X-Goog-Upload-Protocol': 'raw',
        },
        body: mediaBytes,
      );

      if (uploadResponse.statusCode != 200) {
        throw Exception('Upload failed: ${uploadResponse.statusCode}');
      }

      final uploadToken = uploadResponse.body;

      // Step 3: batchCreate
      final mediaItem = {
        'simpleMediaItem': {
          'uploadToken': uploadToken,
          'fileName': fileName,
        },
      };

      final Map<String, dynamic> requestBody = {
        'newMediaItems': [mediaItem],
        if (albumId != null) 'albumId': albumId,
      };

      final createResponse = await http.post(
        Uri.parse('https://photoslibrary.googleapis.com/v1/mediaItems:batchCreate'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode(requestBody),
      );

      if (createResponse.statusCode != 200) {
        throw Exception('Media creation failed: ${createResponse.statusCode}');
      }

      final createData = json.decode(createResponse.body);
      final newItem = createData['newMediaItems']?[0]?['mediaItem'];

      if (newItem != null) {
        return {
          'id': newItem['id'],
          'url': newItem['productUrl'],
          'thumbnailUrl': newItem['baseUrl'] + '=w150-h150-c',
        };
      }
      return null;
    } catch (e) {
      debugPrint('[PHOTOS_API] Error uploading media: $e');
      rethrow;
    }
  }

  /// Get app-created photos as PhotoItem objects
  Future<List<PhotoItem>> getUploadedPhotos(GoogleAccount account, {String? source}) async {
    try {
      final token = await _baseApi.getValidToken(account);
      if (token == null) throw Exception('Failed to get valid token');

      String? nextPageToken;
      final List<dynamic> allItems = [];

      do {
        final response = await http.post(
          Uri.parse('https://photoslibrary.googleapis.com/v1/mediaItems:search'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: json.encode({
            'pageSize': 100,
            'filters': {'excludeNonAppCreatedData': true},
            if (nextPageToken != null) 'pageToken': nextPageToken,
          }),
        );

        if (response.statusCode != 200) {
          throw GooglePhotosApiException('API Error ${response.statusCode}', response.body);
        }

        final data = json.decode(response.body);
        allItems.addAll(data['mediaItems'] ?? []);
        nextPageToken = data['nextPageToken'];
      } while (nextPageToken != null && nextPageToken.isNotEmpty);

      final photos = allItems.map<PhotoItem>((item) {
        final meta = item['mediaMetadata'] ?? {};
        final baseUrl = item['baseUrl'] ?? '';
        return PhotoItem(
          id: item['id'] ?? '',
          name: item['filename'] ?? '',
          url: item['productUrl'] ?? '',
          thumbnailUrl: baseUrl.isNotEmpty ? '$baseUrl=w150-h150-c' : '',
          size: 0,
          width: int.tryParse('${meta['width'] ?? '0'}') ?? 0,
          height: int.tryParse('${meta['height'] ?? '0'}') ?? 0,
          mediaType: meta['video'] != null ? 'VIDEO' : 'PHOTO',
          createdAt: DateTime.tryParse(meta['creationTime'] ?? '') ?? DateTime.now(),
          source: source ?? 'Phozi App',
        );
      }).toList();

      return await _filterOutTrashedPhotos(account, photos);
    } catch (e) {
      debugPrint('[PHOTOS_API] Error: $e');
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> createAlbum(GoogleAccount account, String title) async {
    final token = await _baseApi.getValidToken(account);
    if (token == null) return null;

    final response = await http.post(
      Uri.parse('https://photoslibrary.googleapis.com/v1/albums'),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: json.encode({'album': {'title': title}}),
    );

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      return {'id': data['id'], 'title': data['title'], 'url': data['productUrl']};
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> listAlbums(GoogleAccount account) async {
    final token = await _baseApi.getValidToken(account);
    if (token == null) return [];

    final response = await http.get(
      Uri.parse('https://photoslibrary.googleapis.com/v1/albums'),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      return List<Map<String, dynamic>>.from(data['albums'] ?? []).map((album) => {
        'id': album['id'],
        'title': album['title'],
        'url': album['productUrl'],
        'mediaItemsCount': album['mediaItemsCount'] ?? 0,
        'coverPhotoBaseUrl': album['coverPhotoBaseUrl'],
      }).toList();
    }
    return [];
  }

  Future<bool> movePhotosToTrash(GoogleAccount account, List<String> mediaItemIds, String? sourceAlbumId) async {
    if (mediaItemIds.isEmpty) return false;
    
    final albums = await listAlbums(account);
    String? trashAlbumId;
    for (final album in albums) {
      if (album['title'] == 'Phozi Trash') {
        trashAlbumId = album['id'];
        break;
      }
    }

    if (trashAlbumId == null) {
      final newAlbum = await createAlbum(account, 'Phozi Trash');
      trashAlbumId = newAlbum?['id'];
    }

    if (trashAlbumId == null) return false;

    // Add to trash album
    final token = await _baseApi.getValidToken(account);
    await http.post(
      Uri.parse('https://photoslibrary.googleapis.com/v1/albums/$trashAlbumId:batchAddMediaItems'),
      headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: json.encode({'mediaItemIds': mediaItemIds}),
    );

    if (sourceAlbumId != null) {
      await http.post(
        Uri.parse('https://photoslibrary.googleapis.com/v1/albums/$sourceAlbumId:batchRemoveMediaItems'),
        headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
        body: json.encode({'mediaItemIds': mediaItemIds}),
      );
    }
    return true;
  }

  Future<List<PhotoItem>> getPhotosInAlbum(GoogleAccount account, String albumId) async {
    final token = await _baseApi.getValidToken(account);
    if (token == null) return [];

    final response = await http.get(
      Uri.parse('https://photoslibrary.googleapis.com/v1/albums/$albumId/mediaItems'),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      return List<dynamic>.from(data['mediaItems'] ?? []).map((item) {
        return PhotoItem(
          id: item['id'] ?? '',
          name: item['filename'] ?? '',
          url: item['productUrl'] ?? '',
          thumbnailUrl: '${item['baseUrl']}=w150-h150-c',
          size: 0,
          width: item['mediaMetadata']?['width'] ?? 0,
          height: item['mediaMetadata']?['height'] ?? 0,
          mediaType: item['mediaMetadata']?['mimeType']?.contains('video') == true ? 'video' : 'image',
          createdAt: DateTime.tryParse(item['mediaMetadata']?['creationTime'] ?? '') ?? DateTime.now(),
        );
      }).toList();
    }
    return [];
  }

  // --- Private Helpers ---

  Future<List<PhotoItem>> _filterOutTrashedPhotos(GoogleAccount account, List<PhotoItem> photos) async {
    final albums = await listAlbums(account);
    String? trashId;
    for (final a in albums) if (a['title'] == 'Phozi Trash') trashId = a['id'];
    
    if (trashId == null) return photos;
    
    final trashed = await getPhotosInAlbum(account, trashId);
    final trashedIds = trashed.map((p) => p.id).toSet();
    return photos.where((p) => !trashedIds.contains(p.id)).toList();
  }

  Future<String?> _getOrCreateSourceAlbum(GoogleAccount account, String source) async {
    final name = _getAlbumNameForSource(source);
    final albums = await listAlbums(account);
    for (final a in albums) if (a['title'] == name) return a['id'];
    final created = await createAlbum(account, name);
    return created?['id'];
  }

  String _getAlbumNameForSource(String source) {
    final s = source.toLowerCase();
    if (s.contains('camera') || s.contains('dcim')) return 'Camera';
    if (s.contains('screenshot')) return 'Screenshots';
    if (s.contains('download')) return 'Downloads';
    if (s.contains('video') || s.contains('movies')) return 'Videos';
    return 'Other';
  }
}
