import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../models/google_account.dart';
import 'google_api_service.dart';

/// Specialized service for Google Drive API
class GoogleDriveService {
  static final GoogleDriveService _instance = GoogleDriveService._internal();
  factory GoogleDriveService() => _instance;
  GoogleDriveService._internal();

  final GoogleApiService _baseApi = GoogleApiService();
  GoogleApiService getBaseApi() => _baseApi;

  static const List<String> driveScopes = [
    'https://www.googleapis.com/auth/drive',
    'https://www.googleapis.com/auth/drive.readonly',
    'https://www.googleapis.com/auth/drive.file',
    'https://www.googleapis.com/auth/drive.activity.readonly',
  ];

  /// Fetch Google Drive files for a given account
  Future<List<dynamic>> getDriveFiles(
    GoogleAccount account, {
    int? maxPages,
    int pageSize = 200,
  }) async {
    try {
      final token = await _baseApi.getValidToken(account);
      if (token == null) throw Exception('Failed to get valid token');

      final List<Map<String, dynamic>> all = [];
      String? pageToken;
      int pagesFetched = 0;
      final String fields = 'nextPageToken, files(id,name,mimeType,iconLink,thumbnailLink,parents,size,createdTime,modifiedTime,webContentLink,ownedByMe,owners(emailAddress),permissions(emailAddress,role,type),shortcutDetails(targetId,targetMimeType))';

      do {
        final params = {
          'pageSize': pageSize.toString(),
          'fields': fields,
          if (pageToken != null) 'pageToken': pageToken!,
          'q': "trashed = false",
          'includeItemsFromAllDrives': 'true',
          'supportsAllDrives': 'true',
        };
        final uri = Uri.https('www.googleapis.com', '/drive/v3/files', params);
        final resp = await http.get(uri, headers: {'Authorization': 'Bearer $token'});
        if (resp.statusCode != 200) break;
        
        final body = json.decode(resp.body) as Map<String, dynamic>;
        all.addAll(List<Map<String, dynamic>>.from(body['files'] ?? []));
        pageToken = body['nextPageToken'] as String?;
        pagesFetched++;
        if (maxPages != null && pagesFetched >= maxPages) break;
      } while (pageToken != null && pageToken!.isNotEmpty);

      return all;
    } catch (e) {
      debugPrint('[DRIVE_API] Exception: $e');
      rethrow;
    }
  }

  /// Drive Activity API: Query recent activity for a file
  Future<List<Map<String, dynamic>>> getDriveFileActivity(GoogleAccount account, String fileId, {int pageSize = 20}) async {
    try {
      final token = await _baseApi.getValidToken(account);
      if (token == null) throw Exception('Failed to get valid token');

      final url = 'https://driveactivity.googleapis.com/v2/activity:query';
      final response = await http.post(
        Uri.parse(url),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'itemName': 'items/$fileId',
          'pageSize': pageSize,
        }),
      );

      if (response.statusCode != 200) return [];

      final data = json.decode(response.body) as Map<String, dynamic>;
      final activities = (data['activities'] as List<dynamic>?) ?? const [];
      final normalized = <Map<String, dynamic>>[];
      
