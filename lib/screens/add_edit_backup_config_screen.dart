import 'package:flutter/material.dart';
import 'dart:io';
import '../models/backup_config.dart';
import '../models/photo_folder_info.dart';
import '../services/device_data_mapping_service.dart';
import '../services/device_media_service.dart';
import '../services/google_oauth2_account_manager.dart';
import '../models/google_account.dart';
import '../models/video_album.dart';
import '../smart_file_manager_screen.dart';

/// Screen to add or edit a single backup configuration
class AddEditBackupConfigScreen extends StatefulWidget {
  final BackupConfig? existing;

  const AddEditBackupConfigScreen({super.key, this.existing});

  @override
  State<AddEditBackupConfigScreen> createState() => _AddEditBackupConfigScreenState();
}

class _AddEditBackupConfigScreenState extends State<AddEditBackupConfigScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _mappingService = DeviceDataMappingService();

  // Basic settings
  String _frequency = 'daily';
  String _backupTime = '02:00';
  String _destination = 'google_drive';
  bool _wifiOnly = true;
  bool _chargingOnly = false;

  // File type flags
  bool _includePhotos = false;
  bool _includeVideos = false;
  bool _includeDocuments = false;
  bool _includeOtherFiles = false;

  // Advanced options
  bool _autoDeleteAfterBackup = false;
  bool _saveMetadata = true;
  bool _compressFiles = false;

  // Specific filesystem folder paths
  List<String> _specificFolderPaths = [];
  // Specific filesystem individual file paths
  List<String> _specificFilePaths = [];

  // Account selection per schedule
  bool _useAnyAccount = true;
  List<String> _selectedAccountEmails = [];

  // Per-folder selections
  Map<String, bool> _selectedPhotoFolders = {};
  Map<String, bool> _selectedVideoFolders = {};
  Map<String, bool> _selectedDocumentFolders = {};

  // Folder data
  List<PhotoFolderInfo> _photoFolders = [];
  List<VideoAlbum> _videoFolders = [];
  Map<String, int> _documentFolderCounts = {};

  // Loaded Google accounts
  List<GoogleAccount> _accounts = [];

  bool _loadingFolders = false;

  // Expansion state
  bool _photosExpanded = false;
  bool _videosExpanded = false;
  bool _documentsExpanded = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _nameController.text = e.name;
      _frequency = e.frequency;
      _backupTime = e.backupTime;
      _destination = e.destination;
      _wifiOnly = e.wifiOnly;
      _chargingOnly = e.chargingOnly;
      _includePhotos = e.includePhotos;
      _includeVideos = e.includeVideos;
      _includeDocuments = e.includeDocuments;
      _includeOtherFiles = e.includeOtherFiles;
      _selectedPhotoFolders = Map.from(e.selectedPhotoFolders);
      _selectedVideoFolders = Map.from(e.selectedVideoFolders);
      _selectedDocumentFolders = Map.from(e.selectedDocumentFolders);
      _autoDeleteAfterBackup = e.autoDeleteAfterBackup;
      _saveMetadata = e.saveMetadata;
      _compressFiles = e.compressFiles;
      _specificFolderPaths = List.from(e.specificFolderPaths);
      _specificFilePaths = List.from(e.specificFilePaths);
      _useAnyAccount = e.useAnyAccount;
      _selectedAccountEmails = List.from(e.accountEmails);
    }
    _loadFolders();
    _loadAccounts();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _loadFolders() async {
    setState(() => _loadingFolders = true);
    try {
      // Load photos
      final photos = await _mappingService.getPhotoFolders();
      // Load videos
      final videos = await DeviceMediaService.listVideoAlbumsQuick();
      // Load documents
      final docs = await _discoverDocumentFolders();

      setState(() {
        _photoFolders = photos;
        _videoFolders = videos;
        _documentFolderCounts = docs;

        // Initialise selection maps for new configs
        if (widget.existing == null) {
          // Do not pre-select any folders by default; user chooses explicitly.
          _selectedPhotoFolders = {for (final f in photos) f.name: false};
          _selectedVideoFolders = {for (final f in videos) f.name: false};
          _selectedDocumentFolders = {for (final name in docs.keys) name: false};
        } else {
          // Merge: add any new folders not in saved config
          for (final f in photos) {
            _selectedPhotoFolders.putIfAbsent(f.name, () => _includePhotos);
          }
          for (final f in videos) {
            _selectedVideoFolders.putIfAbsent(f.name, () => _includeVideos);
          }
          for (final name in docs.keys) {
            _selectedDocumentFolders.putIfAbsent(name, () => _includeDocuments);
          }
        }
      });
    } catch (e) {
      debugPrint('Error loading folders: $e');
    } finally {
      if (mounted) setState(() => _loadingFolders = false);
    }
  }

  Future<void> _loadAccounts() async {
    try {
      final mgr = GoogleOAuth2AccountManager();
      await mgr.loadAccounts();
      if (!mounted) return;
      setState(() {
        _accounts = mgr.accounts;
      });
    } catch (e) {
      debugPrint('Error loading accounts: $e');
    }
  }

  Future<Map<String, int>> _discoverDocumentFolders() async {
    if (!Platform.isAndroid) return {};
    const basePath = '/storage/emulated/0';
    final dirs = [
      Directory('$basePath/Download'),
      Directory('$basePath/Downloads'),
      Directory('$basePath/Documents'),
    ];
    final counts = <String, int>{};
    const docExts = {'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt', 'csv'};
    try {
      for (final dir in dirs) {
        if (!await dir.exists()) continue;
        await for (final entity in dir.list(recursive: true, followLinks: false)) {
          if (entity is File) {
            final ext = entity.path.split('.').last.toLowerCase();
            if (docExts.contains(ext)) {
              final parentName = entity.parent.path.split('/').last;
              counts.update(parentName, (v) => v + 1, ifAbsent: () => 1);
            }
          }
          if (counts.length > 30) break;
        }
      }
    } catch (_) {}
    return counts;
  }

  Future<void> _save({bool backupNow = false}) async {
    if (!_formKey.currentState!.validate()) return;

    // Auto-derive top-level flags from folder selections so the saved config
    // is always consistent even if the user never toggled the master switch.
    final effectiveIncludePhotos =
        _includePhotos || _selectedPhotoFolders.values.any((v) => v);
    final effectiveIncludeVideos =
        _includeVideos || _selectedVideoFolders.values.any((v) => v);
    final effectiveIncludeDocuments =
        _includeDocuments || _selectedDocumentFolders.values.any((v) => v);

    // For Google Photos, we allow custom selections now, but we'll show a one-time
    // informational dialog if non-media types are included, so the user
    // knows they won't be uploaded.
    if (_destination == 'google_photos' &&
        (effectiveIncludeDocuments ||
            _includeOtherFiles ||
            _specificFolderPaths.isNotEmpty ||
            _specificFilePaths.isNotEmpty)) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Google Photos Note'),
          content: const Text(
            'Google Photos only stores photos and videos. '
            'External folders, documents, and other file types in this backup '
            'will be scanned, but only the images and videos within them will be uploaded.\n\n'
            'Do you want to proceed?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('CANCEL'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF6C63FF),
                foregroundColor: Colors.white,
              ),
              child: const Text('PROCEED'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

        final config = widget.existing != null
        ? BackupConfig(
            id: widget.existing!.id,
            name: _nameController.text.trim(),
            includePhotos: effectiveIncludePhotos,
            includeVideos: effectiveIncludeVideos,
            includeDocuments: effectiveIncludeDocuments,
            includeOtherFiles: _includeOtherFiles,
            selectedPhotoFolders: _selectedPhotoFolders,
            selectedVideoFolders: _selectedVideoFolders,
            selectedDocumentFolders: _selectedDocumentFolders,
            frequency: _frequency,
            backupTime: _backupTime,
            destination: _destination,
            wifiOnly: _wifiOnly,
            chargingOnly: _chargingOnly,
            isEnabled: widget.existing!.isEnabled,
            autoDeleteAfterBackup: _autoDeleteAfterBackup,
            saveMetadata: _saveMetadata,
            compressFiles: _compressFiles,
            specificFolderPaths: _specificFolderPaths,
            specificFilePaths: _specificFilePaths,
            useAnyAccount: _useAnyAccount,
            accountEmails: _selectedAccountEmails,
            lastRun: widget.existing!.lastRun,
            createdAt: widget.existing!.createdAt,
          )
        : BackupConfig.create(
            name: _nameController.text.trim(),
            includePhotos: effectiveIncludePhotos,
            includeVideos: effectiveIncludeVideos,
            includeDocuments: effectiveIncludeDocuments,
            includeOtherFiles: _includeOtherFiles,
            selectedPhotoFolders: _selectedPhotoFolders,
            selectedVideoFolders: _selectedVideoFolders,
            selectedDocumentFolders: _selectedDocumentFolders,
            frequency: _frequency,
            backupTime: _backupTime,
            destination: _destination,
            wifiOnly: _wifiOnly,
            chargingOnly: _chargingOnly,
            autoDeleteAfterBackup: _autoDeleteAfterBackup,
            saveMetadata: _saveMetadata,
            compressFiles: _compressFiles,
            specificFolderPaths: _specificFolderPaths,
            specificFilePaths: _specificFilePaths,
            useAnyAccount: _useAnyAccount,
            accountEmails: _selectedAccountEmails,
          );

    if (!mounted) return;
    Navigator.pop(context, {'config': config, 'backupNow': backupNow});
  }

  Future<void> _pickTime() async {
    final parts = _backupTime.split(':');
    final hour = int.tryParse(parts[0]) ?? 2;
    final minute = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;

    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: hour, minute: minute),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.dark(
              primary: Color(0xFF6C63FF),
              onPrimary: Colors.white,
              surface: Color(0xFF1A1D2E),
              onSurface: Colors.white,
            ),
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF6C63FF),
              ),
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null && mounted) {
      setState(() {
        _backupTime =
            '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      });
    }
  }

  IconData _photoFolderIcon(String name) {
    final n = name.toLowerCase();
    if (n.contains('camera')) return Icons.camera_alt;
    if (n.contains('whatsapp')) return Icons.chat;
    if (n.contains('screenshot')) return Icons.screenshot;
    if (n.contains('instagram')) return Icons.photo_camera;
    if (n.contains('facebook')) return Icons.facebook;
    if (n.contains('telegram')) return Icons.telegram;
    if (n.contains('download')) return Icons.download;
    return Icons.photo_library;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEdit = widget.existing != null;
    return Scaffold(
      backgroundColor: const Color(0xFF0F1117),
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A1D2E),
        foregroundColor: Colors.white,
        title: Text(isEdit ? 'Edit Backup' : 'New Backup Schedule',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        elevation: 0,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // ── Name ──────────────────────────────────────────────────────
            _card(
              icon: Icons.label_outline,
              title: 'Backup Name',
              child: TextFormField(
                controller: _nameController,
                style: const TextStyle(color: Colors.white),
                decoration: _inputDecoration('e.g. Camera Daily Backup'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Please enter a name' : null,
              ),
            ),
            const SizedBox(height: 16),

            // ── Destination ───────────────────────────────────────────────
            _card(
              icon: Icons.cloud_upload_outlined,
              title: 'Backup Destination',
              child: SegmentedButton<String>(
                style: SegmentedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F1117),
                  selectedBackgroundColor: const Color(0xFF6C63FF),
                  foregroundColor: isDark ? Colors.white70 : Colors.white54,
                  selectedForegroundColor: Colors.white,
                ),
                segments: const [
                  ButtonSegment(
                      value: 'google_drive',
                      label: Text('Google Drive'),
                      icon: Icon(Icons.folder)),
                  ButtonSegment(
                      value: 'google_photos',
                      label: Text('Google Photos'),
                      icon: Icon(Icons.photo_library)),
                ],
                selected: {_destination},
                onSelectionChanged: (s) async {
                  final next = s.first;

                  // We no longer block selection, but we could show a snackbar or small hint
                  // if they switch to Photos while having non-media selected.
                  setState(() => _destination = next);
                },
              ),
            ),
            const SizedBox(height: 16),

            // ── Frequency ─────────────────────────────────────────────────
            _card(
              icon: Icons.repeat,
              title: 'Backup Frequency',
              child: DropdownButtonFormField<String>(
                initialValue: _frequency,
                dropdownColor: const Color(0xFF1A1D2E),
                style: const TextStyle(color: Colors.white),
                decoration: _inputDecoration('Select frequency'),
                items: const [
                  DropdownMenuItem(value: 'daily', child: Text('Every Day')),
                  DropdownMenuItem(value: 'weekly', child: Text('Every Week')),
                  DropdownMenuItem(value: 'monthly', child: Text('Every Month')),
                  DropdownMenuItem(value: 'manual', child: Text('Manual Only')),
                ],
                onChanged: (v) => setState(() => _frequency = v!),
              ),
            ),
            const SizedBox(height: 16),

            // ── Time ──────────────────────────────────────────────────────
            if (_frequency != 'manual') ...[
              _card(
                icon: Icons.access_time,
                title: 'Backup Time',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      onTap: _pickTime,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.white24),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                             const Icon(Icons.schedule, color: Colors.white70, size: 20),
                            const SizedBox(width: 12),
                            Text(
                              _backupTime,
                              style: const TextStyle(color: Colors.white, fontSize: 16),
                            ),
                            const Spacer(),
                             const Icon(Icons.chevron_right, color: Colors.white70),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Backups run in the background around this time (not to the exact minute), '
                      'depending on system battery optimizations.',
                      style: TextStyle(color: Colors.white38, fontSize: 11),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // ── Conditions ────────────────────────────────────────────────
            _card(
              icon: Icons.settings_outlined,
              title: 'Conditions',
              child: Column(
                children: [
                  _switchTile('WiFi Only', 'Only backup on WiFi', Icons.wifi, _wifiOnly,
                      (v) => setState(() => _wifiOnly = v)),
                  const SizedBox(height: 8),
                  _switchTile('Charging Only', 'Only backup while charging',
                      Icons.battery_charging_full, _chargingOnly,
                      (v) => setState(() => _chargingOnly = v)),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // ── What to back up ───────────────────────────────────────────
            _buildContentSection(),
            const SizedBox(height: 16),

            // ── Account selection ─────────────────────────────────────────
            _buildAccountSelectionSection(),
            const SizedBox(height: 16),

            // ── Browse & Select Folders & Files ───────────────────────────
            _buildBrowseAndSelectSection(),
            const SizedBox(height: 16),

            // ── Advanced Options ──────────────────────────────────────────
            _card(
              icon: Icons.tune,
              title: 'Advanced Options',
              child: Column(
                children: [
                  _switchTile(
                    'Auto Delete After Backup',
                    'Remove files from device once backed up',
                    Icons.delete_sweep_outlined,
                    _autoDeleteAfterBackup,
                    (v) => setState(() => _autoDeleteAfterBackup = v),
                    danger: true,
                  ),
                  const SizedBox(height: 8),
                  _switchTile(
                    'Save Metadata',
                    'Preserve EXIF data, timestamps & location',
                    Icons.info_outline,
                    _saveMetadata,
                    (v) => setState(() => _saveMetadata = v),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // ── Backup Now ────────────────────────────────────────────────
            _buildBackupNowButton(),
            const SizedBox(height: 80),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Specific folder picker (full filesystem tree)
  // ─────────────────────────────────────────────────────────────────────────

  Future<void> _openBrowseAndSelectPicker() async {
    final result = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => SmartFileManagerScreen(
          foldersAndFilesPickerMode: true,
          initialSelectedPaths: _specificFolderPaths,
          initialSelectedFilePaths: _specificFilePaths,
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _specificFolderPaths = List<String>.from(result['folders'] ?? []);
        _specificFilePaths = List<String>.from(result['files'] ?? []);
      });
    }
  }

  Widget _buildBrowseAndSelectSection() {
    final totalCount = _specificFolderPaths.length + _specificFilePaths.length;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1A1D2E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                const Icon(Icons.folder_open, size: 18, color: Color(0xFF6C63FF)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Browse & Select Folders & Files',
                          style: TextStyle(
                               color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600)),
                      SizedBox(height: 2),
                      Text('Select folders (entire tree) and/or individual files to back up',
                          style: TextStyle(color: Colors.white38, fontSize: 11)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Colors.white10, height: 1),

          if (totalCount > 0) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ..._specificFolderPaths.map((path) => _buildSelectedChip(path, true)),
                  ..._specificFilePaths.map((path) => _buildSelectedChip(path, false)),
                ],
              ),
            ),
          ],

          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _openBrowseAndSelectPicker,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF6C63FF),
                  side: const BorderSide(color: Color(0xFF6C63FF)),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.folder_open_outlined, size: 20),
                label: Text(
                  totalCount == 0
                      ? 'Browse & Select Folders & Files'
                      : 'Edit Selection (${_specificFolderPaths.length} folder${_specificFolderPaths.length == 1 ? '' : 's'}, ${_specificFilePaths.length} file${_specificFilePaths.length == 1 ? '' : 's'})',
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, fontSize: 14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedChip(String path, bool isFolder) {
    final name = path.split('/').last;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF6C63FF).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
            color: const Color(0xFF6C63FF).withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(isFolder ? Icons.folder : Icons.insert_drive_file,
              size: 14, color: const Color(0xFF6C63FF)),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 160),
            child: Text(
              name,
               style: const TextStyle(color: Colors.white, fontSize: 12),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: () => setState(() {
              if (isFolder) {
                _specificFolderPaths.remove(path);
              } else {
                _specificFilePaths.remove(path);
              }
            }),
             child: const Icon(Icons.close, size: 14, color: Colors.white70),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Content selection (Photos / Videos / Documents / Other)
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildContentSection() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1A1D2E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                const Icon(Icons.folder_copy_outlined, size: 18, color: Color(0xFF6C63FF)),
                const SizedBox(width: 8),
                const Text('What to Back Up',
                    style: TextStyle(
                         color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                const Spacer(),
                if (_loadingFolders)
                  const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 1.5, color: Color(0xFF6C63FF))),
              ],
            ),
          ),
          const Divider(color: Colors.white10, height: 1),

          // Photos
          _buildCategoryRow(
            icon: Icons.photo_library_outlined,
            title: 'Photos',
            count: _photoFolders.length,
            included: _includePhotos,
            isExpanded: _photosExpanded,
            onToggleInclude: (v) => setState(() {
              _includePhotos = v;
              _selectedPhotoFolders.updateAll((_, __) => v);
            }),
            onToggleExpand: () => setState(() => _photosExpanded = !_photosExpanded),
            expandedContent: _buildPhotoFolderList(),
          ),

          const Divider(color: Colors.white10, height: 1, indent: 16),

          // Videos
          _buildCategoryRow(
            icon: Icons.video_library_outlined,
            title: 'Videos',
            count: _videoFolders.length,
            included: _includeVideos,
            isExpanded: _videosExpanded,
            onToggleInclude: (v) => setState(() {
              _includeVideos = v;
              _selectedVideoFolders.updateAll((_, __) => v);
            }),
            onToggleExpand: () => setState(() => _videosExpanded = !_videosExpanded),
            expandedContent: _buildVideoFolderList(),
          ),

          const Divider(color: Colors.white10, height: 1, indent: 16),

          // Documents
          _buildCategoryRow(
            icon: Icons.description_outlined,
            title: 'Documents',
            count: _documentFolderCounts.length,
            included: _includeDocuments,
            isExpanded: _documentsExpanded,
            onToggleInclude: (v) => setState(() {
              _includeDocuments = v;
              _selectedDocumentFolders.updateAll((_, __) => v);
            }),
            onToggleExpand: () => setState(() => _documentsExpanded = !_documentsExpanded),
            expandedContent: _buildDocumentFolderList(),
          ),

          const Divider(color: Colors.white10, height: 1, indent: 16),

          // Other Files (no sub-folders)
          _buildOtherFilesRow(),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Account selection (Any vs specific accounts)
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildAccountSelectionSection() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1A1D2E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: const [
                Icon(Icons.account_circle_outlined,
                    size: 18, color: Color(0xFF6C63FF)),
                SizedBox(width: 8),
                Text(
                  'Accounts to Use',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Mode selection
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RadioListTile<bool>(
                  value: true,
                  groupValue: _useAnyAccount,
                  activeColor: const Color(0xFF6C63FF),
                  title: const Text(
                    'Any account (with enough free space)',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  subtitle: const Text(
                    'Backup will automatically choose from your connected accounts.',
                    style: TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => _useAnyAccount = v);
                  },
                ),
                RadioListTile<bool>(
                  value: false,
                  groupValue: _useAnyAccount,
                  activeColor: const Color(0xFF6C63FF),
                  title: const Text(
                    'Selected accounts only',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  subtitle: const Text(
                    'Choose one or more accounts to use for this backup.',
                    style: TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => _useAnyAccount = v);
                  },
                ),
              ],
            ),
            if (!_useAnyAccount) ...[
              const SizedBox(height: 8),
              if (_accounts.isEmpty)
                const Text(
                  'No connected accounts. Add an account from the main dashboard first.',
                  style: TextStyle(color: Colors.white38, fontSize: 11),
                )
              else
                Column(
                  children: _accounts.map((acc) {
                    final selected =
                        _selectedAccountEmails.contains(acc.email);
                    final display =
                        acc.displayName.isNotEmpty ? acc.displayName : acc.email;
                    return CheckboxListTile(
                      value: selected,
                      onChanged: (v) {
                        setState(() {
                          if (v == true) {
                            if (!_selectedAccountEmails.contains(acc.email)) {
                              _selectedAccountEmails.add(acc.email);
                            }
                          } else {
                            _selectedAccountEmails.remove(acc.email);
                          }
                        });
                      },
                      activeColor: const Color(0xFF6C63FF),
                      checkColor: Colors.white,
                      dense: true,
                      title: Text(
                        display,
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 13),
                      ),
                      subtitle: Text(
                        acc.email,
                        style: const TextStyle(
                            color: Colors.white38, fontSize: 11),
                      ),
                    );
                  }).toList(),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildCategoryRow({
    required IconData icon,
    required String title,
    required int count,
    required bool included,
    required bool isExpanded,
    required ValueChanged<bool> onToggleInclude,
    required VoidCallback onToggleExpand,
    required Widget expandedContent,
  }) {
    return Column(
      children: [
        InkWell(
          onTap: onToggleExpand,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                // Checkbox
                GestureDetector(
                  onTap: () => onToggleInclude(!included),
                  child: _roundCheckbox(included, (v) => onToggleInclude(v ?? false)),
                ),
                const SizedBox(width: 12),
                Icon(icon, size: 20, color: included ? const Color(0xFF6C63FF) : Colors.white38),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: included ? Colors.white : Colors.white54,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
                // Folder count badge
                if (count > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6C63FF).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$count',
                      style: const TextStyle(
                          color: Color(0xFF6C63FF), fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ),
                const SizedBox(width: 8),
                AnimatedRotation(
                  turns: isExpanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: const Icon(Icons.keyboard_arrow_down, color: Colors.white38, size: 20),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeInOut,
          child: isExpanded ? expandedContent : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _buildPhotoFolderList() {
    if (_photoFolders.isEmpty) return _emptyFolderHint('No photo folders found');
    return _folderList(
      items: _photoFolders.map((f) => _FolderItem(
            name: f.name,
            count: f.photoCount,
            icon: _photoFolderIcon(f.name),
          )).toList(),
      selection: _selectedPhotoFolders,
    );
  }

  Widget _buildVideoFolderList() {
    if (_videoFolders.isEmpty) return _emptyFolderHint('No video folders found');
    return _folderList(
      items: _videoFolders.map((f) => _FolderItem(
            name: f.name,
            count: f.count,
            icon: Icons.videocam,
          )).toList(),
      selection: _selectedVideoFolders,
    );
  }

  Widget _buildDocumentFolderList() {
    if (_documentFolderCounts.isEmpty) return _emptyFolderHint('No document folders found');
    return _folderList(
      items: _documentFolderCounts.entries.map((e) => _FolderItem(
            name: e.key,
            count: e.value,
            icon: Icons.folder,
          )).toList(),
      selection: _selectedDocumentFolders,
    );
  }

  Widget _folderList({required List<_FolderItem> items, required Map<String, bool> selection}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        children: [
          // Select All / Clear All
          Row(
            children: [
              TextButton(
                onPressed: () => setState(() => selection.updateAll((_, __) => true)),
                style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFF6C63FF),
                    padding: const EdgeInsets.symmetric(horizontal: 8)),
                child: const Text('Select All', style: TextStyle(fontSize: 12)),
              ),
              TextButton(
                onPressed: () => setState(() => selection.updateAll((_, __) => false)),
                style: TextButton.styleFrom(
                    foregroundColor: Colors.white38,
                    padding: const EdgeInsets.symmetric(horizontal: 8)),
                child: const Text('Clear All', style: TextStyle(fontSize: 12)),
              ),
              const Spacer(),
              Text(
                '${selection.values.where((v) => v).length}/${items.length} selected',
                style: const TextStyle(color: Colors.white38, fontSize: 11),
              ),
            ],
          ),
          ...items.map((item) {
            final isSelected = selection[item.name] ?? false;
            return Container(
              margin: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFF6C63FF).withValues(alpha: 0.08)
                    : const Color(0xFF0F1117),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isSelected ? const Color(0xFF6C63FF).withValues(alpha: 0.3) : Colors.white10,
                ),
              ),
              child: CheckboxListTile(
                dense: true,
                value: isSelected,
                onChanged: (v) => setState(() => selection[item.name] = v ?? false),
                activeColor: const Color(0xFF6C63FF),
                checkColor: Colors.white,
                secondary: Icon(item.icon,
                    size: 18,
                    color: isSelected ? const Color(0xFF6C63FF) : Colors.white38),
                title: Text(
                  item.name,
                  style: TextStyle(
                    color: isSelected ? Colors.white : Colors.white60,
                    fontSize: 13,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
                subtitle: item.count > 0
                    ? Text('${item.count} items',
                        style: const TextStyle(color: Colors.white70, fontSize: 11))
                    : null,
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildOtherFilesRow() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          _roundCheckbox(_includeOtherFiles, (v) => setState(() => _includeOtherFiles = v ?? false)),
          const SizedBox(width: 12),
          const Icon(Icons.insert_drive_file_outlined, size: 20, color: Colors.white38),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Other Files',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14)),
                Text('APKs, ZIPs, and other file types',
                    style: TextStyle(color: Colors.white38, fontSize: 11)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyFolderHint(String msg) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        child: Text(msg, style: const TextStyle(color: Colors.white38, fontSize: 12)),
      );

  // ─────────────────────────────────────────────────────────────────────────
  // Shared helpers
  // ─────────────────────────────────────────────────────────────────────────

  Widget _card({required IconData icon, required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1D2E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: const Color(0xFF6C63FF)),
              const SizedBox(width: 8),
              Text(title,
                  style: const TextStyle(
                      color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _roundCheckbox(bool value, ValueChanged<bool?> onChanged) {
    return SizedBox(
      width: 22,
      height: 22,
      child: Checkbox(
        value: value,
        onChanged: onChanged,
        activeColor: const Color(0xFF6C63FF),
        checkColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        side: const BorderSide(color: Colors.white38, width: 1.5),
      ),
    );
  }

  InputDecoration _inputDecoration(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white38),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Colors.white24),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFF6C63FF)),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Colors.red),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Colors.red),
        ),
        filled: true,
        fillColor: const Color(0xFF0F1117),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      );

  Widget _switchTile(
      String title, String subtitle, IconData icon, bool value, ValueChanged<bool> onChanged,
      {bool danger = false}) {
    final activeColor = danger ? Colors.red.shade400 : const Color(0xFF6C63FF);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF0F1117),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: (danger && value) ? Colors.red.withValues(alpha: 0.4) : Colors.white10,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20,
              color: value
                  ? (danger ? Colors.red.shade400 : const Color(0xFF6C63FF))
                  : Colors.white38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        color: (danger && value) ? Colors.red.shade300 : Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w500)),
                Text(subtitle, style: const TextStyle(color: Colors.white38, fontSize: 11)),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: activeColor,
          ),
        ],
      ),
    );
  }

  Widget _buildBackupNowButton() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Warning if auto-delete is on
        if (_autoDeleteAfterBackup)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Colors.red.shade300, size: 18),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Auto Delete is ON — files will be removed from your device after backup.',
                    style: TextStyle(color: Colors.red, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        // Backup Now button
        InkWell(
          onTap: () => _save(backupNow: true),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF6C63FF), Color(0xFF9C27B0)],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF6C63FF).withValues(alpha: 0.35),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.backup, color: Colors.white, size: 22),
                SizedBox(width: 10),
                Text(
                  'Save & Backup Now',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        // Plain Save button
        OutlinedButton.icon(
          onPressed: () => _save(backupNow: false),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF6C63FF),
            side: const BorderSide(color: Color(0xFF6C63FF)),
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          icon: const Icon(Icons.save_outlined, size: 20),
          label: const Text('Save Only',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        ),
      ],
    );
  }
}

/// Simple data holder for folder list items
class _FolderItem {
  final String name;
  final int count;
  final IconData icon;
  const _FolderItem({required this.name, required this.count, required this.icon});
}
