import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';
import 'package:photo_manager/photo_manager.dart';
import '../models/backup_config.dart';
import '../services/cloud_data_background_service.dart';
import '../services/device_mapping_notification_service.dart';
import 'add_edit_backup_config_screen.dart';
import '../permission_handler.dart';

/// Screen showing all saved backup configurations
class BackupConfigsScreen extends StatefulWidget {
  const BackupConfigsScreen({super.key});

  @override
  State<BackupConfigsScreen> createState() => _BackupConfigsScreenState();
}

class _BackupConfigsScreenState extends State<BackupConfigsScreen> {
  List<BackupConfig> _configs = [];
  bool _isLoading = true;
  bool _isOptimized = false;

  @override
  void initState() {
    super.initState();
    _loadConfigs();
    _checkBatteryStatus();
  }

  Future<void> _checkBatteryStatus() async {
    final isIgnored = await PermissionService.isBatteryOptimizationIgnored();
    if (mounted) {
      setState(() => _isOptimized = !isIgnored);
    }
  }

  Future<void> _loadConfigs() async {
    setState(() => _isLoading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('backup_configs');
      if (raw != null && raw.isNotEmpty) {
        setState(() {
          _configs = BackupConfigService.decodeList(raw);
        });
      }
    } catch (e) {
      debugPrint('Error loading backup configs: $e');
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _saveConfigs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('backup_configs', BackupConfigService.encodeList(_configs));
  }

  Future<void> _addConfig() async {
    final result = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(builder: (_) => const AddEditBackupConfigScreen()),
    );
    if (result != null) {
      final config = result['config'] as BackupConfig;
      final backupNow = result['backupNow'] as bool? ?? false;
      setState(() => _configs.add(config));
      await _saveConfigs();
      // Register the precise one-off WorkManager task for this config's schedule
      await CloudDataBackgroundService.scheduleBackupConfig(config);
      if (backupNow && mounted) await _runBackupNow(config);
    }
  }

