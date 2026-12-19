import 'package:flutter/material.dart';
import 'models/photo_item.dart';
import 'widgets/problem_state_widget.dart';
import 'services/device_media_service.dart';
import 'album_videos_screen.dart';
import 'package:open_filex/open_filex.dart';
import 'models/video_album.dart';
import 'services/cloud_backup_service.dart';
import 'services/google_oauth2_account_manager.dart';
import 'models/google_account.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DeviceVideoScreen extends StatefulWidget {
  const DeviceVideoScreen({super.key});

  @override
  State<DeviceVideoScreen> createState() => _DeviceVideoScreenState();
}

class _DeviceVideoScreenState extends State<DeviceVideoScreen> {
  List<PhotoItem> _deviceVideos = [];
  bool _isLoading = true;
  bool _hasPermission = false;
  String _selectedView = 'grid'; // 'grid', 'list'
  String? _errorMessage;
  final Map<String, List<PhotoItem>> _videosByFolder = {};
  List<VideoAlbum> _quickAlbums = [];
  final Map<String, int> _albumSizes = {}; // albumId -> total bytes
  final Map<String, DateTime> _albumLatest = {}; // albumId -> latest modified
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  String _sortMode = 'size'; // 'size', 'modified', 'name', 'count'
  // Unified search state
  List<PhotoItem> _searchVideoResults = [];

  // Selection
  bool _selectionMode = false;
  final Set<String> _selectedAlbumIds = {};

  @override
  void initState() {
    super.initState();
    _loadPersistedView();
    _loadDeviceVideos();
  }

