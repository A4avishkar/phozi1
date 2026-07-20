import 'dart:io';
import 'package:permission_handler/permission_handler.dart';

class PermissionService {
  static Future<bool> requestPhotoPermission() async {
    if (Platform.isIOS) {
      var status = await Permission.photos.status;
      if (status.isDenied) {
        status = await Permission.photos.request();
      }
      return status.isGranted;
    } else {
      // Android
      var status = await Permission.storage.status;
      if (status.isDenied) {
        status = await Permission.storage.request();
      }
      if (status.isGranted) {
        return true;
      }
      // For Android 11+ (API 30+), MANAGE_EXTERNAL_STORAGE may be needed
      var manageStatus = await Permission.manageExternalStorage.status;
      if (manageStatus.isDenied) {
        manageStatus = await Permission.manageExternalStorage.request();
      }
      return manageStatus.isGranted || status.isGranted;
    }
  }

  static Future<bool> requestNotificationPermission() async {
    final status = await Permission.notification.status;
    if (status.isDenied) {
      final result = await Permission.notification.request();
      return result.isGranted;
    }
    return status.isGranted;
  }

  static Future<bool> isBatteryOptimizationIgnored() async {
    if (Platform.isAndroid) {
      return await Permission.ignoreBatteryOptimizations.isGranted;
    }
    return true; 
    }

  static Future<bool> requestIgnoreBatteryOptimization() async {
    if (Platform.isAndroid) {
      final status = await Permission.ignoreBatteryOptimizations.request();
      return status.isGranted;
    }
    return true;
  }

  /// Checks if all critical permissions are granted.
  static Future<bool> hasAllCriticalPermissions() async {
    final photo = await checkPhotoPermission();
    final notify = await Permission.notification.isGranted;
    final battery = await isBatteryOptimizationIgnored();
    return photo && notify && battery;
  }

  static Future<bool> checkPhotoPermission() async {
    if (Platform.isIOS) {
      return await Permission.photos.isGranted;
    } else {
      final s = await Permission.storage.isGranted;
      final m = await Permission.manageExternalStorage.isGranted;
      return s || m;
    }
  }

  /// Background-safe check - only checks status, does not request UI.
  static Future<bool> checkPhotoPermissionOnly() async {
    if (Platform.isIOS) {
      return await Permission.photos.status.isGranted;
    } else {
      // On Android, we check storage or photos (for API 33+) permissions.
      final storageGranted = await Permission.storage.status.isGranted;
      final photosGranted = await Permission.photos.status.isGranted;
      final manageGranted = await Permission.manageExternalStorage.status.isGranted;
      return storageGranted || photosGranted || manageGranted;
    }
  }
}