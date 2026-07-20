import 'package:flutter/material.dart';
import '../services/cloud_data_mapping_service.dart';
import 'dart:io';

/// Screen to identify and display device-only duplicates using fingerprints
class DeviceDuplicatesScreen extends StatefulWidget {
  const DeviceDuplicatesScreen({super.key});

  @override
  State<DeviceDuplicatesScreen> createState() => _DeviceDuplicatesScreenState();
}

class _DeviceDuplicatesScreenState extends State<DeviceDuplicatesScreen> {
  final CloudDataMappingService _mappingService = CloudDataMappingService();
  
  bool _isLoading = true;
  String? _errorMessage;
  List<DeviceDuplicateGroup> _duplicateGroups = [];
  int _totalDuplicateFiles = 0;
  int _totalStorageUsed = 0;
  int _potentialSavings = 0;

  @override
  void initState() {
    super.initState();
    _loadDeviceDuplicates();
  }

  Future<void> _loadDeviceDuplicates() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await _mappingService.init();
      final db = _mappingService.database;
      
      if (db == null) {
        throw Exception('Database not initialized');
      }

      // Query for device-only duplicates
      // Find fingerprints that appear multiple times for device files only
      debugPrint('[DEVICE_DUPLICATES] Starting duplicate detection query...');
      
      // First, let's check what's in the database
      final totalDeviceFiles = await db.rawQuery('''
        SELECT COUNT(*) as count 
        FROM account_data_mapping 
        WHERE account_id = 'device' AND provider = 'device'
      ''');
      debugPrint('[DEVICE_DUPLICATES] Total device files in DB: ${totalDeviceFiles.first['count']}');
      
      // Check how many have MD5 checksums
      final filesWithMd5 = await db.rawQuery('''
        SELECT COUNT(*) as count 
        FROM account_data_mapping 
        WHERE account_id = 'device' AND provider = 'device' AND md5_checksum IS NOT NULL AND md5_checksum != ''
      ''');
      debugPrint('[DEVICE_DUPLICATES] Device files with MD5: ${filesWithMd5.first['count']}');
      
      // Check how many have SHA-256 fingerprints
      final filesWithSha = await db.rawQuery('''
        SELECT COUNT(*) as count 
        FROM account_data_mapping 
        WHERE account_id = 'device' AND provider = 'device' AND file_fingerprint IS NOT NULL AND file_fingerprint != ''
      ''');
      debugPrint('[DEVICE_DUPLICATES] Device files with SHA-256: ${filesWithSha.first['count']}');
      
      // Query for device-only duplicates (no cloud relation, no tag requirement)
      // Find fingerprints/MD5 that appear multiple times for device files only
      final duplicateFingerprints = await db.rawQuery('''
        SELECT 
          COALESCE(md5_checksum, file_fingerprint) as fingerprint,
          COUNT(*) as count,
          SUM(size_bytes) as total_size,
          media_type
        FROM account_data_mapping
        WHERE account_id = 'device' 
          AND provider = 'device'
        GROUP BY COALESCE(md5_checksum, file_fingerprint)
        HAVING count > 1
        ORDER BY count DESC, total_size DESC
      ''');
      
      debugPrint('[DEVICE_DUPLICATES] Found ${duplicateFingerprints.length} duplicate groups');
      
      // Log first few duplicates for debugging
      for (int i = 0; i < duplicateFingerprints.length && i < 3; i++) {
        final dup = duplicateFingerprints[i];
        debugPrint('[DEVICE_DUPLICATES] Group $i: fingerprint=${(dup['fingerprint'] as String).substring(0, 16)}..., count=${dup['count']}, size=${dup['total_size']}');
      }

      final groups = <DeviceDuplicateGroup>[];
      int totalFiles = 0;
      int totalStorage = 0;
      int savings = 0;
      final staleEntries = <String>[]; // Track entries to remove