  Future<void> _editConfig(int index) async {
    final result = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => AddEditBackupConfigScreen(existing: _configs[index]),
      ),
    );
    if (result != null) {
      final config = result['config'] as BackupConfig;
      final backupNow = result['backupNow'] as bool? ?? false;
      setState(() => _configs[index] = config);
      await _saveConfigs();
      // Re-schedule this config's one-off task with the updated settings
      await CloudDataBackgroundService.scheduleBackupConfig(config);
      if (backupNow && mounted) await _runBackupNow(config);
    }
  }

  /// Collect file paths from config and hand off to WorkManager for background execution.
  /// Shows a persistent notification immediately; backup survives app closure.
  Future<void> _runBackupNow(BackupConfig config) async {
    if (!mounted) return;

    // Show scanning indicator
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const SizedBox(width: 20, height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
            const SizedBox(width: 12),
            Expanded(child: Text('Scanning files for "${config.name}"...')),
          ],
        ),
        duration: const Duration(seconds: 4),
        backgroundColor: const Color(0xFF1A1D2E),
      ),
    );

    final filePaths = <String>{};

    // ── 1. Media files via photo_manager (works on all devices) ──────────────
    // Trigger if top-level flag is on OR if user selected specific folders
    final hasSelectedPhotoFolders = config.selectedPhotoFolders.values.any((v) => v);
    final hasSelectedVideoFolders = config.selectedVideoFolders.values.any((v) => v);
    final wantsMedia = config.includePhotos || config.includeVideos ||
        hasSelectedPhotoFolders || hasSelectedVideoFolders;

    if (wantsMedia) {
      try {
        // Use photo_manager's own permission API (not permission_handler)
        final permission = await PhotoManager.requestPermissionExtend();
        if (permission.isAuth || permission.hasAccess) {
          final wantPhotos = config.includePhotos || hasSelectedPhotoFolders;
          final wantVideos = config.includeVideos || hasSelectedVideoFolders;
          final requestType = (wantPhotos && wantVideos)
              ? RequestType.all
              : wantPhotos
                  ? RequestType.image
                  : RequestType.video;

          final allAlbums = await PhotoManager.getAssetPathList(type: requestType);
          debugPrint('[BACKUP_SCAN] Albums found: ${allAlbums.length}');

          // Filter by selected folders; if none selected → back up all albums
          final selectedNames = {
            ...config.selectedPhotoFolders.entries.where((e) => e.value).map((e) => e.key),
            ...config.selectedVideoFolders.entries.where((e) => e.value).map((e) => e.key),
          };
          final albums = selectedNames.isEmpty
              ? allAlbums
              : allAlbums.where((a) => selectedNames.contains(a.name)).toList();
          debugPrint('[BACKUP_SCAN] Backing up ${albums.length} album(s): ${albums.map((a) => a.name).join(', ')}');

          for (final album in albums) {
            final assets = await album.getAssetListPaged(page: 0, size: 10000);
            for (final asset in assets) {
              final file = await asset.file;
              if (file != null) filePaths.add(file.path);
            }
          }
          debugPrint('[BACKUP_SCAN] Found ${filePaths.length} media files via photo_manager');
        } else {
          debugPrint('[BACKUP_SCAN] photo_manager permission denied: $permission');
        }
      } catch (e) {
        debugPrint('[BACKUP_SCAN] photo_manager error: $e');
      }
    }

    // ── 2. Documents via filesystem (respects selected document folders) ─
    if (config.includeDocuments) {
      // Match the same core document types used in the folder discovery logic.
      const docExtensions = {
        '.pdf', '.doc', '.docx', '.xls', '.xlsx', '.ppt', '.pptx',
        '.txt', '.csv',
      };

      final scanRoots = <String>[
        '/storage/emulated/0/Documents',
        '/storage/emulated/0/Download',
        '/storage/emulated/0/Downloads',
      ];

      // If the user has selected specific document folders, only include files
      // whose immediate parent folder name matches one of those selections.
      final selectedDocFolders = config.selectedDocumentFolders.entries
          .where((e) => e.value)
          .map((e) => e.key)
          .toSet();

      for (final root in scanRoots) {
        final dir = Directory(root);
        if (!await dir.exists()) continue;
        try {
          await for (final entity
              in dir.list(recursive: true, followLinks: false)) {
            if (entity is! File) continue;

            final lowerPath = entity.path.toLowerCase();
            final dotIndex = lowerPath.lastIndexOf('.');
            if (dotIndex == -1) continue;
            final ext = lowerPath.substring(dotIndex);
            if (!docExtensions.contains(ext)) continue;

            if (selectedDocFolders.isNotEmpty) {
              final parentName = entity.parent.path.split('/').last;
              if (!selectedDocFolders.contains(parentName)) continue;
            }

            filePaths.add(entity.path);
          }
        } catch (_) {}
      }
      debugPrint('[BACKUP_SCAN] Total after documents scan: ${filePaths.length} files');
    }

    // ── 3. Other files via filesystem (non-document types) ───────────────
    if (config.includeOtherFiles) {
      const otherExtensions = {
        '.zip', '.rar', '.7z', '.tar', '.gz',
        '.apk', '.mp3', '.wav', '.aac', '.flac',
      };
      final scanRoots = <String>[
        '/storage/emulated/0/Documents',
        '/storage/emulated/0/Download',
        '/storage/emulated/0/Downloads',
      ];
      for (final root in scanRoots) {
        final dir = Directory(root);
        if (!await dir.exists()) continue;
        try {
          await for (final entity
              in dir.list(recursive: true, followLinks: false)) {
            if (entity is! File) continue;
            final lowerPath = entity.path.toLowerCase();
            final dotIndex = lowerPath.lastIndexOf('.');
            if (dotIndex == -1) continue;
            final ext = lowerPath.substring(dotIndex);
            if (otherExtensions.contains(ext)) {
              filePaths.add(entity.path);
            }
          }
        } catch (_) {}
      }
      debugPrint('[BACKUP_SCAN] Total after other-files scan: ${filePaths.length} files');
    }

    // ── 4. Explicit custom folder paths ──────────────────────────────────
    for (final folderPath in config.specificFolderPaths) {
      final dir = Directory(folderPath);
      if (await dir.exists()) {
        try {
          await for (final entity
              in dir.list(recursive: true, followLinks: false)) {
            if (entity is File) filePaths.add(entity.path);
          }
        } catch (_) {}
      }
    }

    // ── 5. Specific individual file paths ────────────────────────────────
    for (final filePath in config.specificFilePaths) {
      if (await File(filePath).exists()) {
        filePaths.add(filePath);
      }
    }

    if (filePaths.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No files found for "${config.name}". '
            'Make sure Photos/Videos are enabled and permission is granted.',
          ),
          backgroundColor: Colors.orange,
          duration: const Duration(seconds: 5),
        ),
      );
      return;
    }

    // If destination is Google Photos, ensure all queued files are media files.
    // Google Photos cannot store arbitrary documents or other file types.
    if (config.destination == 'google_photos') {
      const allowedExtensions = {
        '.jpg', '.jpeg', '.png', '.gif', '.webp', '.heic', '.heif',
        '.mp4', '.mov', '.avi', '.mkv', '.m4v', '.3gp',
      };

      final invalidPaths = filePaths.where((p) {
        final lower = p.toLowerCase();
        final dotIndex = lower.lastIndexOf('.');
        if (dotIndex == -1) return true;
        final ext = lower.substring(dotIndex);
        return !allowedExtensions.contains(ext);
      }).toList();

      if (invalidPaths.isNotEmpty) {
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Cannot Backup to Google Photos'),
            content: const Text(
              'Some selected folders contain files that are not photos or videos.\n\n'
              'Google Photos can only store media files. '
              'Please select photo/video folders only or switch destination to Google Drive.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK'),
              ),
            ],
          ),
        );
        return;
      }
    }

    // Queue paths and schedule WorkManager task (survives app close)
    await CloudDataBackgroundService.scheduleManualBackupTask(
      filePaths: filePaths.toList(),
      configName: config.name,
      autoDeleteAfterBackup: config.autoDeleteAfterBackup,
      wifiOnly: config.wifiOnly,
    );

    // Update lastRun timestamp for this config so the UI no longer shows
    // "Never run yet" and reflects that a backup has been initiated.
    config.lastRun = DateTime.now();
    await _saveConfigs();

    // Show persistent notification immediately
    await DeviceMappingNotificationService.startBackup(
      configName: config.name,
      totalFiles: filePaths.length,
    );

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '🚀 Backup started — ${filePaths.length} files queued. '
          'Check the notification to track progress.',
        ),
        backgroundColor: const Color(0xFF6C63FF),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: 'Stop',
          textColor: Colors.white,
          onPressed: () async {
            await CloudDataBackgroundService.cancelManualBackupTask();
            await DeviceMappingNotificationService.cancelBackup();
          },
        ),
      ),
    );
  }

  Future<void> _deleteConfig(int index) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Backup'),
        content: Text('Delete "${_configs[index].name}"? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      final deletedId = _configs[index].id;
      setState(() => _configs.removeAt(index));
      await _saveConfigs();
      // Cancel the WorkManager task so it never fires for the deleted config
      await CloudDataBackgroundService.cancelBackupConfig(deletedId);
    }
  }

  Future<void> _toggleConfig(int index, bool value) async {
    setState(() => _configs[index].isEnabled = value);
    await _saveConfigs();
    // Schedule or cancel the one-off WorkManager task for this specific config.
    // The periodic fallback task (6-hour) is only registered once on app start.
    if (value) {
      await CloudDataBackgroundService.scheduleBackupConfig(_configs[index]);
    } else {
      await CloudDataBackgroundService.cancelBackupConfig(_configs[index].id);
    }
  }

  @override
  Widget build(BuildContext context) {

    return Scaffold(
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _configs.isEmpty
              ? _buildEmptyState()
              : _buildConfigList(),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addConfig,
        backgroundColor: const Color(0xFF6C63FF),
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text('Add Backup', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      ),
    );
  }


  String _formatTime(DateTime dt) {
    return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  Widget _buildEmptyState() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      children: [
        if (_isOptimized) _buildReliabilityBanner(),
        Expanded(
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(28),
                  decoration: BoxDecoration(
                    color: const Color(0xFF6C63FF).withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.backup_outlined, size: 64, color: Color(0xFF6C63FF)),
                ),
                const SizedBox(height: 24),
                const Text(
                  'No Backup Schedules',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'Tap "Add Backup" to create your first\nautomated backup schedule',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: isDark ? Colors.white54 : Colors.black54, fontSize: 14),
                ),
                const SizedBox(height: 32),
                ElevatedButton.icon(
                  onPressed: _addConfig,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF6C63FF),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('Add Backup Schedule', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildConfigList() {
    return Column(
      children: [
        if (_isOptimized) _buildReliabilityBanner(),
        // Summary banner
        Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF6C63FF), Color(0xFF9C27B0)],
            ),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              const Icon(Icons.backup, color: Colors.white, size: 28),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_configs.length} Backup Schedule${_configs.length == 1 ? '' : 's'}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  Text(
                    '${_configs.where((c) => c.isEnabled).length} active',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
            itemCount: _configs.length,
            itemBuilder: (context, index) => _buildConfigCard(_configs[index], index),
          ),
        ),
      ],
    );
  }

  Widget _buildConfigCard(BackupConfig config, int index) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final destIcon = config.destination == 'google_drive' ? Icons.folder : Icons.photo_library;
    final destColor = config.destination == 'google_drive' ? Colors.blue : Colors.green;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: config.isEnabled ? const Color(0xFF6C63FF).withValues(alpha: 0.4) : Theme.of(context).dividerColor,
        ),
      ),
      child: Column(
        children: [
          // Header row
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 0),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: destColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(destIcon, color: destColor, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        config.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        config.destinationLabel,
                        style: TextStyle(color: destColor, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: config.isEnabled,
                  onChanged: (v) => _toggleConfig(index, v),
                  activeThumbColor: const Color(0xFF6C63FF),
                ),
              ],
            ),
          ),
          // Info chips
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(
              children: [
                _chip(Icons.schedule, config.frequencyLabel, Colors.orange),
                const SizedBox(width: 8),
                _chip(Icons.access_time, config.backupTime, Colors.teal),
                if (config.wifiOnly) ...[
                  const SizedBox(width: 8),
                  _chip(Icons.wifi, 'WiFi only', Colors.blue),
                ],
              ],
            ),
          ),
          // Content summary
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                const Icon(Icons.folder_copy_outlined, size: 14, color: Colors.grey),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    config.contentSummary,
                    style: TextStyle(color: isDark ? Colors.white70 : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6), fontSize: 12),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          // Last run — always visible
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Row(
              children: [
                Icon(
                  Icons.history,
                  size: 14,
                  color: config.lastRun != null ? Colors.teal.shade300 : Colors.grey,
                ),
                const SizedBox(width: 6),
                Text(
                  config.lastRun != null
                      ? 'Last backup: ${_formatDate(config.lastRun!)}'
                      : 'Never run yet',
                  style: TextStyle(
                    color: config.lastRun != null ? (isDark ? Colors.white70 : Colors.black54) : (isDark ? Colors.white38 : Colors.black26),
                    fontSize: 12,
                    fontStyle: config.lastRun == null ? FontStyle.italic : FontStyle.normal,
                  ),
                ),
              ],
            ),
          ),
          // Next scheduled run
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Row(
              children: [
                Icon(
                  Icons.alarm,
                  size: 14,
                  color: config.isEnabled && config.frequency != 'manual'
                      ? const Color(0xFF6C63FF)
                      : Colors.grey,
                ),
                const SizedBox(width: 6),
                Text(
                  'Next run: ${_nextRunLabel(config)}',
                  style: TextStyle(
                    color: config.isEnabled && config.frequency != 'manual'
                        ? (isDark ? Colors.white70 : const Color(0xFF6C63FF).withValues(alpha: 0.8))
                        : (isDark ? Colors.white38 : Colors.black26),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          // Warning if no content selected
          if (!config.includePhotos &&
              !config.includeVideos &&
              !config.includeDocuments &&
              !config.includeOtherFiles &&
              config.specificFolderPaths.isEmpty &&
              config.specificFilePaths.isEmpty &&
              !config.selectedPhotoFolders.values.any((v) => v) &&
              !config.selectedVideoFolders.values.any((v) => v))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Row(
                children: const [
                  Icon(Icons.warning_amber_rounded, size: 14, color: Colors.orange),
                  SizedBox(width: 6),
                  Text(
                    'No content selected — backup will be skipped',
                    style: TextStyle(color: Colors.orange, fontSize: 11),
                  ),
                ],
              ),
            ),
          // Action buttons
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: () => _editConfig(index),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Edit'),
                  style: TextButton.styleFrom(foregroundColor: isDark ? Colors.white70 : Colors.white54),
                ),
                TextButton.icon(
                  onPressed: () => _deleteConfig(index),
                  icon: const Icon(Icons.delete_outline, size: 16),
                  label: const Text('Delete'),
                  style: TextButton.styleFrom(foregroundColor: Colors.red.shade300),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(IconData icon, String label, Color color) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(color: isDark ? Colors.white : color, fontSize: 11, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  String _formatDate(DateTime dt) {
    return '${dt.day}/${dt.month}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  /// Returns a short human-readable label for the next scheduled run time.
  String _nextRunLabel(BackupConfig config) {
    if (!config.isEnabled) return 'Disabled';
    if (config.frequency == 'manual') return 'Manual only';
    final next = CloudDataBackgroundService.nextScheduledRunTime(config);
    if (next == null) return 'Not scheduled';
    final now = DateTime.now();
    final diff = next.difference(now);
    if (diff.inMinutes < 60) return 'In ${diff.inMinutes} min';
    if (diff.inHours < 24) return 'In ${diff.inHours}h ${diff.inMinutes % 60}m';
    return '${next.day}/${next.month} at ${next.hour.toString().padLeft(2, '0')}:${next.minute.toString().padLeft(2, '0')}';
  }

  Widget _buildReliabilityBanner() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.orange.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.bolt, color: Colors.orange),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Reliability Tip',
                      style: TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'Background backups might be restricted by your system. Setting Phozi to "Unrestricted" ensures reliable schedules.',
                      style: TextStyle(color: isDark ? Colors.white70 : Colors.black87, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () async {
                await PermissionService.requestIgnoreBatteryOptimization();
                // Re-check status after returning
                _checkBatteryStatus();
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.orange,
                side: const BorderSide(color: Colors.orange),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              child: const Text('Open Battery Settings'),
            ),
          ),
        ],
      ),
    );
  }
}