      for (final a in activities) {
        final primaryAction = (a['primaryActionDetail'] ?? {}) as Map<String, dynamic>;
        final actors = (a['actors'] as List<dynamic>?) ?? const [];
        String action = primaryAction.keys.isNotEmpty ? primaryAction.keys.first : 'activity';
        String actor = 'Someone';
        if (actors.isNotEmpty) {
          final user = (actors.first as Map<String, dynamic>)['user'] as Map<String, dynamic>?;
          actor = user?['knownUser']?['personName'] ?? actor;
        }

        normalized.add({
          'actor': actor,
          'action': action,
          'time': a['timestamp'] ?? a['timeRange']?['endTime'],
        });
      }
      return normalized;
    } catch (e) {
      return [];
    }
  }

  Future<Map<String, dynamic>> getDriveStorageQuota(GoogleAccount account) async {
    final response = await _baseApi.makeApiCall(
      'https://www.googleapis.com/drive/v3/about?fields=storageQuota',
      account,
      {'Authorization': 'Bearer ${account.accessToken}'},
    );
    if (response.statusCode == 200) {
      return (json.decode(response.body) as Map<String, dynamic>)['storageQuota'] ?? {};
    }
    throw Exception('Failed to fetch storage quota');
  }

  Future<List<Map<String, dynamic>>> listChildren(GoogleAccount account, String? folderId, {bool supportsAllDrives = true}) async {
    final token = await _baseApi.getValidToken(account);
    if (token == null) throw Exception('No valid token');
    final q = folderId == null ? "( 'root' in parents or parents = null )" : "'$folderId' in parents";
    final url = Uri.parse('https://www.googleapis.com/drive/v3/files?q=${Uri.encodeQueryComponent(q)}&fields=files(id,name,mimeType,parents)&supportsAllDrives=$supportsAllDrives&includeItemsFromAllDrives=$supportsAllDrives');
    final res = await http.get(url, headers: {'Authorization': 'Bearer $token'});
    if (res.statusCode == 200) {
      final data = json.decode(res.body) as Map<String, dynamic>;
      return List<Map<String, dynamic>>.from(data['files'] ?? []);
    }
    return [];
  }

  Future<bool> moveItemWithinAccount(GoogleAccount account, String fileId, {String? addParentId, String? removeParentId, bool supportsAllDrives = true}) async {
    final token = await _baseApi.getValidToken(account);
    if (token == null) return false;
    final url = Uri.parse('https://www.googleapis.com/drive/v3/files/$fileId?addParents=${Uri.encodeComponent(addParentId ?? '')}&removeParents=${Uri.encodeComponent(removeParentId ?? '')}&supportsAllDrives=$supportsAllDrives');
    final res = await http.patch(url, headers: {'Authorization': 'Bearer $token'});
    return res.statusCode == 200;
  }

  Future<bool> createDriveFolder(GoogleAccount account, String name, {String? parentId}) async {
    final id = await createDriveFolderWithId(account, name, parentId: parentId);
    return id != null;
  }

  Future<String?> createDriveFolderWithId(GoogleAccount account, String name, {String? parentId}) async {
    final token = await _baseApi.getValidToken(account);
    if (token == null) return null;
    final response = await http.post(
      Uri.parse('https://www.googleapis.com/drive/v3/files'),
      headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: json.encode({
        'name': name,
        'mimeType': 'application/vnd.google-apps.folder',
        if (parentId != null) 'parents': [parentId],
      }),
    );
    if (response.statusCode == 200 || response.statusCode == 201) {
      final data = json.decode(response.body);
      return data['id'];
    }
    return null;
  }

  Future<String?> uploadDriveFile(GoogleAccount account, File file, {String? parentId, String? mimeType}) async {
    final token = await _baseApi.getValidToken(account);
    if (token == null) return null;

    final bytes = await file.readAsBytes();
    final fileName = file.path.split(Platform.pathSeparator).last;
    final resolvedMime = mimeType ?? _inferMimeType(fileName);
    final boundary = '----phoziBoundary${DateTime.now().millisecondsSinceEpoch}';

    final List<int> bodyBytes = [];
    void write(String s) => bodyBytes.addAll(utf8.encode(s));

    write('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n');
    write(json.encode({'name': fileName, if (parentId != null) 'parents': [parentId]}));
    write('\r\n--$boundary\r\nContent-Type: $resolvedMime\r\n\r\n');
    bodyBytes.addAll(bytes);
    write('\r\n--$boundary--\r\n');

    final response = await http.post(
      Uri.parse('https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart'),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'multipart/related; boundary=$boundary',
      },
      body: bodyBytes,
    );
    if (response.statusCode == 200 || response.statusCode == 201) {
      final data = json.decode(response.body);
      return data['id'];
    }
    return null;
  }

  /// Check if a file with the same name exists in a specific folder.
  /// Returns the file ID if found, otherwise null.
  Future<String?> findFileInFolder(GoogleAccount account, String fileName, {String? parentId}) async {
    try {
      final token = await _baseApi.getValidToken(account);
      if (token == null) return null;

      String query = "name = '${fileName.replaceAll("'", "\\'")}' and trashed = false";
      if (parentId != null) {
        query += " and '$parentId' in parents";
      }

      final params = {
        'q': query,
        'fields': 'files(id, name, size, md5Checksum)',
        'pageSize': '1',
      };

      final uri = Uri.https('www.googleapis.com', '/drive/v3/files', params);
      final response = await http.get(uri, headers: {'Authorization': 'Bearer $token'});

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final files = data['files'] as List;
        if (files.isNotEmpty) {
          return files[0]['id'];
        }
      }
      return null;
    } catch (e) {
      debugPrint('[DRIVE_API] findFileInFolder error: $e');
      return null;
    }
  }

  String _inferMimeType(String fileName) {

    final lower = fileName.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.mp4')) return 'video/mp4';
    if (lower.endsWith('.pdf')) return 'application/pdf';
    return 'application/octet-stream';
  }

  Future<List<int>> downloadDriveFile(GoogleAccount account, String fileId) async {
    final token = await _baseApi.getValidToken(account);
    if (token == null) return [];
    final res = await http.get(
      Uri.parse('https://www.googleapis.com/drive/v3/files/$fileId?alt=media'),
      headers: {'Authorization': 'Bearer $token'},
    );
    return res.statusCode == 200 ? res.bodyBytes : [];
  }

  Future<void> deleteDriveFile(GoogleAccount account, String fileId) async {
    final token = await _baseApi.getValidToken(account);
    if (token == null) return;
    await http.delete(
      Uri.parse('https://www.googleapis.com/drive/v3/files/$fileId'),
      headers: {'Authorization': 'Bearer $token'},
    );
  }

  Future<bool> shareWithUser(GoogleAccount account, String fileId, String email, {String role = 'reader'}) async {
    try {
      final token = await _baseApi.getValidToken(account);
      if (token == null) return false;
      
      final response = await http.post(
        Uri.parse('https://www.googleapis.com/drive/v3/files/$fileId/permissions'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          'role': role,
          'type': 'user',
          'emailAddress': email,
        }),
      );
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (e) {
      debugPrint('[DRIVE_API] Share error: $e');
      return false;
    }
  }

  Future<String?> copyDriveFileWithinAccount(GoogleAccount account, String fileId, {String? parentId}) async {
    try {
      final token = await _baseApi.getValidToken(account);
      if (token == null) return null;

      final response = await http.post(
        Uri.parse('https://www.googleapis.com/drive/v3/files/$fileId/copy'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: json.encode({
          if (parentId != null) 'parents': [parentId],
        }),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return data['id'];
      }
      return null;
    } catch (e) {
      debugPrint('[DRIVE_API] Copy error: $e');
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> listPermissions(GoogleAccount account, String fileId) async {
    try {
      final token = await _baseApi.getValidToken(account);
      if (token == null) return [];

      final response = await http.get(
        Uri.parse('https://www.googleapis.com/drive/v3/files/$fileId/permissions?fields=permissions(id,emailAddress,role,type)'),
        headers: {'Authorization': 'Bearer $token'},
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return List<Map<String, dynamic>>.from(data['permissions'] ?? []);
      }
      return [];
    } catch (e) {
      debugPrint('[DRIVE_API] List permissions error: $e');
      return [];
    }
  }

  Future<bool> deletePermission(GoogleAccount account, String fileId, String permissionId) async {
    try {
      final token = await _baseApi.getValidToken(account);
      if (token == null) return false;

      final response = await http.delete(
        Uri.parse('https://www.googleapis.com/drive/v3/files/$fileId/permissions/$permissionId'),
        headers: {'Authorization': 'Bearer $token'},
      );
      return response.statusCode == 204 || response.statusCode == 200;
    } catch (e) {
      debugPrint('[DRIVE_API] Delete permission error: $e');
      return false;
    }
  }
}
