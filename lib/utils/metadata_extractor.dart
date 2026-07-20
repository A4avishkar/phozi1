import 'package:flutter/foundation.dart';
import 'dart:io';
import 'package:exif/exif.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as path;

class MetadataExtractor {
  /// Extract comprehensive metadata from a photo or video file
  static Future<Map<String, dynamic>> extractMetadata(File file) async {
    try {
      final Map<String, dynamic> metadata = {};
      final String extension = path.extension(file.path).toLowerCase();
      
      // Extract basic file information
      metadata['fileName'] = path.basename(file.path);
      metadata['fileSize'] = await file.length();
      metadata['filePath'] = file.path;
      metadata['extension'] = extension;
      
      // Check if it's an image file that can have EXIF data
      if (_isImageFile(extension)) {
        await _extractImageMetadata(file, metadata);
      } else if (_isVideoFile(extension)) {
        await _extractVideoMetadata(file, metadata);
      }
      
      // Extract file creation and modification times
      await _extractFileTimes(file, metadata);
      
      return metadata;
    } catch (e) {
      debugPrint('Error extracting metadata: $e');
      return {};
    }
  }
  
  /// Extract EXIF metadata from image files
  static Future<void> _extractImageMetadata(File file, Map<String, dynamic> metadata) async {
    try {
      // Read EXIF data
      final bytes = await file.readAsBytes();
      final exifData = await readExifFromBytes(bytes);
      
      if (exifData.isNotEmpty) {
        // Extract camera information
        metadata['cameraInfo'] = _extractCameraInfo(exifData);
        
        // Extract GPS coordinates
        metadata['location'] = _extractGPSInfo(exifData);
        
        // Extract date and time information
        metadata['creationTime'] = _extractDateTimeInfo(exifData);
        
        // Extract technical details
        metadata['technicalDetails'] = _extractTechnicalDetails(exifData);
        
        // Extract image dimensions
        await _extractImageDimensions(file, metadata);
      }
      
      // If no EXIF data, try to get basic image info
      if (metadata['cameraInfo'] == null) {
        await _extractBasicImageInfo(file, metadata);
      }
    } catch (e) {
      debugPrint('Error extracting image metadata: $e');
    }
  }
  
  /// Extract basic metadata from video files
  static Future<void> _extractVideoMetadata(File file, Map<String, dynamic> metadata) async {
    try {
      // For videos, we can extract basic file information
      // Note: Most video files don't contain extensive metadata like photos
      metadata['mediaType'] = 'VIDEO';
      
      // Try to extract basic video info if possible
      // This would require additional video processing libraries
    } catch (e) {
      debugPrint('Error extracting video metadata: $e');
    }
  }
  
  /// Extract camera information from EXIF data
  static Map<String, dynamic>? _extractCameraInfo(Map<String, IfdTag> exifData) {
    try {
      final Map<String, dynamic> cameraInfo = {};
      
      // Camera make and model
      if (exifData.containsKey('Image Make')) {
        cameraInfo['make'] = exifData['Image Make']?.printable ?? '';
      }
      if (exifData.containsKey('Image Model')) {
        cameraInfo['model'] = exifData['Image Model']?.printable ?? '';
      }
      if (exifData.containsKey('EXIF ExposureTime')) {
        cameraInfo['exposureTime'] = exifData['EXIF ExposureTime']?.printable ?? '';
      }
      if (exifData.containsKey('EXIF FNumber')) {
        cameraInfo['fNumber'] = exifData['EXIF FNumber']?.printable ?? '';
      }
      if (exifData.containsKey('EXIF ISOSpeedRatings')) {
        cameraInfo['iso'] = exifData['EXIF ISOSpeedRatings']?.printable ?? '';
      }
      if (exifData.containsKey('EXIF FocalLength')) {
        cameraInfo['focalLength'] = exifData['EXIF FocalLength']?.printable ?? '';
      }
      if (exifData.containsKey('EXIF Flash')) {
        cameraInfo['flash'] = exifData['EXIF Flash']?.printable ?? '';
      }
      if (exifData.containsKey('EXIF LensModel')) {
        cameraInfo['lensModel'] = exifData['EXIF LensModel']?.printable ?? '';
      }
      if (exifData.containsKey('EXIF LensMake')) {
        cameraInfo['lensMake'] = exifData['EXIF LensMake']?.printable ?? '';
      }
      
      return cameraInfo.isNotEmpty ? cameraInfo : null;
    } catch (e) {
      debugPrint('Error extracting camera info: $e');
      return null;
    }
  }
  
