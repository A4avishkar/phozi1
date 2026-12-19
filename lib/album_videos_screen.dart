import 'package:flutter/material.dart';
import 'models/photo_item.dart';
import 'package:open_filex/open_filex.dart';
import 'services/device_media_service.dart';
import 'services/cloud_backup_service.dart';
import 'services/google_oauth2_account_manager.dart';
import 'models/google_account.dart';

class AlbumVideosScreen extends StatefulWidget {
  final String albumId;
  final String albumName;
  final int totalCount;
  final List<PhotoItem> initialVideos;

  const AlbumVideosScreen({
    super.key,
    required this.albumId,
    required this.albumName,
    required this.totalCount,
    required this.initialVideos,
  });

  @override
  State<AlbumVideosScreen> createState() => _AlbumVideosScreenState();
}

class _AlbumVideosScreenState extends State<AlbumVideosScreen> {
  final List<PhotoItem> _videos = [];
  final ScrollController _scrollController = ScrollController();
  bool _isLoadingMore = false;
  int _currentPage = 0;
  static const int _pageSize = 60;
  bool _selectionMode = false;
  final Set<String> _selectedVideoIds = {};
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  String _sortMode = 'modified';
  String _viewMode = 'list'; // 'list' | 'grid'

  @override
  void initState() {
    super.initState();
    _videos.addAll(widget.initialVideos);
    _currentPage = _videos.isEmpty ? 0 : 1; // first page already loaded if provided
    _scrollController.addListener(_onScroll);
    // Preload next page in background
    if (_videos.length < widget.totalCount) {
      _loadMore();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_isLoadingMore) return;
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 300) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore) return;
    if (_videos.length >= widget.totalCount) return;
    setState(() {
      _isLoadingMore = true;
    });
    final next = await DeviceMediaService.loadAlbumVideosPage(
      albumId: widget.albumId,
      page: _currentPage,
      pageSize: _pageSize,
    );
    if (!mounted) return;
    setState(() {
      _videos.addAll(next);
      _currentPage += 1;
      _isLoadingMore = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: _selectionMode
            ? Text('${_selectedVideoIds.length} selected')
            : _isSearching
                ? TextField(
                    controller: _searchController,
                    autofocus: true,
                    decoration: const InputDecoration(hintText: 'Search videos...', border: InputBorder.none),
                    onChanged: (_) => setState(() {}),
                  )
                : Text(widget.albumName),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          if (_selectionMode) ...[
            TextButton(onPressed: _toggleSelectAll, child: const Text('Select All')),
            IconButton(icon: const Icon(Icons.copy), onPressed: _copySelectedVideos),
            IconButton(icon: const Icon(Icons.drive_file_move), onPressed: _moveSelectedVideos),
            IconButton(icon: const Icon(Icons.cloud_upload), onPressed: _uploadSelectedVideos),
            IconButton(icon: const Icon(Icons.delete), onPressed: _confirmDeleteSelectedVideos),
            IconButton(icon: const Icon(Icons.close), onPressed: () { setState(() { _selectionMode = false; _selectedVideoIds.clear(); }); }),
          ] else ...[
            if (!_isSearching)
              IconButton(
                icon: Icon(_viewMode == 'grid' ? Icons.view_list : Icons.grid_view),
                onPressed: () {
                  setState(() {
                    _viewMode = _viewMode == 'grid' ? 'list' : 'grid';
                  });
                },
                tooltip: 'Toggle layout',
              ),
            if (!_isSearching)
              PopupMenuButton<String>(
                onSelected: (v) => setState(() => _sortMode = v),
                itemBuilder: (_) => [
                  CheckedPopupMenuItem(value: 'modified', checked: _sortMode == 'modified', child: const Text('Modified (newest)')),
                  CheckedPopupMenuItem(value: 'name', checked: _sortMode == 'name', child: const Text('Name (A-Z)')),
                  CheckedPopupMenuItem(value: 'size', checked: _sortMode == 'size', child: const Text('Size (largest)')),
                ],
                icon: const Icon(Icons.sort),
                tooltip: 'Sort',
              ),
            IconButton(
              icon: Icon(_isSearching ? Icons.close : Icons.search),
              onPressed: () {
                setState(() {
                  if (_isSearching) {
                    _isSearching = false;
                    _searchController.clear();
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
      body: _videos.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : (_viewMode == 'grid' ? _buildGridBody() : _buildListBody()),
    );
  }

  Widget _buildListBody() {
    return ListView.separated(
      controller: _scrollController,
      padding: const EdgeInsets.all(16),
      itemCount: _filteredAndSortedVideos().length + 1,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final filtered = _filteredAndSortedVideos();
        if (index == filtered.length) {
          final allLoaded = _videos.length >= widget.totalCount;
          return allLoaded
              ? const SizedBox.shrink()
              : const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(child: CircularProgressIndicator()),
                );
        }
        final v = filtered[index];
        return _buildVideoListTile(v);
      },
    );
  }

  Widget _buildGridBody() {
    final filtered = _filteredAndSortedVideos();
    return GridView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 16/9,
      ),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final v = filtered[index];
        return _buildVideoGridTile(v);
      },
    );
  }

  Widget _buildVideoListTile(PhotoItem v) {
    return FutureBuilder(
      future: DeviceMediaService.getThumbnailBytes(v.id, width: 320, height: 180),
      builder: (context, snapshot) {
        final isSelected = _selectedVideoIds.contains(v.id);
        Widget leading;
        if (snapshot.connectionState == ConnectionState.waiting) {
          leading = _thumbnailPlaceholder(width: 80, height: 45);
        } else if (snapshot.hasData && snapshot.data != null) {
          leading = ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.memory(
              snapshot.data as dynamic,
              width: 80,
              height: 45,
              fit: BoxFit.cover,
            ),
          );
        } else {
          leading = _thumbnailPlaceholder(width: 80, height: 45);
        }

        return ListTile(
          selected: isSelected,
          selectedTileColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
          tileColor: Theme.of(context).cardColor,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          leading: Stack(
            alignment: Alignment.center,
            children: [
              leading,
              Container(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(6),
                ),
                width: 80,
                height: 45,
              ),
              const Icon(Icons.play_arrow, color: Colors.white),
            ],
          ),
          title: Text(v.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(_formatFileSize(v.fileSize ?? 0)),
          trailing: _selectionMode ? null : const Icon(Icons.open_in_new),
          onTap: () {
            if (_selectionMode) {
              setState(() {
                if (isSelected) {
                  _selectedVideoIds.remove(v.id);
                  if (_selectedVideoIds.isEmpty) _selectionMode = false;
                } else {
                  _selectedVideoIds.add(v.id);
                }
              });
            } else {
              _openVideo(v);
            }
          },
          onLongPress: () {
            setState(() {
              _selectionMode = true;
              _selectedVideoIds.add(v.id);
            });
          },
        );
      },
    );
  }

  Widget _buildVideoGridTile(PhotoItem v) {
    return FutureBuilder(
      future: DeviceMediaService.getThumbnailBytes(v.id, width: 640, height: 360),
      builder: (context, snapshot) {
        final isSelected = _selectedVideoIds.contains(v.id);
        Widget thumb;
        if (snapshot.connectionState == ConnectionState.waiting) {
          thumb = _thumbnailPlaceholder(width: double.infinity, height: double.infinity);
        } else if (snapshot.hasData && snapshot.data != null) {
          thumb = Image.memory(snapshot.data as dynamic, fit: BoxFit.cover);
        } else {
          thumb = _thumbnailPlaceholder(width: double.infinity, height: double.infinity);
        }
        return GestureDetector(
          onTap: () {
            if (_selectionMode) {
              setState(() {
                if (isSelected) {
                  _selectedVideoIds.remove(v.id);
                  if (_selectedVideoIds.isEmpty) _selectionMode = false;
                } else {
                  _selectedVideoIds.add(v.id);
                }
              });
            } else {
              _openVideo(v);
            }
          },
          onLongPress: () {
            setState(() {
              _selectionMode = true;
              _selectedVideoIds.add(v.id);
            });
          },
          child: Container(
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(8),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  thumb,
                  Container(color: Colors.black26),
                  const Center(child: Icon(Icons.play_arrow, color: Colors.white)),
                  Positioned(
                    left: 8,
                    right: 8,
                    bottom: 6,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            v.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 12),
                          ),
                        ),
                        Text(
                          _formatFileSize(v.fileSize ?? 0),
                          style: const TextStyle(color: Colors.white, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  if (isSelected)
                    const Positioned(
                      top: 8,
                      right: 8,
                      child: CircleAvatar(radius: 10, backgroundColor: Colors.blue, child: Icon(Icons.check, size: 14, color: Colors.white)),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _openVideo(PhotoItem video) {
    if (video.url.isEmpty) return;
    OpenFilex.open(video.url, type: 'video/*');
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
  
  void _toggleSelectAll() {
    setState(() {
      if (_selectedVideoIds.length == _videos.length) {
        _selectedVideoIds.clear();
        _selectionMode = false;
      } else {
        _selectedVideoIds
          ..clear()
          ..addAll(_videos.map((v) => v.id));
        _selectionMode = true;
      }
    });
  }

  Future<void> _confirmDeleteSelectedVideos() async {
    if (_selectedVideoIds.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Selected'),
        content: const Text('Delete selected videos? This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    final ok = await DeviceMediaService.deleteAssetsByIds(_selectedVideoIds.toList());
    if (!mounted) return;
    if (ok) {
      setState(() {
        _videos.removeWhere((v) => _selectedVideoIds.contains(v.id));
        _selectedVideoIds.clear();
        _selectionMode = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Deleted successfully')));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Failed to delete some items')));
    }
  }

  void _uploadSelectedVideos() {
    _showAccountPickerAndUploadVideos();
  }

  void _moveSelectedVideos() {
    _promptPickDestinationAndMove();
  }

  Future<void> _promptPickDestinationAndMove() async {
    if (_selectedVideoIds.isEmpty) return;
    final name = await _pickDestinationFolderName();
    if (name == null || name.isEmpty) return;

    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final res = await DeviceMediaService.moveAssetsToFolder(_selectedVideoIds.toList(), name);
    final ok = res.values.where((v) => v).length;
    final fail = res.length - ok;
    messenger.showSnackBar(SnackBar(content: Text('Moved: $ok success, $fail failed')));
    if (ok > 0) {
      // Remove moved items from current view
      setState(() {
        _videos.removeWhere((v) => _selectedVideoIds.contains(v.id));
        _selectedVideoIds.clear();
        _selectionMode = false;
      });
    }
  }

  Future<void> _copySelectedVideos() async {
    if (_selectedVideoIds.isEmpty) return;
    final name = await _pickDestinationFolderName();
    if (name == null || name.isEmpty) return;

    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final res = await DeviceMediaService.copyAssetsToFolder(_selectedVideoIds.toList(), name);
    final ok = res.values.where((v) => v).length;
    final fail = res.length - ok;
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

  Future<void> _showAccountPickerAndUploadVideos() async {
    if (_selectedVideoIds.isEmpty) return;
    final accountManager = GoogleOAuth2AccountManager();
    await accountManager.loadAccounts();
    final accounts = accountManager.accounts;
    if (accounts.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No cloud accounts found. Please add an account.')));
      return;
    }

    GoogleAccount? chosen;
      if (!mounted) return;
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

    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    int success = 0, fail = 0;
    final cloud = CloudBackupService();

    for (final id in _selectedVideoIds) {
      final file = await DeviceMediaService.fileForAssetId(id);
      if (file == null) { fail++; continue; }
      final ok = await cloud.uploadToGooglePhotos(file, chosen!);
      if (ok) {
        success++;
      } else {
        fail++;
      }
    }

    messenger.showSnackBar(SnackBar(content: Text('Upload complete: $success success, $fail failed')));
  }
  
  List<PhotoItem> _filteredAndSortedVideos() {
    final q = _searchController.text.trim().toLowerCase();
    final base = q.isEmpty
        ? List<PhotoItem>.from(_videos)
        : _videos.where((v) => v.name.toLowerCase().contains(q)).toList();
    base.sort((a, b) {
      switch (_sortMode) {
        case 'name':
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case 'size':
          final asz = a.fileSize ?? 0;
          final bsz = b.fileSize ?? 0;
          if (asz != bsz) return bsz.compareTo(asz);
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        case 'modified':
        default:
          final ad = a.createdAt;
          final bd = b.createdAt;
          if (ad != bd) return bd.compareTo(ad);
          final asz2 = a.fileSize ?? 0;
          final bsz2 = b.fileSize ?? 0;
          if (asz2 != bsz2) return bsz2.compareTo(asz2);
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
    });
    return base;
  }
  
  Widget _thumbnailPlaceholder({double width = 80, double height = 45}) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.grey.shade300,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Icon(Icons.videocam, color: Colors.grey.shade600),
    );
  }
}
