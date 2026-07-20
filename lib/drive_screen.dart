import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
// You will need to implement or import DriveFile and DriveManager as per your provided logic
// import 'services/drive_manager.dart';
// import 'models/drive_file.dart';

// --- DriveFile model (inline, from user) ---
import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'package:path/path.dart' as path;
import 'services/google_oauth2_account_manager.dart';
import 'services/google_api_service.dart';
import 'services/google_drive_service.dart';
import 'services/folder_upload_service.dart';
import 'models/google_account.dart';
import 'package:photo_view/photo_view.dart';
import 'package:file_picker/file_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'dart:typed_data';
import 'utils/network_util.dart';
import 'widgets/clean_avatar_widget.dart';
import 'widgets/folder_upload_progress_dialog.dart';
import 'shared_by_me_screen.dart';
import 'services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cached_network_image/cached_network_image.dart';

class DriveFile {
  final String id;
  final String name;
  final String mimeType;
  final String? iconLink;
  final String? thumbnailLink;
  final DateTime? createdTime;
  final DateTime? modifiedTime;
  final int size;
  final String accountEmail;
  final List<String>? parents;
  final String? webContentLink;
  final bool isShortcut;
  final String? shortcutTargetId;
  final String? shortcutTargetMimeType;
  final bool shared;
  final List<String>? sharedWithEmails; // Emails of people this file is shared with
  final bool ownedByMe;
  
  DriveFile({
    required this.id,
    required this.name,
    required this.mimeType,
    this.iconLink,
    this.thumbnailLink,
    this.createdTime,
    this.modifiedTime,
    required this.size,
    required this.accountEmail,
    this.parents,
    this.webContentLink,
    this.isShortcut = false,
    this.shortcutTargetId,
    this.shortcutTargetMimeType,
    this.shared = false,
    this.sharedWithEmails,
    this.ownedByMe = false,
  });
  
  factory DriveFile.fromJson(Map<String, dynamic> json, String accountEmail) {
    final rawSize = json['size'];
    final parsedSize = rawSize != null ? (rawSize is int ? rawSize : int.tryParse(rawSize.toString()) ?? 0) : 0;
    
    // Removing verbose debugPrint for every file to prevent terminal flooding

    // Extract owners' emails if provided
    List<String>? ownerEmails;
    try {
      if (json['owners'] is List) {
        ownerEmails = (json['owners'] as List)
            .map<String?>((o) => (o is Map && o['emailAddress'] is String) ? o['emailAddress'] as String : null)
            .whereType<String>()
            .toList();
      }
    } catch (_) {
      ownerEmails = null;
    }

    // Extract sharedWithEmails from permissions - improved parsing
    List<String>? sharedWith;
    try {
      if (json['permissions'] is List) {
        final permissions = json['permissions'] as List;
        sharedWith = permissions
            .where((p) => p is Map && p['emailAddress'] is String && p['emailAddress'] != accountEmail)
            .map<String>((p) => p['emailAddress'] as String)
            .toList();
        
        // Also check for any permission that's not the owner
        if (ownerEmails != null) {
          final nonOwnerPermissions = permissions
              .where((p) => p is Map && p['emailAddress'] is String && !ownerEmails!.contains(p['emailAddress']))
              .map<String>((p) => p['emailAddress'] as String)
              .toList();
          sharedWith = <String>{...sharedWith, ...nonOwnerPermissions}.toList();
        }
      } else if (json['sharedWithEmails'] != null) {
        sharedWith = List<String>.from(json['sharedWithEmails']);
      }
    } catch (_) {
      sharedWith = null;
    }

    // Determine ownership more robustly
    bool ownedByMe = false;
    
    // Primary check: Google Drive's ownedByMe flag
    if (json['ownedByMe'] == true) {
      ownedByMe = true;
    } else if (ownerEmails != null && ownerEmails.contains(accountEmail)) {
      // Secondary check: if current account is in owners list
      ownedByMe = true;
    } else if (json['ownedByMe'] == false) {
      // Explicitly not owned by me
      ownedByMe = false;
    } else if (json['ownedByMe'] == null && ownerEmails != null && ownerEmails.isNotEmpty) {
      // If ownedByMe is null but we have owner emails, check if current account is owner
      ownedByMe = ownerEmails.contains(accountEmail);
    } else {
      // Default to false for shared files when ownership is unclear
      ownedByMe = false;
    }
    
    // Shared flag from API (fast path); fallback to whether any non-owner permission exists
    final bool sharedFlag = (json['shared'] == true) || ((sharedWith?.isNotEmpty) == true);

    // Removing verbose ownership log
    
    return DriveFile(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      mimeType: json['mimeType'] ?? 'application/octet-stream',
      iconLink: json['iconLink'],
      thumbnailLink: json['thumbnailLink'],
      createdTime: json['createdTime'] != null ? DateTime.parse(json['createdTime']) : null,
      modifiedTime: json['modifiedTime'] != null ? DateTime.parse(json['modifiedTime']) : null,
      size: parsedSize,
      accountEmail: accountEmail,
      parents: json['parents'] != null ? List<String>.from(json['parents']) : null,
      webContentLink: json['webContentLink'],
      isShortcut: json['mimeType'] == 'application/vnd.google-apps.shortcut',
      shortcutTargetId: (json['shortcutDetails'] != null) ? json['shortcutDetails']['targetId'] as String? : null,
      shortcutTargetMimeType: (json['shortcutDetails'] != null) ? json['shortcutDetails']['targetMimeType'] as String? : null,
      shared: sharedFlag,
      sharedWithEmails: sharedWith,
      ownedByMe: ownedByMe,
    );
  }
  
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'mimeType': mimeType,
      'iconLink': iconLink,
      'thumbnailLink': thumbnailLink,
      'createdTime': createdTime?.toIso8601String(),
      'modifiedTime': modifiedTime?.toIso8601String(),
      'size': size,
      'accountEmail': accountEmail,
      'parents': parents,
      'webContentLink': webContentLink,
      'isShortcut': isShortcut,
      'shortcutTargetId': shortcutTargetId,
      'shortcutTargetMimeType': shortcutTargetMimeType,
      'shared': shared,
      'sharedWithEmails': sharedWithEmails,
    };
  }
  
  // Generate hash for duplicate detection (by name and size)
  String get hash {
    // Use name and size for duplicate detection
    // Also include mimeType to avoid false positives
    final data = '${name.toLowerCase()}_${size}_$mimeType';
    return sha256.convert(utf8.encode(data)).toString();
  }

  bool get isFolderLike {
    if (mimeType.contains('folder')) return true;
    if (isShortcut && (shortcutTargetMimeType?.contains('folder') ?? false)) return true;
    return false;
  }

  String get effectiveFolderId {
    if (isShortcut && (shortcutTargetMimeType?.contains('folder') ?? false)) {
      return shortcutTargetId ?? id;
    }
    return id;
  }

  // Check if this file is shared with others by the current user
  bool get isSharedByMe {
    // Only files owned by the current user can be shared by them
    if (!ownedByMe) return false;
    // Trust API shared flag primarily
    if (shared) return true;
    // Fallback: Check if there are any shared emails (excluding the owner)
    return (sharedWithEmails != null && sharedWithEmails!.isNotEmpty);
  }

  // Check if this file is shared TO the current user (not owned by them)
  bool get isSharedToMe {
    // Files not owned by the current user but accessible to them
    // If the file appears in your drive but you don't own it, it's shared to you
    return !ownedByMe;
  }
}

class DriveScreen extends StatefulWidget {
  const DriveScreen({super.key});

  @override
  State<DriveScreen> createState() => _DriveScreenState();
}

class _DriveScreenState extends State<DriveScreen> {
  List<DriveFile> _files = [];
  List<DriveFile> _filteredFiles = [];
  String _searchQuery = '';
  bool _loading = true;
  bool _showDuplicates = false;
  String _sortBy = 'date';
  String _sortOrder = 'desc';
  String? _currentFolderId;
  String? _currentFolderName;
  bool _selectionMode = false;
  Set<String> _selectedIds = {};
  bool _actionInProgress = false;
  String? _actionMessage;
  List<GoogleAccount> _accounts = [];
  bool _showSearchBar = false;
  final TextEditingController _searchController = TextEditingController();
  String? _activeTypeFilter; // Single filter selection
  String? _selectedAccountEmail; // Add selected account state
  final Set<String> _selectedAccountEmails = <String>{};
  final ScrollController _scrollController = ScrollController();
  bool _showAccountSection = true;
  final bool _showSharedByMe = false; // Filter to show files shared by current user
  bool _isGridView = true; // View mode toggle
  
  // Pagination
  int _currentPage = 0;
  static const int _pageSize = 50;

  // Selected action from FAB menu
  String? _pendingFabAction; // 'create_folder', 'upload_file', or 'upload_folder'
  
  // Folder upload state
  bool _cancelFolderUpload = false;

  // Remember scroll position per folder (null key for root)
  final Map<String?, double> _scrollOffsetsByFolder = <String?, double>{};
  // Navigation stack of folder ids to restore on back (null for root)
  final List<String?> _folderIdStack = <String?>[];

  // Session-scoped type filter preference (persists while app is in memory)
  static String? _sessionActiveFilter;
  static bool _sessionFiltersInitialized = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    // Initialize session filter: default to 'files' on fresh app launch
    if (!_sessionFiltersInitialized) {
      _sessionActiveFilter = 'files';
      _sessionFiltersInitialized = true;
    }
    _activeTypeFilter = _sessionActiveFilter;
    _restorePreferences().then((_) => _fetchAccountsAndFiles());
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onFabPressed() {
    _showFabOptions();
  }