  /// Extract GPS coordinates from EXIF data
  static Map<String, dynamic>? _extractGPSInfo(Map<String, IfdTag> exifData) {
    try {
      final Map<String, dynamic> gpsInfo = {};
      
      final lat = exifData['GPS GPSLatitude'];
      final latRef = exifData['GPS GPSLatitudeRef']?.printable;
      final lon = exifData['GPS GPSLongitude'];
      final lonRef = exifData['GPS GPSLongitudeRef']?.printable;
      if (lat != null && latRef != null && lon != null && lonRef != null) {
        final latitude = _convertGPSCoordinate(lat, latRef);
        final longitude = _convertGPSCoordinate(lon, lonRef);
        if (latitude != null && longitude != null) {
          gpsInfo['latitude'] = latitude;
          gpsInfo['longitude'] = longitude;
          gpsInfo['latitudeRef'] = latRef;
          gpsInfo['longitudeRef'] = lonRef;
          final alt = exifData['GPS GPSAltitude'];
          final altRef = exifData['GPS GPSAltitudeRef']?.printable ?? '0';
          if (alt != null) {
            gpsInfo['altitude'] = _convertGPSAltitude(alt, altRef);
          }
          return gpsInfo;
        }
      }
      
      return null;
    } catch (e) {
      debugPrint('Error extracting GPS info: $e');
      return null;
    }
  }
  
  /// Extract date and time information from EXIF data
  static String? _extractDateTimeInfo(Map<String, IfdTag> exifData) {
    try {
      // Try different date fields in order of preference
      final dateFields = [
        'EXIF DateTimeOriginal',
        'EXIF DateTime',
        'Image DateTime',
        'EXIF SubSecTimeOriginal',
        'EXIF SubSecTime',
      ];
      
      for (final field in dateFields) {
        final dateValue = exifData[field]?.printable;
        if (dateValue != null && dateValue.isNotEmpty) {
          return dateValue;
        }
      }
      
      return null;
    } catch (e) {
      debugPrint('Error extracting date time info: $e');
      return null;
    }
  }
  
  /// Extract technical details from EXIF data
  static Map<String, dynamic>? _extractTechnicalDetails(Map<String, IfdTag> exifData) {
    try {
      final Map<String, dynamic> technical = {};
      
      final width = exifData['EXIF ExifImageWidth']?.printable;
      if (width != null) technical['width'] = width;
      final height = exifData['EXIF ExifImageLength']?.printable;
      if (height != null) technical['height'] = height;
      final colorSpace = exifData['EXIF ColorSpace']?.printable;
      if (colorSpace != null) technical['colorSpace'] = colorSpace;
      final componentsConfig = exifData['EXIF ComponentsConfiguration']?.printable;
      if (componentsConfig != null) technical['componentsConfiguration'] = componentsConfig;
      final compression = exifData['Image Compression']?.printable;
      if (compression != null) technical['compression'] = compression;
      
      return technical.isNotEmpty ? technical : null;
    } catch (e) {
      debugPrint('Error extracting technical details: $e');
      return null;
    }
  }
  
  /// Extract image dimensions using image processing
  static Future<void> _extractImageDimensions(File file, Map<String, dynamic> metadata) async {
    try {
      final bytes = await file.readAsBytes();
      final image = img.decodeImage(bytes);
      
      if (image != null) {
        metadata['width'] = image.width;
        metadata['height'] = image.height;
        metadata['aspectRatio'] = image.width / image.height;
      }
    } catch (e) {
      debugPrint('Error extracting image dimensions: $e');
    }
  }
  
