import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:intl/intl.dart';
import '../models/photo_item.dart';
import 'dart:math' as math;

class MediaInfoWidget extends StatelessWidget {
  final PhotoItem media;
  final bool showExtendedInfo;
  final VoidCallback? onTap;

  const MediaInfoWidget({
    super.key,
    required this.media,
    this.showExtendedInfo = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.all(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header with media type icon
              Row(
                children: [
                  Icon(
                    media.isVideo ? Icons.videocam : Icons.photo,
                    color: Theme.of(context).primaryColor,
                    size: 24,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      media.isVideo ? 'Video Details' : 'Photo Details',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              
              // Basic info grid
              _buildInfoGrid(context),
              
              if (showExtendedInfo) ...[
                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 16),
                _buildExtendedInfo(context),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoGrid(BuildContext context) {
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      crossAxisSpacing: 16,
      mainAxisSpacing: 12,
      childAspectRatio: 3,
      children: [
        _InfoItem(
          icon: Icons.calendar_today,
          label: 'Created',
          value: _formatDate(media.creationTime),
        ),
        _InfoItem(
          icon: Icons.storage,
          label: 'Size',
          value: _formatFileSize(media.fileSize ?? 0),
        ),
        _InfoItem(
          icon: Icons.aspect_ratio,
          label: 'Dimensions',
          value: '${media.width} × ${media.height}',
        ),
        _InfoItem(
          icon: Icons.location_on,
          label: 'Location',
          value: _getLocationInfo(),
        ),
      ],
    );
  }

  Widget _buildExtendedInfo(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Extended Information',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).primaryColor,
          ),
        ),
        const SizedBox(height: 12),
        
        // File path
        _ExtendedInfoRow(
          label: 'File Path',
          value: media.relativePath ?? 'Unknown',
        ),
        
        // Album
        if (media.albumId != null) ...[
          const SizedBox(height: 8),
          _ExtendedInfoRow(
            label: 'Album',
            value: media.albumId!,
          ),
        ],
        
        // Duration for videos
        if (media.isVideo && media.duration != null) ...[
          const SizedBox(height: 8),
          _ExtendedInfoRow(
            label: 'Duration',
            value: _formatDuration(media.duration!),
          ),
        ],
        
        // File type
        const SizedBox(height: 8),
        _ExtendedInfoRow(
          label: 'File Type',
          value: _getFileExtension(),
        ),
        
        // Modified date
        if (media.modifiedTime != null) ...[
          const SizedBox(height: 8),
          _ExtendedInfoRow(
            label: 'Modified',
            value: _formatDate(media.modifiedTime!),
          ),
        ],
      ],
    );
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final difference = now.difference(date);
    
    if (difference.inDays == 0) {
      return 'Today at ${DateFormat('HH:mm').format(date)}';
    } else if (difference.inDays == 1) {
      return 'Yesterday at ${DateFormat('HH:mm').format(date)}';
    } else if (difference.inDays < 7) {
      return DateFormat('EEEE').format(date);
    } else {
      return DateFormat('MMM dd, yyyy').format(date);
    }
  }

  String _formatFileSize(int bytes) {
    if (bytes == 0) return '0 B';
    
    const suffixes = ['B', 'KB', 'MB', 'GB'];
    final i = (math.log(bytes) / math.log(1024)).floor();
    
    return '${(bytes / math.pow(1024, i)).toStringAsFixed(1)} ${suffixes[i]}';
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    } else {
      return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
  }

  String _getLocationInfo() {
    // This would need to be implemented based on your location data
    // For now, returning a placeholder
    return 'Location data not available';
  }

  String _getFileExtension() {
    final fileName = media.title ?? '';
    final dotIndex = fileName.lastIndexOf('.');
    if (dotIndex != -1 && dotIndex < fileName.length - 1) {
      return fileName.substring(dotIndex + 1).toUpperCase();
    }
    return media.isVideo ? 'VIDEO' : 'IMAGE';
  }
}

class _InfoItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoItem({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          icon,
          size: 20,
          color: Colors.grey[600],
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey[600],
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ExtendedInfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _ExtendedInfoRow({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 80,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey[600],
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
            overflow: TextOverflow.ellipsis,
            maxLines: 2,
          ),
        ),
      ],
    );
  }
}
