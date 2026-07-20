import 'package:flutter/material.dart';
import '../photo_manager.dart';
import '../models/photo_item.dart';

class DateGroupedPhotoGrid extends StatelessWidget {
  final List<PhotoItem> photos;
  final Function(PhotoItem, List<PhotoItem>, int) onPhotoTap;
  final Function(PhotoItem) onPhotoLongPress;
  final Set<PhotoItem> selectedPhotos;
  final bool multiSelectMode;
  final ScrollController? scrollController;

  const DateGroupedPhotoGrid({
    super.key,
    required this.photos,
    required this.onPhotoTap,
    required this.onPhotoLongPress,
    required this.selectedPhotos,
    required this.multiSelectMode,
    this.scrollController,
  });

  @override
  Widget build(BuildContext context) {
    if (photos.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.photo_library, size: 64, color: Colors.grey),
            SizedBox(height: 16),
            Text('No photos found'),
          ],
        ),
      );
    }

    // Group photos by date
    final groupedPhotos = _groupPhotosByDate(photos);

    return ListView.builder(
      controller: scrollController,
      padding: const EdgeInsets.all(12),
      itemCount: groupedPhotos.length,
      itemBuilder: (context, index) {
        final dateGroup = groupedPhotos[index];
        return _buildDateGroup(context, dateGroup);
      },
    );
  }

  List<MapEntry<DateTime, List<PhotoItem>>> _groupPhotosByDate(List<PhotoItem> photos) {
    final Map<DateTime, List<PhotoItem>> grouped = {};
    
    for (final photo in photos) {
      final date = DateTime(
        photo.creationTime.year,
        photo.creationTime.month,
        photo.creationTime.day,
      );
      
      if (!grouped.containsKey(date)) {
        grouped[date] = [];
      }
      grouped[date]!.add(photo);
    }

    // Sort by date (newest first) and photos within each date (oldest first)
    final sortedEntries = grouped.entries.toList()
      ..sort((a, b) => b.key.compareTo(a.key)); // Newest dates first
    
    for (final entry in sortedEntries) {
      entry.value.sort((a, b) => a.creationTime.compareTo(b.creationTime)); // Oldest photos first
    }

    return sortedEntries;
  }

  Widget _buildDateGroup(BuildContext context, MapEntry<DateTime, List<PhotoItem>> dateGroup) {
    final date = dateGroup.key;
    final photos = dateGroup.value;
    final photoCount = photos.length;
    final videoCount = photos.where((p) => p.isVideo).length;
    final imageCount = photoCount - videoCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Date Header
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            border: Border(
              bottom: BorderSide(
                color: Colors.grey.shade300,
                width: 0.5,
              ),
            ),
          ),
          child: Row(
            children: [
              Text(
                _formatDate(date),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _getMediaCountText(imageCount, videoCount),
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // Photo Grid
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 2,
            mainAxisSpacing: 2,
          ),
          itemCount: photos.length,
          itemBuilder: (context, index) {
            final photo = photos[index];
            return _buildPhotoTile(photo, photos, index);
          },
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildPhotoTile(PhotoItem photo, List<PhotoItem> photos, int index) {
    final isSelected = selectedPhotos.contains(photo);
    
    return GestureDetector(
      onTap: () => onPhotoTap(photo, photos, index),
      onLongPress: () => onPhotoLongPress(photo),
      child: Container(
        decoration: BoxDecoration(
          border: isSelected
              ? Border.all(color: Colors.blue, width: 3)
              : null,
        ),
        child: Stack(
          children: [
            // Photo/Video
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: photo.isVideo
                  ? _buildVideoThumbnail(photo)
                  : _buildImageThumbnail(photo),
            ),
            // Selection indicator
            if (isSelected)
              Positioned(
                top: 4,
                right: 4,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: Colors.blue,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: const Icon(
                    Icons.check,
                    color: Colors.white,
                    size: 12,
                  ),
                ),
              ),
            // Video indicator
            if (photo.isVideo)
              Positioned(
                bottom: 4,
                right: 4,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: const Icon(
                    Icons.play_arrow,
                    color: Colors.white,
                    size: 12,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildImageThumbnail(PhotoItem photo) {
    return Image.network(
      photo.thumbnailUrl,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) return child;
        return Container(
          color: Colors.grey.shade200,
          child: const Center(
            child: CircularProgressIndicator(),
          ),
        );
      },
      errorBuilder: (context, error, stackTrace) {
        return Container(
          color: Colors.grey.shade200,
          child: const Icon(Icons.error),
        );
      },
    );
  }

  Widget _buildVideoThumbnail(PhotoItem photo) {
    // For videos, we'll use a placeholder for now
    // In a real implementation, you'd want to extract video thumbnails
    return Container(
      color: Colors.grey.shade300,
      child: const Center(
        child: Icon(Icons.videocam, color: Colors.grey),
      ),
    );
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final photoDate = DateTime(date.year, date.month, date.day);

    if (photoDate == today) {
      return 'Today';
    } else if (photoDate == yesterday) {
      return 'Yesterday';
    } else {
      // Format as "December 15, 2023"
      final months = [
        'January', 'February', 'March', 'April', 'May', 'June',
        'July', 'August', 'September', 'October', 'November', 'December'
      ];
      return '${months[date.month - 1]} ${date.day}, ${date.year}';
    }
  }

  String _getMediaCountText(int imageCount, int videoCount) {
    if (imageCount > 0 && videoCount > 0) {
      return '($imageCount photos, $videoCount videos)';
    } else if (imageCount > 0) {
      return '($imageCount photos)';
    } else if (videoCount > 0) {
      return '($videoCount videos)';
    } else {
      return '';
    }
  }
}
