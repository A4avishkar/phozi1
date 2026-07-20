import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'services/google_oauth2_account_manager.dart';
import 'services/auth_service.dart';
import 'services/google_api_service.dart';
import 'services/google_drive_service.dart';
import 'drive_screen.dart';

class DuplicateDriveGroup {
  final String hash;
  final List<DriveFile> files;
  final int duplicateCount;
  DuplicateDriveGroup({required this.hash, required this.files}) : duplicateCount = files.length;
  List<String> get accountEmails => files.map((f) => f.accountEmail).toSet().toList();
}

class DriveManager {
  static final List<DriveFile> _allFiles = [];
  static final Map<String, List<DriveFile>> _filesByAccount = {};
  static final Map<String, DuplicateDriveGroup> _duplicateGroups = {};
  
  static List<DriveFile> get allFiles => _allFiles;
  static Map<String, List<DriveFile>> get filesByAccount => _filesByAccount;
  static List<DuplicateDriveGroup> get duplicateGroups => _duplicateGroups.values.toList();
  
  // Fetch files from all accounts
  static Future<List<DriveFile>> getAllFilesFromAllAccounts() async {
    final allFiles = <DriveFile>[];
    
    debugPrint('📁 Fetching files from all accounts...');
    
    final accounts = AuthService().getAllAccounts();
    for (var account in accounts) {
      try {
        final files = await _fetchFilesFromAccount(account);
        allFiles.addAll(files);
        _filesByAccount[account] = files;
        debugPrint('📁 Fetched ${files.length} files from $account');
      } catch (e) {
        debugPrint('❌ Error fetching files from $account: $e');
      }
    }
    
    _allFiles.clear();
    _allFiles.addAll(allFiles);
    
    debugPrint('📁 Total files fetched: ${_allFiles.length}');
    return _allFiles;
  }
  
  // Fetch files from specific accounts
  static Future<List<DriveFile>> getFilesFromSpecificAccounts(List<String> accountEmails) async {
    final files = <DriveFile>[];
    
    for (var email in accountEmails) {
      if (_filesByAccount.containsKey(email)) {
        files.addAll(_filesByAccount[email]!);
      } else {
        try {
          final accountFiles = await _fetchFilesFromAccount(email);
          _filesByAccount[email] = accountFiles;
          files.addAll(accountFiles);
        } catch (e) {
          debugPrint('❌ Error fetching files from $email: $e');
        }
      }
    }
    
    return files;
  }
  
  // Fetch files from a specific account
  static Future<List<DriveFile>> _fetchFilesFromAccount(String accountEmail) async {
    try {
      // Get the Google account object
      final accountManager = GoogleOAuth2AccountManager();
      final account = accountManager.accounts.firstWhere(
        (acc) => acc.email == accountEmail,
        orElse: () => throw Exception('Account not found: $accountEmail'),
      );
      
      // Use GoogleDriveService to fetch drive files
      final googleApiService = GoogleDriveService();
      final driveItems = await googleApiService.getDriveFiles(account);
      
      // Convert to DriveFile objects
      final files = driveItems.map((item) => DriveFile.fromJson(item, accountEmail)).toList();
      
      debugPrint('📁 Fetched ${files.length} files from $accountEmail');
      return files;
    } catch (e) {
      debugPrint('❌ Error fetching files from $accountEmail: $e');
      return [];
    }
  }
  
  // Detect duplicates across all accounts
  static Future<List<DuplicateDriveGroup>> detectDuplicates() async {
    debugPrint('🔍 Detecting duplicates...');
    
    final duplicateMap = <String, List<DriveFile>>{};
    
    for (var file in _allFiles) {
      final hash = file.hash;
      if (duplicateMap.containsKey(hash)) {
        duplicateMap[hash]!.add(file);
      } else {
        duplicateMap[hash] = [file];
      }
    }
    
    _duplicateGroups.clear();
    
    for (var entry in duplicateMap.entries) {
      if (entry.value.length > 1) {
        _duplicateGroups[entry.key] = DuplicateDriveGroup(
          hash: entry.key,
          files: entry.value,
        );
      }
    }
    
    debugPrint('🔍 Found ${_duplicateGroups.length} duplicate groups');
    return _duplicateGroups.values.toList();
  }
  
  // Upload file to specific account
  static Future<bool> uploadFile(File file, {String? targetAccount}) async {
    try {
      // This is a placeholder implementation
      // In a real app, you would use the Google Drive API
      debugPrint('📤 Uploading ${file.path} to ${targetAccount ?? 'default account'}');
      return true;
    } catch (e) {
      debugPrint('❌ Upload failed: $e');
      return false;
    }
  }
  
  // Download file
  static Future<bool> downloadFile(DriveFile file, String downloadPath) async {
    try {
      // This is a placeholder implementation
      // In a real app, you would use the Google Drive API
      debugPrint('📥 Downloading ${file.name} to $downloadPath');
      return true;
    } catch (e) {
      debugPrint('❌ Download failed: $e');
      return false;
    }
  }
  
  // Delete file
  static Future<bool> deleteFile(DriveFile file) async {
    try {
      // This is a placeholder implementation
      // In a real app, you would use the Google Drive API
      debugPrint('🗑️ Deleting ${file.name}');
      return true;
    } catch (e) {
      debugPrint('❌ Delete failed: $e');
      return false;
    }
  }
  
  // Get file metadata
  static Future<Map<String, dynamic>> getFileMetadata(DriveFile file) async {
    try {
      // This is a placeholder implementation
      // In a real app, you would use the Google Drive API
      return {
        'id': file.id,
        'name': file.name,
        'size': file.size,
        'mimeType': file.mimeType,
        'createdTime': file.createdTime?.toIso8601String(),
        'modifiedTime': file.modifiedTime?.toIso8601String(),
      };
    } catch (e) {
      debugPrint('❌ Failed to get metadata for ${file.name}: $e');
      return {};
    }
  }
}
