import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart' as pm;
import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'photo_service.dart';
import 'permission_handler.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:image_picker/image_picker.dart';
import 'calendar_gallery_screen.dart';
import 'enhanced_video_player.dart';
import 'services/cloud_backup_service.dart';
import 'services/device_media_service.dart';
import 'widgets/loading_states.dart';
import 'widgets/problem_state_widget.dart';

class DeviceGalleryScreen extends StatefulWidget {
  const DeviceGalleryScreen({super.key});

  @override
  State<DeviceGalleryScreen> createState() => _DeviceGalleryScreenState();
}

class DeviceMediaViewer extends StatefulWidget {
  final List<pm.AssetEntity> media;
  final int initialIndex;

  const DeviceMediaViewer({required this.media, required this.initialIndex});

  @override
  State<DeviceMediaViewer> createState() => _DeviceMediaViewerState();
}

class _DeviceMediaViewerState extends State<DeviceMediaViewer> {
  late PageController _controller;
  late int _currentIndex;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _controller = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black, // Often desired for media viewers
      appBar: AppBar(
        backgroundColor: Colors.black, // Often desired for media viewers
        iconTheme: IconThemeData(color: Theme.of(context).colorScheme.onPrimary),
        title: Text(
          '${_currentIndex + 1} / ${widget.media.length}',
          style: TextStyle(color: Theme.of(context).colorScheme.onPrimary),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.cloud_upload, color: Theme.of(context).colorScheme.onPrimary),
            onPressed: _uploading ? null : _uploadCurrent,
            tooltip: 'Upload to cloud',
          ),
        ],
      ),
      body: PageView.builder(
        controller: _controller,
        itemCount: widget.media.length,
        onPageChanged: (index) {
          setState(() {
            _currentIndex = index;
          });
        },
        itemBuilder: (context, index) {
          final asset = widget.media[index];
          if (asset.type == pm.AssetType.video) {
            return EnhancedVideoPlayer(asset: asset);
          }
          return FutureBuilder<Uint8List?>(
            future: asset.originBytes,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.done && snapshot.data != null) {
                return Center(
                  child: InteractiveViewer(
                    child: Image.memory(
                      snapshot.data!,
                      fit: BoxFit.contain,
                    ),
                  ),
                );
              }
              return const Center(child: CircularProgressIndicator());
            },
          );
        },
      ),
    );
  }

  Future<void> _uploadCurrent() async {
    setState(() { _uploading = true; });
    try {
      final asset = widget.media[_currentIndex];
      final file = await asset.originFile ?? await asset.file;
      if (file == null) return;
      // Use the asset's relativePath when available to approximate the album/folder
      // name; fallback to a generic label if not present.
      final parentName = asset.relativePath ?? 'Gallery';
      final ok = await CloudBackupService().backupFile(
        file,
        subfolderName: parentName,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ok ? 'Uploaded to cloud' : 'Upload failed')),
      );
    } finally {
      if (mounted) setState(() { _uploading = false; });
    }
  }
}

class _DeviceGalleryScreenState extends State<DeviceGalleryScreen> {
  List<pm.AssetPathEntity> _albums = [];
  List<pm.AssetEntity> _media = [];
  bool _isLoading = true;
  String? _error;
  bool _selectMode = false;
  final Set<pm.AssetEntity> _selectedItems = {};
  pm.AssetPathEntity? _currentAlbum;
  List<Directory> _privateFolders = [];
  String _selectedView = 'grid'; // 'grid', 'list', 'timeline'
  String _selectedSort = 'date'; // 'date', 'name', 'size'
  final bool _showUploadDialog = false;
  final ImagePicker _picker = ImagePicker();
  bool _isBulkWorking = false;

  @override
  void initState() {
    super.initState();
    _fetchAlbums();
  }

