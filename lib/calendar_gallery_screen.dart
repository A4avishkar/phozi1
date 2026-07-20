import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart' as pm;
import 'dart:io';
import 'dart:typed_data';
import 'dart:isolate';
import 'dart:async';
import 'package:path_provider/path_provider.dart';
import 'photo_service.dart';
import 'permission_handler.dart';
import 'package:permission_handler/permission_handler.dart';

class CalendarGalleryScreen extends StatefulWidget {
  const CalendarGalleryScreen({super.key});

  @override
  State<CalendarGalleryScreen> createState() => _CalendarGalleryScreenState();
}

class _CalendarGalleryScreenState extends State<CalendarGalleryScreen> {
  List<pm.AssetPathEntity> _albums = [];
  List<pm.AssetEntity> _allMedia = [];
  bool _isLoading = true;
  String? _error;
  String _selectedSort = 'list'; // 'list', 'most_photos', 'most_storage'
  Map<String, List<pm.AssetEntity>> _groupedMedia = {};
  List<String> _sortedDates = [];
  pm.AssetPathEntity? _currentAlbum;
  String _selectedView = 'grid'; // 'grid', 'list', 'timeline'
  bool _showLimitedView = true; // true = show 6 photos, false = show all photos
  
  // Performance optimization variables
  static const int _pageSize = 100;
  int _currentPage = 0;
  bool _hasMoreMedia = true;
  bool _isLoadingMore = false;
  final Map<String, Uint8List> _thumbnailCache = {};
  final Map<String, Completer<Uint8List?>> _thumbnailCompleters = {};
  Timer? _debounceTimer;
  bool _isProcessingData = false;

  @override
  void initState() {
    super.initState();
    _fetchAlbums();
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _clearThumbnailCache();
    super.dispose();
  }

  void _clearThumbnailCache() {
    _thumbnailCache.clear();
    _thumbnailCompleters.clear();
  }

  Future<void> _fetchAlbums() async {
    setState(() {
      _isLoading = true;
      _error = null;
      _currentAlbum = null;
      _allMedia = [];
      _groupedMedia = {};
      _sortedDates = [];
      _currentPage = 0;
      _hasMoreMedia = true;
    });

    final permission = await PermissionService.requestPhotoPermission();
    if (!permission) {
      setState(() {
        _isLoading = false;
        _error = 'Permission denied. Please allow access to device media.';
      });
      return;
    }

    try {
      final albums = await pm.PhotoManager.getAssetPathList(
        type: pm.RequestType.all,
        filterOption: pm.FilterOptionGroup(
          imageOption: const pm.FilterOption(needTitle: true),
          videoOption: const pm.FilterOption(needTitle: true),
        ),
      );

      if (albums.isNotEmpty) {
        await _openAlbum(albums.first);
      }

      setState(() {
        _albums = albums;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        _error = 'Failed to load albums: $e';
      });
    }
  }

  Future<void> _openAlbum(pm.AssetPathEntity album) async {
    setState(() {
      _isLoading = true;
      _currentAlbum = album;
      _allMedia = [];
      _groupedMedia = {};
      _sortedDates = [];
      _currentPage = 0;
      _hasMoreMedia = true;
    });

    try {
      // Load first page
      await _loadMoreMedia();
      
      // Process data in background
      _processDataInBackground();
    } catch (e) {
      setState(() {
        _isLoading = false;
        _error = 'Failed to load album: $e';
      });
    }
  }

  Future<void> _loadMoreMedia() async {
    if (!_hasMoreMedia || _isLoadingMore) return;

    setState(() {
      _isLoadingMore = true;
    });

    try {
      final media = await _currentAlbum!.getAssetListPaged(
        page: _currentPage, 
        size: _pageSize
      );

      if (media.isEmpty) {
        _hasMoreMedia = false;
      } else {
        setState(() {
          _allMedia.addAll(media);
          _currentPage++;
        });
      }
    } catch (e) {
      debugPrint('Error loading more media: $e');
    } finally {
      setState(() {
        _isLoadingMore = false;
      });
    }
  }

