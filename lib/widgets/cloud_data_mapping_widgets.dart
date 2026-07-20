import 'package:flutter/material.dart';
import '../services/cloud_data_mapping_service.dart';

/// Reusable card widget for cloud data mapping
class CloudDataMappingCard extends StatelessWidget {
  final String title;
  final Widget child;
  final List<Widget>? actions;

  const CloudDataMappingCard({
    super.key,
    required this.title,
    required this.child,
    this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: isDark ? Theme.of(context).cardColor.withValues(alpha: 0.8) : Colors.white.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: isDark ? Colors.white.withValues(alpha: 0.1) : Colors.white.withValues(alpha: 0.3)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ColorFilter.mode(
            Colors.white.withValues(alpha: 0.4),
            BlendMode.srcOver,
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                        color: isDark ? Colors.grey.shade300 : Colors.black,
                      ),
                    ),
                    if (actions != null) ...actions!,
                  ],
                ),
                const SizedBox(height: 16),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Widget for displaying account details
class AccountDetailsWidget extends StatelessWidget {
  final AccountDataStats stats;
  final VoidCallback onViewFiles;
  final VoidCallback onViewDuplicates;

  const AccountDetailsWidget({
    super.key,
    required this.stats,
    required this.onViewFiles,
    required this.onViewDuplicates,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Basic stats
        _buildStatRow(context, 'Total Files', '${stats.totalFiles}'),
        _buildStatRow(context, 'Duplicates', '${stats.duplicatesCount} (${stats.duplicatePercentage.toStringAsFixed(1)}%)'),
        _buildStatRow(context, 'Total Size', stats.formattedTotalSize),
        _buildStatRow(context, 'Potential Savings', stats.formattedSavings),
        
        const SizedBox(height: 16),
        
        // Media type breakdown
        if (stats.mediaTypeBreakdown.isNotEmpty) ...[
          const Text('Media Types:', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
          const SizedBox(height: 8),
          ...stats.mediaTypeBreakdown.entries.map((entry) => 
            _buildBreakdownRow(context, entry.key, entry.value.count, entry.value.totalSizeBytes)),
          const SizedBox(height: 16),
        ],
        
        // Provider breakdown
        if (stats.providerBreakdown.isNotEmpty) ...[
          const Text('Providers:', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
          const SizedBox(height: 8),
          ...stats.providerBreakdown.entries.map((entry) => 
            _buildBreakdownRow(context, entry.key, entry.value.count, entry.value.totalSizeBytes)),
          const SizedBox(height: 16),
        ],
        
        // Action buttons
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: onViewFiles,
                icon: const Icon(Icons.folder),
                label: const Text('View Files'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.black,
                  foregroundColor: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: onViewDuplicates,
                icon: const Icon(Icons.copy_all),
                label: const Text('View Duplicates'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2C2C2C),
                  foregroundColor: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStatRow(BuildContext context, String label, String value) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: isDark ? Colors.white70 : null)),
          Text(value, style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white : null)),
        ],
      ),
    );
  }

  Widget _buildBreakdownRow(BuildContext context, String label, int count, int sizeBytes) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: isDark ? Colors.white70 : null)),
          Text('$count files (${_formatBytes(sizeBytes)})', style: TextStyle(color: isDark ? Colors.white : null)),
        ],
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)}GB';
  }
}

/// Widget for displaying duplicate groups
class DuplicateGroupWidget extends StatelessWidget {
  final DuplicateGroup group;
  final VoidCallback onViewDetails;

  const DuplicateGroupWidget({
    super.key,
    required this.group,
    required this.onViewDetails,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Group info
        _buildStatRow(context, 'Total Copies', '${group.totalCount}'),
        _buildStatRow(context, 'Accounts', '${group.accountsCount}'),
        _buildStatRow(context, 'Total Size', _formatBytes(group.totalSizeBytes)),
        _buildStatRow(context, 'Wasted Space', _formatBytes((group.totalSizeBytes * (group.totalCount - 1) / group.totalCount).round())),
        
        const SizedBox(height: 16),
        
        // Action button
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: onViewDetails,
            icon: const Icon(Icons.visibility),
            label: const Text('View Details'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStatRow(BuildContext context, String label, String value) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: isDark ? Colors.white70 : null)),
          Text(value, style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white : null)),
        ],
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)}GB';
  }
}

/// Widget for displaying file entries with enhanced information
class FileEntryWidget extends StatelessWidget {
  final AccountDataEntry entry;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  const FileEntryWidget({
    super.key,
    required this.entry,
    this.onTap,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
      child: ListTile(
        leading: _buildFileIcon(),
        title: Text(
          entry.pathRelative,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${_formatBytes(entry.sizeBytes)} • ${entry.provider} • ${entry.mediaType}'),
            if (entry.isDuplicate)
              Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: isDark ? Colors.orange.withValues(alpha: 0.2) : Colors.orange[100],
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'DUPLICATE',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : Colors.orange,
                  ),
                ),
              ),
          ],
        ),
        trailing: entry.isDuplicate
            ? PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'delete' && onDelete != null) {
                    onDelete!();
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        Icon(Icons.delete, color: Colors.red),
                        SizedBox(width: 8),
                        Text('Delete'),
                      ],
                    ),
                  ),
                ],
              )
            : null,
        onTap: onTap,
      ),
    );
  }

  Widget _buildFileIcon() {
    IconData iconData;
    Color iconColor = Colors.blue;

    switch (entry.mediaType.toLowerCase()) {
      case 'photo':
        iconData = Icons.image;
        break;
      case 'video':
        iconData = Icons.videocam;
        break;
      case 'doc':
        iconData = Icons.description;
        break;
      default:
        iconData = Icons.insert_drive_file;
    }

    if (entry.isDuplicate) {
      iconColor = Colors.orange;
    }

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: iconColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(iconData, color: iconColor, size: 20),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)}GB';
  }
}

