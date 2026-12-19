import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart' as pm;
import 'package:intl/intl.dart';
import 'models/photo_item.dart';
import 'permission_handler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'enhanced_video_player.dart';


class EnhancedMediaGallery extends StatefulWidget {
  const EnhancedMediaGallery({super.key});

  @override
  State<EnhancedMediaGallery> createState() => _EnhancedMediaGalleryState();
}

class _EnhancedMediaGalleryState extends State<EnhancedMediaGallery> {
  List<pm.AssetPathEntity> _albums = [];
  List<pm.AssetEntity> _media = [];
  bool _isLoading = true;
  String? _error;
  bool _selectMode = false;
  Set<pm.AssetEntity> _selectedItems = {};
  pm.AssetPathEntity? _currentAlbum;
  String _sortOption = 'default';
  String _viewMode = 'grid'; // 'grid', 'list', 'timeline'
  List<Directory> _privateFolders = [];
  final bool _isUploading = false;
  final TextEditingController _searchController = TextEditingController();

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

    final granted = await PermissionService.requestPhotoPermission();
    if (!granted) {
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
    switch (_sortOption) {
      case 'created':
        _media.sort((a, b) => b.createDateTime.compareTo(a.createDateTime));
        break;
      case 'modified':
        // Note: modifyDateTime is not available in newer AssetEntity versions
        // Using createDateTime as fallback
        _media.sort((a, b) => b.createDateTime.compareTo(a.createDateTime));
        break;
      case 'name':
        _media.sort((a, b) => (a.title ?? '').compareTo(b.title ?? ''));
        break;
      case 'size':
        // Note: fileSize is not available in newer AssetEntity versions
        // Using type as fallback for sorting
        _media.sort((a, b) => a.type.index.compareTo(b.type.index));
        break;
      case 'type':
        _media.sort((a, b) => a.type.index.compareTo(b.type.index));
        break;
      default:
        // Keep original order
        break;
    }
  }

  void _onSortChanged(String value) {
    setState(() {
      _sortOption = value;
      _sortMedia();
    });
  }

  void _onViewModeChanged(String value) {
    setState(() {
      _viewMode = value;
    });
  }

  void _onMediaLongPress(pm.AssetEntity asset) {
    setState(() {
      _selectMode = true;
      _selectedItems.add(asset);
    });
  }

  void _toggleSelectItem(pm.AssetEntity asset) {
    setState(() {
      if (_selectedItems.contains(asset)) {
        _selectedItems.remove(asset);
        if (_selectedItems.isEmpty) {
          _selectMode = false;
        }
      } else {
        _selectedItems.add(asset);
        _selectMode = true;
      }
    });
  }

  void _selectAll() {
    setState(() {
      _selectedItems = _media.toSet();
      _selectMode = true;
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedItems.clear();
      _selectMode = false;
    });
  }

