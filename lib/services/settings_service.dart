import 'package:shared_preferences/shared_preferences.dart';

class SettingsService {
  static final SettingsService _instance = SettingsService._internal();
  factory SettingsService() => _instance;
  SettingsService._internal();

  // Settings Keys
  static const String _askAccountOnUploadKey = 'ask_account_on_upload';
  static const String _defaultUploadAccountKey = 'backup_target_account';
  static const String _autoBackupEnabledKey = 'auto_backup_enabled';
  static const String _uploadQualityKey = 'upload_quality';
  static const String _showUploadProgressKey = 'show_upload_progress';
  static const String _compressImagesKey = 'compress_images';
  static const String _compressVideosKey = 'compress_videos';
  static const String _maxImageSizeKey = 'max_image_size';
  static const String _maxVideoSizeKey = 'max_video_size';
  static const String _dataMappingFrequencyKey = 'data_mapping_frequency';
  static const String _automaticCloudMappingEnabledKey = 'automatic_cloud_mapping_enabled';
  static const String _automaticDeviceMappingEnabledKey = 'automatic_device_mapping_enabled';

  // Upload Account Selection Settings
  Future<bool> getAskAccountOnUpload() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_askAccountOnUploadKey) ?? true; // Default: ask user
  }

  Future<void> setAskAccountOnUpload(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_askAccountOnUploadKey, value);
  }

  Future<String?> getDefaultUploadAccount() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_defaultUploadAccountKey);
  }

  Future<void> setDefaultUploadAccount(String? accountEmail) async {
    final prefs = await SharedPreferences.getInstance();
    if (accountEmail != null) {
      await prefs.setString(_defaultUploadAccountKey, accountEmail);
    } else {
      await prefs.remove(_defaultUploadAccountKey);
    }
  }

  // Auto Backup Settings
  Future<bool> getAutoBackupEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_autoBackupEnabledKey) ?? false;
  }

  Future<void> setAutoBackupEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoBackupEnabledKey, value);
  }

  // Upload Quality Settings
  Future<String> getUploadQuality() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_uploadQualityKey) ?? 'original'; // 'original', 'high', 'medium'
  }

  Future<void> setUploadQuality(String quality) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_uploadQualityKey, quality);
  }

  // Upload Progress Settings
  Future<bool> getShowUploadProgress() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_showUploadProgressKey) ?? true;
  }

  Future<void> setShowUploadProgress(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_showUploadProgressKey, value);
  }

  // Compression Settings
  Future<bool> getCompressImages() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_compressImagesKey) ?? false;
  }

  Future<void> setCompressImages(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_compressImagesKey, value);
  }

  Future<bool> getCompressVideos() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_compressVideosKey) ?? false;
  }

  Future<void> setCompressVideos(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_compressVideosKey, value);
  }

  // File Size Limits
  Future<double> getMaxImageSize() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_maxImageSizeKey) ?? 10.0; // MB
  }

  Future<void> setMaxImageSize(double sizeMB) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_maxImageSizeKey, sizeMB);
  }

  Future<double> getMaxVideoSize() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_maxVideoSizeKey) ?? 100.0; // MB
  }

  Future<void> setMaxVideoSize(double sizeMB) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_maxVideoSizeKey, sizeMB);
  }

  // Get all settings as a map for debugging
  Future<Map<String, dynamic>> getAllSettings() async {
    return {
      'askAccountOnUpload': await getAskAccountOnUpload(),
      'defaultUploadAccount': await getDefaultUploadAccount(),
      'autoBackupEnabled': await getAutoBackupEnabled(),
      'uploadQuality': await getUploadQuality(),
      'showUploadProgress': await getShowUploadProgress(),
      'compressImages': await getCompressImages(),
      'compressVideos': await getCompressVideos(),
      'maxImageSize': await getMaxImageSize(),
      'maxVideoSize': await getMaxVideoSize(),
      'dataMappingFrequency': await getDataMappingFrequency(),
      'automaticCloudMappingEnabled': await getAutomaticCloudMappingEnabled(),
      'automaticDeviceMappingEnabled': await getAutomaticDeviceMappingEnabled(),
    };
  }

  // Data Mapping Frequency Settings
  Future<String> getDataMappingFrequency() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_dataMappingFrequencyKey) ?? 'daily'; // Default: daily
  }

  Future<void> setDataMappingFrequency(String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_dataMappingFrequencyKey, value);
  }

  // Automatic Cloud Mapping Settings
  Future<bool> getAutomaticCloudMappingEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_automaticCloudMappingEnabledKey) ?? false; // Default: false
  }

  Future<void> setAutomaticCloudMappingEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_automaticCloudMappingEnabledKey, value);
  }

  // Automatic Device Mapping Settings
  Future<bool> getAutomaticDeviceMappingEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_automaticDeviceMappingEnabledKey) ?? false; // Default: false
  }

  Future<void> setAutomaticDeviceMappingEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_automaticDeviceMappingEnabledKey, value);
  }

  // Reset all settings to defaults
  Future<void> resetToDefaults() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
  }
}