  Future<void> _loadPersistedView() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getString('device_videos_selected_view');
      if (v == 'grid' || v == 'list') {
        setState(() {
          _selectedView = v!;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadDeviceVideos() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      // First check device media availability
      debugPrint('🔍 Checking device media availability...');
      final availability = await DeviceMediaService.checkDeviceMediaAvailability();
      
      if (!availability['hasPermission']) {
        setState(() {
          _hasPermission = false;
          _errorMessage = 'Permission denied. Please grant photo access permission to view device videos.';
          _isLoading = false;
        });
        return;
      }

      setState(() {
        _hasPermission = true;
      });

      debugPrint('📊 Device media status: ${availability['videoCount']} videos, ${availability['photoCount']} photos, ${availability['albumCount']} albums');

      if (availability['videoCount'] == 0) {
        setState(() {
          _deviceVideos = [];
          _isLoading = false;
          _errorMessage = 'No videos found on your device. The device video button will show videos once you have some stored on your device.';
        });
        return;
      }

      // Fast path: load only album metadata first
      debugPrint('🎥 Loading album list (fast)...');
      final albums = await DeviceMediaService.listVideoAlbumsQuick();
      // Merge with custom folders (as zero-count placeholder items)
      final custom = await DeviceMediaService.loadCustomFolders();
      final placeholders = custom.map((c) => VideoAlbum(id: c['path']!, name: c['name']!, count: 0, coverAssetId: null));
      final merged = <VideoAlbum>[];
      merged.addAll(albums);
      // Avoid duplicates by name
      final existingNames = albums.map((a) => a.name).toSet();
      for (final p in placeholders) {
        if (!existingNames.contains(p.name)) merged.add(p);
      }
      setState(() {
        _quickAlbums = merged;
        _isLoading = false;
      });
      // compute sizes in background
      for (final a in albums) {
        DeviceMediaService.albumTotalSizeBytes(a.id).then((bytes) {
          if (!mounted) return;
          setState(() {
            _albumSizes[a.id] = bytes;
          });
        });
        DeviceMediaService.albumLatestModified(a.id).then((dt) {
          if (!mounted || dt == null) return;
          setState(() {
            _albumLatest[a.id] = dt;
          });
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Error loading device videos: $e';
        _isLoading = false;
      });
      debugPrint('Error in _loadDeviceVideos: $e');
    }
  }

  Future<void> _retryWithPermissions() async {
    await _loadDeviceVideos();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: _selectionMode
            ? Text('${_selectedAlbumIds.length} selected')
            : _isSearching
                ? Container(
                    height: 44,
                    decoration: BoxDecoration(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? Colors.grey.shade900
                          : Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.grey.shade800
                            : Colors.grey.shade300,
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        const Icon(Icons.search, color: Colors.grey),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                    controller: _searchController,
                    autofocus: true,
                    decoration: const InputDecoration(
                              hintText: 'Search folders and videos...',
                      border: InputBorder.none,
                    ),
                            onChanged: _onSearchChanged,
                          ),
                        ),
                        if (_searchController.text.isNotEmpty)
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                _searchController.clear();
                                _searchVideoResults = [];
                              });
                            },
                            child: const Icon(Icons.close, color: Colors.grey),
                          ),
                      ],
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Device Videos',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_quickAlbums.length} folders • View: ${_selectedView == 'grid' ? 'Grid' : 'List'}',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          if (_selectionMode) ...[
            TextButton(
              onPressed: _toggleSelectAll,
              child: const Text('Select All'),
            ),
            IconButton(
              icon: const Icon(Icons.copy),
              onPressed: _copySelectedAlbums,
              tooltip: 'Copy',
            ),
            IconButton(
              icon: const Icon(Icons.delete),
              onPressed: _confirmDeleteSelectedAlbums,
              tooltip: 'Delete',
            ),
            IconButton(
              icon: const Icon(Icons.cloud_upload),
              onPressed: _uploadSelectedAlbums,
              tooltip: 'Upload',
            ),
            IconButton(
              icon: const Icon(Icons.drive_file_move),
              onPressed: _moveSelectedAlbums,
              tooltip: 'Move',
            ),
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => setState(() {
                _selectionMode = false;
                _selectedAlbumIds.clear();
              }),
            ),
          ] else ...[
            if (!_isSearching)
              IconButton(
                icon: Icon(_selectedView == 'grid' ? Icons.view_list : Icons.grid_view),
                onPressed: () async {
                  setState(() {
                    _selectedView = _selectedView == 'grid' ? 'list' : 'grid';
                  });
                  try {
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setString('device_videos_selected_view', _selectedView);
                  } catch (_) {}
                },
                tooltip: 'Toggle layout',
              ),
            if (!_isSearching)
              PopupMenuButton<String>(
                onSelected: (value) => setState(() => _sortMode = value),
                itemBuilder: (context) => [
                  CheckedPopupMenuItem(
                    value: 'size',
                    checked: _sortMode == 'size',
                    child: const Row(
                      children: [Icon(Icons.sd_storage, size: 18), SizedBox(width: 8), Text('Size (largest)')],
                    ),
                  ),
                  CheckedPopupMenuItem(
                    value: 'modified',
                    checked: _sortMode == 'modified',
                    child: const Row(
                      children: [Icon(Icons.update, size: 18), SizedBox(width: 8), Text('Modified (newest)')],
                    ),
                  ),
                  CheckedPopupMenuItem(
                    value: 'count',
                    checked: _sortMode == 'count',
                    child: const Row(
                      children: [Icon(Icons.format_list_numbered, size: 18), SizedBox(width: 8), Text('Count (most)')],
                    ),
                  ),
                  CheckedPopupMenuItem(
                    value: 'name',
                    checked: _sortMode == 'name',
                    child: const Row(
                      children: [Icon(Icons.sort_by_alpha, size: 18), SizedBox(width: 8), Text('Name (A-Z)')],
                    ),
                  ),
                ],
                icon: const Icon(Icons.tune),
                tooltip: 'Sort options',
              ),
            IconButton(
              icon: Icon(_isSearching ? Icons.close : Icons.search),
              onPressed: () {
                setState(() {
                  if (_isSearching) {
                    _isSearching = false;
                    _searchController.clear();
                    _searchVideoResults = [];
                  } else {
                    _isSearching = true;
                  }
                });
              },
              tooltip: _isSearching ? 'Close search' : 'Search',
            ),
          ],
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : !_hasPermission
              ? _buildPermissionDeniedState()
              : _errorMessage != null
                  ? _buildErrorState()
                  : _isSearching && _searchController.text.trim().isNotEmpty
                      ? _buildUnifiedSearchResults()
                      : (_quickAlbums.isEmpty)
                      ? _buildEmptyState()
                      : _buildAlbumsQuickContent(),
      floatingActionButton: _hasPermission && !_selectionMode
          ? FloatingActionButton.extended(
              onPressed: _promptCreateFolder,
              icon: const Icon(Icons.create_new_folder),
              label: const Text('Create folder'),
            )
          : null,
    );
  }

  Widget _buildPermissionDeniedState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.block,
            size: 80,
            color: Colors.orange.shade400,
          ),
          const SizedBox(height: 16),
          Text(
            'Permission Required',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'This app needs access to your device media to show videos',
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey.shade500,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: _retryWithPermissions,
            icon: const Icon(Icons.refresh),
            label: const Text('Grant Permission'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return ProblemStateWidget(
      title: 'Error loading videos',
      message: _errorMessage ?? 'An unknown error occurred',
      onRetry: _loadDeviceVideos,
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.videocam_off_outlined,
            size: 80,
            color: Colors.grey.shade400,
          ),
          const SizedBox(height: 16),
          Text(
            'No videos found',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Videos stored on your device will appear here',
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey.shade500,
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: () {
              _showVideoOptions(context);
            },
            icon: const Icon(Icons.videocam),
            label: const Text('Record Video'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVideosContent() {
    return Column(
      children: [
        // Stats header
        Container(
          padding: const EdgeInsets.all(16),
          color: Theme.of(context).brightness == Brightness.dark
              ? Colors.grey.shade900.withValues(alpha: 0.5)
              : Colors.grey.shade50,
          child: Row(
            children: [
              Icon(Icons.videocam, color: Colors.red.shade600, size: 20),
              const SizedBox(width: 8),
              Text(
                '${_deviceVideos.length} videos',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: Colors.grey.shade700,
                ),
              ),
              const Spacer(),
              Text(
                _formatTotalSize(),
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ),
        
        // Videos grid/list
        Expanded(
          child: _selectedView == 'grid'
              ? _buildVideosGrid()
              : _buildVideosList(),
        ),
      ],
    );
  }

  Widget _buildAlbumsContent() {
    final entries = _videosByFolder.entries.toList()
      ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()));

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          color: Colors.grey.shade50,
          child: Row(
            children: [
              Icon(Icons.folder, color: Colors.amber.shade700, size: 20),
              const SizedBox(width: 8),
              Text(
                '${entries.length} folders',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  color: Colors.grey.shade700,
                ),
              ),
              const Spacer(),
              Text(
                _formatTotalSize(),
                style: TextStyle(
                  fontSize: 14,
                  color: Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: entries.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final entry = entries[index];
              final albumName = entry.key;
              final videos = entry.value;
              // Use the first video's thumbnail as folder preview
              final firstVideo = videos.isNotEmpty ? videos.first : null;
              return ListTile(
                tileColor: Theme.of(context).cardColor,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (firstVideo != null && firstVideo.thumbnailUrl.isNotEmpty && firstVideo.thumbnailUrl != 'placeholder_thumbnail')
                          Image.network(firstVideo.thumbnailUrl, fit: BoxFit.cover, errorBuilder: (_, __, ___) => _buildPlaceholderThumbnail(size: 56))
                        else
                          _buildPlaceholderThumbnail(size: 56),
                        Container(color: Colors.black.withValues(alpha: 0.15)),
                        const Align(alignment: Alignment.center, child: Icon(Icons.folder, color: Colors.white)),
                      ],
                    ),
                  ),
                ),
                title: Text(albumName),
                subtitle: Text('${videos.length} videos'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AlbumVideosScreen(albumId: '', albumName: albumName, totalCount: videos.length, initialVideos: videos),
                    ),
                  );
                },
                onLongPress: () {
                  setState(() {
                    _selectionMode = true;
                  });
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildAlbumsQuickContent() {
    if (_quickAlbums.isEmpty) {
      // fallback to legacy if quick list not available
      return _buildAlbumsContent();
    }

    final items = _filteredAndSortedAlbums();

    // Compute total size across visible items
    int totalBytes = 0;
    for (final a in items) {
      totalBytes += (_albumSizes[a.id] ?? 0);
    }

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: Colors.grey.shade50,
          child: Row(
            children: [
              Icon(Icons.folder, color: Colors.amber.shade700, size: 18),
              const SizedBox(width: 6),
              Text(
                '${items.length} folders',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Colors.grey.shade800),
              ),
              const Spacer(),
              Text(
                _formatFileSize(totalBytes),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _loadDeviceVideos,
            child: _selectedView == 'grid'
                ? GridView.builder(
                    padding: const EdgeInsets.all(16),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 2.0,
                    ),
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final album = items[index];
                      final isSelected = _selectedAlbumIds.contains(album.id);
                      return InkWell(
                        onTap: () async {
                          if (_selectionMode) {
                            setState(() {
                              if (isSelected) {
                                _selectedAlbumIds.remove(album.id);
                                if (_selectedAlbumIds.isEmpty) _selectionMode = false;
                              } else {
                                _selectedAlbumIds.add(album.id);
                              }
                            });
                            return;
                          }
                          final firstPage = await DeviceMediaService.loadAlbumVideosPage(albumId: album.id, page: 0, pageSize: 60);
                          if (!mounted) return;
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => AlbumVideosScreen(
                                albumId: album.id,
                                albumName: album.name,
                                totalCount: album.count,
                                initialVideos: firstPage,
                              ),
                            ),
                          );
                        },
                        onLongPress: () {
                          setState(() {
                            _selectionMode = true;
                            _selectedAlbumIds.add(album.id);
                          });
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            color: Theme.of(context).cardColor,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              FutureBuilder(
                                future: album.coverAssetId != null
                                    ? DeviceMediaService.getThumbnailBytes(album.coverAssetId!, width: 120, height: 120)
                                    : Future.value(null),
                                builder: (context, snapshot) {
                                  final thumb = (snapshot.connectionState == ConnectionState.done && snapshot.hasData && snapshot.data != null)
                                      ? ClipRRect(
                                          borderRadius: BorderRadius.circular(6),
                                          child: Image.memory(snapshot.data as dynamic, width: 56, height: 56, fit: BoxFit.cover),
                                        )
                                      : _buildPlaceholderThumbnail(size: 56);
                                  return Stack(
                                    alignment: Alignment.topRight,
                                    children: [
                                      thumb,
                                      if (isSelected)
                                        const CircleAvatar(radius: 10, backgroundColor: Colors.blue, child: Icon(Icons.check, size: 14, color: Colors.white)),
                                    ],
                                  );
                                },
                              ),
                              const SizedBox(width: 12),
                              Flexible(
                                child: Text(
                                  album.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Icon(Icons.chevron_right),
                            ],
                          ),
                        ),
                      );
                    },
                  )
                : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final album = items[index];
                final isSelected = _selectedAlbumIds.contains(album.id);
                return ListTile(
          selected: isSelected,
          selectedTileColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
          tileColor: Theme.of(context).cardColor,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          leading: SizedBox(
            width: 56,
            height: 56,
            child: FutureBuilder(
              future: album.coverAssetId != null
                  ? DeviceMediaService.getThumbnailBytes(album.coverAssetId!, width: 120, height: 120)
                  : Future.value(null),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return _buildPlaceholderThumbnail(size: 56);
                }
                if (snapshot.hasData && snapshot.data != null) {
                  return Stack(
                    alignment: Alignment.topRight,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.memory(snapshot.data as dynamic, width: 56, height: 56, fit: BoxFit.cover),
                      ),
                      if (isSelected)
                        const CircleAvatar(radius: 10, backgroundColor: Colors.blue, child: Icon(Icons.check, size: 14, color: Colors.white)),
                    ],
                  );
                }
                return Stack(
                  alignment: Alignment.topRight,
                  children: [
                    _buildPlaceholderThumbnail(size: 56),
                    if (isSelected)
                      const CircleAvatar(radius: 10, backgroundColor: Colors.blue, child: Icon(Icons.check, size: 14, color: Colors.white)),
                  ],
                );
              },
            ),
          ),
          title: Text(album.name),
          subtitle: Text('${album.count} videos • ${_formatFileSize((_albumSizes[album.id] ?? 0))} • Modified ${_formatRelativeDate(_albumLatest[album.id])}'),
          trailing: _selectionMode ? null : const Icon(Icons.chevron_right),
          onTap: () async {
            if (_selectionMode) {
              setState(() {
                if (isSelected) {
                  _selectedAlbumIds.remove(album.id);
                  if (_selectedAlbumIds.isEmpty) _selectionMode = false;
                } else {
                  _selectedAlbumIds.add(album.id);
                }
              });
              return;
            }
            // Load first page lazily and navigate streaming-ready screen
            final firstPage = await DeviceMediaService.loadAlbumVideosPage(albumId: album.id, page: 0, pageSize: 60);
            if (!mounted) return;
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => AlbumVideosScreen(
                  albumId: album.id,
                  albumName: album.name,
                  totalCount: album.count,
                  initialVideos: firstPage,
                ),
              ),
            );
          },
          onLongPress: () {
            setState(() {
              _selectionMode = true;
              _selectedAlbumIds.add(album.id);
            });
          },
        );
      },
    ),
          ),
        ),
      ],
    );
  }

  List<VideoAlbum> _filteredAndSortedAlbums() {
    final query = _searchController.text.trim().toLowerCase();
    final base = query.isEmpty
        ? _quickAlbums
        : _quickAlbums.where((a) => a.name.toLowerCase().contains(query)).toList();
    base.sort((a, b) {
      switch (_sortMode) {
        case 'modified':
          final da = _albumLatest[a.id];
          final db = _albumLatest[b.id];
          if (da != null && db != null && da != db) return db.compareTo(da);
          final saM = _albumSizes[a.id] ?? -1;
          final sbM = _albumSizes[b.id] ?? -1;
          if (saM != sbM) return sbM.compareTo(saM);
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case 'count':
          if (a.count != b.count) return b.count.compareTo(a.count);
          final saC = _albumSizes[a.id] ?? -1;
          final sbC = _albumSizes[b.id] ?? -1;
          if (saC != sbC) return sbC.compareTo(saC);
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case 'name':
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case 'size':
        default:
          final sa = _albumSizes[a.id] ?? -1;
          final sb = _albumSizes[b.id] ?? -1;
          if (sa != sb) return sb.compareTo(sa); // bigger first
          final daS = _albumLatest[a.id];
          final dbS = _albumLatest[b.id];
          if (daS != null && dbS != null && daS != dbS) return dbS.compareTo(daS);
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
    });
    return base;
  }

  String _formatRelativeDate(DateTime? dt) {
    if (dt == null) return '—';
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inDays >= 365) return '${(diff.inDays / 365).floor()}y ago';
    if (diff.inDays >= 30) return '${(diff.inDays / 30).floor()}mo ago';
    if (diff.inDays >= 7) return '${(diff.inDays / 7).floor()}w ago';
    if (diff.inDays > 0) return '${diff.inDays}d ago';
    if (diff.inHours > 0) return '${diff.inHours}h ago';
    if (diff.inMinutes > 0) return '${diff.inMinutes}m ago';
    return 'just now';
  }

  Widget _buildVideosGrid() {
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemCount: _deviceVideos.length,
      itemBuilder: (context, index) {
        final video = _deviceVideos[index];
        return _buildVideoGridItem(video);
      },
    );
  }

  Widget _buildVideosList() {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _deviceVideos.length,
      itemBuilder: (context, index) {
        final video = _deviceVideos[index];
        return _buildVideoListItem(video);
      },
    );
  }

  Widget _buildVideoGridItem(PhotoItem video) {
    return GestureDetector(
      onTap: () => _showVideoDetails(context, video),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.grey.withValues(alpha: 0.2),
              spreadRadius: 1,
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            children: [
              video.thumbnailUrl.isNotEmpty && video.thumbnailUrl != 'placeholder_thumbnail'
                  ? Image.network(
                      video.thumbnailUrl,
                      width: double.infinity,
                      height: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) {
                        return _buildPlaceholderThumbnail();
                      },
                    )
                  : _buildPlaceholderThumbnail(),
              // Play button overlay
              Center(
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.play_arrow,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
              ),
              // Duration badge
              Positioned(
                bottom: 4,
                right: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    '2:45',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVideoListItem(PhotoItem video) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            // Video thumbnail with play button
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: video.thumbnailUrl.isNotEmpty && video.thumbnailUrl != 'placeholder_thumbnail'
                      ? Image.network(
                          video.thumbnailUrl,
                          width: 60,
                          height: 60,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) {
                            return _buildPlaceholderThumbnail(size: 60);
                          },
                        )
                      : _buildPlaceholderThumbnail(size: 60),
                ),
                Positioned(
                  top: 18,
                  left: 18,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.6),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow,
                      color: Colors.white,
                      size: 16,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 12),
            // Video info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    video.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w500,
                      fontSize: 16,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _formatFileSize((video.fileSize ?? 0)),
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey.shade600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Created ${_formatDate(video.createdAt)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade500,
                    ),
                  ),
                ],
              ),
            ),
            // Action button
            PopupMenuButton<String>(
              onSelected: (value) => _handleVideoAction(value, video),
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'play',
                  child: Row(
                    children: [
                      Icon(Icons.play_arrow),
                      SizedBox(width: 8),
                      Text('Play'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'share',
                  child: Row(
                    children: [
                      Icon(Icons.share),
                      SizedBox(width: 8),
                      Text('Share'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      Icon(Icons.delete, color: Colors.red),
                      SizedBox(width: 8),
                      Text('Delete', style: TextStyle(color: Colors.red)),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showVideoDetails(BuildContext context, PhotoItem video) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              children: [
                video.url.startsWith('http')
                    ? Image.network(
                        video.url,
                        width: double.infinity,
                        height: 300,
                        fit: BoxFit.cover,
                      )
                    : Container(
                        width: double.infinity,
                        height: 300,
                        color: Colors.grey.shade300,
                        child: Icon(
                          Icons.videocam,
                          color: Colors.grey.shade600,
                          size: 80,
                        ),
                      ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.red.withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'VIDEO',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    video.name,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildDetailRow('Size', _formatFileSize((video.fileSize ?? 0))),
                  _buildDetailRow('Type', video.mediaType),
                  _buildDetailRow('Created', _formatDate(video.createdAt)),
                  _buildDetailRow('Duration', '2:45'),
                ],
              ),
            ),
            OverflowBar(
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Close'),
                ),
                ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context);
                    _handleVideoAction('play', video);
                  },
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                  child: const Text('Play'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Text(
            '$label: ',
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
          Text(value),
        ],
      ),
    );
  }

  void _handleVideoAction(String action, PhotoItem video) {
    switch (action) {
      case 'play':
        _playVideo(video);
        break;
      case 'share':
        _shareVideo(video);
        break;
      case 'delete':
        _deleteVideo(video);
        break;
    }
  }

  void _playVideo(PhotoItem video) {
    if (video.url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Video file not found')),
      );
      return;
    }
    OpenFilex.open(video.url, type: 'video/*');
  }

  void _shareVideo(PhotoItem video) {
    // TODO: Implement video sharing
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Sharing ${video.name}...'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _deleteVideo(PhotoItem video) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Video'),
        content: Text('Are you sure you want to delete "${video.name}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              setState(() {
                _deviceVideos.removeWhere((v) => v.id == video.id);
              });
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('${video.name} deleted'),
                  duration: const Duration(seconds: 2),
                ),
              );
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  void _showVideoOptions(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => Container(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Video Options',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade800,
              ),
            ),
            const SizedBox(height: 20),
            ListTile(
              leading: const Icon(Icons.videocam, color: Colors.red),
              title: const Text('Record New Video'),
              onTap: () {
                Navigator.pop(context);
                _recordVideo();
              },
            ),
            ListTile(
              leading: const Icon(Icons.video_library, color: Colors.blue),
              title: const Text('Choose from Gallery'),
              onTap: () {
                Navigator.pop(context);
                _selectFromGallery();
              },
            ),
            ListTile(
              leading: const Icon(Icons.folder, color: Colors.orange),
              title: const Text('Select Video Files'),
              onTap: () {
                Navigator.pop(context);
                _selectVideoFiles();
              },
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  void _recordVideo() {
    // TODO: Implement video recording
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Video recording feature coming soon!'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _selectFromGallery() {
    // TODO: Implement gallery selection
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Gallery selection feature coming soon!'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  void _selectVideoFiles() {
    // TODO: Implement file selection
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('File selection feature coming soon!'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _promptCreateFolder() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create new folder'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Folder name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Create')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    final dir = await DeviceMediaService.createVideoFolder(name);
    if (!mounted) return;
    if (dir != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Folder created: ${dir.path}')));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Failed to create folder')));
    }
  }


  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String _formatTotalSize() {
    final totalBytes = _deviceVideos.fold<int>(0, (sum, video) => sum + (video.fileSize ?? 0));
    return _formatFileSize(totalBytes);
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final difference = now.difference(date);

    if (difference.inDays > 0) {
      return '${difference.inDays} day${difference.inDays == 1 ? '' : 's'} ago';
    } else if (difference.inHours > 0) {
      return '${difference.inHours} hour${difference.inHours == 1 ? '' : 's'} ago';
    } else if (difference.inMinutes > 0) {
      return '${difference.inMinutes} minute${difference.inMinutes == 1 ? '' : 's'} ago';
    } else {
      return 'Just now';
    }
  }

  Widget _buildPlaceholderThumbnail({double size = double.infinity}) {
    return Container(
      width: size,
      height: size,
      color: Colors.grey.shade300,
      child: Icon(
        Icons.videocam,
        color: Colors.grey.shade600,
        size: size * 0.3,
      ),
    );
  }

  Future<void> _toggleSelectAll() async {
    setState(() {
      if (_selectedAlbumIds.length == _quickAlbums.length) {
        _selectedAlbumIds.clear();
        _selectionMode = false;
      } else {
        _selectedAlbumIds
          ..clear()
          ..addAll(_quickAlbums.map((a) => a.id));
        _selectionMode = true;
      }
    });
  }

  Future<void> _confirmDeleteSelectedAlbums() async {
    if (_selectedAlbumIds.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Selected'),
        content: const Text('Delete all videos inside the selected folders? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;

    // Collect all video asset IDs in selected albums
    final ids = <String>[];
    for (final id in _selectedAlbumIds) {
      final albumIds = await DeviceMediaService.listAlbumVideoIds(id);
      ids.addAll(albumIds);
    }
    final ok = await DeviceMediaService.deleteAssetsByIds(ids);
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Deleted successfully')));
      _selectedAlbumIds.clear();
      _selectionMode = false;
      _loadDeviceVideos();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Failed to delete some items')));
    }
  }

  void _onSearchChanged(String value) async {
    final q = value.trim();
    if (q.isEmpty) {
      setState(() {
        _searchVideoResults = [];
      });
      return;
    }
    final results = await DeviceMediaService.searchVideosByName(q, limit: 200);
    if (!mounted) return;
    setState(() {
      _searchVideoResults = results;
    });
  }

  Widget _buildUnifiedSearchResults() {
    final albums = _filteredAndSortedAlbums();
    final videos = _searchVideoResults;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (albums.isNotEmpty) ...[
          Text('Folders', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          const SizedBox(height: 8),
          ...albums.map((album) {
            final isSelected = _selectedAlbumIds.contains(album.id);
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                tileColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                leading: SizedBox(
                  width: 56,
                  height: 56,
                  child: FutureBuilder(
                    future: album.coverAssetId != null
                        ? DeviceMediaService.getThumbnailBytes(album.coverAssetId!, width: 120, height: 120)
                        : Future.value(null),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return _buildPlaceholderThumbnail(size: 56);
                      }
                      if (snapshot.hasData && snapshot.data != null) {
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Image.memory(snapshot.data as dynamic, width: 56, height: 56, fit: BoxFit.cover),
                        );
                      }
                      return _buildPlaceholderThumbnail(size: 56);
                    },
                  ),
                ),
                title: Text(album.name),
                subtitle: Text('${album.count} videos • ${_formatFileSize((_albumSizes[album.id] ?? 0))}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  if (_selectionMode) {
                    setState(() {
                      if (isSelected) {
                        _selectedAlbumIds.remove(album.id);
                        if (_selectedAlbumIds.isEmpty) _selectionMode = false;
                      } else {
                        _selectedAlbumIds.add(album.id);
                      }
                    });
                    return;
                  }
                  final firstPage = await DeviceMediaService.loadAlbumVideosPage(albumId: album.id, page: 0, pageSize: 60);
                  if (!mounted) return;
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => AlbumVideosScreen(
                        albumId: album.id,
                        albumName: album.name,
                        totalCount: album.count,
                        initialVideos: firstPage,
                      ),
                    ),
                  );
                },
              ),
            );
          }),
          const SizedBox(height: 16),
        ],
        if (videos.isNotEmpty) ...[
          Text('Videos', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
          const SizedBox(height: 8),
          if (_selectedView == 'grid')
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
              ),
              itemCount: videos.length,
              itemBuilder: (context, index) => _buildVideoGridItem(videos[index]),
            )
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              itemCount: videos.length,
              itemBuilder: (context, index) => _buildVideoListItem(videos[index]),
            ),
        ],
        if (albums.isEmpty && videos.isEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 48),
              child: Text('No results', style: TextStyle(color: Colors.grey.shade600)),
            ),
          ),
      ],
    );
  }

  void _uploadSelectedAlbums() {
    _showAccountPickerAndUploadAlbums();
  }

  void _moveSelectedAlbums() {
    _promptMoveAlbumsToFolder();
  }

  Future<void> _showAccountPickerAndUploadAlbums() async {
    if (_selectedAlbumIds.isEmpty) return;
    final accountManager = GoogleOAuth2AccountManager();
    await accountManager.loadAccounts();
    final accounts = accountManager.accounts;
    if (accounts.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No cloud accounts found. Please add an account.')));
      return;
    }

    GoogleAccount? chosen;
      if (!mounted) return null;
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Upload to account'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: accounts.length,
            itemBuilder: (_, i) {
              final a = accounts[i];
              return ListTile(
                leading: const Icon(Icons.account_circle),
                title: Text(a.email),
                onTap: () {
                  chosen = a;
                  Navigator.pop(context);
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ],
      ),
    );
    if (chosen == null) return;

    // Gather files from selected albums and upload sequentially
    final albumIds = _selectedAlbumIds.toList();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    int success = 0, fail = 0;
    final cloud = CloudBackupService();

    for (final albumId in albumIds) {
      final assetIds = await DeviceMediaService.listAlbumVideoIds(albumId);
      for (final assetId in assetIds) {
        final file = await DeviceMediaService.fileForAssetId(assetId);
        if (file == null) { fail++; continue; }
        final ok = await cloud.uploadToGooglePhotos(file, chosen!);
        if (ok) {
          success++;
        } else {
          fail++;
        }
      }
    }

    messenger.showSnackBar(SnackBar(content: Text('Upload complete: $success success, $fail failed')));
  }

  Future<void> _promptMoveAlbumsToFolder() async {
    if (_selectedAlbumIds.isEmpty) return;
    final name = await _pickDestinationFolderName();
    if (name == null || name.isEmpty) return;

    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    int ok = 0, fail = 0;
    for (final albumId in _selectedAlbumIds) {
      final ids = await DeviceMediaService.listAlbumVideoIds(albumId);
      final res = await DeviceMediaService.moveAssetsToFolder(ids, name);
      ok += res.values.where((v) => v).length;
      fail += res.length - res.values.where((v) => v).length;
    }
    messenger.showSnackBar(SnackBar(content: Text('Moved: $ok success, $fail failed')));
  }

  Future<void> _copySelectedAlbums() async {
    if (_selectedAlbumIds.isEmpty) return;
    final name = await _pickDestinationFolderName();
    if (name == null || name.isEmpty) return;

    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    int ok = 0, fail = 0;
    for (final albumId in _selectedAlbumIds) {
      final ids = await DeviceMediaService.listAlbumVideoIds(albumId);
      final res = await DeviceMediaService.copyAssetsToFolder(ids, name);
      ok += res.values.where((v) => v).length;
      fail += res.length - res.values.where((v) => v).length;
    }
    messenger.showSnackBar(SnackBar(content: Text('Copied: $ok success, $fail failed')));
  }

  Future<String?> _pickDestinationFolderName() async {
    final custom = await DeviceMediaService.loadCustomFolders();
    final albums = await DeviceMediaService.listVideoAlbumsQuick();
    final names = <String>{}
      ..addAll(custom.map((e) => e['name'] ?? ''))
      ..addAll(albums.map((a) => a.name));
    names.removeWhere((e) => e.isEmpty);
    final options = names.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    String? chosen;
      if (!mounted) return null;
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Select destination'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 240,
                child: ListView.builder(
                  itemCount: options.length,
                  itemBuilder: (_, i) => ListTile(
                    leading: const Icon(Icons.folder),
                    title: Text(options[i]),
                    onTap: () { chosen = options[i]; Navigator.pop(context); },
                  ),
                ),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.create_new_folder),
                title: const Text('Create new folder'),
                onTap: () async {
                  final controller = TextEditingController();
                  final res = await showDialog<String>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('New folder'),
                      content: TextField(autofocus: true, controller: controller, decoration: const InputDecoration(hintText: 'Folder name')),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                        ElevatedButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Create')),
                      ],
                    ),
                  );
                  if (res != null && res.isNotEmpty) {
                    await DeviceMediaService.createVideoFolder(res);
                    chosen = res;
                    if (context.mounted) Navigator.pop(context);
                  }
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
    return chosen;
  }
}
