import 'package:flutter/foundation.dart';
import 'dart:io';
import 'package:flutter/services.dart';

/// Manager for native Android foreground service
/// Provides platform channel communication with DeviceMappingService
class ForegroundServiceManager {
  static const MethodChannel _channel = MethodChannel('com.phozi.app/foreground_service');
  
  /// Start the foreground service
  static Future<bool> startService({int totalFiles = 0}) async {
    if (!Platform.isAndroid) return false;
    
    try {
      final bool result = await _channel.invokeMethod('startService', {
        'totalFiles': totalFiles,
      });
      debugPrint('[FOREGROUND_SERVICE] Started: $result');
      return result;
    } catch (e) {
      debugPrint('[FOREGROUND_SERVICE] Failed to start: $e');
      return false;
    }
  }
  
  /// Update progress in the foreground service notification
  static Future<void> updateProgress({
    required int current,
    required int total,
  }) async {
    if (!Platform.isAndroid) return;
    
    try {
      await _channel.invokeMethod('updateProgress', {
        'current': current,
        'total': total,
      });
    } catch (e) {
      debugPrint('[FOREGROUND_SERVICE] Failed to update progress: $e');
    }
  }
  
  /// Stop the foreground service
  static Future<void> stopService() async {
    if (!Platform.isAndroid) return;
    
    try {
      await _channel.invokeMethod('stopService');
      debugPrint('[FOREGROUND_SERVICE] Stopped');
    } catch (e) {
      debugPrint('[FOREGROUND_SERVICE] Failed to stop: $e');
    }
  }
  
  /// Check if service is running
  static Future<bool> isServiceRunning() async {
    if (!Platform.isAndroid) return false;
    
    try {
      final bool result = await _channel.invokeMethod('isServiceRunning');
      return result;
    } catch (e) {
      debugPrint('[FOREGROUND_SERVICE] Failed to check status: $e');
      return false;
    }
  }
}