  void _showFabOptions() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.create_new_folder),
              title: const Text('Create a folder'),
              onTap: () async {
                Navigator.pop(ctx);
                _pendingFabAction = 'create_folder';
                await _showAccountPickerThenProceed();
              },
            ),
            ListTile(
              leading: const Icon(Icons.upload_file),
              title: const Text('Upload a file'),
              onTap: () async {
                Navigator.pop(ctx);
                _pendingFabAction = 'upload_file';
                await _showAccountPickerThenProceed();
              },
            ),
            ListTile(
              leading: const Icon(Icons.folder_open, color: Colors.purple),
              title: const Text('Upload folder'),
              subtitle: const Text('Upload entire folder with subfolders'),
              onTap: () async {
                Navigator.pop(ctx);
                _pendingFabAction = 'upload_folder';
                await _showAccountPickerThenProceed();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAccountPickerThenProceed() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accounts = _accounts;
    if (accounts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No accounts found. Please add an account.')),
      );
      return;
    }
    GoogleAccount? chosen;
    if (accounts.length == 1) {
      chosen = accounts.first;
    } else {
      chosen = await showDialog<GoogleAccount>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Choose an account'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: accounts.length,
              itemBuilder: (context, index) {
                final a = accounts[index];
                return ListTile(
                  leading: SizedBox(
                    width: 36,
                    height: 36,
                    child: CleanAvatar(
                      account: a,
                      radius: 18,
                      showBorder: true,
                      borderColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
                      borderWidth: 1,
                      backgroundColor: isDark ? Colors.white12 : Colors.grey.shade100,
                    ),
                  ),
                  title: Text(a.displayName.isNotEmpty ? a.displayName : a.email.split('@').first),
                  subtitle: Text(a.email),
                  onTap: () => Navigator.pop(ctx, a),
                );
              },
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ],
        ),
      );
    }
    if (chosen == null) return;
    if (_pendingFabAction == 'create_folder') {
      await _handleCreateFolderFlow(chosen);
    } else if (_pendingFabAction == 'upload_file') {
      await _handleUploadFileFlow(chosen);
    } else if (_pendingFabAction == 'upload_folder') {
      await _handleUploadFolderFlow(chosen);
    }
    _pendingFabAction = null;
  }

  Future<void> _handleCreateFolderFlow(GoogleAccount account) async {
    final controller = TextEditingController();
    final folderName = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create folder'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Folder name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Create')),
        ],
      ),
    );
    if (folderName == null || folderName.isEmpty) return;
    setState(() { _actionInProgress = true; _actionMessage = 'Creating folder...'; });
    try {
      final parentId = _currentFolderId; // respect current folder
      final created = await GoogleDriveService().createDriveFolder(account, folderName, parentId: parentId);
      setState(() { _actionInProgress = false; _actionMessage = null; });
      if (created) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Folder "$folderName" created.')));
        await _fetchFiles();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Failed to create folder')));
      }
    } catch (_) {
      setState(() { _actionInProgress = false; _actionMessage = null; });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Failed to create folder')));
    }
  }

  Future<void> _handleUploadFileFlow(GoogleAccount account) async {
    try {
      setState(() { _actionInProgress = true; _actionMessage = 'Picking file...'; });
      final result = await FilePicker.platform.pickFiles(allowMultiple: false);
      if (!mounted) return;
      if (result == null || result.files.isEmpty) {
        setState(() { _actionInProgress = false; _actionMessage = null; });
        return;
      }
      final picked = result.files.single;
      final path = picked.path;
      if (path == null) {
        setState(() { _actionInProgress = false; _actionMessage = null; });
        return;
      }
      final file = File(path);

      setState(() { _actionInProgress = true; _actionMessage = 'Uploading...'; });
      final cloudId = await GoogleDriveService().uploadDriveFile(
        account,
        file,
        parentId: _currentFolderId,
        mimeType: null,
      );
      if (!mounted) return;
      setState(() { _actionInProgress = false; _actionMessage = null; });
      if (cloudId != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Uploaded ${picked.name}')));
        await _fetchFiles();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Upload failed')));
      }
    } catch (_) {
      setState(() { _actionInProgress = false; _actionMessage = null; });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Failed to upload file')));
    }
  }

  Future<void> _handleUploadFolderFlow(GoogleAccount account) async {
    try {
      // Get directory path
      String? selectedDirectory = await FilePicker.platform.getDirectoryPath();
      
      if (selectedDirectory == null) {
        // User canceled the picker
        return;
      }

      debugPrint('[DRIVE_FOLDER_UPLOAD] Selected directory: $selectedDirectory');

      // Show confirmation dialog with folder info
      final shouldProceed = await _showFolderUploadConfirmation(selectedDirectory);
      if (!shouldProceed) return;

      // Start folder upload process
      await _uploadFolderToDrive(selectedDirectory, account);
      
    } catch (e) {
      debugPrint('[DRIVE_FOLDER_UPLOAD] Error selecting folder: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to select folder: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<bool> _showFolderUploadConfirmation(String folderPath) async {
    try {
      // Scan folder to get file count (not just media files, ALL files)
      final directory = Directory(folderPath);
      int fileCount = 0;
      int folderCount = 0;
      int totalSize = 0;

      await for (final entity in directory.list(recursive: true)) {
        if (entity is File) {
          fileCount++;
          try {
            final stat = await entity.stat();
            totalSize += stat.size;
          } catch (_) {}
        } else if (entity is Directory) {
          folderCount++;
        }
      }

      final folderName = path.basename(folderPath);
      final formattedSize = _formatBytes(totalSize);

      return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Row(
            children: [
              Icon(Icons.folder_open, color: Colors.purple),
              SizedBox(width: 12),
              Expanded(child: Text('Upload Folder to Drive?')),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                folderName,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 16),
              _buildStatRow(Icons.insert_drive_file, 'Files', '$fileCount'),
              _buildStatRow(Icons.folder, 'Subfolders', '$folderCount'),
              _buildStatRow(Icons.storage, 'Total Size', formattedSize),
              SizedBox(height: 16),
              Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.purple.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.purple.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: Colors.purple, size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Folder structure will be preserved in Google Drive.',
                        style: TextStyle(fontSize: 12, color: Colors.purple.shade700),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(context, true),
              icon: Icon(Icons.cloud_upload),
              label: Text('Upload'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.purple,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ) ?? false;
    } catch (e) {
      debugPrint('[DRIVE_FOLDER_UPLOAD] Error showing confirmation: $e');
      return false;
    }
  }

  Widget _buildStatRow(IconData icon, String label, String value) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: isDark ? Colors.white38 : Colors.grey[600]),
          SizedBox(width: 8),
          Text(
            '$label:',
            style: TextStyle(color: isDark ? Colors.white : Colors.grey[700]),
          ),
          Spacer(),
          Text(
            value,
            style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white : null),
          ),
        ],
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  Future<void> _uploadFolderToDrive(String folderPath, GoogleAccount account) async {
    GlobalKey<FolderUploadProgressDialogState> progressKey = GlobalKey();
    
    try {
      // Scan folder for ALL files (not just media)
      debugPrint('[DRIVE_FOLDER_UPLOAD] Scanning folder...');
      final directory = Directory(folderPath);
      final List<FileSystemEntity> allEntities = [];
      
      await for (final entity in directory.list(recursive: true)) {
        if (entity is File) {
          allEntities.add(entity);
        }
      }
      
      if (allEntities.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No files found in folder'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }

      debugPrint('[DRIVE_FOLDER_UPLOAD] Found ${allEntities.length} files');

      // Show upload progress dialog
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => FolderUploadProgressDialog(
          key: progressKey,
          totalFiles: allEntities.length,
          onCancel: () {
            _cancelFolderUpload = true;
          },
        ),
      );

      // Upload files with progress tracking
      int uploadedCount = 0;
      int failedCount = 0;
      _cancelFolderUpload = false;

      // Create folder structure map (relative path -> Drive folder ID)
      Map<String, String> folderIdMap = {};
      folderIdMap[''] = _currentFolderId ?? 'root'; // Root folder

      for (int i = 0; i < allEntities.length; i++) {
        if (_cancelFolderUpload) {
          debugPrint('[DRIVE_FOLDER_UPLOAD] Upload canceled by user');
          break;
        }

        final file = allEntities[i] as File;
        final relativePath = path.relative(file.path, from: folderPath);
        final fileName = path.basename(file.path);
        final folderRelativePath = path.dirname(relativePath);
        
        try {
          // Update progress
          progressKey.currentState?.updateProgress(
            i + 1,
            fileName,
          );

          debugPrint('[DRIVE_FOLDER_UPLOAD] Uploading file ${i + 1}/${allEntities.length}: $fileName');

          // Ensure parent folders exist
          String parentFolderId = await _ensureFolderPath(
            folderRelativePath,
            folderIdMap,
            account,
          );

          // Upload file to Google Drive
          final cloudId = await GoogleDriveService().uploadDriveFile(
            account,
            file,
            parentId: parentFolderId,
            mimeType: null,
          );
          
          if (cloudId != null) {
            uploadedCount++;
            progressKey.currentState?.incrementUploaded();
          } else {
            failedCount++;
            progressKey.currentState?.incrementFailed();
          }
          
        } catch (e) {
          debugPrint('[DRIVE_FOLDER_UPLOAD] Failed to upload $relativePath: $e');
          failedCount++;
          progressKey.currentState?.incrementFailed();
        }
      }

      // Close progress dialog
      if (mounted) {
        Navigator.of(context).pop();
      }

      // Show completion message
      _showUploadCompletionDialog(uploadedCount, failedCount, allEntities.length);

      // Refresh files
      await _fetchFiles();

    } catch (e) {
      debugPrint('[DRIVE_FOLDER_UPLOAD] Error during folder upload: $e');
      if (mounted) {
        Navigator.of(context).pop(); // Close progress dialog
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Folder upload failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<String> _ensureFolderPath(
    String relativePath,
    Map<String, String> folderIdMap,
    GoogleAccount account,
  ) async {
    if (relativePath == '.' || relativePath.isEmpty) {
      return folderIdMap['']!;
    }

    // Check if we already created this folder
    if (folderIdMap.containsKey(relativePath)) {
      return folderIdMap[relativePath]!;
    }

    // Split path into parts
    final parts = path.split(relativePath);
    String currentPath = '';
    String parentId = folderIdMap['']!;

    for (final part in parts) {
      currentPath = currentPath.isEmpty ? part : path.join(currentPath, part);
      
      if (!folderIdMap.containsKey(currentPath)) {
        // Create this folder
        debugPrint('[DRIVE_FOLDER_UPLOAD] Creating folder: $currentPath');
        final created = await GoogleDriveService().createDriveFolder(
          account,
          part,
          parentId: parentId,
        );
        
        if (created) {
          // Get the folder ID (we need to fetch it)
          // For now, we'll use a placeholder - in production, createDriveFolder should return the ID
          final folderId = await _getFolderIdByName(account, part, parentId);
          if (folderId != null) {
            folderIdMap[currentPath] = folderId;
            parentId = folderId;
          } else {
            // Fallback to parent if we can't get the ID
            folderIdMap[currentPath] = parentId;
          }
        }
      } else {
        parentId = folderIdMap[currentPath]!;
      }
    }

    return parentId;
  }

  Future<String?> _getFolderIdByName(GoogleAccount account, String folderName, String parentId) async {
    try {
      // Fetch files in parent folder and find the one with matching name
      final files = await GoogleDriveService().getDriveFiles(account, maxPages: 1, pageSize: 100);
      for (final fileJson in files) {
        final file = DriveFile.fromJson(fileJson, account.email);
        if (file.name == folderName && 
            file.isFolderLike && 
            (file.parents?.contains(parentId) ?? false)) {
          return file.id;
        }
      }
    } catch (e) {
      debugPrint('[DRIVE_FOLDER_UPLOAD] Error getting folder ID: $e');
    }
    return null;
  }

  void _showUploadCompletionDialog(int uploaded, int failed, int total) {
    if (!mounted) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final bool hasFailures = failed > 0;
    final bool wasCanceled = uploaded + failed < total;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(
              hasFailures ? Icons.warning : Icons.check_circle,
              color: hasFailures ? Colors.orange : Colors.green,
            ),
            SizedBox(width: 12),
            Text(wasCanceled ? 'Upload Canceled' : 'Upload Complete', style: TextStyle(color: isDark ? Colors.white : null)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildResultRow(Icons.check_circle, 'Uploaded', uploaded, Colors.green),
            if (failed > 0)
              _buildResultRow(Icons.error, 'Failed', failed, Colors.red),
            if (wasCanceled)
              _buildResultRow(Icons.cancel, 'Skipped', total - uploaded - failed, Colors.grey),
            SizedBox(height: 8),
            Divider(),
            SizedBox(height: 8),
            Text(
              'Total: $total files',
              style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white : null),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('OK'),
          ),
        ],
      ),
    );
  }

  Widget _buildResultRow(IconData icon, String label, int count, Color color) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          SizedBox(width: 8),
          Text('$label:', style: TextStyle(color: isDark ? Colors.white70 : null)),
          Spacer(),
          Text(
            '$count',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  void _onScroll() {
    if (_scrollController.offset > 100) {
      if (_showAccountSection) {
        setState(() {
          _showAccountSection = false;
        });
      }
    } else {
      if (!_showAccountSection) {
        setState(() {
          _showAccountSection = true;
        });
      }
    }
    
    // Load more items when near the end
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 200) {
      _loadMore();
    }
  }

  Future<void> _fetchAccountsAndFiles() async {
    await GoogleOAuth2AccountManager().loadAccounts();
    setState(() {
      _accounts = GoogleOAuth2AccountManager().accounts;
    });
    await _fetchFiles();
  }

  Future<void> _fetchFiles() async {
    setState(() { _loading = true; });

    // Fast-first-load: fetch first pages quickly, render, then fetch remaining in background
    final fastFutures = _accounts.map((acct) async {
      try {
        final raw = await GoogleDriveService().getDriveFiles(acct, maxPages: 1, pageSize: 200);
        return raw.map((j) => DriveFile.fromJson(j, acct.email)).toList(growable: false);
      } catch (_) {
        return <DriveFile>[];
      }
    }).toList();

    final fastResults = await Future.wait(fastFutures);
    final firstBatch = fastResults.expand((l) => l).toList();

    if (!mounted) return;
    if (kDebugMode) {
      debugPrint('[DRIVE] First batch loaded: ${firstBatch.length} files');
      final rootFiles = firstBatch.where((f) => f.parents == null || f.parents!.contains('root')).length;
      debugPrint('[DRIVE] Root-level files in first batch: $rootFiles');
    }
    setState(() {
      _files = firstBatch;
      _applyFilters();
      _loading = false;
    });

    // Background full sync: complete rest of pages per account
    // Note: we refetch with no maxPages to gather remaining pages; duplicates will be de-duped by id
    final backgroundFutures = _accounts.map((acct) async {
      try {
        final raw = await GoogleDriveService().getDriveFiles(acct, pageSize: 500);
        return raw.map((j) => DriveFile.fromJson(j, acct.email)).toList(growable: false);
      } catch (_) {
        return <DriveFile>[];
      }
    }).toList();

    Future.wait(backgroundFutures).then((fullResults) {
      final all = fullResults.expand((l) => l).toList();
      // Merge by id to avoid duplicates
      final Map<String, DriveFile> byId = {for (final f in all) f.id: f};
      if (!mounted) return;
      if (kDebugMode) {
        debugPrint('[DRIVE] Full sync complete: ${byId.length} total files');
        final rootFiles = byId.values.where((f) => f.parents == null || f.parents!.contains('root')).length;
        debugPrint('[DRIVE] Root-level files in full sync: $rootFiles');
      }
      setState(() {
        _files = byId.values.toList();
        _applyFilters();
      });
    });
  }

  // Apply all filters and sorting, then reset pagination
  void _applyFilters() {
    // Use the more comprehensive filtering logic
    _filterAndSortFiles();
  }

  // Pagination: show pageSize×(currentPage+1) items
  List<DriveFile> get _visibleFiles {
    final end = (_currentPage + 1) * _pageSize;
    return _filteredFiles.take(end).toList();
  }

  void _loadMore() {
    if ((_currentPage + 1) * _pageSize < _filteredFiles.length) {
      setState(() => _currentPage++);
    }
  }

  // Sort comparator
  int _currentSortComparator(DriveFile a, DriveFile b) {
    int comparison = 0;
    switch (_sortBy) {
      case 'date':
        final aDate = a.modifiedTime ?? a.createdTime ?? DateTime(1900);
        final bDate = b.modifiedTime ?? b.createdTime ?? DateTime(1900);
        comparison = aDate.compareTo(bDate);
        if (comparison == 0) {
          comparison = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        }
        break;
      case 'size':
        comparison = a.size.compareTo(b.size);
        if (comparison == 0) {
          comparison = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        }
        break;
      case 'name':
        comparison = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        break;
    }
    return _sortOrder == 'desc' ? -comparison : comparison;
  }

  // Legacy method for compatibility
  void _filterAndSortFiles() {
    List<DriveFile> filtered = _files;
    
    // 1) Filter by selected accounts first
    if (_selectedAccountEmails.isNotEmpty) {
      filtered = filtered.where((f) => _selectedAccountEmails.contains(f.accountEmail)).toList();
    }

    final bool isRoot = _currentFolderId == null;

    // Helper: map id -> file
    final Map<String, DriveFile> idToFile = {for (final f in _files) f.id: f};

    // Helper: get top-level ancestor in current scope (root or first-level under current folder)
    String? topAncestorInScope(DriveFile file) {
      // If folder/file is already directly under the scope, return that folder id
      List<String> parents = List<String>.from(file.parents ?? const []);
      if (isRoot) {
        if (parents.isEmpty || parents.contains('root')) return file.isFolderLike ? file.id : null;
      } else {
        if (parents.contains(_currentFolderId!)) return file.isFolderLike ? file.id : null;
      }
      // Climb up to find the top-most parent in scope
      String? currentId = file.isFolderLike ? file.id : (parents.isNotEmpty ? parents.first : null);
      // To prevent infinite loops, cap iterations
      int guard = 0;
      while (currentId != null && guard < 1000) {
        guard++;
        final current = idToFile[currentId];
        if (current == null) break;
        final p = current.parents ?? const [];
        if (isRoot) {
          if (p.isEmpty || p.contains('root')) return current.id;
          currentId = p.isNotEmpty ? p.first : null;
    } else {
          if (p.contains(_currentFolderId!)) return current.id; // first-level child under current folder
          currentId = p.isNotEmpty ? p.first : null;
        }
      }
      return null;
    }

    // Ownership scoped filters
    if (_activeTypeFilter == 'shared') {
      // Only files shared with me (not owned by me)
      filtered = filtered.where((f) => !f.ownedByMe).toList();
    } else if (_activeTypeFilter == 'files') {
      // Only files owned by me
      filtered = filtered.where((f) => f.ownedByMe).toList();
    } else if (_activeTypeFilter == 'folders') {
      // Only folders at current level
      filtered = filtered.where((f) => f.isFolderLike).toList();
    }

    // Type-specific filters (owned + shared content)
    final bool wantDocs = _activeTypeFilter == 'docs';
    final bool wantImages = _activeTypeFilter == 'images';
    final bool wantVideos = _activeTypeFilter == 'videos';
    final bool wantAudio = _activeTypeFilter == 'audio';
    final bool wantPdfs = _activeTypeFilter == 'pdfs' || _activeTypeFilter == 'pdf';
    final bool wantApplications = _activeTypeFilter == 'applications' || _activeTypeFilter == 'application' || _activeTypeFilter == 'documents';
    final bool wantOther = _activeTypeFilter == 'other';

    bool anyTypeFilter = wantDocs || wantImages || wantVideos || wantAudio || wantPdfs || wantApplications || wantOther;
    // Don't apply complex type filtering if we're already filtering by folders
    if (anyTypeFilter && _activeTypeFilter != 'folders') {
      bool typeMatch(DriveFile f) {
        if (f.isFolderLike) return false; // types evaluate on files
        if (wantDocs) return _isDocumentType(f.mimeType);
        if (wantImages) return f.mimeType.startsWith('image/');
        if (wantVideos) return f.mimeType.startsWith('video/');
        if (wantAudio) return f.mimeType.startsWith('audio/');
        if (wantPdfs) return f.mimeType == 'application/pdf';
        if (wantApplications) return f.mimeType.startsWith('application/') && f.mimeType != 'application/pdf';
        if (wantOther) {
          return !f.mimeType.startsWith('image/') &&
                 !f.mimeType.startsWith('video/') &&
                 !_isDocumentType(f.mimeType) &&
                 !f.mimeType.startsWith('audio/') &&
                 !f.mimeType.startsWith('application/') &&
                 f.mimeType != 'application/pdf';
        }
        return false;
      }

      // Apply type filtering to files in current scope only
      filtered = filtered.where((f) {
        if (f.isFolderLike) return false; // Don't show folders for type filters
        return typeMatch(f);
      }).toList();
    }

    // 5) Final Query Filter & Scoping
    final query = _searchQuery.toLowerCase().trim();

    // Scoping block: only apply if search is NOT active
    if (query.isEmpty) {
      if (!anyTypeFilter || _activeTypeFilter == 'folders') {
        if (isRoot) {
          // Root-level items: Show items that are directly in root or whose parent folders are not in our dataset
          final Set<String> knownFolderIds = _files.where((x) => x.isFolderLike).map((x) => x.id).toSet();
          filtered = filtered.where((f) {
            final p = f.parents;
            if (p == null || p.isEmpty) return true; // No parents = root level
            if (p.contains('root')) return true; // Explicitly in root
            // If parent is not in our known folders, treat as root level (e.g., shared drives)
            final bool parentIsKnown = p.any((id) => knownFolderIds.contains(id));
            return !parentIsKnown;
          }).toList();
        } else {
          // Inside a folder: show only direct children
          filtered = filtered.where((f) => (f.parents?.contains(_currentFolderId!) ?? false)).toList();
        }
      }
    } else {
      // Search is active: Filter globally by name OR mimeType matches
      filtered = filtered.where((file) =>
        file.name.toLowerCase().contains(query) ||
        file.mimeType.toLowerCase().contains(query)
      ).toList();
    }
    filtered.sort((a, b) {
      int comparison = 0;
      switch (_sortBy) {
        case 'date':
          final aDate = a.modifiedTime ?? a.createdTime ?? DateTime(1900);
          final bDate = b.modifiedTime ?? b.createdTime ?? DateTime(1900);
          comparison = aDate.compareTo(bDate);
          if (comparison == 0) {
            comparison = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          }
          break;
        case 'size':
          final aSize = a.size;
          final bSize = b.size;
          comparison = aSize.compareTo(bSize);
          if (comparison == 0) {
            comparison = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          }
          break;
        case 'name':
          comparison = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          break;
      }
      return _sortOrder == 'desc' ? -comparison : comparison;
    });
    if (kDebugMode) {
      debugPrint('[DRIVE] Filtering complete: ${filtered.length} files shown (from ${_files.length} total)');
      debugPrint('[DRIVE] Current folder: ${_currentFolderId ?? 'root'}');
      debugPrint('[DRIVE] Active filter: $_activeTypeFilter');
      debugPrint('[DRIVE] Selected accounts: $_selectedAccountEmails');
      if (_activeTypeFilter == 'pdfs' || _activeTypeFilter == 'pdf') {
        final pdfFiles = filtered.where((f) => f.mimeType == 'application/pdf').toList();
        debugPrint('[DRIVE] PDF files found: ${pdfFiles.length}');
        for (final pdf in pdfFiles.take(3)) {
          debugPrint('[DRIVE] PDF: ${pdf.name} (owned: ${pdf.ownedByMe})');
        }
      }
      if (_activeTypeFilter == 'images') {
        final imageFiles = filtered.where((f) => f.mimeType.startsWith('image/')).toList();
        debugPrint('[DRIVE] Image files found: ${imageFiles.length}');
        for (final img in imageFiles.take(3)) {
          debugPrint('[DRIVE] Image: ${img.name} (owned: ${img.ownedByMe})');
        }
      }
    }
    
    setState(() {
      _filteredFiles = filtered;
    });

    // Persist the session-scoped filter preference for this app session
    _sessionActiveFilter = _activeTypeFilter;

    // Fallback: if nothing visible at root and NO filter is active, relax scoping to show something for debugging
    if (mounted && _filteredFiles.isEmpty && isRoot && _activeTypeFilter == null && _searchQuery.isEmpty) {
      debugPrint('[DRIVE] Fallback engaged: showing all items for selected accounts at root');
      List<DriveFile> relaxed = _files;
      if (_selectedAccountEmails.isNotEmpty) {
        relaxed = relaxed.where((f) => _selectedAccountEmails.contains(f.accountEmail)).toList();
      }
      // Apply basic sorting to the relaxed list
      relaxed.sort(_currentSortComparator);
      setState(() { _filteredFiles = relaxed; });
    }
  }

  void _searchFiles(String query) {
    setState(() {
      _searchQuery = query;
      _filterAndSortFiles();
    });
  }

  void _toggleDuplicates() async {
    setState(() => _loading = true);
    // TODO: Use DriveManager.detectDuplicates() if available
    setState(() {
      _showDuplicates = !_showDuplicates;
      _loading = false;
    });
  }

  void _showFileActions(BuildContext context, DriveFile file) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.info),
              title: const Text('View Metadata'),
              onTap: () {
                Navigator.pop(ctx);
                _showMetadataDialog(file);
              },
            ),
            ListTile(
              leading: const Icon(Icons.download),
              title: const Text('Download'),
              onTap: () {
                Navigator.pop(ctx);
                // TODO: Implement download logic
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete),
              title: const Text('Delete'),
              onTap: () {
                Navigator.pop(ctx);
                // TODO: Implement delete logic
              },
            ),
            ListTile(
              leading: const Icon(Icons.share),
              title: const Text('Share'),
              onTap: () {
                Navigator.pop(ctx);
                // TODO: Implement share logic
              },
            ),
          ],
        ),
      ),
    );
  }

  void _showMetadataDialog(DriveFile file) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Metadata: ${file.name}'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('ID: ${file.id}'),
              Text('Type: ${file.mimeType}'),
              Text('Size: ${file.size}'),
              Text('Created: ${file.createdTime ?? 'Unknown'}'),
              Text('Modified: ${file.modifiedTime ?? 'Unknown'}'),
              Text('Account: ${file.accountEmail}'),
              Text('Ownership: ${file.ownedByMe ? 'Owned by me' : 'Shared with me'}', 
                   style: TextStyle(
                     color: file.ownedByMe ? Colors.green : (isDark ? Colors.orange.shade300 : Colors.orange),
                     fontWeight: FontWeight.bold,
                   )),
              if (file.sharedWithEmails != null && file.sharedWithEmails!.isNotEmpty)
                Text('Shared with: ${file.sharedWithEmails!.join(", ")}'),
              if (file.parents != null) Text('Parents: ${file.parents!.join(", ")}'),
              if (file.webContentLink != null) Text('Web Link: ${file.webContentLink}'),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  void _onSortChanged(String sortBy) {
    setState(() {
      if (_sortBy == sortBy) {
        _sortOrder = _sortOrder == 'asc' ? 'desc' : 'asc';
      } else {
        _sortBy = sortBy;
        _sortOrder = 'desc';
      }
      _filterAndSortFiles();
    });
    _persistPreferences();
  }

  Future<void> _persistPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Selected accounts
      await prefs.setStringList('drive_selected_accounts', _selectedAccountEmails.toList());
      // Sort prefs
      await prefs.setString('drive_sort_by', _sortBy);
      await prefs.setString('drive_sort_order', _sortOrder);
      // View mode
      await prefs.setBool('drive_is_grid_view', _isGridView);
    } catch (_) {}
  }

  Future<void> _restorePreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedAccounts = prefs.getStringList('drive_selected_accounts');
      if (savedAccounts != null) {
        _selectedAccountEmails
          ..clear()
          ..addAll(savedAccounts);
      }
      _sortBy = prefs.getString('drive_sort_by') ?? _sortBy;
      _sortOrder = prefs.getString('drive_sort_order') ?? _sortOrder;
      _isGridView = prefs.getBool('drive_is_grid_view') ?? _isGridView;
    } catch (_) {}
  }

  void _navigateToFolder(DriveFile folder) {
    // Save current scroll offset for current folder (or root)
    _scrollOffsetsByFolder[_currentFolderId] = _scrollController.hasClients ? _scrollController.offset : 0.0;
    // Push current folder onto stack to enable back navigation
    _folderIdStack.add(_currentFolderId);
    if (kDebugMode) {
      debugPrint('[DRIVE] Navigating to folder: ${folder.name} (ID: ${folder.effectiveFolderId})');
      debugPrint('[DRIVE] Active filter before navigation: $_activeTypeFilter');
    }
    setState(() {
      _currentFolderId = folder.effectiveFolderId;
      _currentFolderName = folder.name;
      // Clear folders filter when entering a folder to show all contents
      if (_activeTypeFilter == 'folders') {
        _activeTypeFilter = null;
        if (kDebugMode) {
          debugPrint('[DRIVE] Cleared folders filter for navigation');
        }
      }
      _filterAndSortFiles();
    });
    // On entering a folder, start at top (or restore if we have prior offset for this folder in the session)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        final double target = _scrollOffsetsByFolder[_currentFolderId] ?? 0.0;
        _scrollController.jumpTo(target);
      }
    });
  }

  void _goBackFolder() {
    // Save current folder's scroll offset
    _scrollOffsetsByFolder[_currentFolderId] = _scrollController.hasClients ? _scrollController.offset : 0.0;
    // Determine previous folder from stack (null = root)
    final String? previousFolderId = _folderIdStack.isNotEmpty ? _folderIdStack.removeLast() : null;
    final String? previousFolderName = previousFolderId == null ? null : _files.firstWhere(
      (f) => f.effectiveFolderId == previousFolderId,
      orElse: () => DriveFile(
        id: previousFolderId,
        name: _currentFolderName ?? 'Folder',
        mimeType: 'application/vnd.google-apps.folder',
        accountEmail: _selectedAccountEmail ?? (_accounts.isNotEmpty ? _accounts.first.email : ''),
        size: 0,
      ),
    ).name;
    final double targetOffset = _scrollOffsetsByFolder[previousFolderId] ?? 0.0;
    setState(() {
      _currentFolderId = previousFolderId;
      _currentFolderName = previousFolderName;
      // Preserve user's selection preference; do not clear
      _filterAndSortFiles();
    });
    // Restore previous scroll offset for target folder after rebuild
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(targetOffset);
      }
    });
  }

  void _toggleSelectionMode([bool? enable]) {
    setState(() {
      _selectionMode = enable ?? !_selectionMode;
      if (!_selectionMode) _selectedIds.clear();
    });
  }

  void _toggleSelectItem(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
        if (_selectedIds.isEmpty) _selectionMode = false;
      } else {
        _selectedIds.add(id);
        _selectionMode = true;
      }
    });
  }

  void _selectAll() {
    setState(() {
      _selectedIds = _filteredFiles.map((f) => f.id).toSet();
      _selectionMode = true;
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedIds.clear();
      _selectionMode = false;
    });
  }

  void _showSelectionMenu(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.select_all),
              title: const Text('Select All'),
              onTap: () {
                Navigator.pop(ctx);
                _selectAll();
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete),
              title: const Text('Delete'),
              enabled: _selectedIds.isNotEmpty,
              onTap: () {
                Navigator.pop(ctx);
                if (_selectedIds.isNotEmpty) _bulkDelete();
              },
            ),
            ListTile(
              leading: const Icon(Icons.download),
              title: const Text('Download'),
              enabled: _selectedIds.isNotEmpty,
              onTap: () {
                Navigator.pop(ctx);
                if (_selectedIds.isNotEmpty) _bulkDownload();
              },
            ),
            ListTile(
              leading: const Icon(Icons.share),
              title: const Text('Share'),
              enabled: _selectedIds.isNotEmpty,
              onTap: () {
                Navigator.pop(ctx);
                if (_selectedIds.isNotEmpty) _bulkShare();
              },
            ),
            ListTile(
              leading: const Icon(Icons.drive_file_move),
              title: const Text('Move'),
              enabled: _selectedIds.isNotEmpty,
              onTap: () {
                Navigator.pop(ctx);
                if (_selectedIds.isNotEmpty) _bulkMove();
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('Copy'),
              enabled: _selectedIds.isNotEmpty,
              onTap: () {
                Navigator.pop(ctx);
                if (_selectedIds.isNotEmpty) _bulkCopy();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<GoogleAccount?> _pickAccountForAction(String title) async {
    if (_accounts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No accounts found. Please add an account.')),
      );
      return null;
    }
    if (_accounts.length == 1) return _accounts.first;
    return showDialog<GoogleAccount>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: _accounts.length,
            itemBuilder: (context, index) {
              final a = _accounts[index];
              return ListTile(
                leading: SizedBox(
                  width: 36,
                  height: 36,
                  child: CleanAvatar(
                    account: a,
                    radius: 18,
                    showBorder: true,
                    borderColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.3),
                    borderWidth: 1,
                    backgroundColor: Colors.grey.shade100,
                  ),
                ),
                title: Text(a.displayName.isNotEmpty ? a.displayName : a.email.split('@').first),
                subtitle: Text(a.email),
                onTap: () => Navigator.pop(ctx, a),
              );
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        ],
      ),
    );
  }

  // --- Bulk Actions ---
  Future<void> _bulkDelete() async {
    if (_selectedIds.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Selected'),
        content: Text('Are you sure you want to delete ${_selectedIds.length} selected items?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() { _actionInProgress = true; _actionMessage = 'Deleting...'; });
    await Future.delayed(const Duration(seconds: 1)); // Placeholder for real logic
    setState(() { _actionInProgress = false; _actionMessage = null; });
    _clearSelection();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Deleted ${_selectedIds.length} items (placeholder).')),
    );
  }
  Future<void> _bulkDownload() async {
    if (_selectedIds.isEmpty) return;
    setState(() { _actionInProgress = true; _actionMessage = 'Downloading...'; });
    await Future.delayed(const Duration(seconds: 1)); // Placeholder
    setState(() { _actionInProgress = false; _actionMessage = null; });
    _clearSelection();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Downloaded ${_selectedIds.length} items (placeholder).')),
    );
  }
  Future<void> _bulkShare() async {
    if (_selectedIds.isEmpty) return;
    setState(() { _actionInProgress = true; _actionMessage = 'Sharing...'; });
    await Future.delayed(const Duration(seconds: 1)); // Placeholder
    setState(() { _actionInProgress = false; _actionMessage = null; });
    _clearSelection();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Shared ${_selectedIds.length} items (placeholder).')),
    );
  }
  Future<void> _bulkMove() async {
    if (_selectedIds.isEmpty) return;
    final targetAccount = await _pickAccountForAction('Choose an account to move into');
    if (targetAccount == null) return;
    // TODO: Optionally prompt for destination folder within the chosen account
    setState(() { _actionInProgress = true; _actionMessage = 'Moving...'; });
    try {
      // Prepare selected files
      final List<DriveFile> selectedFiles = _files.where((f) => _selectedIds.contains(f.id)).toList();
      for (final file in selectedFiles) {
        final isSameAccount = file.accountEmail == targetAccount.email;
        bool moved = false;
        if (isSameAccount) {
          // Server-side move via reparenting
          // Determine old parent (first parent) and new parent (_currentFolderId or 'root')
          final oldParent = (file.parents != null && file.parents!.isNotEmpty) ? file.parents!.first : 'root';
          final newParent = _currentFolderId ?? 'root';
          moved = await GoogleDriveService().moveItemWithinAccount(
            _accounts.firstWhere((a) => a.email == file.accountEmail),
            file.id,
            addParentId: newParent,
            removeParentId: oldParent,
          );
        } else {
          // Cross-account: share to target, copy as target, then remove share to avoid lingering shared status
          final sourceAccount = _accounts.firstWhere((a) => a.email == file.accountEmail);
          final shared = await GoogleDriveService().shareWithUser(sourceAccount, file.id, targetAccount.email, role: 'reader');
          if (shared) {
            final copyId = await GoogleDriveService().copyDriveFileWithinAccount(
              targetAccount,
              file.id,
              parentId: _currentFolderId,
            );
            if (copyId != null) {
              await GoogleDriveService().deleteDriveFile(sourceAccount, file.id);
              moved = true;
            }
            // Attempt to remove the temporary share
            try {
              final perms = await GoogleDriveService().listPermissions(sourceAccount, file.id);
              final perm = perms.firstWhere(
                (p) => (p['emailAddress'] == targetAccount.email),
                orElse: () => const {},
              );
              final pid = perm['id'] as String?;
              if (pid != null) {
                await GoogleDriveService().deletePermission(sourceAccount, file.id, pid);
              }
            } catch (_) {}
          }
        }
      }
    setState(() { _actionInProgress = false; _actionMessage = null; });
    _clearSelection();
      await _fetchFiles();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Move completed.')));
    } catch (_) {
      setState(() { _actionInProgress = false; _actionMessage = null; });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Move failed. Some items may remain in original location.')));
    }
  }
  Future<void> _bulkCopy() async {
    if (_selectedIds.isEmpty) return;
    final targetAccount = await _pickAccountForAction('Choose an account to copy into');
    if (targetAccount == null) return;
    // TODO: Optionally prompt for destination folder within the chosen account
    setState(() { _actionInProgress = true; _actionMessage = 'Copying...'; });
    try {
      final List<DriveFile> selectedFiles = _files.where((f) => _selectedIds.contains(f.id)).toList();
      for (final file in selectedFiles) {
        final isSameAccount = file.accountEmail == targetAccount.email;
        if (isSameAccount) {
          await GoogleDriveService().copyDriveFileWithinAccount(
            _accounts.firstWhere((a) => a.email == file.accountEmail),
            file.id,
            parentId: _currentFolderId,
          );
        } else {
          final sourceAccount = _accounts.firstWhere((a) => a.email == file.accountEmail);
          final shared = await GoogleDriveService().shareWithUser(sourceAccount, file.id, targetAccount.email, role: 'reader');
          if (shared) {
            await GoogleDriveService().copyDriveFileWithinAccount(
              targetAccount,
              file.id,
              parentId: _currentFolderId,
            );
          }
        }
      }
    setState(() { _actionInProgress = false; _actionMessage = null; });
    _clearSelection();
      await _fetchFiles();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copy completed.')));
    } catch (_) {
      setState(() { _actionInProgress = false; _actionMessage = null; });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copy failed.')));
    }
  }

  // --- File Preview Dialogs ---
  void _openFilePreview(DriveFile file) async {
    final mime = file.mimeType.toLowerCase();
    if (mime.startsWith('image/')) {
      showDialog(
        context: context,
        builder: (context) => Dialog(
          child: SizedBox(
            width: 400,
            height: 400,
            child: PhotoView(
              imageProvider: file.thumbnailLink != null
                  ? NetworkImage(file.thumbnailLink!)
                  : NetworkImage(file.webContentLink ?? ''),
              backgroundDecoration: const BoxDecoration(color: Colors.black),
            ),
          ),
        ),
      );
    } else if (mime.startsWith('video/')) {
      showDialog(
        context: context,
        builder: (context) => _VideoPreviewDialog(url: file.webContentLink, name: file.name),
      );
    } else if (mime == 'application/pdf') {
      showDialog(
        context: context,
        builder: (context) => _PDFPreviewDialog(url: file.webContentLink, name: file.name),
      );
    } else if (mime.startsWith('text/')) {
      String? content;
      if (file.webContentLink != null) {
        final bytes = await NetworkUtil.fetchUrlBytes(file.webContentLink!);
        content = bytes != null ? utf8.decode(bytes) : 'Failed to load text file.';
      } else {
        content = 'No content link.';
      }
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(file.name),
          content: SingleChildScrollView(child: Text(content ?? 'No content.')),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
        ),
      );
    } else {
      _showMetadataDialog(file);
    }
  }

  // --- UI ---
  @override
  Widget build(BuildContext context) {
    // Determine theme mode
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    
    return PopScope(
      canPop: _currentFolderId == null && !_selectionMode && !_showSearchBar,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_showSearchBar) {
          setState(() {
            _showSearchBar = false;
            _searchQuery = '';
            _searchController.clear();
            _applyFilters();
          });
        } else if (_selectionMode) {
          _toggleSelectionMode(false);
        } else if (_currentFolderId != null) {
          _goBackFolder();
        }
      },
      child: Stack(
        children: [
          Scaffold(
            appBar: AppBar(
              toolbarHeight: 44,
              backgroundColor: isDark ? const Color(0xFF1A1D2E) : Theme.of(context).colorScheme.primary,
              elevation: 1,
              shadowColor: Colors.black.withValues(alpha: 0.1),
              leading: _currentFolderId != null
                  ? Tooltip(
                      message: 'Back',
                      child: IconButton(
                        icon: const Icon(Icons.arrow_back, size: 20, color: Colors.white),
                        onPressed: _goBackFolder,
                      ),
                    )
                  : null,
        titleSpacing: 0,
        title: _showSearchBar
            ? TextField(
                controller: _searchController,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Search files...',
                  hintStyle: TextStyle(color: Colors.white70),
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: 0),
                ),
                style: const TextStyle(color: Colors.white, fontSize: 14),
                onChanged: (v) {
                  setState(() => _searchQuery = v);
                  _filterAndSortFiles();
                },
              )
            : Text(
                _currentFolderId != null ? (_currentFolderName ?? 'Folder') : 'Drive',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
        actions: [
          if (!_showSearchBar && !_selectionMode) ...[
            Tooltip(
              message: 'Shared by Me',
              child: IconButton(
                icon: const Icon(Icons.share, size: 20, color: Colors.white),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const SharedByMeScreen(),
                    ),
                  );
                },
              ),
            ),
            // Sort menu
            PopupMenuButton<String>(
              tooltip: 'Sort',
              onSelected: (value) {
                switch (value) {
                  case 'date_asc':
                    setState(() { _sortBy = 'date'; _sortOrder = 'asc'; _filterAndSortFiles(); });
                    break;
                  case 'date_desc':
                    setState(() { _sortBy = 'date'; _sortOrder = 'desc'; _filterAndSortFiles(); });
                    break;
                  case 'name_asc':
                    setState(() { _sortBy = 'name'; _sortOrder = 'asc'; _filterAndSortFiles(); });
                    break;
                  case 'name_desc':
                    setState(() { _sortBy = 'name'; _sortOrder = 'desc'; _filterAndSortFiles(); });
                    break;
                  case 'size_asc':
                    setState(() { _sortBy = 'size'; _sortOrder = 'asc'; _filterAndSortFiles(); });
                    break;
                  case 'size_desc':
                    setState(() { _sortBy = 'size'; _sortOrder = 'desc'; _filterAndSortFiles(); });
                    break;
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'date_desc', child: Text('Date (Newest First)')),
                PopupMenuItem(value: 'date_asc', child: Text('Date (Oldest First)')),
                PopupMenuDivider(),
                PopupMenuItem(value: 'name_asc', child: Text('Name (A–Z)')),
                PopupMenuItem(value: 'name_desc', child: Text('Name (Z–A)')),
                PopupMenuDivider(),
                PopupMenuItem(value: 'size_desc', child: Text('Size (Largest First)')),
                PopupMenuItem(value: 'size_asc', child: Text('Size (Smallest First)')),
              ],
              icon: const Icon(Icons.sort, size: 20, color: Colors.white),
            ),
            Tooltip(
              message: _isGridView ? 'List view' : 'Grid view',
              child: IconButton(
                icon: Icon(_isGridView ? Icons.view_list : Icons.grid_view, size: 20, color: Colors.white),
                onPressed: () async {
                  setState(() => _isGridView = !_isGridView);
                  await _persistPreferences();
                },
              ),
            ),
            Tooltip(
              message: 'Search',
              child: IconButton(
                icon: const Icon(Icons.search, size: 20, color: Colors.white),
                onPressed: () => setState(() => _showSearchBar = true),
              ),
            ),
          ],
          if (_showSearchBar)
            Tooltip(
              message: 'Clear search',
              child: IconButton(
                icon: const Icon(Icons.close, size: 20, color: Colors.white),
                onPressed: () {
                  setState(() {
                    _showSearchBar = false;
                    _searchQuery = '';
                    _searchController.clear();
                    _applyFilters();
                  });
                },
              ),
            ),
          if (_selectionMode) ...[
            IconButton(
              icon: const Icon(Icons.more_vert, size: 20, color: Colors.white),
              onPressed: () => _showSelectionMenu(context),
              tooltip: 'Selection options',
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 20, color: Colors.white),
              onPressed: () => _toggleSelectionMode(false),
              tooltip: 'Exit selection',
            ),
          ],
        ],
      ),
          body: Column(
            children: [
              if (_currentFolderId == null) ...[
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                height: _showAccountSection ? null : 0,
                child: _showAccountSection ? _buildEnhancedAccountAvatars() : const SizedBox.shrink(),
              ),
              ],
              // Breadcrumb removed to avoid double app bars when inside a folder
              if (_currentFolderId == null)
                _buildFileTypeSummaryBar(),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _filteredFiles.isEmpty
                        ? const Center(child: Text('No files found.', style: TextStyle(color: Colors.white)))
                        : (_isGridView ? _buildGridView() : _buildListView()),
          ),
        ],
      ),
          floatingActionButton: !_selectionMode
              ? FloatingActionButton(
                  onPressed: _onFabPressed,
                  tooltip: 'Add',
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(Icons.add, color: Colors.white, size: 30),
                )
              : null,
        ),
        if (_actionInProgress)
          Container(
            color: Colors.black.withValues(alpha: 0.3),
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
        children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(_actionMessage ?? '', style: const TextStyle(color: Colors.white)),
                ],
              ),
            ),
          ),
      ],
    ),
    );
  }

  Widget _buildFolderBreadcrumb() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container
    (
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        border: Border(
          bottom: BorderSide(color: isDark ? Colors.white10 : Colors.grey.shade200, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: _goBackFolder,
            child: Container(
              padding: const EdgeInsets.all(6),
              child: Icon(
                Icons.arrow_back,
                color: Theme.of(context).colorScheme.primary,
                size: 20,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              _currentFolderName ?? 'Folder',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGridView() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Use paginated visible files
    final items = _visibleFiles;
    return GridView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 0.92, // Adjusted for thumbnail display
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final isFolder = item.isFolderLike;
        final isSelected = _selectedIds.contains(item.id);
        final hasThumbnail = !isFolder && item.thumbnailLink != null;

        // Derive subfolder / file counts text for folders from _formatChildCounts
        String subfolderText = '';
        String filesText = '';
        if (isFolder) {
          final counts = _formatChildCounts(item.effectiveFolderId);
          final parts = counts.split('•').map((s) => s.trim()).toList();
          if (parts.isNotEmpty) {
            subfolderText = parts[0];
          }
          if (parts.length > 1) {
            // Join any remaining segments back with a separator (e.g. "files (X total)")
            filesText = parts.sublist(1).join(' • ');
          }
        }
        
        return GestureDetector(
          onLongPress: () => _toggleSelectItem(item.id),
          onTap: () {
            if (_selectionMode) {
              _toggleSelectItem(item.id);
            } else if (isFolder) {
              _navigateToFolder(item);
            } else {
              _openFilePreview(item);
            }
          },
          child: Stack(
            children: [
              Card(
                elevation: 2,
                clipBehavior: Clip.antiAlias,
                color: (!item.ownedByMe) ? (isDark ? Colors.orange.withValues(alpha: 0.1) : Colors.orange.shade50) : null,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Thumbnail or Icon Section
                    Expanded(
                      flex: 6,
                      child: Container(
                        width: double.infinity,
                        color: hasThumbnail ? Colors.grey[200] : (isFolder ? Colors.amber.withValues(alpha: 0.1) : Colors.blue.withValues(alpha: 0.1)),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (hasThumbnail)
                              CachedNetworkImage(
                                imageUrl: item.thumbnailLink!,
                                fit: BoxFit.cover,
                                errorWidget: (context, url, error) => Center(
                                  child: Icon(Icons.broken_image, color: Colors.grey[400]),
                                ),
                              )
                            else
                              Center(
                                child: Icon(
                                  isFolder ? Icons.folder : Icons.insert_drive_file,
                                  color: isFolder ? Colors.amber : Colors.blue,
                                  size: 40,
                                ),
                              ),
                            // Overlays
                            if (!item.ownedByMe)
                              Positioned(
                                top: 6,
                                right: 6,
                                child: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                    boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 2)],
                                  ),
                                  child: Icon(Icons.share, color: Colors.orange, size: 14),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    // Info Section
                    Expanded(
                      flex: 4,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold, 
                                fontSize: 11,
                                height: 1.1,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              isFolder ? 'Folder' : '${item.mimeType}',
                              style: TextStyle(
                                color: isDark ? Colors.white : Colors.grey[600], 
                                fontSize: 9,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const Spacer(),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                if (isFolder)
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          subfolderText,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: isDark ? Colors.white : Colors.grey[700],
                                            fontSize: 9,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        if (filesText.isNotEmpty)
                                          Text(
                                            filesText,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: isDark ? Colors.white70 : Colors.grey[600],
                                              fontSize: 9,
                                            ),
                                          ),
                                      ],
                                    ),
                                  )
                                else
                                  Text(
                                    _formatFileSize(item.size),
                                    style: TextStyle(
                                      color: isDark ? Colors.white : Colors.grey[700],
                                      fontSize: 9,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                if (isFolder)
                                  Icon(Icons.chevron_right, size: 12, color: isDark ? Colors.white38 : Colors.grey[400]),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_selectionMode)
                Positioned(
                  top: 6,
                  right: 6,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isSelected ? Colors.blue : Colors.white,
                      border: Border.all(color: Colors.blue, width: 2),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.1),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Icon(
                      isSelected ? Icons.check : Icons.add,
                      color: isSelected ? Colors.white : Colors.blue,
                      size: 16,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildListView() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ListView.separated(
      controller: _scrollController,
      padding: const EdgeInsets.all(12),
      itemCount: _visibleFiles.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = _visibleFiles[index];
        final isFolder = item.isFolderLike;
        final isSelected = _selectionMode && _selectedIds.contains(item.id);
        return Container(
          decoration: BoxDecoration(
            color: (!item.ownedByMe) ? (isDark ? Colors.orange.withValues(alpha: 0.1) : Colors.orange.shade50) : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: ListTile(
          onTap: () {
            if (_selectionMode) {
              _toggleSelectItem(item.id);
            } else if (isFolder) {
              _navigateToFolder(item);
            } else {
              _openFilePreview(item);
            }
          },
          onLongPress: () => _toggleSelectItem(item.id),
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(isFolder ? Icons.folder : Icons.insert_drive_file, color: isFolder ? Colors.amber : Colors.blue),
              if (!item.ownedByMe) ...[
                const SizedBox(width: 4),
                Icon(Icons.share, color: Colors.orange, size: 16),
              ],
            ],
          ),
          title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            isFolder 
              ? _formatChildCounts(item.effectiveFolderId) 
              : '${_formatFileSize(item.size)}${!item.ownedByMe ? ' • Shared' : ''}', 
            maxLines: 1, 
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: !item.ownedByMe ? (isDark ? Colors.orange.shade300 : Colors.orange[700]) : (isDark ? Colors.white : null),
              fontWeight: !item.ownedByMe ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
          trailing: _selectionMode
              ? Checkbox(value: isSelected, onChanged: (_) => _toggleSelectItem(item.id))
              : IconButton(icon: const Icon(Icons.more_vert), onPressed: () => _showFileActions(context, item)),
          ),
        );
      },
    );
  }

  String _formatFileSize(int bytes) {
    if (bytes < 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  int _recursiveFileCount(String folderId) {
    final descendantIds = _collectDescendantFolderIds(folderId);
    return _files.where((f) {
      if (f.isFolderLike) return false;
      final parents = f.parents ?? const [];
      return parents.any((p) => descendantIds.contains(p));
    }).length;
  }

  String _formatChildCounts(String folderId) {
    // Count immediate children (subfolders and files) of the given folderId
    final directChildren = _files.where((f) => (f.parents?.contains(folderId) ?? false)).toList();
    final subfolderCount = directChildren.where((f) => f.isFolderLike).length;
    final fileCount = directChildren.where((f) => !f.isFolderLike).length;
    final totalFiles = _recursiveFileCount(folderId);
    final subfoldersLabel = subfolderCount == 1 ? '1 subfolder' : '$subfolderCount subfolders';
    final filesLabel = fileCount == 1 ? '1 file' : '$fileCount files';
    if (totalFiles != fileCount && totalFiles > 0) {
      return '$subfoldersLabel • $filesLabel ($totalFiles total)';
    }
    return '$subfoldersLabel • $filesLabel';
  }

  // Check if a file should be shown in docs (all files except images, videos, audio, PDFs)
  bool _isDocumentType(String mimeType) {
    return !mimeType.startsWith('image/') &&
           !mimeType.startsWith('video/') &&
           !mimeType.startsWith('audio/') &&
           mimeType != 'application/pdf' &&
           !mimeType.contains('folder');
  }

  // Collect current folder id and all descendant folder ids (by scanning relationships from loaded files)
  Set<String> _collectDescendantFolderIds(String rootFolderId) {
    final Set<String> result = {rootFolderId};
    final Map<String, List<DriveFile>> parentToChildren = {};
    for (final f in _files) {
      final parents = f.parents ?? const [];
      for (final p in parents) {
        (parentToChildren[p] ??= []).add(f);
      }
    }
    final List<String> queue = [rootFolderId];
    while (queue.isNotEmpty) {
      final current = queue.removeLast();
      final children = parentToChildren[current] ?? const [];
      for (final child in children) {
        if (child.isFolderLike && !result.contains(child.id)) {
          result.add(child.id);
          queue.add(child.id);
        }
      }
    }
    return result;
  }

  Widget _buildEnhancedAccountAvatars() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_accounts.isEmpty) return const SizedBox.shrink();
    
    return Container(
      height: 98, // Slightly reduced further
      padding: const EdgeInsets.symmetric(vertical: 6),
      margin: const EdgeInsets.only(bottom: 2), // Reduced from 8
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        border: Border(
          bottom: BorderSide(
            color: isDark ? Colors.white10 : Colors.grey.shade200,
            width: 0.5,
          ),
        ),
      ),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: _accounts.length + 1, // +1 for "All Accounts" option
        itemBuilder: (context, index) {
          if (index == 0) {
            // "All Accounts" option
            final isSelected = _selectedAccountEmails.isEmpty;
            final allPhotosCount = _files.where((f) => f.mimeType.startsWith('image/')).length;
            final allVideosCount = _files.where((f) => f.mimeType.startsWith('video/')).length;
            final count = allPhotosCount + allVideosCount;
            
            return Container(
              width: 77, // ~20% smaller than 96
              margin: const EdgeInsets.only(right: 12), // ~20% smaller than 16
              child: GestureDetector(
                onTap: () async {
                  setState(() {
                    _selectedAccountEmail = null;
                    _selectedAccountEmails.clear();
                    _applyFilters();
                  });
                  await _persistPreferences();
                },
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Stack(
                      children: [
                        SizedBox(
                          width: 52,
                          height: 52,
                          child: CleanAvatar(
                            account: null,
                            radius: 26, // ~20% smaller than 32
                            backgroundColor: Colors.grey.shade100,
                            showBorder: true,
                            borderColor: isSelected ? Theme.of(context).colorScheme.primary : (isDark ? Colors.white10 : Colors.grey.shade300),
                            borderWidth: isSelected ? 2 : 1,
                            fallbackImageAsset: 'assets/ogo.png',
                          ),
                        ),
                        if (isSelected)
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.primary,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 1),
                              ),
                              child: const Icon(
                                Icons.check,
                                color: Colors.white,
                                size: 10,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'All',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: isSelected ? (isDark ? Colors.white : Theme.of(context).colorScheme.primary) : (isDark ? Colors.white : Colors.grey.shade700),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 0),
                  ],
                ),
              ),
            );
          } else {
            // Individual account avatars
            final account = _accounts[index - 1];
            final isSelected = _selectedAccountEmails.contains(account.email);
            final accountPhotosCount = _files.where((f) => 
              f.accountEmail == account.email && f.mimeType.startsWith('image/')
            ).length;
            final accountVideosCount = _files.where((f) => 
              f.accountEmail == account.email && f.mimeType.startsWith('video/')
            ).length;
            final count = accountPhotosCount + accountVideosCount;
            
            return Container(
              width: 77, // ~20% smaller than 96
              margin: EdgeInsets.only(right: index == _accounts.length ? 0 : 12), // ~20% smaller than 16
              child: GestureDetector(
                onTap: () async {
                  setState(() {
                    if (isSelected) {
                      _selectedAccountEmails.remove(account.email);
                    } else {
                      _selectedAccountEmails.add(account.email);
                    }
                    _selectedAccountEmail = null;
                    _applyFilters();
                  });
                  await _persistPreferences();
                },
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Stack(
                      children: [
                        SizedBox(
                          width: 52,
                          height: 52,
                          child: CleanAvatar(
                            account: account,
                            radius: 26, // ~20% smaller than 32
                            backgroundColor: Colors.grey.shade100,
                            textColor: isSelected ? Theme.of(context).colorScheme.primary : Colors.blueGrey,
                            showBorder: true,
                            borderColor: isSelected ? Theme.of(context).colorScheme.primary : (isDark ? Colors.white24 : Colors.grey.shade300),
                            borderWidth: isSelected ? 2 : 1,
                          ),
                        ),
                        if (isSelected)
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.primary,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 1),
                              ),
                              child: const Icon(
                                Icons.check,
                                color: Colors.white,
                                size: 10,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      account.displayName.isNotEmpty 
                          ? account.displayName 
                          : account.email.split('@')[0],
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: isSelected ? (isDark ? Colors.white : Theme.of(context).colorScheme.primary) : (isDark ? Colors.white : Colors.grey.shade700),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 0),
                  ],
                ),
              ),
            );
          }
        },
      ),
    );
  }



  Widget _buildTitle() {
    return const SizedBox.shrink(); // Return empty widget instead of "Drive" text
  }

  // Add this widget to build the horizontal summary bar
  Widget _buildFileTypeSummaryBar() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Categorize files based on current filter (selected account or all), and only top-level items at root
    List<DriveFile> allFiles;
    if (_selectedAccountEmails.isNotEmpty) {
      allFiles = _files.where((f) => _selectedAccountEmails.contains(f.accountEmail)).toList();
    } else if (_selectedAccountEmail != null) {
      allFiles = _files.where((f) => f.accountEmail == _selectedAccountEmail).toList();
    } else {
      allFiles = _files;
    }

    if (_currentFolderId == null) {
      // Root-level items, allow items whose parent isn't present (e.g., shared drive root)
        final Set<String> knownFolderIds = _files.where((x) => x.isFolderLike).map((x) => x.id).toSet();
      allFiles = allFiles.where((f) {
        final p = f.parents;
        if (p == null || p.isEmpty) return true;
        if (p.contains('root')) return true;
        final bool parentIsKnown = p.any((id) => knownFolderIds.contains(id));
        return !parentIsKnown;
      }).toList();
    } else {
      allFiles = allFiles.where((f) => (f.parents?.contains(_currentFolderId!) ?? false)).toList();
    }
    final folders = allFiles.where((f) => f.isFolderLike).toList();
    final filesOnly = allFiles.where((f) => !f.isFolderLike).toList();
    final images = allFiles.where((f) => f.mimeType.startsWith('image/')).toList();
    final videos = allFiles.where((f) => f.mimeType.startsWith('video/')).toList();
    // PDF count should match the filtering logic - only current scope
    final pdfs = allFiles.where((f) => f.mimeType == 'application/pdf').toList();
    final docs = allFiles.where((f) => _isDocumentType(f.mimeType)).toList();
    final audio = allFiles.where((f) => f.mimeType.startsWith('audio/')).toList();
    final documents = allFiles.where((f) => f.mimeType.startsWith('application/') && !f.isFolderLike && f.mimeType != 'application/pdf').toList();
    final other = allFiles.where((f) =>
      !f.mimeType.contains('folder') &&
      !f.mimeType.startsWith('image/') &&
      !f.mimeType.startsWith('video/') &&
      f.mimeType != 'application/pdf' &&
      !_isDocumentType(f.mimeType) &&
      !f.mimeType.startsWith('audio/') &&
      !f.mimeType.startsWith('application/')
    ).toList();

    // Separate shared-to-me files (not owned by me)
    final sharedFiles = allFiles.where((f) => !f.ownedByMe).toList();

    final items = [
      {
        'icon': Icons.insert_drive_file,
        'label': 'All',
        'count': allFiles.length,
        'type': null,
        'color': Colors.blue,
      },
      {
        'icon': Icons.description,
        'label': 'Files',
        'count': filesOnly.length,
        'type': 'files',
        'color': Colors.indigo,
      },
      {
        'icon': Icons.share,
        'label': 'Shared',
        'count': sharedFiles.length,
        'type': 'shared',
        'color': Colors.orange,
      },
      {
        'icon': Icons.folder,
        'label': 'Folders',
        'count': folders.length,
        'type': 'folders',
        'color': Colors.amber,
      },
      {
        'icon': Icons.description,
        'label': 'Docs',
        'count': documents.length,
        'type': 'documents',
        'color': Colors.green,
      },
      {
        'icon': Icons.picture_as_pdf,
        'label': 'PDFs',
        'count': pdfs.length,
        'type': 'pdfs',
        'color': Colors.red,
      },
      {
        'icon': Icons.image,
        'label': 'Images',
        'count': images.length,
        'type': 'images',
        'color': Colors.purple,
      },
      {
        'icon': Icons.videocam,
        'label': 'Videos',
        'count': videos.length,
        'type': 'videos',
        'color': Colors.teal,
      },
      {
        'icon': Icons.audiotrack,
        'label': 'Audio',
        'count': audio.length,
        'type': 'audio',
        'color': Colors.pink,
      },
      {
        'icon': Icons.device_unknown,
        'label': 'Other',
        'count': other.length,
        'type': 'other',
        'color': Colors.grey,
      },
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 2),
      child: Column(
        children: [
          Container(
            height: 56, // Slightly reduced
            margin: const EdgeInsets.only(top: 2, bottom: 4), // Reduced top margin
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final item = items[index];
                final itemType = item['type'] as String?;
                final isActive = itemType != null ? _activeTypeFilter == itemType : _activeTypeFilter == null;
                final count = item['count'] as int;
                final iconColor = item['color'] as Color;
                
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      if (itemType == null) {
                        _activeTypeFilter = null;
                      } else if (_activeTypeFilter == itemType) {
                        // Toggle off if already selected
                        _activeTypeFilter = null;
                      } else {
                        // Select the new filter
                        _activeTypeFilter = itemType;
                      }
                      _applyFilters();
                    });
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 55, // Slightly increased width for labels
                    decoration: BoxDecoration(
                      color: isActive ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.15) : Theme.of(context).cardColor,
                      borderRadius: BorderRadius.circular(12),
                      border: isActive ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2) : Border.all(color: isDark ? Colors.white12 : Colors.grey.shade200, width: 1),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Icon with badge
                        Expanded(
                          child: Stack(
                            children: [
                              // Icon centered
                              Center(
                                child: Icon(
                                  item['icon'] as IconData, 
                                  size: 18, // Slightly smaller icon
                                  color: isActive ? Theme.of(context).colorScheme.primary : iconColor,
                                ),
                              ),
                              // Expandable badge
                              if (count > 0)
                                Positioned(
                                  top: 0,
                                  right: 0,
                                  child: Container(
                                    constraints: const BoxConstraints(minWidth: 14, minHeight: 14),
                                    padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.8),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: Colors.white, width: 0.5),
                                    ),
                                    child: Text(
                                      count.toString(),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 2),
                        // Label below icon
                        Text(
                          item['label'] as String,
                          style: TextStyle(
                            fontSize: 8, // Very small font
                            fontWeight: FontWeight.w600,
                            color: isActive 
                                ? (isDark ? Colors.white : Theme.of(context).colorScheme.primary) 
                                : (isDark ? Colors.white.withValues(alpha: 0.7) : Colors.grey.shade700),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// --- Video Preview Dialog ---
class _VideoPreviewDialog extends StatefulWidget {
  final String? url;
  final String name;
  const _VideoPreviewDialog({required this.url, required this.name});
  @override
  State<_VideoPreviewDialog> createState() => _VideoPreviewDialogState();
}

class _VideoPreviewDialogState extends State<_VideoPreviewDialog> {
  VideoPlayerController? _controller;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.url != null) {
      _controller = VideoPlayerController.networkUrl(Uri.parse(widget.url!))
        ..initialize().then((_) {
          setState(() => _isLoading = false);
          _controller!.play();
        }).catchError((e) {
          setState(() {
            _error = 'Failed to load video.';
            _isLoading = false;
          });
        });
    } else {
      _error = 'No video URL.';
      _isLoading = false;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: SizedBox(
        width: 400,
        height: 400,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Text(widget.name, style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(child: Text(_error!))
                      : AspectRatio(
                          aspectRatio: _controller!.value.aspectRatio,
                          child: VideoPlayer(_controller!),
                        ),
            ),
            if (_controller != null && !_isLoading && _error == null)
              VideoProgressIndicator(_controller!, allowScrubbing: true),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
          ],
        ),
      ),
    );
  }
}

