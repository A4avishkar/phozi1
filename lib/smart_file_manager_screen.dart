import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart' as pm;
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:image_picker/image_picker.dart';
import 'models/photo_item.dart';
import 'services/google_oauth2_account_manager.dart';
import 'services/google_photos_service.dart';
import 'services/google_drive_service.dart';
import 'services/cloud_backup_service.dart';
import 'widgets/loading_states.dart';
import 'services/deletion_history_service.dart';
import 'services/index_service.dart';
import 'services/hash_util.dart';
import 'image_viewer_screen.dart';
import 'package:open_filex/open_filex.dart';
import 'services/smart_clean_queue_service.dart';
import 'services/device_data_mapping_service.dart';
import 'services/cloud_data_mapping_service.dart';
import 'services/cloud_data_background_service.dart';

/// Top-level function for isolate: sorts file paths by size/date/name/type.
/// Runs off main thread to avoid blocking UI when folder has many files.
List<String> _sortFilePathsInIsolate((List<Map<String, dynamic>>, String) args) {
  final entries = args.$1;
  final sortBy = args.$2;
  final paths = entries.map((e) => e['path'] as String).toList();
  final isDirMap = {for (final e in entries) e['path'] as String: e['isDir'] as bool};
  paths.sort((a, b) {
    final aIsDir = isDirMap[a] ?? false;
    final bIsDir = isDirMap[b] ?? false;
    if (aIsDir && !bIsDir) return -1;
    if (!aIsDir && bIsDir) return 1;
    if (aIsDir && bIsDir) {
      return a.split('/').last.toLowerCase().compareTo(b.split('/').last.toLowerCase());
    }
    // Both files
    switch (sortBy) {
      case 'size':
        try {
          return File(b).lengthSync().compareTo(File(a).lengthSync());
        } catch (_) {
          return 0;
        }
      case 'date':
        try {
          return File(b).statSync().modified.compareTo(File(a).statSync().modified);
        } catch (_) {
          return 0;
        }
      case 'name':
        return a.split('/').last.toLowerCase().compareTo(b.split('/').last.toLowerCase());
      case 'type':
        return a.split('.').last.toLowerCase().compareTo(b.split('.').last.toLowerCase());
      default:
        return a.split('/').last.toLowerCase().compareTo(b.split('/').last.toLowerCase());
    }
  });
  return paths;
}

class SmartFileManagerScreen extends StatefulWidget {
  /// When true, the screen acts as a folder picker.
  /// Tapping a folder selects/deselects it; long-press navigates into it.
  /// Pops with [List<String>] of selected folder paths when confirmed.
  final bool folderPickerMode;
  final bool filePickerMode;
  /// When true, user can select both folders and files. Pops with
  /// [Map] {'folders': List<String>, 'files': List<String>} when confirmed.
  final bool foldersAndFilesPickerMode;
  final List<String> initialSelectedPaths;
  final List<String> initialSelectedFilePaths;

  const SmartFileManagerScreen({
    super.key,
    this.folderPickerMode = false,
    this.filePickerMode = false,
    this.foldersAndFilesPickerMode = false,
    this.initialSelectedPaths = const [],
    this.initialSelectedFilePaths = const [],
  });

  @override
  State<SmartFileManagerScreen> createState() => _SmartFileManagerScreenState();
}