/// Widget for displaying duplicate analysis with charts
class DuplicateAnalysisWidget extends StatelessWidget {
  final CrossAccountAnalysis analysis;
  final List<AccountDataStats> accountStats;

  const DuplicateAnalysisWidget({
    super.key,
    required this.analysis,
    required this.accountStats,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Summary cards
        Row(
          children: [
            Expanded(
              child: _buildSummaryCard(
                context,
                'Total Files',
                '${analysis.totalFiles}',
                Icons.folder,
                Colors.grey.shade400,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildSummaryCard(
                context,
                'Duplicates',
                '${analysis.duplicateGroups}',
                Icons.copy_all,
                Colors.grey.shade500,
              ),
            ),
          ],
        ),
        
        const SizedBox(height: 16),
        
        Row(
          children: [
            Expanded(
              child: _buildSummaryCard(
                context,
                'Unique Files',
                '${analysis.uniqueFiles}',
                Icons.check_circle,
                Colors.grey.shade600,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildSummaryCard(
                context,
                'Potential Savings',
                analysis.formattedSavings,
                Icons.savings,
                Colors.black,
              ),
            ),
          ],
        ),
        
        const SizedBox(height: 24),
        
        // Duplicate percentage indicator
        _buildDuplicatePercentageIndicator(context),
        
        const SizedBox(height: 24),
        
        // Account breakdown
        _buildAccountBreakdown(context),
      ],
    );
  }

  Widget _buildSummaryCard(BuildContext context, String title, String value, IconData icon, Color color) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.1)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(height: 12),
            Text(
              value,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              title,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white70 : Colors.grey.shade600,
                letterSpacing: 0.2,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDuplicatePercentageIndicator(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final percentage = analysis.duplicatePercentage;
    Color color = Colors.green.shade500;
    if (percentage > 30) color = Colors.orange.shade500;
    if (percentage > 50) color = Colors.red.shade500;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Duplicate Analysis',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white.withValues(alpha: 0.9) : Colors.blueGrey.shade900,
                ),
              ),
              Text(
                '${percentage.toStringAsFixed(1)}%',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: color,
                  fontSize: 18,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: percentage / 100,
              minHeight: 10,
              backgroundColor: color.withValues(alpha: 0.1),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            percentage > 40 ? 'High duplication detected' : 'Storage efficiency is good',
            style: TextStyle(
              color: color.withValues(alpha: 0.8),
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountBreakdown(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Text(
            'Account Breakdown',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              letterSpacing: 0.5,
            ),
          ),
        ),
        const SizedBox(height: 8),
        ...accountStats.map((stats) => Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? Theme.of(context).cardColor : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: isDark ? Colors.white.withValues(alpha: 0.1) : Colors.grey.shade100),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: isDark ? Colors.grey.shade300 : Colors.black,
                child: Text(
                  stats.accountId[0].toUpperCase(),
                  style: TextStyle(color: isDark ? Colors.black : Colors.white, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      stats.accountId,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    Text(
                      '${stats.totalFiles} files • ${stats.formattedTotalSize}',
                      style: TextStyle(color: isDark ? Colors.white70 : Colors.grey.shade600, fontSize: 11),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: stats.duplicatePercentage > 20 ? Colors.orange.shade50 : Colors.green.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${stats.duplicatePercentage.toStringAsFixed(1)}% copies',
                  style: TextStyle(
                    color: stats.duplicatePercentage > 20 ? Colors.orange.shade700 : Colors.green.shade700,
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
        )),
      ],
    );
  }
}

/// Widget for displaying storage usage with visual indicators
class StorageUsageWidget extends StatelessWidget {
  final List<AccountDataStats> accountStats;

  const StorageUsageWidget({
    super.key,
    required this.accountStats,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final totalSize = accountStats.fold<int>(0, (sum, stats) => sum + stats.totalSizeBytes);
    
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Storage Usage by Account',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            ...accountStats.map((stats) {
              final percentage = totalSize > 0 ? (stats.totalSizeBytes / totalSize) * 100 : 0;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(stats.accountId),
                        Text('${percentage.toStringAsFixed(1)}%'),
                      ],
                    ),
                    const SizedBox(height: 4),
                    LinearProgressIndicator(
                      value: percentage / 100,
                      backgroundColor: Colors.grey[300],
                      valueColor: AlwaysStoppedAnimation<Color>(
                        _getAccountColor(stats.accountId),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${stats.formattedTotalSize} (${stats.totalFiles} files)',
                      style: TextStyle(fontSize: 12, color: isDark ? Colors.white70 : Colors.grey),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Color _getAccountColor(String accountId) {
    final colors = [
      Colors.blue,
      Colors.green,
      Colors.orange,
      Colors.purple,
      Colors.red,
      Colors.teal,
    ];
    final index = accountId.hashCode % colors.length;
    return colors[index.abs()];
  }
}