// --- PDF Preview Dialog ---
class _PDFPreviewDialog extends StatefulWidget {
  final String? url;
  final String name;
  const _PDFPreviewDialog({required this.url, required this.name});
  @override
  State<_PDFPreviewDialog> createState() => _PDFPreviewDialogState();
}

class _PDFPreviewDialogState extends State<_PDFPreviewDialog> {
  String? _localPath;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _downloadPdf();
  }

  Future<void> _downloadPdf() async {
    if (widget.url == null) {
      setState(() {
        _error = 'No PDF URL.';
        _isLoading = false;
      });
      return;
    }
    final path = await NetworkUtil.fetchUrlToTempFile(widget.url!, suffix: '.pdf');
    if (mounted) {
      setState(() {
        _localPath = path;
        _isLoading = false;
        if (path == null) _error = 'Failed to load PDF.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: SizedBox(
        width: 400,
        height: 500,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Text(widget.name, style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(child: Text(_error!))
                      : _localPath != null
                          ? PDFView(
                              filePath: _localPath!,
                              enableSwipe: true,
                              swipeHorizontal: false,
                              autoSpacing: true,
                              pageFling: true,
                            )
                          : const Center(child: Text('No PDF file.')),
            ),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
          ],
        ),
      ),
    );
  }
} 