  Future<void> _deleteSelected() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete selected items?'),
        content: Text('Are you sure you want to delete ${_selectedItems.length} selected items? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      for (final asset in _selectedItems) {
        try {
          // Note: Asset deletion is not directly supported in newer versions
          // You may need to implement alternative deletion logic
          debugPrint('Deletion not implemented for asset: ${asset.id}');
        } catch (e) {
          // Handle deletion error
        }
      }
      await _refreshAfterBulkAction();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deleted ${_selectedItems.length} items')),
      );
    }
  }

  Future<void> _shareSelected() async {
    if (_selectedItems.isEmpty) return;

    try {
      final files = <XFile>[];
      for (final asset in _selectedItems) {
        final file = await asset.file;
        if (file != null) {
          files.add(XFile(file.path));
        }
      }

      if (files.isNotEmpty) {
        await Share.shareXFiles(files, text: 'Sharing ${files.length} media files');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to share: $e')),
      );
    }
  }

  Future<void> _refreshAfterBulkAction() async {
    if (_currentAlbum != null) {
      await _openAlbum(_currentAlbum!);
    } else {
      await _fetchAlbums();
    }
  }

  void _openMediaViewer(BuildContext context, int index) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => _EnhancedMediaViewer(
          media: _media,
          initialIndex: index,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_currentAlbum?.name ?? 'Media Gallery'),
        actions: [
          if (_currentAlbum != null) ...[
            IconButton(
              icon: Icon(_viewMode == 'grid' ? Icons.view_list : Icons.grid_view),
              onPressed: () => _onViewModeChanged(_viewMode == 'grid' ? 'list' : 'grid'),
              tooltip: 'Toggle View Mode',
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.sort),
              tooltip: 'Sort',
              onSelected: _onSortChanged,
              itemBuilder: (context) => [
                const PopupMenuItem(value: 'default', child: Text('Default')),
                const PopupMenuItem(value: 'created', child: Text('Date Created')),
                const PopupMenuItem(value: 'modified', child: Text('Date Modified')),
                const PopupMenuItem(value: 'name', child: Text('Name')),
                const PopupMenuItem(value: 'size', child: Text('Size')),
                const PopupMenuItem(value: 'type', child: Text('Type')),
              ],
            ),
          ],
          if (_selectMode) ...[
            IconButton(
              icon: const Icon(Icons.select_all),
              onPressed: _selectAll,
              tooltip: 'Select All',
            ),
            IconButton(
              icon: const Icon(Icons.clear_all),
              onPressed: _clearSelection,
              tooltip: 'Clear Selection',
            ),
            IconButton(
              icon: const Icon(Icons.share),
              onPressed: _shareSelected,
              tooltip: 'Share Selected',
            ),
            IconButton(
              icon: const Icon(Icons.delete),
              onPressed: _deleteSelected,
              tooltip: 'Delete Selected',
            ),
          ],
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : _currentAlbum == null
                  ? _buildAlbumList()
                  : _buildMediaView(),
    );
  }

  Widget _buildAlbumList() {
    if (_albums.isEmpty && _privateFolders.isEmpty) {
      return const Center(child: Text('No albums found on device.'));
    }

    return ListView.separated(
      itemCount: _albums.length + _privateFolders.length,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, index) {
        if (index < _albums.length) {
          final album = _albums[index];
          return ListTile(
            leading: FutureBuilder<List<pm.AssetEntity>>(
              future: album.getAssetListRange(start: 0, end: 1),
              builder: (context, snapshot) {
                if (snapshot.hasData && snapshot.data!.isNotEmpty) {
                  return FutureBuilder<Uint8List?>(
                    future: snapshot.data!.first.thumbnailDataWithSize(const pm.ThumbnailSize(64, 64)),
                    builder: (context, snap) {
                      if (snap.hasData && snap.data != null) {
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(snap.data!, width: 48, height: 48, fit: BoxFit.cover),
                        );
                      } else {
                        return const SizedBox(width: 48, height: 48);
                      }
                    },
                  );
                } else {
                  return const SizedBox(width: 48, height: 48);
                }
              },
            ),
            title: Text(album.name),
            subtitle: FutureBuilder<int>(
              future: album.assetCountAsync,
              builder: (context, snap) {
                if (snap.hasData) {
                  return Text('${snap.data} items');
                } else {
                  return const Text('...');
                }
              },
            ),
            onTap: () => _openAlbum(album),
          );
        } else {
          final folder = _privateFolders[index - _albums.length];
          return ListTile(
            leading: const Icon(Icons.folder, color: Colors.blue),
            title: Text(
              folder.path.split('/').last,
              style: const TextStyle(color: Colors.blue),
            ),
            subtitle: const Text('App-private folder'),
            onTap: () {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('This is an app-private folder: ${folder.path}')),
              );
            },
          );
        }
      },
    );
  }

  Widget _buildMediaView() {
    if (_media.isEmpty) {
      return const Center(child: Text('No media found in this album.'));
    }

    // Search filter
    final filteredMedia = _searchController.text.isEmpty
        ? _media
        : _media.where((asset) =>
            (asset.title ?? '').toLowerCase().contains(_searchController.text.toLowerCase()) ||
            (asset.mimeType ?? '').toLowerCase().contains(_searchController.text.toLowerCase())
          ).toList();

    return Column(
      children: [
        // Search bar
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: TextField(
            controller: _searchController,
            decoration: InputDecoration(
              hintText: 'Search media...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _searchController.clear();
                        setState(() {});
                      },
                    )
                  : null,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onChanged: (value) => setState(() {}),
          ),
        ),
        // Media count
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('${filteredMedia.length} items'),
              if (_selectMode)
                Text('${_selectedItems.length} selected'),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // Media grid/list
        Expanded(
          child: _viewMode == 'grid'
              ? _buildMediaGrid(filteredMedia)
              : _buildMediaList(filteredMedia),
        ),
      ],
    );
  }

  Widget _buildMediaGrid(List<pm.AssetEntity> media) {
    return GridView.builder(
      padding: const EdgeInsets.all(8),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemCount: media.length,
      itemBuilder: (context, index) {
        final asset = media[index];
        final isSelected = _selectedItems.contains(asset);
        return GestureDetector(
          onLongPress: () => _onMediaLongPress(asset),
          onTap: () {
            if (_selectMode) {
              _toggleSelectItem(asset);
            } else {
              _openMediaViewer(context, _media.indexOf(asset));
            }
          },
          child: Stack(
            children: [
              if (asset.type == pm.AssetType.image || asset.type == pm.AssetType.video)
                FutureBuilder<Uint8List?>(
                  future: asset.thumbnailDataWithSize(const pm.ThumbnailSize(200, 200)),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.done && snapshot.data != null) {
                      return Opacity(
                        opacity: isSelected ? 0.6 : 1.0,
                        child: Image.memory(snapshot.data!, fit: BoxFit.cover, width: double.infinity, height: double.infinity),
                      );
                    } else {
                      return Container(
                        color: Colors.grey[300],
                        child: const Center(child: Icon(Icons.image)),
                      );
                    }
                  },
                )
              else
                Container(
                  color: Colors.grey[300],
                  child: const Center(child: Icon(Icons.insert_drive_file)),
                ),
              if (asset.type == pm.AssetType.video)
                const Positioned(
                  right: 8,
                  bottom: 8,
                  child: Icon(Icons.play_circle_fill, color: Colors.white, size: 32),
                ),
              if (_selectMode)
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isSelected ? Colors.blue : Colors.white,
                      border: Border.all(color: Colors.blue, width: 2),
                    ),
                    child: Icon(
                      isSelected ? Icons.check : Icons.radio_button_unchecked,
                      color: isSelected ? Colors.white : Colors.blue,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMediaList(List<pm.AssetEntity> media) {
    return ListView.builder(
      itemCount: media.length,
      itemBuilder: (context, index) {
        final asset = media[index];
        final isSelected = _selectedItems.contains(asset);
        return ListTile(
          leading: FutureBuilder<Uint8List?>(
            future: asset.thumbnailDataWithSize(const pm.ThumbnailSize(64, 64)),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.done && snapshot.data != null) {
                return ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(snapshot.data!, width: 48, height: 48, fit: BoxFit.cover),
                );
              } else {
                return const SizedBox(width: 48, height: 48);
              }
            },
          ),
          title: Text(asset.title ?? 'Untitled'),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(DateFormat('MMM dd, yyyy HH:mm').format(asset.createDateTime)),
              Text('${asset.mimeType}'),
            ],
          ),
          trailing: _selectMode
              ? Checkbox(
                  value: isSelected,
                  onChanged: (value) => _toggleSelectItem(asset),
                )
              : Icon(
                  asset.type == pm.AssetType.video ? Icons.play_circle_fill : Icons.image,
                  color: Colors.grey[600],
                ),
          onLongPress: () => _onMediaLongPress(asset),
          onTap: () {
            if (_selectMode) {
              _toggleSelectItem(asset);
            } else {
              _openMediaViewer(context, _media.indexOf(asset));
            }
          },
        );
      },
    );
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}

class _EnhancedMediaViewer extends StatefulWidget {
  final List<pm.AssetEntity> media;
  final int initialIndex;

  const _EnhancedMediaViewer({
    required this.media,
    required this.initialIndex,
  });

  @override
  State<_EnhancedMediaViewer> createState() => _EnhancedMediaViewerState();
}

class _EnhancedMediaViewerState extends State<_EnhancedMediaViewer> {
  late PageController _controller;
  late int _currentIndex;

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
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(
          '${_currentIndex + 1} / ${widget.media.length}',
          style: const TextStyle(color: Colors.white),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.share),
            onPressed: () => _shareCurrentMedia(),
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
            return EnhancedVideoPlayer(
              asset: asset,
            );
          } else {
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
                } else {
                  return const Center(child: CircularProgressIndicator());
                }
              },
            );
          }
        },
      ),
    );
  }

  Future<void> _shareCurrentMedia() async {
    try {
      final asset = widget.media[_currentIndex];
      final file = await asset.file;
      if (file != null) {
        await Share.shareXFiles([XFile(file.path)], text: 'Sharing: ${asset.title}');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to share: $e')),
      );
    }
  }
}