  void _processDataInBackground() {
    if (_isProcessingData) return;
    _isProcessingData = true;

    // Use compute for heavy processing
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      _processMediaData();
    });
  }

  Future<void> _processMediaData() async {
    if (_allMedia.isEmpty) {
      setState(() {
        _isLoading = false;
        _isProcessingData = false;
      });
      return;
    }

    try {
      // Process in background
      final result = await _processMediaInBackground(_allMedia);
      
      if (mounted) {
        setState(() {
          _groupedMedia = result['grouped'] as Map<String, List<pm.AssetEntity>>;
          _sortedDates = result['sorted'] as List<String>;
          _isLoading = false;
          _isProcessingData = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isProcessingData = false;
          _error = 'Failed to process media: $e';
        });
      }
    }
  }

  static Future<Map<String, dynamic>> _processMediaInBackground(List<pm.AssetEntity> media) async {
    final groupedMedia = <String, List<pm.AssetEntity>>{};
    
    // Group media by date
    for (final item in media) {
      final date = item.createDateTime ?? DateTime.now();
      final dateKey = DateTime(date.year, date.month, date.day).toIso8601String();
      
      if (!groupedMedia.containsKey(dateKey)) {
        groupedMedia[dateKey] = [];
      }
      groupedMedia[dateKey]!.add(item);
    }

    // Sort dates (newest first)
    final sortedDates = groupedMedia.keys.toList()..sort((a, b) => b.compareTo(a));
    
    return {
      'grouped': groupedMedia,
      'sorted': sortedDates,
    };
  }

  void _applySorting() {
    if (_groupedMedia.isEmpty) return;

    List<String> newSortedDates;
    switch (_selectedSort) {
      case 'list':
        // Chronological order (newest first)
        newSortedDates = _groupedMedia.keys.toList()..sort((a, b) => b.compareTo(a));
        break;
      case 'most_photos':
        // Most photos first
        newSortedDates = _groupedMedia.keys.toList()
          ..sort((a, b) => _groupedMedia[b]!.length.compareTo(_groupedMedia[a]!.length));
        break;
      case 'most_storage':
        // Most storage usage first
        newSortedDates = _groupedMedia.keys.toList()
          ..sort((a, b) {
            final aSize = _calculateTotalSize(_groupedMedia[a]!);
            final bSize = _calculateTotalSize(_groupedMedia[b]!);
            return bSize.compareTo(aSize);
          });
        break;
      default:
        newSortedDates = _sortedDates;
    }
    
    // Only update state if the order actually changed
    if (!_areListsEqual(_sortedDates, newSortedDates)) {
      setState(() {
        _sortedDates = newSortedDates;
      });
    }
  }

  bool _areListsEqual(List<String> list1, List<String> list2) {
    if (list1.length != list2.length) return false;
    for (int i = 0; i < list1.length; i++) {
      if (list1[i] != list2[i]) return false;
    }
    return true;
  }

  int _calculateTotalSize(List<pm.AssetEntity> mediaList) {
    int totalSize = 0;
    for (final media in mediaList) {
      totalSize += media.width ?? 0;
    }
    return totalSize;
  }

  void _onSortChanged(String newSort) {
    setState(() {
      _selectedSort = newSort;
    });
    _applySorting();
  }

  void _onViewChanged(String newView) {
    setState(() {
      _selectedView = newView;
    });
  }

  void _toggleViewMode() {
    setState(() {
      _showLimitedView = !_showLimitedView;
    });
  }

  // Optimized thumbnail loading with caching
  Future<Uint8List?> _getThumbnail(pm.AssetEntity media, {int size = 150}) {
    final cacheKey = '${media.id}_$size';
    
    // Return cached thumbnail if available
    if (_thumbnailCache.containsKey(cacheKey)) {
      return Future.value(_thumbnailCache[cacheKey]);
    }

    // Return existing completer if request is in progress
    if (_thumbnailCompleters.containsKey(cacheKey)) {
      return _thumbnailCompleters[cacheKey]!.future;
    }

    // Create new completer and start loading
    final completer = Completer<Uint8List?>();
    _thumbnailCompleters[cacheKey] = completer;

    if (media.type == pm.AssetType.image || media.type == pm.AssetType.video) {
      media.thumbnailDataWithSize(pm.ThumbnailSize(size, size)).then((thumbnail) {
        if (thumbnail != null) {
          // Limit cache size to prevent memory issues
          if (_thumbnailCache.length > 200) {
            final keysToRemove = _thumbnailCache.keys.take(50).toList();
            for (final key in keysToRemove) {
              _thumbnailCache.remove(key);
            }
          }
          _thumbnailCache[cacheKey] = thumbnail;
        }
        completer.complete(thumbnail);
        _thumbnailCompleters.remove(cacheKey);
      }).catchError((error) {
        completer.completeError(error);
        _thumbnailCompleters.remove(cacheKey);
      });
    } else {
      completer.complete(null);
      _thumbnailCompleters.remove(cacheKey);
    }

    return completer.future;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Calendar Gallery'),
        actions: [
          // View mode toggle button
          IconButton(
            icon: Icon(_showLimitedView ? Icons.view_agenda : Icons.view_list),
            onPressed: _toggleViewMode,
            tooltip: _showLimitedView ? 'Show all photos' : 'Show 6 photos only',
          ),
          PopupMenuButton<String>(
            onSelected: _onSortChanged,
            itemBuilder: (context) => [
              CheckedPopupMenuItem(
                value: 'list',
                checked: _selectedSort == 'list',
                child: const Row(
                  children: [Icon(Icons.list), SizedBox(width: 8), Text('List Photos (Newest First)')],
                ),
              ),
              CheckedPopupMenuItem(
                value: 'most_photos',
                checked: _selectedSort == 'most_photos',
                child: const Row(
                  children: [Icon(Icons.photo_library), SizedBox(width: 8), Text('Most Photos First')],
                ),
              ),
              CheckedPopupMenuItem(
                value: 'most_storage',
                checked: _selectedSort == 'most_storage',
                child: const Row(
                  children: [Icon(Icons.storage), SizedBox(width: 8), Text('Most Storage First')],
                ),
              ),
              const PopupMenuDivider(),
              CheckedPopupMenuItem(
                value: 'view_grid',
                checked: _selectedView == 'grid',
                child: const Row(
                  children: [Icon(Icons.grid_view), SizedBox(width: 8), Text('View: Grid')],
                ),
              ),
              CheckedPopupMenuItem(
                value: 'view_list',
                checked: _selectedView == 'list',
                child: const Row(
                  children: [Icon(Icons.view_list), SizedBox(width: 8), Text('View: List')],
                ),
              ),
              CheckedPopupMenuItem(
                value: 'view_timeline',
                checked: _selectedView == 'timeline',
                child: const Row(
                  children: [Icon(Icons.timeline), SizedBox(width: 8), Text('View: Timeline')],
                ),
              ),
            ],
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.error_outline, size: 64, color: Colors.red.shade300),
                      const SizedBox(height: 16),
                      Text(_error!, style: const TextStyle(fontSize: 16)),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: () {
                          openAppSettings();
                        },
                        child: const Text('Open App Settings'),
                      ),
                    ],
                  ),
                )
              : _buildCalendarView(),
    );
  }

  Widget _buildCalendarView() {
    if (_groupedMedia.isEmpty) {
      if (_isProcessingData) {
        return const Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Processing media...'),
              SizedBox(height: 8),
              Text('This may take a moment for large libraries'),
            ],
          ),
        );
      }
      
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.calendar_today, size: 64, color: Colors.grey),
            SizedBox(height: 16),
            Text('No media found'),
            SizedBox(height: 8),
            Text('Try refreshing or check permissions'),
          ],
        ),
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (ScrollNotification scrollInfo) {
        // Load more media when user scrolls near the bottom
        if (scrollInfo.metrics.pixels >= scrollInfo.metrics.maxScrollExtent - 200 && 
            _hasMoreMedia && 
            !_isLoadingMore) {
          _loadMoreMedia().then((_) {
            if (_hasMoreMedia && _allMedia.isNotEmpty) {
              _processDataInBackground();
            }
          });
        }
        return false;
      },
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _sortedDates.length + (_hasMoreMedia ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == _sortedDates.length) {
            // Loading indicator at the bottom
            return _hasMoreMedia
                ? const Padding(
                    padding: EdgeInsets.all(16.0),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : const SizedBox.shrink();
          }

          final dateKey = _sortedDates[index];
          final mediaList = _groupedMedia[dateKey]!;
          final date = DateTime.parse(dateKey);
          
          return _buildDateSection(date, mediaList);
        },
      ),
    );
  }

  Widget _buildDateSection(DateTime date, List<pm.AssetEntity> mediaList) {
    final photoCount = mediaList.where((m) => m.type == pm.AssetType.image).length;
    final videoCount = mediaList.where((m) => m.type == pm.AssetType.video).length;
    final totalSize = _calculateTotalSize(mediaList);
                
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Date Header
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark
                  ? Colors.blue.shade900.withValues(alpha: 0.2)
                  : Colors.blue.shade50,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.calendar_today, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _formatDateHeader(date),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      Text(
                        '$photoCount photos, $videoCount videos',
                        style: TextStyle(
                          fontSize: 14,
                          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.expand_more),
                  onPressed: () => _showDateMedia(date, mediaList),
                  tooltip: 'View all media from this date',
                ),
              ],
            ),
          ),
          
          // Media Preview Grid
          Container(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _showLimitedView 
                          ? 'Preview (${mediaList.length > 6 ? 6 : mediaList.length} of ${mediaList.length} items)'
                          : 'All Photos (${mediaList.length} items)',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      _formatBytes(totalSize),
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _buildMediaPreviewGrid(mediaList),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMediaPreviewGrid(List<pm.AssetEntity> mediaList) {
    final previewCount = _showLimitedView 
        ? (mediaList.length > 6 ? 6 : mediaList.length)
        : mediaList.length;
    final previewMedia = mediaList.take(previewCount).toList();

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 1,
      ),
      itemCount: previewCount,
      itemBuilder: (context, index) {
        final media = previewMedia[index];
        return _buildMediaThumbnail(media);
      },
    );
  }

  Widget _buildMediaThumbnail(pm.AssetEntity media) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Stack(
        children: [
          FutureBuilder<Uint8List?>(
            future: _getThumbnail(media, size: 150),
            builder: (context, snapshot) {
              if (snapshot.hasData && snapshot.data != null) {
                return Image.memory(
                  snapshot.data!,
                  width: double.infinity,
                  height: double.infinity,
                  fit: BoxFit.cover,
                );
              } else {
                return Container(
                  color: Colors.grey.shade200,
                  child: Icon(
                    media.type == pm.AssetType.video ? Icons.videocam : Icons.photo,
                    color: Colors.grey.shade400,
                  ),
                );
              }
            },
          ),
          if (media.type == pm.AssetType.video)
            Positioned(
              bottom: 4,
              right: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(4),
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
    );
  }

  void _showDateMedia(DateTime date, List<pm.AssetEntity> mediaList) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => DateMediaDetailScreen(
          date: date,
          mediaList: mediaList,
          selectedView: _selectedView,
        ),
      ),
    );
  }

  String _formatDateHeader(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(date.year, date.month, date.day);
    final diffDays = today.difference(d).inDays;
    
    if (diffDays == 0) return 'Today';
    if (diffDays == 1) return 'Yesterday';
    if (diffDays < 7) return '$diffDays days ago';
    
    return '${date.day} ${_getMonthName(date.month)} ${date.year}';
  }

  String _getMonthName(int month) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return months[month - 1];
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}

