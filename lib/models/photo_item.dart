import 'dart:typed_data';

class PhotoItem {
  // Core fields
  final String id;
  final String url; // Original/download/base URL
  final String name;
  final double size; // Size in MB for mock/demo data
  final int width;
  final int height;
  final String mediaType; // e.g. PHOTO or VIDEO or mime-type
  final DateTime createdAt;

  // Optional metadata
  final String? location;
  final List<String> tags;
  final String? album;
  final String thumbnailUrl; // Non-null to satisfy Image.network usage
  final bool isVideo;
  final int? fileSize;
  final String? source; // Track which app uploaded the photo

  // Additional interoperable fields expected by various widgets/screens
  final String filePath; // Local file path if available, else empty
  final String filename; // Convenience alias for name
  final String accountEmail; // Owning account, empty if N/A
  final String? relativePath;
  final String? albumId;
  final Duration? duration;
  final DateTime? modifiedTime;
  final String? title;

  // Analytics helpers
  final double sizeInMB; // Non-null for analytics/math
  final DateTime date; // Non-null date used in analytics

  PhotoItem({
    required this.id,
    required this.url,
    required this.name,
    required this.size,
    required this.width,
    required this.height,
    required this.mediaType,
    required this.createdAt,
    this.location,
    this.tags = const [],
    this.album,
    String? thumbnailUrl,
    this.isVideo = false,
    String? filePath,
    this.fileSize,
    String? filename,
    String? accountEmail,
    this.relativePath,
    this.albumId,
    this.duration,
    this.modifiedTime,
    String? title,
    double? sizeInMB,
    DateTime? date,
    this.source,
  })  : thumbnailUrl = thumbnailUrl ?? '',
        filePath = filePath ?? '',
        filename = filename ?? name,
        accountEmail = accountEmail ?? '',
        title = title ?? name,
        sizeInMB = sizeInMB ?? (size),
        date = date ?? createdAt;

  // Factory for Google Drive-like JSON
  factory PhotoItem.fromJson(Map<String, dynamic> json, String accountEmail) {
    final created = DateTime.tryParse(json['createdTime'] ?? '') ?? DateTime.now();
    final inferredSizeBytes = json['size'] != null
        ? double.tryParse(json['size'].toString()) ?? 0
        : 0;
    final isVideo = json['mimeType']?.toString().contains('video') == true;

    return PhotoItem(
      id: json['id']?.toString() ?? '',
      url: json['webContentLink'] ?? json['webViewLink'] ?? '',
      name: json['name']?.toString() ?? 'Unknown',
      size: inferredSizeBytes / (1024 * 1024),
      width: json['imageMediaMetadata']?['width'] ?? 0,
      height: json['imageMediaMetadata']?['height'] ?? 0,
      mediaType: isVideo ? 'VIDEO' : 'PHOTO',
      createdAt: created,
      thumbnailUrl: (json['thumbnailLink'] ?? '').toString(),
      isVideo: isVideo,
      fileSize: int.tryParse(json['size']?.toString() ?? ''),
      accountEmail: accountEmail,
      sizeInMB: (inferredSizeBytes) / (1024 * 1024),
      date: created,
      source: json['source'],
    );
  }

  // Interop getters expected by other files
  DateTime get creationTime => createdAt;
  String get baseUrl => url;

  // Some widgets expect a thumbnail future; return null by default
  Future<Uint8List?> get thumbnailData async => null;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'url': url,
      'name': name,
      'size': size,
      'width': width,
      'height': height,
      'mediaType': mediaType,
      'createdAt': createdAt.toIso8601String(),
      'location': location,
      'tags': tags,
      'album': album,
      'thumbnailUrl': thumbnailUrl,
      'isVideo': isVideo,
      'filePath': filePath,
      'fileSize': fileSize,
      'filename': filename,
      'accountEmail': accountEmail,
      'relativePath': relativePath,
      'albumId': albumId,
      'duration': duration?.inMilliseconds,
      'modifiedTime': modifiedTime?.toIso8601String(),
      'title': title,
      'sizeInMB': sizeInMB,
      'date': date.toIso8601String(),
      'source': source,
    };
  }
}
