import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:photo_manager/photo_manager.dart';
import '../models/photo_item.dart';

class PhotoThumbnail extends StatelessWidget {
  final PhotoItem photo;
  final double size;
  final bool isSelected;
  final bool showSelectionIndicator;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final Widget? overlay;

  const PhotoThumbnail({
    super.key,
    required this.photo,
    this.size = 120,
    this.isSelected = false,
    this.showSelectionIndicator = true,
    this.onTap,
    this.onLongPress,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.overlay,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: borderRadius ?? BorderRadius.circular(8),
          border: isSelected && showSelectionIndicator
              ? Border.all(color: Theme.of(context).primaryColor, width: 3)
              : null,
        ),
        child: ClipRRect(
          borderRadius: borderRadius ?? BorderRadius.circular(8),
          child: Stack(
            children: [
              // Photo/Video content
              _buildMediaContent(),
              
              // Video indicator
              if (photo.isVideo) _buildVideoIndicator(),
              
              // Selection indicator
              if (isSelected && showSelectionIndicator) _buildSelectionIndicator(),
              
              // Custom overlay
              if (overlay != null) overlay!,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMediaContent() {
    if (photo.isVideo) {
      return FutureBuilder<Uint8List?>(
        future: photo.thumbnailData,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Container(
              color: Colors.grey[300],
              child: const Center(
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          
          if (snapshot.hasData && snapshot.data != null) {
            return Image.memory(
              snapshot.data!,
              fit: fit,
              errorBuilder: (context, error, stackTrace) {
                return _buildErrorWidget();
              },
            );
          }
          
          return _buildErrorWidget();
        },
      );
    } else {
      return FutureBuilder<Uint8List?>(
        future: photo.thumbnailData,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Container(
              color: Colors.grey[300],
              child: const Center(
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          
          if (snapshot.hasData && snapshot.data != null) {
            return Image.memory(
              snapshot.data!,
              fit: fit,
              errorBuilder: (context, error, stackTrace) {
                return _buildErrorWidget();
              },
            );
          }
          
          return _buildErrorWidget();
        },
      );
    }
  }

  Widget _buildVideoIndicator() {
    return Positioned(
      top: 8,
      right: 8,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(4),
        ),
        child: const Icon(
          Icons.play_arrow,
          color: Colors.white,
          size: 16,
        ),
      ),
    );
  }

  Widget _buildSelectionIndicator() {
    return Positioned(
      top: 8,
      left: 8,
      child: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: Colors.blue,
          shape: BoxShape.circle,
        ),
        child: const Icon(
          Icons.check,
          color: Colors.white,
          size: 16,
        ),
      ),
    );
  }

  Widget _buildErrorWidget() {
    return Container(
      color: Colors.grey[300],
      child: const Center(
        child: Icon(
          Icons.broken_image,
          color: Colors.grey,
          size: 32,
        ),
      ),
    );
  }
}