class DateMediaDetailScreen extends StatefulWidget {
  final DateTime date;
  final List<pm.AssetEntity> mediaList;
  final String selectedView;

  const DateMediaDetailScreen({
    super.key,
    required this.date,
    required this.mediaList,
    required this.selectedView,
  });

  @override
  State<DateMediaDetailScreen> createState() => _DateMediaDetailScreenState();
}

class _DateMediaDetailScreenState extends State<DateMediaDetailScreen> {
  bool _selectMode = false;
  final Set<pm.AssetEntity> _selectedItems = {};
  String _selectedView = 'grid';
  
  // Performance optimization variables
  final Map<String, Uint8List> _thumbnailCache = {};
  final Map<String, Completer<Uint8List?>> _thumbnailCompleters = {};

  @override
  void dispose() {
    _clearThumbnailCache();
    super.dispose();
  }

  void _clearThumbnailCache() {
    _thumbnailCache.clear();
    _thumbnailCompleters.clear();
  }

  // Optimized thumbnail loading with caching
  Future<Uint8List?> _getThumbnail(pm.AssetEntity media, {int size = 200}) {
    final cacheKey = '${media.id}_$size';
    
    // Return cached thumbnail if available
    if (_thumbnailCache.containsKey(cacheKey)) {
      return Future.value(_thumbnailCache[cacheKey]);
    }

    // Return existing completer if request is in progress
    if (_thumbnailCompleters.containsKey(cacheKey)) {
      return _thumbnailCompleters[cacheKey]!.future;
    }

    // Create new completer and start loading
    final completer = Completer<Uint8List?>();
    _thumbnailCompleters[cacheKey] = completer;

    if (media.type == pm.AssetType.image || media.type == pm.AssetType.video) {
      media.thumbnailDataWithSize(pm.ThumbnailSize(size, size)).then((thumbnail) {
        if (thumbnail != null) {
          // Limit cache size to prevent memory issues
          if (_thumbnailCache.length > 200) {
            final keysToRemove = _thumbnailCache.keys.take(50).toList();
            for (final key in keysToRemove) {
              _thumbnailCache.remove(key);
            }
          }
          _thumbnailCache[cacheKey] = thumbnail;
        }
        completer.complete(thumbnail);
        _thumbnailCompleters.remove(cacheKey);
      }).catchError((error) {
        completer.completeError(error);
        _thumbnailCompleters.remove(cacheKey);
      });
    } else {
      completer.complete(null);
      _thumbnailCompleters.remove(cacheKey);
    }

    return completer.future;
  }