  Future<void> _fetchAlbums() async {
    setState(() {
      _isLoading = true;
      _error = null;
      _selectMode = false;
      _selectedItems.clear();
      _currentAlbum = null;
      _media = [];
      _privateFolders = [];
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
      final appDir = await getApplicationDocumentsDirectory();
      final appFolders = appDir
          .listSync()
          .whereType<Directory>()
          .toList();
      setState(() {
        _albums = albums;
        _privateFolders = appFolders;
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
      _error = null;
      _selectMode = false;
      _selectedItems.clear();
      _currentAlbum = album;
      _media = [];
    });
    try {
      final media = await album.getAssetListPaged(page: 0, size: 1000);
      setState(() {
        _media = media;
        _isLoading = false;
      });
      _sortMedia();
    } catch (e) {
      setState(() {
        _isLoading = false;
        _error = 'Failed to load album: $e';
      });
    }
  }

  void _sortMedia() {
    switch (_selectedSort) {
      case 'date':
        _media.sort((a, b) => (b.createDateTime ?? DateTime.now())
            .compareTo(a.createDateTime ?? DateTime.now()));
        break;
      case 'name':
        _media.sort((a, b) => (a.title ?? '').compareTo(b.title ?? ''));
        break;
      case 'size':
        _media.sort((a, b) => (b.width ?? 0).compareTo(a.width ?? 0));
        break;
    }
  }

  void _toggleSelectMode() {
    setState(() {
      _selectMode = !_selectMode;
      if (!_selectMode) {
        _selectedItems.clear();
      }
    });
  }

  Future<void> _confirmAndDeleteSelected() async {
    if (_selectedItems.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete selected items?'),
        content: Text('This will delete ${_selectedItems.length} item(s) from device.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() { _isBulkWorking = true; });
    try {
      final ids = _selectedItems.map((e) => e.id).toList();
      final ok = await DeviceMediaService.deleteAssetsByIds(ids);
      if (!mounted) return;
      if (ok) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Deleted ${ids.length} item(s)')));
        // Refresh album
        if (_currentAlbum != null) {
          await _openAlbum(_currentAlbum!);
        }
        setState(() { _selectMode = false; _selectedItems.clear(); });
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Failed to delete some items')));
      }
    } finally {
      if (mounted) setState(() { _isBulkWorking = false; });
    }
  }

  Future<void> _uploadSelectedToCloud() async {
    if (_selectedItems.isEmpty) return;
    setState(() { _isBulkWorking = true; });
    int success = 0;
    try {
      final backup = CloudBackupService();
      final albumName = _currentAlbum?.name ?? 'Gallery';
      for (final asset in _selectedItems) {
        try {
          final file = await asset.originFile ?? await asset.file;
          if (file == null) continue;
          final ok = await backup.backupFile(
            file,
            subfolderName: albumName,
          );
          if (ok) success++;
        } catch (_) {}
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Uploaded $success/${_selectedItems.length} to cloud')));
    } finally {
      if (mounted) setState(() { _isBulkWorking = false; });
    }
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

  void _showUploadOptions() {
    _showUploadOptionsDialog();
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final XFile? image = await _picker.pickImage(source: source);
      if (image != null) {
        // TODO: Implement upload to cloud storage
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Image selected: ${image.name}')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error picking image: $e')),
      );
    }
  }

  Future<void> _pickVideo(ImageSource source) async {
    try {
      final XFile? video = await _picker.pickVideo(source: source);
      if (video != null) {
        // TODO: Implement upload to cloud storage
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Video selected: ${video.name}')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error picking video: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Device Gallery'),
        backgroundColor: Theme.of(context).appBarTheme.backgroundColor,
        elevation: Theme.of(context).appBarTheme.elevation,
        actions: [
          if (_currentAlbum != null && _selectMode) ...[
            IconButton(
              icon: const Icon(Icons.cloud_upload),
              onPressed: _isBulkWorking ? null : _uploadSelectedToCloud,
              tooltip: 'Upload selected to cloud',
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: _isBulkWorking ? null : _confirmAndDeleteSelected,
              tooltip: 'Delete selected',
            ),
          ],
          IconButton(
            icon: const Icon(Icons.calendar_today),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const CalendarGalleryScreen(),
                ),
              );
            },
            tooltip: 'Calendar View',
          ),
          PopupMenuButton<String>(
            onSelected: _onMenuSelected,
            itemBuilder: (context) => [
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
              const PopupMenuDivider(),
              CheckedPopupMenuItem(
                value: 'sort_date',
                checked: _selectedSort == 'date',
                child: const Row(
                  children: [Icon(Icons.schedule), SizedBox(width: 8), Text('Sort: Date')],
                ),
              ),
              CheckedPopupMenuItem(
                value: 'sort_name',
                checked: _selectedSort == 'name',
                child: const Row(
                  children: [Icon(Icons.sort_by_alpha), SizedBox(width: 8), Text('Sort: Name (A–Z)')],
                ),
              ),
              CheckedPopupMenuItem(
                value: 'sort_size',
                checked: _selectedSort == 'size',
                child: const Row(
                  children: [Icon(Icons.storage), SizedBox(width: 8), Text('Sort: Size')],
                ),
              ),
              if (_currentAlbum != null && !_selectMode) const PopupMenuDivider(),
              if (_currentAlbum != null && !_selectMode)
                const PopupMenuItem(
                  value: 'bulk_select',
                  child: Row(children: [Icon(Icons.checklist), SizedBox(width: 8), Text('Select multiple')]),
                ),
            ],
          ),
        ],
      ),
      body: _isLoading
          ? LoadingStates.shimmerPhotoGrid(itemCount: 12, itemSize: 100)
          : _error != null
              ? ProblemStateWidget(
                  title: 'Something went wrong',
                  message: _error!,
                  action: ElevatedButton(
                    onPressed: () => openAppSettings(),
                    child: const Text('Open App Settings'),
                  ),
                )
              : _currentAlbum == null
                  ? _buildAlbumList()
                  : _buildMediaView(),
      floatingActionButton: _currentAlbum != null && !_selectMode
          ? FloatingActionButton(
              onPressed: _showUploadOptions,
              tooltip: 'Add Media',
              child: const Icon(Icons.add),
            )
          : null,
    );
  }

  void _onMenuSelected(String value) {
    switch (value) {
      case 'view_grid':
        setState(() { _selectedView = 'grid'; });
        break;
      case 'view_list':
        setState(() { _selectedView = 'list'; });
        break;
      case 'view_timeline':
        setState(() { _selectedView = 'timeline'; });
        break;
      case 'sort_date':
        setState(() { _selectedSort = 'date'; });
        _sortMedia();
        break;
      case 'sort_name':
        setState(() { _selectedSort = 'name'; });
        _sortMedia();
        break;
      case 'sort_size':
        setState(() { _selectedSort = 'size'; });
        _sortMedia();
        break;
      case 'bulk_select':
        if (_currentAlbum != null && !_selectMode) {
          _toggleSelectMode();
        }
        break;
    }
  }

  Widget _buildAlbumList() {
    if (_albums.isEmpty && _privateFolders.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.photo_library_outlined, size: 64, color: Colors.grey),
            SizedBox(height: 16),
            Text('No albums found on device'),
            SizedBox(height: 8),
            Text('Try refreshing or check permissions'),
          ],
        ),
      );
    }
    
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: _albums.length + _privateFolders.length,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, index) {
        if (index < _albums.length) {
          final album = _albums[index];
          return _buildAlbumTile(album);
        } else {
          final folder = _privateFolders[index - _albums.length];
          return _buildFolderTile(folder);
        }
      },
    );
  }



  Widget _buildAlbumTile(pm.AssetPathEntity album) {
    return ListTile(
      leading: FutureBuilder<List<pm.AssetEntity>>(
        future: album.getAssetListRange(start: 0, end: 1),
        builder: (context, snapshot) {
          if (snapshot.hasData && snapshot.data!.isNotEmpty) {
            return FutureBuilder<Uint8List?>(
              future: (snapshot.data!.first.type == pm.AssetType.image || snapshot.data!.first.type == pm.AssetType.video)
                  ? snapshot.data!.first.thumbnailDataWithSize(const pm.ThumbnailSize(64, 64))
                  : Future.value(null),
              builder: (context, snap) {
                if (snap.hasData && snap.data != null) {
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(snap.data!, width: 48, height: 48, fit: BoxFit.cover),
                  );
                } else {
                  return Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(Icons.photo, color: Colors.grey.shade400),
                  );
                }
              },
            );
          } else {
            return Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Colors.grey.shade200,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.photo, color: Colors.grey.shade400),
            );
          }
        },
      ),
      title: Text(album.name),
      subtitle: FutureBuilder<int>(
        future: album.assetCountAsync,
        builder: (context, snapshot) {
          if (snapshot.hasData) {
            return Text('${snapshot.data} items');
          }
          return const Text('Loading...');
        },
      ),
      trailing: IconButton(
        icon: const Icon(Icons.arrow_forward_ios),
        onPressed: () => _openAlbum(album),
      ),
      onTap: () => _openAlbum(album),
    );
  }

  Widget _buildFolderTile(Directory folder) {
    return ListTile(
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: Colors.orange.shade100,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(Icons.folder, color: Colors.orange.shade600),
      ),
      title: Text(folder.path.split('/').last),
      subtitle: Text('Private folder'),
      trailing: IconButton(
        icon: const Icon(Icons.arrow_forward_ios),
        onPressed: () {
          // TODO: Navigate to folder contents
        },
      ),
    );
  }

  Widget _buildMediaView() {
    if (_media.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.photo_library_outlined, size: 64, color: Colors.grey),
            SizedBox(height: 16),
            Text('No media in this album'),
            SizedBox(height: 8),
            Text('Try adding some photos or videos'),
          ],
        ),
      );
    }

    return _buildMediaContent();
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
    final isPortrait = MediaQuery.of(context).orientation == Orientation.portrait;
    const horizontalPadding = 16.0;
    const gap = 8.0;
    final usable = width - (horizontalPadding * 2);
    final targetTileWidth = isPortrait ? 120.0 : 140.0;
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
      itemCount: _media.length,
      itemBuilder: (context, index) {
        final media = _media[index];
        final isSelected = _selectedItems.contains(media);
        
        return InkWell(
          onTap: () {
            if (_selectMode) {
              _toggleItemSelection(media);
            } else {
              _openMediaViewer(index);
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
                  future: (media.type == pm.AssetType.image || media.type == pm.AssetType.video)
                      ? media.thumbnailDataWithSize(const pm.ThumbnailSize(200, 200))
                      : Future.value(null),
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
                      color: isSelected ? Colors.white : Colors.grey,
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
      itemCount: _media.length,
      itemBuilder: (context, index) {
        final media = _media[index];
        final isSelected = _selectedItems.contains(media);
        
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          color: Theme.of(context).cardColor,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: ListTile(
            leading: FutureBuilder<Uint8List?>(
              future: (media.type == pm.AssetType.image || media.type == pm.AssetType.video)
                  ? media.thumbnailDataWithSize(const pm.ThumbnailSize(60, 60))
                  : Future.value(null),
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
                      color: Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      media.type == pm.AssetType.video ? Icons.videocam : Icons.photo,
                      color: Colors.grey.shade400,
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
                _openMediaViewer(index);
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
    // Group media by exact day (yyyy-MM-dd)
    final groupedMedia = <String, List<pm.AssetEntity>>{};
    for (final media in _media) {
      final dt = media.createDateTime ?? DateTime.now();
      final key = DateTime(dt.year, dt.month, dt.day).toIso8601String();
      groupedMedia.putIfAbsent(key, () => []).add(media);
    }
    final sortedDates = groupedMedia.keys.toList()..sort((a, b) => b.compareTo(a));
    
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: sortedDates.length,
      itemBuilder: (context, index) {
        final date = sortedDates[index];
        final mediaList = groupedMedia[date]!;
        
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                _friendlyDateHeader(DateTime.parse(date)),
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Colors.blue.shade700,
                ),
              ),
            ),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                crossAxisSpacing: 4,
                mainAxisSpacing: 4,
              ),
              itemCount: mediaList.length,
              itemBuilder: (context, mediaIndex) {
                final media = mediaList[mediaIndex];
                final isSelected = _selectedItems.contains(media);
                
                return InkWell(
                  onTap: () {
                    if (_selectMode) {
                      _toggleItemSelection(media);
                    } else {
                      _openMediaViewer(_media.indexOf(media));
                    }
                  },
                  child: Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: FutureBuilder<Uint8List?>(
                          future: (media.type == pm.AssetType.image || media.type == pm.AssetType.video)
                              ? media.thumbnailDataWithSize(const pm.ThumbnailSize(100, 100))
                              : Future.value(null),
                          builder: (context, snapshot) {
                            if (snapshot.hasData && snapshot.data != null) {
                              return Image.memory(
                                snapshot.data!,
                                fit: BoxFit.cover,
                              );
                            } else {
                              return Container(
                                color: Colors.grey.shade200,
                                child: Icon(
                                  media.type == pm.AssetType.video ? Icons.videocam : Icons.photo,
                                  color: Colors.grey.shade400,
                                  size: 20,
                                ),
                              );
                            }
                          },
                        ),
                      ),
                      if (_selectMode)
                        Positioned(
                          top: 2,
                          right: 2,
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
                );
              },
            ),
            const SizedBox(height: 16),
          ],
        );
      },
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

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String _friendlyDateHeader(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(date.year, date.month, date.day);
    final diffDays = today.difference(d).inDays;
    if (diffDays == 0) return 'Today';
    if (diffDays == 1) return 'Yesterday';
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  void _openMediaViewer(int initialIndex) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => DeviceMediaViewer(
          media: _media,
          initialIndex: initialIndex,
        ),
      ),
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

  void _showUploadOptionsDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add Media'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera, color: Colors.blue),
              title: const Text('Take Photo'),
              subtitle: const Text('Use camera to take a new photo'),
              onTap: () {
                Navigator.pop(context);
                _pickImage(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Icons.videocam, color: Colors.red),
              title: const Text('Record Video'),
              subtitle: const Text('Use camera to record a new video'),
              onTap: () {
                Navigator.pop(context);
                _pickVideo(ImageSource.camera);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library, color: Colors.green),
              title: const Text('Choose from Gallery'),
              subtitle: const Text('Select existing photos or videos'),
              onTap: () {
                Navigator.pop(context);
                _showGalleryPicker();
              },
            ),
            ListTile(
              leading: const Icon(Icons.folder, color: Colors.orange),
              title: const Text('Import from Folder'),
              subtitle: const Text('Select files from device storage'),
              onTap: () {
                Navigator.pop(context);
                _showFolderPicker();
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  void _showGalleryPicker() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Select Media Type'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo, color: Colors.blue),
              title: const Text('Photos Only'),
              onTap: () {
                Navigator.pop(context);
                _pickImage(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.videocam, color: Colors.red),
              title: const Text('Videos Only'),
              onTap: () {
                Navigator.pop(context);
                _pickVideo(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.all_inclusive, color: Colors.purple),
              title: const Text('Both Photos & Videos'),
              onTap: () {
                Navigator.pop(context);
                _pickMultipleMedia();
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickMultipleMedia() async {
    try {
      final List<XFile> images = await _picker.pickMultiImage();
      if (images.isNotEmpty) {
        // TODO: Implement multiple image upload
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Selected ${images.length} images for upload')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error picking multiple images: $e')),
      );
    }
  }

  void _showFolderPicker() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Select Folder'),
        content: const Text('Folder picker functionality will be implemented here.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }
} 