      for (final row in duplicateFingerprints) {
        final fingerprint = row['fingerprint'] as String;
        final mediaType = row['media_type'] as String;

        // Get all files with this fingerprint
        final files = await db.query(
          'account_data_mapping',
          where: 'account_id = ? AND provider = ? AND (md5_checksum = ? OR file_fingerprint = ?)',
          whereArgs: ['device', 'device', fingerprint, fingerprint],
          orderBy: 'last_modified_ms DESC',
        );

        // Get tags for files in this duplicate group (optional - for display only)
        // Check both file_fingerprint and md5_checksum
        final tagsMap = <String, List<String>>{};
        for (final f in files) {
          final fileFp = f['file_fingerprint'] as String;
          final md5 = f['md5_checksum'] as String?;
          
          // Try to find tags by fingerprint first
          List<Map<String, Object?>> tagRows = await db.query(
            'device_tags',
            where: 'file_fingerprint = ?',
            whereArgs: [fileFp],
            columns: ['tag_name'],
          );
          
          // If no tags found and MD5 exists, try MD5
          if (tagRows.isEmpty && md5 != null && md5.isNotEmpty) {
            tagRows = await db.query(
              'device_tags',
              where: 'md5_checksum = ?',
              whereArgs: [md5],
              columns: ['tag_name'],
            );
          }
          
          if (tagRows.isNotEmpty) {
            tagsMap[fileFp] = tagRows.map((t) => t['tag_name'] as String).toList();
          }
        }

        debugPrint('[DEVICE_DUPLICATES] Processing fingerprint ${fingerprint.substring(0, 16)}..., found ${files.length} files');

        // Verify file existence and filter out deleted files
        final verifiedFiles = <Map<String, Object?>>[];
        for (final f in files) {
          final cloudItemId = f['cloud_item_id'] as String?;
          
          // For media files, we can't easily verify existence without photo_manager
          // For document files (with file paths), verify existence
          bool fileExists = true;
          
          if (cloudItemId != null && cloudItemId.startsWith('/')) {
            // This is a document file path - verify it exists
            try {
              final file = File(cloudItemId);
              fileExists = await file.exists();
              
              if (!fileExists) {
                // Mark for cleanup
                staleEntries.add(f['file_fingerprint'] as String);
                debugPrint('[DEVICE_DUPLICATES] Stale entry found: $cloudItemId');
              }
            } catch (e) {
              fileExists = false;
              staleEntries.add(f['file_fingerprint'] as String);
            }
          }
          
          if (fileExists) {
            verifiedFiles.add(f);
          }
        }

        debugPrint('[DEVICE_DUPLICATES] After verification: ${verifiedFiles.length} files remain');

        // Only show groups that still have 2+ verified files (all must be on device)
        if (verifiedFiles.length > 1) {
          final duplicateFiles = verifiedFiles.map((f) {
            final fileFp = f['file_fingerprint'] as String;
            return DeviceDuplicateFile(
              fingerprint: fileFp,
              md5Checksum: f['md5_checksum'] as String?,
              cloudItemId: f['cloud_item_id'] as String?,
              pathRelative: f['path_relative'] as String,
              sizeBytes: f['size_bytes'] as int,
              mediaType: f['media_type'] as String,
              lastModifiedMs: f['last_modified_ms'] as int,
              tags: tagsMap[fileFp] ?? [],
            );
          }).toList();

          final verifiedSize = duplicateFiles.fold<int>(0, (sum, file) => sum + file.sizeBytes);
          
          groups.add(DeviceDuplicateGroup(
            fingerprint: fingerprint,
            files: duplicateFiles,
            totalCount: verifiedFiles.length,
            totalSize: verifiedSize,
            mediaType: mediaType,
          ));

          totalFiles += verifiedFiles.length;
          totalStorage += verifiedSize;
          // Savings = all duplicates except one copy
          savings += verifiedSize - (verifiedSize ~/ verifiedFiles.length);
        }
      }