  @override
  void initState() {
    super.initState();
    _selectedView = widget.selectedView;
  }

  void _toggleSelectMode() {
    setState(() {
      _selectMode = !_selectMode;
      if (!_selectMode) {
        _selectedItems.clear();
      }
    });
  }

  void _toggleItemSelection(pm.AssetEntity item) {
    setState(() {
      if (_selectedItems.contains(item)) {
        _selectedItems.remove(item);
      } else {
        _selectedItems.add(item);
      }
    });
  }

  void _deleteSelectedItems() {
    if (_selectedItems.isEmpty) return;
    
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Selected Items'),
        content: Text('Are you sure you want to delete ${_selectedItems.length} selected items?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              // TODO: Implement actual deletion
              setState(() {
                _selectedItems.clear();
                _selectMode = false;
              });
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Deleted ${_selectedItems.length} items')),
              );
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.date.day} ${_getMonthName(widget.date.month)} ${widget.date.year}'),
        actions: [
          if (_selectMode) ...[
            Text('${_selectedItems.length} selected'),
            const SizedBox(width: 16),
            IconButton(
              icon: const Icon(Icons.delete),
              onPressed: _selectedItems.isNotEmpty ? _deleteSelectedItems : null,
              tooltip: 'Delete selected',
            ),
          ],
          IconButton(
            icon: Icon(_selectMode ? Icons.close : Icons.select_all),
            onPressed: _toggleSelectMode,
            tooltip: _selectMode ? 'Cancel selection' : 'Select items',
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              setState(() {
                _selectedView = value;
              });
            },
            itemBuilder: (context) => [
              CheckedPopupMenuItem(
                value: 'grid',
                checked: _selectedView == 'grid',
                child: const Row(
                  children: [Icon(Icons.grid_view), SizedBox(width: 8), Text('Grid View')],
                ),
              ),
              CheckedPopupMenuItem(
                value: 'list',
                checked: _selectedView == 'list',
                child: const Row(
                  children: [Icon(Icons.view_list), SizedBox(width: 8), Text('List View')],
                ),
              ),
              CheckedPopupMenuItem(
                value: 'timeline',
                checked: _selectedView == 'timeline',
                child: const Row(
                  children: [Icon(Icons.timeline), SizedBox(width: 8), Text('Timeline View')],
                ),
              ),
            ],
          ),
        ],
      ),
      body: _buildMediaContent(),
    );
  }

  Widget _buildMediaContent() {
    switch (_selectedView) {
      case 'grid':
        return _buildMediaGrid();
      case 'list':
        return _buildMediaList();
      case 'timeline':
        return _buildMediaTimeline();
      default:
        return _buildMediaGrid();
    }
  }

  Widget _buildMediaGrid() {
    final width = MediaQuery.of(context).size.width;
    const horizontalPadding = 16.0;
    const gap = 8.0;
    final usable = width - (horizontalPadding * 2);
    final targetTileWidth = 120.0;
    int crossAxisCount = (usable / (targetTileWidth + gap)).floor();
    if (crossAxisCount < 2) crossAxisCount = 2;
    if (crossAxisCount > 6) crossAxisCount = 6;

    return GridView.builder(
            padding: const EdgeInsets.all(16),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        crossAxisSpacing: gap,
        mainAxisSpacing: gap,
      ),
      itemCount: widget.mediaList.length,
      itemBuilder: (context, index) {
        final media = widget.mediaList[index];
        final isSelected = _selectedItems.contains(media);
        
        return InkWell(
          onTap: () {
            if (_selectMode) {
              _toggleItemSelection(media);
            } else {
              _showMediaDetails(media);
            }
          },
          onLongPress: () {
            if (!_selectMode) {
              _toggleSelectMode();
              _toggleItemSelection(media);
            }
          },
          child: Stack(
              children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: FutureBuilder<Uint8List?>(
                  future: _getThumbnail(media, size: 200),
                  builder: (context, snapshot) {
                    if (snapshot.hasData && snapshot.data != null) {
                      return Image.memory(
                        snapshot.data!,
                        width: double.infinity,
                        height: double.infinity,
                        fit: BoxFit.cover,
                      );
                    } else {
                      return Container(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.grey.shade800
                            : Colors.grey.shade200,
                        child: Icon(
                          media.type == pm.AssetType.video ? Icons.videocam : Icons.photo,
                          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4),
                        ),
                      );
                    }
                  },
                ),
              ),
              if (_selectMode)
                Positioned(
                  top: 4,
                  right: 4,
                  child: Container(
                    decoration: BoxDecoration(
                      color: isSelected ? Colors.blue : Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSelected ? Colors.blue : Colors.grey,
                        width: 2,
                      ),
                    ),
                    child: Icon(
                      isSelected ? Icons.check : Icons.circle_outlined,
                      color: isSelected ? Colors.white : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4),
                      size: 20,
                    ),
                  ),
                ),
              if (media.type == pm.AssetType.video)
                Positioned(
                  bottom: 4,
                  left: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Icon(Icons.play_arrow, color: Colors.white, size: 14),
                        SizedBox(width: 4),
                        Text('Video', style: TextStyle(color: Colors.white, fontSize: 10)),
              ],
            ),
          ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMediaList() {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: widget.mediaList.length,
              itemBuilder: (context, index) {
        final media = widget.mediaList[index];
        final isSelected = _selectedItems.contains(media);
        
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: FutureBuilder<Uint8List?>(
              future: _getThumbnail(media, size: 60),
              builder: (context, snapshot) {
                if (snapshot.hasData && snapshot.data != null) {
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(snapshot.data!, width: 60, height: 60, fit: BoxFit.cover),
                  );
                } else {
                  return Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? Colors.grey.shade800
                          : Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      media.type == pm.AssetType.video ? Icons.videocam : Icons.photo,
                      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4),
                    ),
                  );
                }
              },
            ),
            title: Text(media.title ?? 'Untitled'),
            subtitle: Text('${_formatDate(media.createDateTime)} • ${_formatBytes(media.width ?? 0)}'),
            trailing: _selectMode
                ? Checkbox(
                    value: isSelected,
                    onChanged: (value) => _toggleItemSelection(media),
                  )
                : IconButton(
                    icon: const Icon(Icons.more_vert),
                    onPressed: () => _showMediaOptions(media),
                  ),
                  onTap: () {
              if (_selectMode) {
                _toggleItemSelection(media);
              } else {
                _showMediaDetails(media);
              }
            },
            onLongPress: () {
              if (!_selectMode) {
                _toggleSelectMode();
                _toggleItemSelection(media);
              }
            },
          ),
        );
      },
    );
  }

  Widget _buildMediaTimeline() {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: widget.mediaList.length,
      itemBuilder: (context, index) {
        final media = widget.mediaList[index];
        final isSelected = _selectedItems.contains(media);
        
        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          child: Row(
            children: [
              // Time indicator
              Container(
                    width: 60,
                alignment: Alignment.center,
                child: Text(
                  _formatTime(media.createDateTime),
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey.shade600,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              
              // Media thumbnail
              Container(
                width: 80,
                height: 80,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                child: InkWell(
                  onTap: () {
                    if (_selectMode) {
                      _toggleItemSelection(media);
                    } else {
                      _showMediaDetails(media);
                    }
                  },
                  onLongPress: () {
                    if (!_selectMode) {
                      _toggleSelectMode();
                      _toggleItemSelection(media);
                    }
                  },
                  child: Stack(
                              children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                                      child: FutureBuilder<Uint8List?>(
                future: _getThumbnail(media, size: 80),
                          builder: (context, snapshot) {
                            if (snapshot.hasData && snapshot.data != null) {
                              return Image.memory(
                                snapshot.data!,
                                width: 80,
                                height: 80,
                                  fit: BoxFit.cover,
                              );
                            } else {
                              return Container(
                                color: Colors.grey.shade200,
                                child: Icon(
                                  media.type == pm.AssetType.video ? Icons.videocam : Icons.photo,
                                  color: Colors.grey.shade400,
                                ),
                              );
                            }
                          },
                        ),
                      ),
                      if (_selectMode)
                        Positioned(
                          top: 4,
                          right: 4,
                          child: Container(
                            decoration: BoxDecoration(
                              color: isSelected ? Colors.blue : Colors.white,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isSelected ? Colors.blue : Colors.grey,
                                width: 1,
                              ),
                            ),
                                  child: Icon(
                              isSelected ? Icons.check : Icons.circle_outlined,
                              color: isSelected ? Colors.white : Colors.grey,
                              size: 16,
                            ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
              
              // Media info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      media.title ?? 'Untitled',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_formatBytes(media.width ?? 0)} • ${media.type == pm.AssetType.video ? 'Video' : 'Photo'}',
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey.shade600,
            ),
          ),
        ],
      ),
              ),
              
              // Action buttons
              if (!_selectMode)
                IconButton(
                  icon: const Icon(Icons.more_vert),
                  onPressed: () => _showMediaOptions(media),
                ),
            ],
          ),
        );
      },
    );
  }

  void _showMediaDetails(pm.AssetEntity media) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(media.title ?? 'Media Details'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Type: ${media.type == pm.AssetType.video ? 'Video' : 'Photo'}'),
            Text('Size: ${_formatBytes(media.width ?? 0)}'),
            Text('Created: ${_formatDate(media.createDateTime)}'),
            if (media.width != null && media.height != null)
              Text('Dimensions: ${media.width}x${media.height}'),
            Text('Duration: ${media.duration != null ? '${media.duration}s' : 'Unknown'}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
              ),
            ],
          ),
    );
  }

  void _showMediaOptions(pm.AssetEntity media) {
    showModalBottomSheet(
      context: context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.download),
            title: const Text('Download'),
            onTap: () {
              Navigator.pop(context);
              // TODO: Implement download
            },
          ),
          ListTile(
            leading: const Icon(Icons.share),
            title: const Text('Share'),
            onTap: () {
              Navigator.pop(context);
              // TODO: Implement share
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete),
            title: const Text('Delete'),
            onTap: () {
              Navigator.pop(context);
              // TODO: Implement delete
            },
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime? date) {
    if (date == null) return 'Unknown Date';
    final now = DateTime.now();
    final difference = now.difference(date);
    
    if (difference.inDays == 0) return 'Today';
    if (difference.inDays == 1) return 'Yesterday';
    if (difference.inDays < 7) return '${difference.inDays} days ago';
    if (difference.inDays < 30) return '${(difference.inDays / 7).floor()} weeks ago';
    if (difference.inDays < 365) return '${(difference.inDays / 30).floor()} months ago';
    return '${(difference.inDays / 365).floor()} years ago';
  }

  String _formatTime(DateTime? date) {
    if (date == null) return '--:--';
    return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String _getMonthName(int month) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return months[month - 1];
  }
}
