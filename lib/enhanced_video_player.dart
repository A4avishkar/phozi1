import 'package:flutter/material.dart';
import 'dart:io';
import 'package:video_player/video_player.dart';
import 'package:chewie/chewie.dart';
import 'package:photo_manager/photo_manager.dart';

class EnhancedVideoPlayer extends StatefulWidget {
  final String videoPath;
  final AssetEntity? asset;
  final String? networkUrl;
  final bool autoPlay;
  final bool looping;
  final bool showControls;

  const EnhancedVideoPlayer({
    super.key,
    this.videoPath = '',
    this.asset,
    this.networkUrl,
    this.autoPlay = false,
    this.looping = false,
    this.showControls = true,
  });

  @override
  State<EnhancedVideoPlayer> createState() => _EnhancedVideoPlayerState();
}

class _EnhancedVideoPlayerState extends State<EnhancedVideoPlayer> {
  late VideoPlayerController _videoPlayerController;
  ChewieController? _chewieController;
  bool _isInitialized = false;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _initializeVideoPlayer();
  }

  Future<void> _initializeVideoPlayer() async {
    try {
      if (widget.asset != null) {
        // Load from asset
        final file = await widget.asset!.file;
        if (file != null) {
          _videoPlayerController = VideoPlayerController.file(file);
        } else {
          throw Exception('Failed to load asset file');
        }
      } else if (widget.networkUrl != null && widget.networkUrl!.isNotEmpty) {
        // Load from network URL
        _videoPlayerController = VideoPlayerController.networkUrl(
          Uri.parse(widget.networkUrl!),
        );
      } else if (widget.videoPath.isNotEmpty) {
        // Load from local file path
        _videoPlayerController = VideoPlayerController.file(File(widget.videoPath));
      } else {
        throw Exception('No valid video source provided');
      }

      await _videoPlayerController.initialize();
      
      _chewieController = ChewieController(
        videoPlayerController: _videoPlayerController,
        autoPlay: widget.autoPlay,
        looping: widget.looping,
        showControls: widget.showControls,
        allowFullScreen: true,
        allowMuting: true,
        showOptions: true,
        materialProgressColors: ChewieProgressColors(
          playedColor: Theme.of(context).primaryColor,
          handleColor: Theme.of(context).primaryColor,
          backgroundColor: Colors.grey,
          bufferedColor: Colors.grey.shade300,
        ),
        placeholder: Container(
          color: Colors.black,
          child: const Center(
            child: CircularProgressIndicator(),
          ),
        ),
        errorBuilder: (context, errorMessage) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.error_outline,
                  color: Colors.white,
                  size: 42,
                ),
                const SizedBox(height: 16),
                Text(
                  errorMessage,
                  style: const TextStyle(color: Colors.white),
                ),
              ],
            ),
          );
        },
      );

      setState(() {
        _isInitialized = true;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _errorMessage = 'Failed to initialize video player: $e';
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _videoPlayerController.dispose();
    _chewieController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.error_outline,
              color: Colors.red,
              size: 48,
            ),
            const SizedBox(height: 16),
            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.red),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () {
                setState(() {
                  _isLoading = true;
                  _errorMessage = null;
                });
                _initializeVideoPlayer();
              },
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    if (!_isInitialized || _chewieController == null) {
      return const Center(
        child: Text('Video player not initialized'),
      );
    }

    return Chewie(controller: _chewieController!);
  }
}

class EnhancedVideoPlayerDialog extends StatefulWidget {
  final String videoPath;
  final AssetEntity? asset;
  final String? networkUrl;
  final String title;

  const EnhancedVideoPlayerDialog({
    super.key,
    this.videoPath = '',
    this.asset,
    this.networkUrl,
    this.title = 'Video Player',
  });

  @override
  State<EnhancedVideoPlayerDialog> createState() => _EnhancedVideoPlayerDialogState();
}

class _EnhancedVideoPlayerDialogState extends State<EnhancedVideoPlayerDialog> {
  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        width: MediaQuery.of(context).size.width * 0.9,
        height: MediaQuery.of(context).size.height * 0.8,
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            // Header
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(12),
                  topRight: Radius.circular(12),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            // Video Player
            Expanded(
              child: EnhancedVideoPlayer(
                videoPath: widget.videoPath,
                asset: widget.asset,
                networkUrl: widget.networkUrl,
                autoPlay: true,
                showControls: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Utility function to show video player dialog
void showEnhancedVideoPlayer({
  required BuildContext context,
  String videoPath = '',
  AssetEntity? asset,
  String? networkUrl,
  String title = 'Video Player',
}) {
  showDialog(
    context: context,
    barrierDismissible: true,
    builder: (context) => EnhancedVideoPlayerDialog(
      videoPath: videoPath,
      asset: asset,
      networkUrl: networkUrl,
      title: title,
    ),
  );
}
