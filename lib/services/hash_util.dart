import 'package:flutter/foundation.dart';
import 'dart:io';
import 'dart:convert';
import 'package:crypto/crypto.dart' as crypto;

class HashUtil {
  /// Chunk size (128 KB) used for content-based fingerprinting so device and cloud
  /// use the same algorithm and can detect duplicates (same file, different name).
  static const int contentChunkSize = 128 * 1024;

  /// Content-based fingerprint from first and last chunks (same format as cloud).
  /// Same file on device and cloud (different names) will get the same fingerprint.
  static String contentFingerprintFromChunks(
    int sizeBytes,
    List<int> firstChunk,
    List<int> lastChunk,
  ) {
    final firstHash = crypto.sha256.convert(firstChunk).toString();
    final lastHash = crypto.sha256.convert(lastChunk).toString();
    final s = 'content|$sizeBytes|$firstHash|$lastHash';
    return crypto.sha256.convert(utf8.encode(s)).toString();
  }

  /// Content-based fingerprint from a local file (first + last 128 KB).
  /// Use this for device mapping so duplicates match cloud (Photos) content fingerprints.
  static Future<String> contentFingerprintFromFile(File file) async {
    final stat = await file.stat();
    final length = stat.size;
    const chunkSize = contentChunkSize;
    List<int> firstBytes = [];
    List<int> lastBytes = [];
    final raf = await file.open();
    try {
      final toRead = length < chunkSize ? length : chunkSize;
      firstBytes = await raf.read(toRead);
      if (length > chunkSize * 2) {
        await raf.setPosition(length - chunkSize);
        lastBytes = await raf.read(chunkSize);
      } else {
        lastBytes = firstBytes;
      }
    } finally {
      await raf.close();
    }
    return contentFingerprintFromChunks(
      length,
      firstBytes,
      lastBytes.isEmpty ? firstBytes : lastBytes,
    );
  }

  /// Compute full MD5 checksum of file (for cross-platform duplicate detection)
  /// This matches Google Drive's md5Checksum field
  /// Uses streaming to avoid Out of Memory errors on large files
  static Future<String> computeMD5(File file) async {
    try {
      final hash = crypto.md5;
      final stream = file.openRead();
      final digest = await hash.bind(stream).first;
      return digest.toString();
    } catch (e) {
      debugPrint('[ERROR] Failed to compute MD5: $e');
      // Return empty string if MD5 computation fails
      return '';
    }
  }

  /// Compute a fast fingerprint based on size, mtime, and partial content hashes.
  /// This avoids reading the entire file for large files.
  static Future<String> computeFastFingerprint(File file) async {
    try {
      final stat = await file.stat();
      final length = stat.size;
      final modifiedMs = stat.modified.millisecondsSinceEpoch;

      // Read up to first and last 1MB for large files
      final int chunkSize = 1024 * 1024; // 1MB
      List<int> firstBytes = [];
      List<int> lastBytes = [];

      final raf = await file.open();
      try {
        final toRead = length < chunkSize ? length : chunkSize;
        firstBytes = await raf.read(toRead);

        if (length > chunkSize * 2) {
          await raf.setPosition(length - chunkSize);
          lastBytes = await raf.read(chunkSize);
        }
      } finally {
        await raf.close();
      }

      final builder = StringBuffer()
        ..write('len=')
        ..write(length)
        ..write('|mtime=')
        ..write(modifiedMs)
        ..write('|first=')
        ..write(crypto.sha256.convert(firstBytes).toString())
        ..write('|last=')
        ..write(crypto.sha256.convert(lastBytes).toString());

      return crypto.sha256.convert(utf8.encode(builder.toString())).toString();
    } catch (_) {
      // Fallback to full fingerprint if fast path fails
      return computeFullFingerprint(file);
    }
  }

  /// Compute a full SHA-256 fingerprint of the file contents.
  /// Uses streaming to avoid Out of Memory errors on large files.
  static Future<String> computeFullFingerprint(File file) async {
    try {
      final hash = crypto.sha256;
      final stream = file.openRead();
      final digest = await hash.bind(stream).first;
      return digest.toString();
    } catch (e) {
      debugPrint('[ERROR] Failed to compute full SHA-256: $e');
      return '';
    }
  }
}