      // Clean up stale entries from database
      if (staleEntries.isNotEmpty) {
        debugPrint('[DEVICE_DUPLICATES] Cleaning up ${staleEntries.length} stale entries');
        for (final fingerprint in staleEntries) {
          await db.delete(
            'account_data_mapping',
            where: 'account_id = ? AND provider = ? AND file_fingerprint = ?',
            whereArgs: ['device', 'device', fingerprint],
          );
        }
      }

      debugPrint('[DEVICE_DUPLICATES] Final result: ${groups.length} groups, $totalFiles files, ${_formatBytes(totalStorage)} storage');


      setState(() {
        _duplicateGroups = groups;
        _totalDuplicateFiles = totalFiles;
        _totalStorageUsed = totalStorage;
        _potentialSavings = savings;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Failed to load device duplicates: $e';
      });
    }
  }
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isDark
                ? [
                    const Color(0xFF1A1D2E).withValues(alpha: 0.9),
                    const Color(0xFF0F1117).withValues(alpha: 0.9),
                  ]
                : [
                    Colors.deepPurple.shade600,
                    Colors.purple.shade600,
                  ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
        title: const Text(
          'Device Duplicates',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 20,
            letterSpacing: 0.5,
          ),
        ),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loadDeviceDuplicates,
            tooltip: 'Refresh',
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
              ? _buildErrorWidget()
              : _buildContent(),
    );
  }

  Widget _buildErrorWidget() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline, size: 64, color: Colors.red[300]),
          const SizedBox(height: 16),
          Text(
            'Error Loading Duplicates',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Colors.red[600],
              ),
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: _loadDeviceDuplicates,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildContent() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_duplicateGroups.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.check_circle_outline,
              size: 80,
              color: Colors.green[300],
            ),
            const SizedBox(height: 16),
            Text(
              'No Duplicates Found',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : null,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Your device has no duplicate files',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: isDark ? Colors.white70 : Colors.grey[600],
              ),
            ),
          ],
        ),
      );
    }



    return Container(
      color: isDark ? Colors.transparent : Colors.grey[50],
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _buildStatisticsCard(),
          ..._duplicateGroups.asMap().entries.map((entry) {
            final index = entry.key;
            final group = entry.value;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _buildDuplicateGroupCard(group, index),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildStatisticsCard() {
    return Container(
      margin: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.deepPurple.shade400,
            Colors.purple.shade400,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.deepPurple.withValues(alpha: 0.3),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.analytics_outlined, color: Colors.white, size: 28),
              const SizedBox(width: 12),
              Text(
                'Device Duplicate Statistics',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildStatRow('Duplicate Groups', '${_duplicateGroups.length}'),
          _buildStatRow('Total Duplicate Files', '$_totalDuplicateFiles'),
          _buildStatRow('Storage Used', _formatBytes(_totalStorageUsed)),
          _buildStatRow('Potential Savings', _formatBytes(_potentialSavings), highlight: true),
        ],
      ),
    );
  }

  Widget _buildStatRow(String label, String value, {bool highlight = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.9),
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: highlight ? Colors.yellow[300] : Colors.white,
              fontSize: highlight ? 16 : 15,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDuplicateGroupCard(DeviceDuplicateGroup group, int index) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isDark ? Theme.of(context).cardColor : Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _showDuplicateDetails(group),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.purple.shade300,
                            Colors.deepPurple.shade300,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        _getMediaTypeIcon(group.mediaType),
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Duplicate Group ${index + 1}',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: isDark ? Colors.blue.shade100 : Colors.grey[800],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${group.totalCount} copies • ${_formatBytes(group.totalSize)}',
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark ? Colors.white70 : Colors.grey[600],
                            ),
                          ),
                        ],
                      ),
                    ),
                       Icon(
                        Icons.chevron_right,
                        color: isDark ? Colors.white54 : Colors.grey[400],
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark ? Colors.black.withValues(alpha: 0.2) : Colors.grey[100],
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                       Icon(Icons.fingerprint, size: 16, color: isDark ? Colors.white54 : Colors.grey[600]),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${group.fingerprint.substring(0, 16)}...',
                          style: TextStyle(
                            fontSize: 12,
                            fontFamily: 'monospace',
                            color: isDark ? Colors.white70 : Colors.grey[700],
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                // Show tag indicator if any file in group has tags
                if (group.files.any((f) => f.tags.isNotEmpty)) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.blue.shade200),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.label_outline, size: 14, color: Colors.blue.shade700),
                        const SizedBox(width: 6),
                        Text(
                          'Tagged',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.blue.shade700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showDuplicateDetails(DeviceDuplicateGroup group) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (context, scrollController) => Container(
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.deepPurple.shade400,
                      Colors.purple.shade400,
                    ],
                  ),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Row(
                      children: [
                        Icon(_getMediaTypeIcon(group.mediaType), color: Colors.white),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Duplicate Files',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                '${group.totalCount} copies found',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.9),
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.separated(
                  controller: scrollController,
                  padding: const EdgeInsets.all(16),
                  itemCount: group.files.length,
                  separatorBuilder: (context, index) => const Divider(height: 24),
                  itemBuilder: (context, index) {
                    final file = group.files[index];
                    return _buildFileItem(file, index);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFileItem(DeviceDuplicateFile file, int index) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.deepPurple.shade100,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Copy ${index + 1}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Colors.deepPurple.shade700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _formatBytes(file.sizeBytes),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey[700],
                  ),
                ),
              ),
            ],
          ),
          if (file.tags.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: file.tags.map((tag) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.blue.shade50,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: Colors.blue.shade200),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.label, size: 12, color: Colors.blue.shade700),
                    const SizedBox(width: 4),
                    Text(
                      tag,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: Colors.blue.shade700,
                      ),
                    ),
                  ],
                ),
              )).toList(),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
               Icon(Icons.folder_outlined, size: 16, color: isDark ? Colors.white54 : Colors.grey[600]),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  file.pathRelative,
                  style: TextStyle(
                    fontSize: 12,
                     color: isDark ? Colors.white70 : Colors.grey[800],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
               Icon(Icons.access_time, size: 14, color: isDark ? Colors.white54 : Colors.grey[500]),
              const SizedBox(width: 6),
              Text(
                _formatDate(file.lastModifiedMs),
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.grey[600],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  IconData _getMediaTypeIcon(String mediaType) {
    switch (mediaType.toLowerCase()) {
      case 'photo':
        return Icons.image;
      case 'video':
        return Icons.videocam;
      case 'document':
        return Icons.description;
      default:
        return Icons.insert_drive_file;
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _formatDate(int milliseconds) {
    final date = DateTime.fromMillisecondsSinceEpoch(milliseconds);
    final now = DateTime.now();
    final diff = now.difference(date);

    if (diff.inDays == 0) {
      return 'Today ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
    } else if (diff.inDays == 1) {
      return 'Yesterday';
    } else if (diff.inDays < 7) {
      return '${diff.inDays} days ago';
    } else {
      return '${date.day}/${date.month}/${date.year}';
    }
  }
}

/// Model for a device duplicate group
class DeviceDuplicateGroup {
  final String fingerprint;
  final List<DeviceDuplicateFile> files;
  final int totalCount;
  final int totalSize;
  final String mediaType;

  DeviceDuplicateGroup({
    required this.fingerprint,
    required this.files,
    required this.totalCount,
    required this.totalSize,
    required this.mediaType,
  });
}

/// Model for a device duplicate file
class DeviceDuplicateFile {
  final String fingerprint;
  final String? md5Checksum;
  final String? cloudItemId;
  final String pathRelative;
  final int sizeBytes;
  final String mediaType;
  final int lastModifiedMs;
  final List<String> tags;

  DeviceDuplicateFile({
    required this.fingerprint,
    required this.md5Checksum,
    required this.cloudItemId,
    required this.pathRelative,
    required this.sizeBytes,
    required this.mediaType,
    required this.lastModifiedMs,
    this.tags = const [],
  });
}