  /// Extract basic image info when EXIF is not available
  static Future<void> _extractBasicImageInfo(File file, Map<String, dynamic> metadata) async {
    try {
      final bytes = await file.readAsBytes();
      final image = img.decodeImage(bytes);
      
      if (image != null) {
        metadata['width'] = image.width;
        metadata['height'] = image.height;
        metadata['aspectRatio'] = image.width / image.height;
        metadata['mediaType'] = 'PHOTO';
      }
    } catch (e) {
      debugPrint('Error extracting basic image info: $e');
    }
  }
  
  /// Extract file creation and modification times
  static Future<void> _extractFileTimes(File file, Map<String, dynamic> metadata) async {
    try {
      final stat = await file.stat();
      metadata['fileCreated'] = stat.changed;
      metadata['fileModified'] = stat.modified;
      metadata['fileAccessed'] = stat.accessed;
    } catch (e) {
      debugPrint('Error extracting file times: $e');
    }
  }
  
  /// Convert GPS coordinate from degrees/minutes/seconds to decimal
  static double? _convertGPSCoordinate(IfdTag coordinate, String ref) {
    try {
      if (coordinate.values.length >= 3) {
        final degrees = coordinate.values.toList()[0].toDouble();
        final minutes = coordinate.values.toList()[1].toDouble();
        final seconds = coordinate.values.toList()[2].toDouble();
        
        double decimal = degrees + (minutes / 60.0) + (seconds / 3600.0);
        
        // Apply reference (N/S for latitude, E/W for longitude)
        if (ref == 'S' || ref == 'W') {
          decimal = -decimal;
        }
        
        return decimal;
      }
      return null;
    } catch (e) {
      debugPrint('Error converting GPS coordinate: $e');
      return null;
    }
  }
  
  /// Convert GPS altitude
  static double? _convertGPSAltitude(IfdTag altitude, String ref) {
    try {
      final alt = altitude.values.toList()[0].toDouble();
      // Apply reference (0 = above sea level, 1 = below sea level)
      return ref == '1' ? -alt : alt;
    } catch (e) {
      debugPrint('Error converting GPS altitude: $e');
      return null;
    }
  }
  
  /// Check if file is an image
  static bool _isImageFile(String extension) {
    return ['.jpg', '.jpeg', '.png', '.gif', '.bmp', '.tiff', '.webp'].contains(extension);
  }
  
  /// Check if file is a video
  static bool _isVideoFile(String extension) {
    return ['.mp4', '.mov', '.avi', '.mkv', '.wmv', '.flv', '.webm'].contains(extension);
  }
  
  /// Create a description from metadata
  static String createDescription(Map<String, dynamic> metadata) {
    final List<String> descriptionParts = [];
    
    // Add camera info
    if (metadata['cameraInfo'] != null) {
      final camera = metadata['cameraInfo'] as Map<String, dynamic>;
      if (camera['make'] != null && camera['model'] != null) {
        descriptionParts.add('${camera['make']} ${camera['model']}');
      }
      if (camera['focalLength'] != null) {
        descriptionParts.add('${camera['focalLength']}mm');
      }
      if (camera['fNumber'] != null) {
        descriptionParts.add('f/${camera['fNumber']}');
      }
      if (camera['exposureTime'] != null) {
        descriptionParts.add('${camera['exposureTime']}s');
      }
      if (camera['iso'] != null) {
        descriptionParts.add('ISO ${camera['iso']}');
      }
    }
    
    // Add location info
    if (metadata['location'] != null) {
      final location = metadata['location'] as Map<String, dynamic>;
      if (location['latitude'] != null && location['longitude'] != null) {
        descriptionParts.add('📍 GPS: ${location['latitude'].toStringAsFixed(6)}, ${location['longitude'].toStringAsFixed(6)}');
      }
    }
    
    // Add dimensions
    if (metadata['width'] != null && metadata['height'] != null) {
      descriptionParts.add('📐 ${metadata['width']} × ${metadata['height']}');
    }
    
    // Add file size
    if (metadata['fileSize'] != null) {
      final sizeInMB = (metadata['fileSize'] / (1024 * 1024)).toStringAsFixed(2);
      descriptionParts.add('💾 $sizeInMB MB');
    }
    
    return descriptionParts.join(' • ');
  }
}
