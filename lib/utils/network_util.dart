import 'dart:typed_data';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Centralized network fetch helpers to avoid duplicated http.get logic.
class NetworkUtil {
  NetworkUtil._();

  /// Fetches URL and returns bytes, or null on failure.
  static Future<Uint8List?> fetchUrlBytes(
    String url, {
    Map<String, String>? headers,
  }) async {
    try {
      final response = await http.get(
        Uri.parse(url),
        headers: headers,
      );
      if (response.statusCode == 200) {
        return response.bodyBytes;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Fetches URL and writes to a temp file. Returns temp file path or null on failure.
  static Future<String?> fetchUrlToTempFile(
    String url, {
    Map<String, String>? headers,
    String suffix = '',
  }) async {
    final bytes = await fetchUrlBytes(url, headers: headers);
    if (bytes == null || bytes.isEmpty) return null;
    try {
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/temp_${DateTime.now().millisecondsSinceEpoch}$suffix');
      await file.writeAsBytes(bytes);
      return file.path;
    } catch (_) {
      return null;
    }
  }
}