class _SmartFileManagerScreenState extends State<SmartFileManagerScreen>
    with TickerProviderStateMixin {
  // File management
  List<FileSystemEntity> _allFiles = [];
  List<FileSystemEntity> _filteredFiles = [];
  List<Directory> _directories = [];
  
  // UI state
  bool _isLoading = true;
  String? _error;
  final String _selectedView = 'list'; // 'grid', 'list', 'details'
  String _selectedSort = 'size'; // 'size', 'date', 'name', 'type'
  final bool _showHiddenFiles = false;
  
  // Selection mode
  bool _selectMode = false;
  Set<FileSystemEntity> _selectedItems = {};
  
  // Search
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  
  // Selection summary size
  int _selectedSize = 0;
  
  // Cloud backup status
  final Map<String, bool> _cloudBackupStatus = {};
  bool _isCheckingCloud = false;
  bool _isRefreshingIndex = false;
  bool _showSearchBar = false;
  
  // Controllers
  late TabController _tabController;
  late ScrollController _scrollController;

  // File manager navigation
  Directory? _currentDir;
  final List<Directory> _dirStack = [];
  List<FileSystemEntity> _currentEntries = [];
  int _dirLoadToken = 0; // cancellation token for async loads
  Timer? _searchDebounce;
  bool _isNavigating = false;


  // Folder/File picker mode state
  final Set<String> _pickerSelectedPaths = {};
  final Set<String> _pickerSelectedFilePaths = {};

  bool get _isFolderPickerActive =>
      widget.folderPickerMode || widget.foldersAndFilesPickerMode;
  bool get _isFilePickerActive =>
      widget.filePickerMode || widget.foldersAndFilesPickerMode;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 1, vsync: this);
    _scrollController = ScrollController();
    // Pre-populate picker selections from initialSelectedPaths
    _pickerSelectedPaths.addAll(widget.initialSelectedPaths);
    _pickerSelectedFilePaths.addAll(widget.initialSelectedFilePaths);
    _fetchFiles();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _scrollController.dispose();
    _searchController.dispose();
    _searchDebounce?.cancel();
    super.dispose();
  }

  Future<void> _fetchFiles() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      // Request permissions
      final photoPermission = await Permission.photos.request();
      final storagePermission = await Permission.storage.request();
      
      if (!photoPermission.isGranted && !storagePermission.isGranted) {
        setState(() {
          _error = 'Storage permission required to access files';
          _isLoading = false;
        });
        return;
      }

      // Get app directories
      final appDir = await getApplicationDocumentsDirectory();
      if (!mounted) return;

      final externalDir = await getExternalStorageDirectory();
      final tempDir = await getTemporaryDirectory();
      
      // Get media directories
      final mediaDir = Directory('/storage/emulated/0/DCIM');
      final downloadsDir = Directory('/storage/emulated/0/Download');
      
      List<Directory> allDirs = [appDir];
      if (externalDir != null) allDirs.add(externalDir);
      if (tempDir != null) allDirs.add(tempDir);
      
      // Add system directories if accessible
      if (await mediaDir.exists()) allDirs.add(mediaDir);
      if (await downloadsDir.exists()) allDirs.add(downloadsDir);
      
      if (!mounted) return;
      setState(() {
        _directories = allDirs;
      });

      // Initialize file-manager root as device root or first accessible dir
      _currentDir = await _pickInitialRoot(allDirs);
      final dir = _currentDir;
      if (dir != null) await _loadDirectory(dir);

      if (!mounted) return;
      setState(() {
        _allFiles = const [];
        _filteredFiles = const [];
        _isLoading = false;
      });
      // Initialize local index once
      try { await IndexService().init(); } catch (_) {}
      _checkCloudBackupStatus();
      
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to load files: $e';
          _isLoading = false;
        });
      }

    }
  }

  Future<List<FileSystemEntity>> _getFilesRecursively(Directory dir) async {
    List<FileSystemEntity> files = [];
    try {
      final entities = await dir.list().toList();
      for (final entity in entities) {
        if (entity is File) {
          files.add(entity);
        } else if (entity is Directory) {
          try {
            final subFiles = await _getFilesRecursively(entity);
            files.addAll(subFiles);
          } catch (e) {
            // Skip inaccessible directories
          }
        }
      }
    } catch (e) {
      // Skip inaccessible directories
    }
    return files;
  }

  Future<List<FileSystemEntity>> _getFilesAndFoldersRecursively(Directory dir) async {
    List<FileSystemEntity> entities = [];
    try {
      final items = await dir.list().toList();
      for (final item in items) {
        if (item is File) {
          entities.add(item);
        } else if (item is Directory) {
          // Add the directory itself
          entities.add(item);
          try {
            // Also add its contents recursively
            final subEntities = await _getFilesAndFoldersRecursively(item);
            entities.addAll(subEntities);
          } catch (e) {
            // Skip inaccessible directories
          }
        }
      }
    } catch (e) {
      // Skip inaccessible directories
    }
    return entities;
  }

  Future<Directory> _pickInitialRoot(List<Directory> dirs) async {
    // Prefer '/storage/emulated/0' if available
    final deviceRoot = Directory('/storage/emulated/0');
    if (await deviceRoot.exists()) return deviceRoot;
    // Fallback to first known directory
    return dirs.first;
  }

  Future<void> _loadDirectory(Directory dir) async {
    try {
      final myToken = ++_dirLoadToken;
      
      // Show directory immediately without waiting for sorting
      final items = await dir.list().toList();
      
      // Quick filter by search query only
      List<FileSystemEntity> filtered = items.where((e) {
        if (_searchQuery.isEmpty) return true;
        return e.path.toLowerCase().contains(_searchQuery.toLowerCase());
      }).toList();

      // Update UI immediately with unsorted results
      if (!mounted || myToken != _dirLoadToken) return;
      setState(() {
        _currentDir = dir;
        _currentEntries = filtered;
      });

      // Sort in background isolate to avoid blocking UI (size/date use sync I/O)
      final sortBy = _selectedSort;
      final entriesForIsolate = filtered.map((e) => {
        'path': e.path,
        'isDir': e is Directory,
      }).toList();
      final sortedPaths = await compute(_sortFilePathsInIsolate, (entriesForIsolate, sortBy));
      final pathToEntity = {for (final e in filtered) e.path: e};
      final sortedEntities = sortedPaths
          .map((p) => pathToEntity[p])
          .whereType<FileSystemEntity>()
          .toList();

      // Update with sorted results (only if user hasn't navigated away)
      if (!mounted || myToken != _dirLoadToken) return;
      setState(() {
        _currentEntries = sortedEntities;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Failed to open directory: $e';
      });
    }
  }

  // Removed previous _dirContainsTypeShallow helper to avoid extra
  // filesystem traversal per directory; Photos/Videos tabs are now
  // built directly from file extensions in the current listing.

  Future<void> _openFolder(Directory dir) async {
    if (_isNavigating) return;
    _isNavigating = true;
    try {
      final cur = _currentDir;
      if (cur != null) _dirStack.add(cur);
      await _loadDirectory(dir);
    } finally {
      if (mounted) setState(() => _isNavigating = false);
    }
  }


  Future<void> _goUp() async {
    if (_isNavigating) return;
    _isNavigating = true;
    try {
      if (_dirStack.isNotEmpty) {
        final prev = _dirStack.removeLast();
        await _loadDirectory(prev);
      } else {
        final cur = _currentDir;
        if (cur != null && cur.parent.path != cur.path) {
          await _loadDirectory(cur.parent);
        }
      }
    } finally {
      if (mounted) setState(() => _isNavigating = false);
    }
  }


  Future<int> _calculateDirectorySize(Directory dir) async {
    int totalSize = 0;
    try {
      final entities = await dir.list().toList();
      for (final entity in entities) {
        if (entity is File) {
          try {
            totalSize += entity.lengthSync();
          } catch (e) {
            // Skip files that can't be accessed
          }
        } else if (entity is Directory) {
          try {
            totalSize += await _calculateDirectorySize(entity);
          } catch (e) {
            // Skip inaccessible directories
          }
        }
      }
    } catch (e) {
      // Skip inaccessible directories
    }
    return totalSize;
  }

  Future<void> _checkCloudBackupStatus() async {
    setState(() {
      _isCheckingCloud = true;
    });

    try {
      final accountManager = GoogleOAuth2AccountManager();
      final accounts = accountManager.accounts;
      
      if (accounts.isEmpty) {
        // No cloud accounts, mark all as not backed up
        for (final file in _allFiles) {
          if (file is File) {
            _cloudBackupStatus[file.path] = false;
          }
        }
        return;
      }

      // Prefer local index; only fallback to API if needed (small subset)
      final accountIds = accounts.map((a) => a.email).toList();
      final providers = ['photos','drive'];
      int checked = 0;
      for (final entity in _allFiles) {
        if (checked >= 200) break; // cap initial checks
        if (entity is File) {
          try {
            final fast = await HashUtil.computeFastFingerprint(entity);
            final matches = await IndexService().findByFastOrFull(
              accountId: accountIds.isNotEmpty ? accountIds.first : '',
              provider: 'drive',
              fastFingerprint: fast,
            );
            bool backed = matches.isNotEmpty;
            if (!backed) {
              // Try across providers and accounts
              for (final provider in providers) {
                for (final accountId in accountIds) {
                  final m = await IndexService().findByFastOrFull(
                    accountId: accountId,
                    provider: provider,
                    fastFingerprint: fast,
                  );
                  if (m.isNotEmpty) { backed = true; break; }
                }
                if (backed) break;
              }
            }
            _cloudBackupStatus[entity.path] = backed;
            checked++;
          } catch (_) {
            _cloudBackupStatus[entity.path] = false;
          }
        }
      }
    } catch (e) {
      debugPrint('Error checking cloud backup status: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isCheckingCloud = false;
        });
      }
    }

  }

  Future<bool> _checkFileInCloud(File file, List<dynamic> accounts) async {
    try {
      final fileName = file.path.split('/').last;
      final fileSize = file.lengthSync();
      
      // Check Google Photos
      for (final account in accounts) {
        try {
          final googleApiService = GooglePhotosService();
          final photos = await googleApiService.getPhotos(account);
          
          for (final photo in photos) {
            if (photo['filename'] == fileName) {
              final photoSize = int.tryParse(photo['mediaMetadata']?['size']?.toString() ?? '0') ?? 0;
              if ((photoSize - fileSize).abs() < 1024) { // Within 1KB difference
                return true;
              }
            }
          }
        } catch (e) {
          // Skip this account if there's an error
        }
      }
      
      return false;
    } catch (e) {
      return false;
    }
  }

  /// Check if a folder and all its contents are backed up in the cloud
  Future<bool> _checkFolderInCloud(Directory folder, List<dynamic> accounts) async {
    try {
      final cloudBackupService = CloudBackupService();
      
      for (final account in accounts) {
        try {
          // Check if folder exists in Google Drive with all contents
          final hasBackup = await cloudBackupService.checkFolderInDrive(folder.path, account);
          if (hasBackup) {
            return true;
          }
        } catch (e) {
          // Skip this account if there's an error
        }
      }
      
      return false;
    } catch (e) {
      return false;
    }
  }

  void _filterFiles() {
    List<FileSystemEntity> filtered = _allFiles;
    
    // Apply search filter
    if (_searchQuery.isNotEmpty) {
      filtered = filtered.where((entity) {
        if (entity is File) {
          return entity.path.toLowerCase().contains(_searchQuery.toLowerCase());
        } else if (entity is Directory) {
          return entity.path.toLowerCase().contains(_searchQuery.toLowerCase());
        }
        return false;
      }).toList();
    }
    
    // Apply sorting
    filtered.sort((a, b) {
      if (a is File && b is File) {
        switch (_selectedSort) {
          case 'size':
            return b.lengthSync().compareTo(a.lengthSync());
          case 'date':
            return b.statSync().modified.compareTo(a.statSync().modified);
          case 'name':
            return a.path.split('/').last.compareTo(b.path.split('/').last);
          case 'type':
            return a.path.split('.').last.compareTo(b.path.split('.').last);
          default:
            return 0;
        }
      } else if (a is Directory && b is Directory) {
        switch (_selectedSort) {
          case 'size':
            // For directories, we'll need to calculate size asynchronously
            return a.path.split('/').last.compareTo(b.path.split('/').last);
          case 'date':
            return b.statSync().modified.compareTo(a.statSync().modified);
          case 'name':
            return a.path.split('/').last.compareTo(b.path.split('/').last);
          case 'type':
            return 'folder'.compareTo('folder');
          default:
            return 0;
        }
      } else if (a is Directory) {
        return -1; // Directories come first
      } else {
        return 1; // Files come after directories
      }
    });
    
    setState(() {
      _filteredFiles = filtered;
    });
  }


  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () async {
      if (!mounted) return;
      setState(() {
        _searchQuery = value;
      });
      final dir = _currentDir;
      if (dir != null) {
        await _loadDirectory(dir);
      } else {
        _filterFiles();
      }
    });
  }

  void _toggleSelection(FileSystemEntity file) {
    if (mounted) {
      setState(() {
        if (_selectedItems.contains(file)) {
          _selectedItems.remove(file);
        } else {
          _selectedItems.add(file);
        }
        _updateSelectedSize();
      });
    }

  }

  void _updateSelectedSize() {
    _selectedSize = 0;
    for (final entity in _selectedItems) {
      if (entity is File) {
        try {
          _selectedSize += entity.lengthSync();
        } catch (e) {
          // Skip files that can't be accessed
        }
      } else if (entity is Directory) {
        try {
          // Calculate directory size recursively
          _calculateDirectorySize(entity).then((size) {
            _selectedSize += size;
            setState(() {});
          });
        } catch (e) {
          // Skip directories that can't be accessed
        }
      }
    }
    setState(() {});
  }

  void _selectAll() {
    if (mounted) {
      setState(() {
        _selectedItems = Set.from(_filteredFiles);
        _updateSelectedSize();
      });
    }

  }

  void _clearSelection() {
    if (mounted) {
      setState(() {
        _selectedItems.clear();
        _selectedSize = 0;
      });
    }

  }

  Future<void> _smartDelete() async {
    if (_selectedItems.isEmpty) return;

    // For bulk operations (10+ files), offer background processing
    final fileCount = _selectedItems.whereType<File>().length;
    if (fileCount >= 10) {
      final useBackground = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Bulk Deletion'),
          content: Text(
            'You selected $fileCount files. Would you like to continue in background?\n\n'
            'Background mode allows you to close the app while files are being backed up and deleted.'
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Foreground'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Background'),
            ),
          ],
        ),
      );

      if (useBackground == true) {
        await _startBackgroundSmartDelete();
        return;
      }
    }

    // Foreground smart delete (original logic with enhancements)
    await _foregroundSmartDelete();
  }

  /// Start background smart delete process
  Future<void> _startBackgroundSmartDelete() async {
    try {
      // Show progress
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Adding files to background queue...'),
          backgroundColor: Colors.blue,
        ),
      );

      // Add files to queue
      final filePaths = _selectedItems
          .whereType<File>()
          .map((f) => f.path)
          .toList();

      await SmartCleanQueueService().addToQueue(filePaths);

      // Schedule background task
      await CloudDataBackgroundService.scheduleSmartCleanTask();

      // Clear selection
      setState(() {
        _selectedItems.clear();
        _selectMode = false;
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${filePaths.length} files queued for background deletion'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to queue files: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Foreground smart delete with fingerprint verification
  Future<void> _foregroundSmartDelete() async {
    final files = _selectedItems.whereType<File>().toList();
    if (files.isEmpty) return;

    // Show progress
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text('Verifying ${files.length} files...'),
          ],
        ),
      ),
    );

    try {
      // Get current account
      final accountManager = GoogleOAuth2AccountManager();
      await accountManager.loadAccounts();
      if (accountManager.accounts.isEmpty) {
        if (!mounted) return;
        Navigator.pop(context);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please connect a Google account first'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }

      final currentAccount = accountManager.accounts.first;
      final deviceMappingService = DeviceDataMappingService();
      final cloudMappingService = CloudDataMappingService();

      final safeToDelete = <File>[];
      final needBackup = <File>[];

      // Check each file with fingerprint verification
      for (final file in files) {
        try {
          // Step 1: Ensure fingerprint exists in device mapping
          final fingerprint = await deviceMappingService.ensureFingerprintExists(file);

          // Step 2: Check if fingerprint exists in cloud for current account
          final existsInCloud = await cloudMappingService.checkCloudFingerprintExists(
            fingerprint: fingerprint,
            accountId: currentAccount.email,
          );

          if (existsInCloud) {
            safeToDelete.add(file);
          } else {
            needBackup.add(file);
          }
        } catch (e) {
          debugPrint('[SMART_DELETE] Error checking file ${file.path}: $e');
          needBackup.add(file); // Be safe, assume needs backup if error
        }
      }

      if (!mounted) return;
      Navigator.pop(context); // Close progress

      // Show results
      if (needBackup.isNotEmpty) {
        final result = await _showSmartDeleteDialog(needBackup.cast<FileSystemEntity>());
        if (result == 'backup') {
          await _backupAndDelete(needBackup.cast<FileSystemEntity>());
        } else if (result == 'delete') {
          await _deleteFiles(needBackup.cast<FileSystemEntity>());
        }
      }

      if (safeToDelete.isNotEmpty) {
        await _deleteFiles(safeToDelete.cast<FileSystemEntity>());
      }

      // Log deletion history
      if (files.isNotEmpty) {
        try {
          await DeletionHistoryService().init();
          final items = await DeletionHistoryService().buildItemsForFiles(files);
          final folderLabel = files.length == 1
              ? files.first.parent.path.split('/').last
              : 'Multiple Items';
          await DeletionHistoryService().logFolderDeletion(
            folderLabel: folderLabel,
            rootPath: files.first.parent.path,
            deletedAtMs: DateTime.now().millisecondsSinceEpoch,
            items: items,
          );
        } catch (e) {
          // non-fatal
        }
      }
    } catch (e) {
      if (!mounted) return;
      Navigator.pop(context);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Smart delete failed: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<String?> _showSmartDeleteDialog(List<FileSystemEntity> files) async {
    final totalSize = files.fold<int>(0, (sum, file) {
      if (file is File) {
        try {
          return sum + file.lengthSync();
        } catch (e) {
          return sum;
        }
      }
      return sum;
    });
    
    final sizeMB = (totalSize / (1024 * 1024)).toStringAsFixed(1);
    
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('⚠️ No Cloud Backup Found'),
        content: Text(
          '${files.length} file(s) ($sizeMB MB) don\'t have cloud backup.\n\n'
          'What would you like to do?'
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'cancel'),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'delete'),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete Anyway'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, 'backup'),
            child: const Text('Backup & Delete'),
          ),
        ],
      ),
    );
  }

  Future<void> _backupAndDelete(List<FileSystemEntity> files) async {
    // Show progress dialog
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text('Backing up ${files.length} files to cloud...'),
            const SizedBox(height: 8),
            const Text('This may take a while depending on file sizes'),
          ],
        ),
      ),
    );

    try {
      final cloudBackupService = CloudBackupService();
      int backupSuccessCount = 0;
      int backupFailedCount = 0;
      
      // Backup each file and folder
      for (int i = 0; i < files.length; i++) {
        final entity = files[i];
        if (entity is File) {
          try {
            final parentName = entity.parent.path.split('/').last;
            final success = await cloudBackupService.backupFile(
              entity,
              subfolderName: parentName,
            );
            if (success) {
              backupSuccessCount++;
              // Update cloud backup status
              _cloudBackupStatus[entity.path] = true;
            } else {
              backupFailedCount++;
            }
          } catch (e) {
            backupFailedCount++;
            debugPrint('Failed to backup file ${entity.path}: $e');
          }
        } else if (entity is Directory) {
          try {
            // For folders, we need to backup all contents
            final success = await _backupFolderContents(entity);
            if (success) {
              backupSuccessCount++;
              // Update cloud backup status
              _cloudBackupStatus[entity.path] = true;
            } else {
              backupFailedCount++;
            }
          } catch (e) {
            backupFailedCount++;
            debugPrint('Failed to backup folder ${entity.path}: $e');
          }
        }
      }

      
      if (mounted) Navigator.pop(context); // Close progress dialog

      
      // Show backup results
      if (backupFailedCount > 0) {
        if (!mounted) return;
        final result = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Backup Results'),
            content: Text(
              'Successfully backed up: $backupSuccessCount files\n'
              'Failed to backup: $backupFailedCount files\n\n'
              'Do you want to delete the successfully backed up files?'
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Delete Backed Up Files'),
              ),
            ],
          ),
        );
        
        if (result == true) {
          // Delete only the successfully backed up files
          final successfulFiles = files.where((f) => 
            f is File && _cloudBackupStatus[f.path] == true
          ).toList();
          await _deleteFiles(successfulFiles);
        }
      } else {
        // All files backed up successfully, delete them all
        await _deleteFiles(files);
      }
      
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Backup completed: $backupSuccessCount successful, $backupFailedCount failed',
          ),
          backgroundColor: backupFailedCount > 0 ? Colors.orange : Colors.green,
        ),
      );
    } catch (e) {
      // Ensure any progress dialog is closed before showing the error.
      if (!mounted) return;
      Navigator.pop(context, true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Backup failed: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  /// Recalculate view after deletions or major changes.
  /// Currently this just reloads the current directory (if any) so the
  /// file list reflects the latest state.
  void _analyzeSpace() {
    final dir = _currentDir;
    if (dir != null) {
      _loadDirectory(dir);
    } else {
      _filterFiles();
    }
  }

  Future<void> _deleteFiles(List<FileSystemEntity> entities) async {
    int deletedCount = 0;
    
    for (final entity in entities) {
      if (entity is File) {
        try {
          await entity.delete();
          deletedCount++;
          _cloudBackupStatus.remove(entity.path);
        } catch (e) {
          debugPrint('Failed to delete file ${entity.path}: $e');
        }
      } else if (entity is Directory) {
        try {
          // Delete directory and all its contents recursively
          await _deleteDirectoryRecursively(entity);
          deletedCount++;
          _cloudBackupStatus.remove(entity.path);
        } catch (e) {
          debugPrint('Failed to delete directory ${entity.path}: $e');
        }
      }
    }
    
    // Clear selection
    _selectedItems.clear();
    setState(() => _selectMode = false);
    
    // Refresh the current directory to update the file list
    final dir = _currentDir;
    if (dir != null) {
      await _loadDirectory(dir);
    } else {
      await _fetchFiles();
    }
    
    _analyzeSpace();
    _updateSelectedSize();
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$deletedCount items deleted successfully')),
      );
    }
  }

  Future<void> _deleteDirectoryRecursively(Directory dir) async {
    try {
      final entities = await dir.list().toList();
      for (final entity in entities) {
        if (entity is File) {
          await entity.delete();
        } else if (entity is Directory) {
          await _deleteDirectoryRecursively(entity);
        }
      }
      await dir.delete();
    } catch (e) {
      debugPrint('Error deleting directory recursively: $e');
      rethrow;
    }
  }

  Future<bool> _backupFolderContents(Directory folder, {String? rootFolderName}) async {
    try {
      final cloudBackupService = CloudBackupService();
      final entities = await folder.list().toList();
      int backupSuccessCount = 0;
      int totalFiles = 0;
      // Use the top-level folder name so everything goes under one Drive folder
      final effectiveRootName =
          rootFolderName ?? folder.path.split('/').last;
      
      for (final entity in entities) {
        if (entity is File) {
          totalFiles++;
          try {
            final success = await cloudBackupService.backupFile(
              entity,
              subfolderName: effectiveRootName,
            );
            if (success) {
              backupSuccessCount++;
            }
          } catch (e) {
            debugPrint('Failed to backup file ${entity.path}: $e');
          }
        } else if (entity is Directory) {
          // Recursively backup subdirectories
          final subSuccess = await _backupFolderContents(
            entity,
            rootFolderName: effectiveRootName,
          );
          if (subSuccess) {
            backupSuccessCount++;
          }
          totalFiles++;
        }
      }
      
      // Consider backup successful if at least 90% of files were backed up
      return backupSuccessCount >= (totalFiles * 0.9);
    } catch (e) {
      debugPrint('Error backing up folder contents: $e');
      return false;
    }
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String _getFileIcon(String filePath) {
    final extension = filePath.split('.').last.toLowerCase();
    
    if (['jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp'].contains(extension)) {
      return '🖼️';
    } else if (['mp4', 'avi', 'mov', 'mkv', 'wmv', 'flv'].contains(extension)) {
      return '🎥';
    } else if (['pdf', 'doc', 'docx', 'txt', 'rtf'].contains(extension)) {
      return '📄';
    } else if (['mp3', 'wav', 'aac', 'flac'].contains(extension)) {
      return '🎵';
    } else if (['zip', 'rar', '7z', 'tar'].contains(extension)) {
      return '📦';
    }
    return '📁';
  }

  Widget _buildThumbnailOrIcon(File file) {
    final ext = file.path.split('.').last.toLowerCase();
    final isImage = ['jpg','jpeg','png','gif','bmp','webp'].contains(ext);
    if (isImage) {
      return ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(7)),
        child: Image.file(
          file,
          fit: BoxFit.cover,
          errorBuilder: (c, e, s) => Center(child: Text(_getFileIcon(file.path), style: const TextStyle(fontSize: 28))),
        ),
      );
    }
    return Center(child: Text(_getFileIcon(file.path), style: const TextStyle(fontSize: 28)));
  }

  Future<void> _openEntity(FileSystemEntity entity) async {
    if (entity is! File) return;
    final ext = entity.path.split('.').last.toLowerCase();
    final isImage = ['jpg','jpeg','png','gif','bmp','webp'].contains(ext);
    if (isImage) {
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (context) => ImageViewerScreen(imageFile: entity)),
      );
      return;
    }
    await OpenFilex.open(entity.path);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    
    return Scaffold(
      extendBodyBehindAppBar: false,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(70),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? [const Color(0xFF1A1D2E), const Color(0xFF0F1117)]
                  : [const Color(0xFF212121), const Color(0xFF323232)],
            ),
          ),
          child: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.foldersAndFilesPickerMode
                      ? 'Select Folders & Files'
                      : widget.folderPickerMode
                          ? 'Select Folders'
                          : _isFilePickerActive
                              ? 'Select Files'
                              : 'Smart File Manager',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (widget.foldersAndFilesPickerMode)
                  Text(
                    '${_pickerSelectedPaths.length} folder${_pickerSelectedPaths.length == 1 ? '' : 's'}, ${_pickerSelectedFilePaths.length} file${_pickerSelectedFilePaths.length == 1 ? '' : 's'}',
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  )
                else if (widget.folderPickerMode)
                  Text(
                    '${_pickerSelectedPaths.length} folder${_pickerSelectedPaths.length == 1 ? '' : 's'} selected',
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  )
                else if (_isFilePickerActive)
                  Text(
                    '${_pickerSelectedFilePaths.length} file${_pickerSelectedFilePaths.length == 1 ? '' : 's'} selected',
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  )
                else if (_selectMode)
                  Text(
                    '${_selectedItems.length} item${_selectedItems.length != 1 ? "s" : ""} selected • ${_formatFileSize(_selectedSize)}',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                    ),
                  ),
              ],
            ),
            actions: [
              if (widget.folderPickerMode || _isFilePickerActive || widget.foldersAndFilesPickerMode) ...[
                TextButton(
                  onPressed: (widget.foldersAndFilesPickerMode &&
                              _pickerSelectedPaths.isEmpty &&
                              _pickerSelectedFilePaths.isEmpty) ||
                          (widget.folderPickerMode && _pickerSelectedPaths.isEmpty) ||
                          (_isFilePickerActive && _pickerSelectedFilePaths.isEmpty)
                      ? null
                      : () {
                          if (widget.foldersAndFilesPickerMode) {
                            Navigator.pop(context, {
                              'folders': _pickerSelectedPaths.toList(),
                              'files': _pickerSelectedFilePaths.toList(),
                            });
                          } else if (widget.folderPickerMode) {
                            Navigator.pop(context, _pickerSelectedPaths.toList());
                          } else {
                            Navigator.pop(context, _pickerSelectedFilePaths.toList());
                          }
                        },
                  child: Text(
                    'Done',
                    style: TextStyle(
                      color: (widget.foldersAndFilesPickerMode &&
                                  _pickerSelectedPaths.isEmpty &&
                                  _pickerSelectedFilePaths.isEmpty) ||
                              (widget.folderPickerMode && _pickerSelectedPaths.isEmpty) ||
                              (_isFilePickerActive && _pickerSelectedFilePaths.isEmpty)
                          ? Colors.white24
                          : Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
              ] else if (_selectMode) ...[
                IconButton(
                  onPressed: _clearSelection,
                  icon: const Icon(Icons.clear, color: Colors.white),
                  tooltip: 'Clear Selection',
                ),
              ],
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: IconButton(
                  onPressed: () => setState(() => _showSearchBar = !_showSearchBar),
                  icon: Icon(
                    _showSearchBar ? Icons.search_off : Icons.search,
                    color: Colors.white,
                  ),
                  tooltip: 'Search',
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.sort, color: Colors.white),
                onSelected: (value) async {
                  setState(() { _selectedSort = value; });
                  final dir = _currentDir;
                  if (dir != null) {
                    await _loadDirectory(dir);
                  } else {
                    _filterFiles();
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'size', child: Text('📊 Sort by Size')),
                  PopupMenuItem(value: 'date', child: Text('📅 Sort by Date')),
                  PopupMenuItem(value: 'name', child: Text('🔤 Sort by Name')),
                  PopupMenuItem(value: 'type', child: Text('📁 Sort by Type')),
                ],
              ),
              const SizedBox(width: 8),
            ],

          ),
        ),
      ),
      body: Column(
        children: [

          // Modern Search Bar
          if (_showSearchBar)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: TextField(
                controller: _searchController,
                style: TextStyle(color: isDark ? Colors.white : Colors.black87),
                decoration: InputDecoration(
                  hintText: 'Search files and folders...',
                  hintStyle: TextStyle(color: Colors.grey.shade500),
                  prefixIcon: const Icon(Icons.search, color: Color(0xFF2C2C2C)),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, color: Colors.grey),
                          onPressed: () {
                            _searchController.clear();
                            _onSearchChanged('');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: isDark ? const Color(0xFF2C2C2C) : Colors.grey.shade100,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: Color(0xFF2C2C2C), width: 2),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                ),
                onChanged: _onSearchChanged,
              ),
            ),

          // Modern Cloud Status Indicator
          if (_isCheckingCloud)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              padding: const EdgeInsets.all (16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [const Color(0xFF2C2C2C).withValues(alpha: 0.1), const Color(0xFF323232).withValues(alpha: 0.1)],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFF2C2C2C).withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF2C2C2C)),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Text(
                    'Checking cloud backup status...',
                    style: TextStyle(
                      color: isDark ? Colors.white70 : Colors.black87,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          
          // Modern Cloud Backup Summary
          if (!_isCheckingCloud && _cloudBackupStatus.isNotEmpty)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                    ? [const Color(0xFF1A1D2E), const Color(0xFF0F1117)]
                    : [const Color(0xFF212121), const Color(0xFF323232)],
                ),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.3),
                    blurRadius: 15,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.cloud_done, color: Colors.white, size: 28),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Cloud Backup Status',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${_cloudBackupStatus.values.where((v) => v).length} backed up',
                                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${_cloudBackupStatus.values.where((v) => !v).length} need backup',
                                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          
          // Modern Selection Summary
          if (_selectedItems.isNotEmpty)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                    ? [const Color(0xFF1A1D2E), const Color(0xFF0F1117)]
                    : [const Color(0xFFEF5350), const Color(0xFFE53935)],
                ),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFE53935).withValues(alpha: 0.3),
                    blurRadius: 15,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.check_circle, color: Colors.white, size: 28),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_selectedItems.length} item${_selectedItems.length != 1 ? "s" : ""} selected',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _formatFileSize(_selectedSize),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: _smartDelete,
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: const [
                              Icon(Icons.cleaning_services, color: Color(0xFFE53935), size: 20),
                              SizedBox(width: 8),
                              Text(
                                'Smart Delete',
                                style: TextStyle(
                                  color: Color(0xFFE53935),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          
          // Main content
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(_error ?? 'Unknown error'),
                            const SizedBox(height: 16),
                            ElevatedButton(
                              onPressed: _fetchFiles,
                              child: const Text('Retry'),
                            ),
                          ],
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () async {
                          final dir = _currentDir;
                          if (dir != null) {
                            await _loadDirectory(dir);
                          } else {
                            await _fetchFiles();
                          }
                        },
                        child: TabBarView(
                          controller: _tabController,
                          physics: const NeverScrollableScrollPhysics(),
                          children: [
                            _buildFileList(_currentDir != null ? _currentEntries : _filteredFiles),
                          ],
                        ),
                      ),
          ),
        ],
      ),
      floatingActionButton: (widget.folderPickerMode || widget.foldersAndFilesPickerMode)
          ? null
          : _selectMode
              ? FloatingActionButton.extended(
                  onPressed: _selectAll,
                  label: const Text('Select All'),
                  icon: const Icon(Icons.select_all),
                )
              : null,
      // Picker mode bottom confirm bar
      bottomNavigationBar: (widget.foldersAndFilesPickerMode &&
                               (_pickerSelectedPaths.isNotEmpty || _pickerSelectedFilePaths.isNotEmpty)) ||
                           (widget.folderPickerMode && _pickerSelectedPaths.isNotEmpty) ||
                           (_isFilePickerActive && _pickerSelectedFilePaths.isNotEmpty)
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: ElevatedButton.icon(
                  onPressed: () {
                    if (widget.foldersAndFilesPickerMode) {
                      Navigator.pop(context, {
                        'folders': _pickerSelectedPaths.toList(),
                        'files': _pickerSelectedFilePaths.toList(),
                      });
                    } else if (widget.folderPickerMode) {
                      Navigator.pop(context, _pickerSelectedPaths.toList());
                    } else {
                      Navigator.pop(context, _pickerSelectedFilePaths.toList());
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF6C63FF),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.check_circle_outline),
                  label: Text(
                    widget.foldersAndFilesPickerMode
                        ? 'Confirm (${_pickerSelectedPaths.length} folder${_pickerSelectedPaths.length == 1 ? '' : 's'}, ${_pickerSelectedFilePaths.length} file${_pickerSelectedFilePaths.length == 1 ? '' : 's'})'
                        : widget.folderPickerMode
                            ? 'Confirm ${_pickerSelectedPaths.length} Folder${_pickerSelectedPaths.length == 1 ? '' : 's'}'
                            : 'Confirm ${_pickerSelectedFilePaths.length} File${_pickerSelectedFilePaths.length == 1 ? '' : 's'}',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
              ),
            )
          : null,
    );
  }

  Future<void> _refreshCloudIndex() async {
    setState(() { _isRefreshingIndex = true; });
    try {
      // Re-check backup status using local index only
      await _checkCloudBackupStatus();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cloud index refreshed')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to refresh index: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() { _isRefreshingIndex = false; });
      }
    }
  }

  Widget _buildFileList(List<FileSystemEntity> files) {
    if (files.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.folder_open, size: 64, color: Colors.grey),
            SizedBox(height: 16),
            Text('No files found', style: TextStyle(fontSize: 18, color: Colors.grey)),
          ],
        ),
      );
    }

    if (_selectedView == 'grid') {
      final width = MediaQuery.of(context).size.width;
      final rawCount = (width / 140).floor();
      final crossAxisCount = rawCount.clamp(2, 6);
      return GridView.builder(
        padding: const EdgeInsets.all(16.0),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: crossAxisCount,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          childAspectRatio: 0.8,
        ),
        itemCount: files.length,
        itemBuilder: (context, index) {
          final entity = files[index];
          if (entity is File) {
            return _buildFileGridItem(entity);
          } else if (entity is Directory) {
            return _buildFolderGridItem(entity);
          }
          return const SizedBox.shrink();
        },
      );
    } else if (_selectedView == 'list') {
      return ListView.builder(
        itemCount: files.length,
        itemBuilder: (context, index) {
          final entity = files[index];
          if (entity is File) {
            return _buildFileListItem(entity);
          } else if (entity is Directory) {
            return _buildFolderListItem(entity);
          }
          return const SizedBox.shrink();
        },
      );
    } else {
      // Details view
      return ListView.builder(
        itemCount: files.length,
        itemBuilder: (context, index) {
          final entity = files[index];
          if (entity is File) {
            return _buildFileDetailItem(entity);
          } else if (entity is Directory) {
            return _buildFolderDetailItem(entity);
          }
          return const SizedBox.shrink();
        },
      );
    }
  }

  Widget _buildFileGridItem(File file) {
    final isSelected = _selectedItems.contains(file);
    final hasBackup = _cloudBackupStatus[file.path] ?? false;
    
    return GestureDetector(
      onTap: () {
        if (_isFilePickerActive) {
          setState(() {
            if (_pickerSelectedFilePaths.contains(file.path)) {
              _pickerSelectedFilePaths.remove(file.path);
            } else {
              _pickerSelectedFilePaths.add(file.path);
            }
          });
        } else if (_selectMode) {
          _toggleSelection(file);
        } else {
          _openEntity(file);
        }
      },
      onLongPress: () {
        if (!_selectMode) {
          setState(() {
            _selectMode = true;
            _selectedItems.add(file);
            _updateSelectedSize();
          });
        }
      },
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: isSelected ? Colors.blue : Colors.grey.shade300,
            width: isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Stack(
          children: [
            Column(
              children: [
                Expanded(
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(7)),
                    ),
                    child: _buildThumbnailOrIcon(file),
                  ),
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(4),
                  decoration: const BoxDecoration(
                    borderRadius: BorderRadius.vertical(bottom: Radius.circular(7)),
                  ),
                  child: Column(
                    children: [
                      Text(
                        file.path.split('/').last,
                        style: const TextStyle(fontSize: 10),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                      ),
                      Text(
                        (() {
                          try {
                            return _formatFileSize(file.lengthSync());
                          } catch (e) {
                            return 'Unknown size';
                          }
                        })(),
                        style: const TextStyle(fontSize: 8, color: Colors.grey),
                      ),

                    ],
                  ),
                ),
              ],
            ),
            // Backup status indicator
            if (hasBackup)
              Positioned(
                top: 4,
                right: 4,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: Colors.green,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.cloud_done,
                    size: 12,
                    color: Colors.white,
                  ),
                ),
              ),
            // Selection indicator
            if (isSelected || (_isFilePickerActive && _pickerSelectedFilePaths.contains(file.path)))
              Positioned(
                top: 4,
                left: 4,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: Colors.blue,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.check,
                    size: 12,
                    color: Colors.white,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFileListItem(File file) {
    final isSelected = _selectedItems.contains(file);
    final hasBackup = _cloudBackupStatus[file.path] ?? false;
    
    return ListTile(
      leading: SizedBox(width: 48, height: 48, child: _buildThumbnailOrIcon(file)),
      title: Text(
        file.path.split('/').last,
        style: TextStyle(
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      subtitle: Text(() {
        try {
          return _formatFileSize(file.lengthSync());
        } catch (e) {
          return 'File not found';
        }
      }()),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasBackup)
            const Icon(Icons.cloud_done, color: Colors.green, size: 16),
          if (_isFilePickerActive)
            Checkbox(
              value: _pickerSelectedFilePaths.contains(file.path),
              onChanged: (_) => setState(() {
                if (_pickerSelectedFilePaths.contains(file.path)) {
                  _pickerSelectedFilePaths.remove(file.path);
                } else {
                  _pickerSelectedFilePaths.add(file.path);
                }
              }),
              activeColor: const Color(0xFF6C63FF),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            )
          else if (isSelected)
            const Icon(Icons.check_circle, color: Colors.blue),
        ],
      ),
      onTap: () {
        if (_isFilePickerActive) {
          setState(() {
            if (_pickerSelectedFilePaths.contains(file.path)) {
              _pickerSelectedFilePaths.remove(file.path);
            } else {
              _pickerSelectedFilePaths.add(file.path);
            }
          });
        } else if (_selectMode) {
          _toggleSelection(file);
        } else {
          _openEntity(file);
        }
      },
      onLongPress: () {
        if (!_selectMode) {
          setState(() {
            _selectMode = true;
            _selectedItems.add(file);
            _updateSelectedSize();
          });
        }
      },
    );
  }

  Widget _buildFileDetailItem(File file) {
    final isSelected = _selectedItems.contains(file);
    final hasBackup = _cloudBackupStatus[file.path] ?? false;
    FileStat? stat;
    try {
      stat = file.statSync();
    } catch (e) {
      // File was deleted
    }
    
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: ListTile(
        leading: SizedBox(width: 56, height: 56, child: _buildThumbnailOrIcon(file)),
        title: Text(
          file.path.split('/').last,
          style: TextStyle(
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(() {
              try {
                return 'Size: ${_formatFileSize(file.lengthSync())}';
              } catch (e) {
                return 'Size: Unknown';
              }
            }()),
            Text('Modified: ${stat?.modified.toString().split('.')[0] ?? 'Unknown'}'),
            Text('Path: ${file.path}'),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasBackup)
              const Icon(Icons.cloud_done, color: Colors.green, size: 20),
            if (_isFilePickerActive)
              Checkbox(
                value: _pickerSelectedFilePaths.contains(file.path),
                onChanged: (_) => setState(() {
                  if (_pickerSelectedFilePaths.contains(file.path)) {
                    _pickerSelectedFilePaths.remove(file.path);
                  } else {
                    _pickerSelectedFilePaths.add(file.path);
                  }
                }),
                activeColor: const Color(0xFF6C63FF),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              )
            else if (isSelected)
              const Icon(Icons.check_circle, color: Colors.blue, size: 20),
          ],
        ),
        onTap: () {
          if (_isFilePickerActive) {
            setState(() {
              if (_pickerSelectedFilePaths.contains(file.path)) {
                _pickerSelectedFilePaths.remove(file.path);
              } else {
                _pickerSelectedFilePaths.add(file.path);
              }
            });
          } else if (_selectMode) {
            _toggleSelection(file);
          } else {
            _openEntity(file);
          }
        },
        onLongPress: () {
          if (!_selectMode) {
            setState(() {
              _selectMode = true;
              _selectedItems.add(file);
              _updateSelectedSize();
            });
          }
        },
      ),
    );
  }

  Widget _buildFolderGridItem(Directory dir) {
    final isSelected = _selectedItems.contains(dir);
    final hasBackup = _cloudBackupStatus[dir.path] ?? false;
    final name = dir.path.split('/').last;
    return GestureDetector(
      onTap: () {
        if (_selectMode) {
          setState(() {
            if (isSelected) {
              _selectedItems.remove(dir);
            } else {
              _selectedItems.add(dir);
            }
          });
        } else {
          _openFolder(dir);
        }
      },
      onLongPress: () {
        if (!_selectMode) {
          setState(() {
            _selectMode = true;
            _selectedItems.add(dir);
          });
        }
      },
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: isSelected ? Colors.blue : Colors.grey.shade300,
            width: isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Stack(
          children: [
            Column(
              children: [
                Expanded(
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: Colors.amber.shade50,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(7)),
                    ),
                    child: const Center(
                      child: Icon(Icons.folder, size: 28, color: Colors.amber),
                    ),
                  ),
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(4),
                  child: Text(
                    name,
                    style: const TextStyle(fontSize: 10),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
            if (hasBackup)
              const Positioned(
                top: 4,
                right: 4,
                child: Icon(Icons.cloud_done, size: 14, color: Colors.green),
              ),
            if (isSelected)
              const Positioned(
                top: 4,
                left: 4,
                child: Icon(Icons.check, size: 14, color: Colors.blue),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFolderListItem(Directory dir) {
    final isSelected = _selectedItems.contains(dir);
    final isPickerSelected = _pickerSelectedPaths.contains(dir.path);
    final hasBackup = _cloudBackupStatus[dir.path] ?? false;
    final name = dir.path.split('/').last;
    return ListTile(
      leading: Icon(
        isPickerSelected ? Icons.folder : Icons.folder,
        color: isPickerSelected ? const Color(0xFF6C63FF) : Colors.amber,
      ),
      title: Text(name,
          style: TextStyle(
            fontWeight: (isSelected || isPickerSelected)
                ? FontWeight.bold
                : FontWeight.normal,
            color: isPickerSelected ? const Color(0xFF6C63FF) : null,
          )),
      subtitle: Text(dir.path, style: const TextStyle(fontSize: 11)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasBackup) const Icon(Icons.cloud_done, color: Colors.green, size: 16),
          if (_isFolderPickerActive)
            Checkbox(
              value: isPickerSelected,
              onChanged: (_) => setState(() {
                if (isPickerSelected) {
                  _pickerSelectedPaths.remove(dir.path);
                } else {
                  _pickerSelectedPaths.add(dir.path);
                }
              }),
              activeColor: const Color(0xFF6C63FF),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            )
          else if (isSelected)
            const Icon(Icons.check_circle, color: Colors.blue),
        ],
      ),
      onTap: () {
        if (_isFolderPickerActive) {
          // In picker mode: tap = navigate into folder (checkbox = select)
          _openFolder(dir);
        } else if (_selectMode) {
          setState(() {
            if (isSelected) {
              _selectedItems.remove(dir);
            } else {
              _selectedItems.add(dir);
            }
          });
        } else {
          _openFolder(dir);
        }
      },
      onLongPress: () {
        if (!_isFolderPickerActive && !_selectMode) {
          setState(() {
            _selectMode = true;
            _selectedItems.add(dir);
          });
        }
      },
    );
  }

  Widget _buildFolderDetailItem(Directory dir) {
    final isSelected = _selectedItems.contains(dir);
    final hasBackup = _cloudBackupStatus[dir.path] ?? false;
    final name = dir.path.split('/').last;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: ListTile(
        leading: const Icon(Icons.folder, color: Colors.amber, size: 28),
        title: Text(name, style: TextStyle(fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
        subtitle: Text('Path: ${dir.path}'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasBackup) const Icon(Icons.cloud_done, color: Colors.green, size: 20),
            if (isSelected) const Icon(Icons.check_circle, color: Colors.blue, size: 20),
          ],
        ),
        onTap: () {
          if (_selectMode) {
            setState(() {
              if (isSelected) {
                _selectedItems.remove(dir);
              } else {
                _selectedItems.add(dir);
              }
            });
          } else {
            _openFolder(dir);
          }
        },
        onLongPress: () {
          if (!_selectMode) {
            setState(() {
              _selectMode = true;
              _selectedItems.add(dir);
            });
          }
        },
      ),
    );
  }
}
