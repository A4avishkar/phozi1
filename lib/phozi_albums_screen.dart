import 'package:flutter/material.dart';
import 'models/photo_item.dart';
import 'models/google_account.dart';
import 'services/google_api_service.dart';
import 'services/google_photos_service.dart';

class PhoziAlbumsScreen extends StatefulWidget {
  final List<GoogleAccount> accounts;
  final String selectedAccount;

  const PhoziAlbumsScreen({
    super.key,
    required this.accounts,
    required this.selectedAccount,
  });

  @override
  State<PhoziAlbumsScreen> createState() => _PhoziAlbumsScreenState();
}

class _PhoziAlbumsScreenState extends State<PhoziAlbumsScreen> {
  List<Map<String, dynamic>> _albums = [];
  bool _isLoading = true;
  String _selectedAccount = '';
  GooglePhotosService? _apiService;

  @override
  void initState() {
    super.initState();
    _selectedAccount = widget.selectedAccount;
    _loadAlbums();
  }

  Future<void> _loadAlbums() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final apiService = GooglePhotosService();
      List<Map<String, dynamic>> allAlbums = [];

      if (_selectedAccount.isEmpty) {
        // Load albums from all accounts
        for (final account in widget.accounts) {
          try {
            final albums = await apiService.listAlbums(account);
            // Filter only Phozi albums
            final phoziAlbums = albums.where((album) {
              final title = album['title']?.toString().toLowerCase() ?? '';
              return title.contains('phozi') || title.contains('phozi');
            }).toList();
            allAlbums.addAll(phoziAlbums);
          } catch (e) {
            debugPrint('Error loading albums from ${account.email}: $e');
          }
        }
      } else {
        // Load albums from selected account
        final selectedAccount = widget.accounts.firstWhere(
          (account) => account.email == _selectedAccount,
          orElse: () => widget.accounts.first,
        );

        final albums = await apiService.listAlbums(selectedAccount);
        // Filter only Phozi albums
        final phoziAlbums = albums.where((album) {
          final title = album['title']?.toString().toLowerCase() ?? '';
          return title.contains('phozi') || title.contains('phozi');
        }).toList();
        allAlbums = phoziAlbums;
      }

      setState(() {
        _albums = allAlbums;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error loading albums: $e');
      setState(() {
        _isLoading = false;
      });
      
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to load albums: ${e.toString()}'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Phozi Albums'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
        actions: [
          if (widget.accounts.length > 1)
            PopupMenuButton<String>(
              onSelected: (account) {
                setState(() {
                  _selectedAccount = account;
                });
                _loadAlbums();
              },
              itemBuilder: (context) => widget.accounts.map((account) {
                return PopupMenuItem(
                  value: account.email,
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 12,
                        backgroundImage: account.photoUrl.isNotEmpty
                            ? NetworkImage(account.photoUrl)
                            : null,
                        child: account.photoUrl.isEmpty
                            ? Text(account.displayName[0].toUpperCase())
                            : null,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          account.displayName,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (account.email == _selectedAccount)
                        const Icon(Icons.check, size: 16),
                    ],
                  ),
                );
              }).toList(),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadAlbums,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _albums.isEmpty
                ? _buildEmptyState()
                : _buildAlbumsList(),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.album_outlined,
            size: 80,
            color: Colors.blue.shade400,
          ),
          const SizedBox(height: 16),
          Text(
            'No Phozi Albums Found',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Albums will appear here when you upload photos',
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey.shade500,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildAlbumsList() {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _albums.length,
      itemBuilder: (context, index) {
        final album = _albums[index];
        return _buildAlbumCard(album);
      },
    );
  }

  Widget _buildAlbumCard(Map<String, dynamic> album) {
    final title = album['title'] ?? 'Untitled Album';
    final mediaItemsCount = album['mediaItemsCount'] ?? 0;
    final coverPhotoBaseUrl = album['coverPhotoBaseUrl'];
    final albumId = album['id'];

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 2,
      child: InkWell(
        onTap: () {
          _openAlbumPhotos(album);
        },
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              // Album cover
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: Theme.of(context).brightness == Brightness.dark
                    ? Colors.grey.shade800
                    : Colors.grey.shade200,
                ),
                child: coverPhotoBaseUrl != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          '$coverPhotoBaseUrl=w80-h80-c',
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) {
                            return Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                color: Colors.blue.shade100,
                              ),
                              child: Icon(
                                Icons.album,
                                color: Colors.blue.shade600,
                                size: 32,
                              ),
                            );
                          },
                        ),
                      )
                    : Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          color: Colors.blue.shade100,
                        ),
                        child: Icon(
                          Icons.album,
                          color: Colors.blue.shade600,
                          size: 32,
                        ),
                      ),
              ),
              const SizedBox(width: 16),
              // Album info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$mediaItemsCount ${mediaItemsCount == 1 ? 'photo' : 'photos'}',
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey.shade600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.blue.shade100,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Phozi Album',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.blue.shade700,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Arrow icon
              Icon(
                Icons.chevron_right,
                color: Colors.grey.shade400,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openAlbumPhotos(Map<String, dynamic> album) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => AlbumPhotosScreen(
          album: album,
          accounts: widget.accounts,
          selectedAccount: _selectedAccount,
        ),
      ),
    ).then((_) {
      // Refresh albums when returning
      _loadAlbums();
    });
  }
}

class AlbumPhotosScreen extends StatefulWidget {
  final Map<String, dynamic> album;
  final List<GoogleAccount> accounts;
  final String selectedAccount;

  const AlbumPhotosScreen({
    super.key,
    required this.album,
    required this.accounts,
    required this.selectedAccount,
  });

  @override
  State<AlbumPhotosScreen> createState() => _AlbumPhotosScreenState();
}

class _AlbumPhotosScreenState extends State<AlbumPhotosScreen> {
  List<PhotoItem> _photos = [];
  bool _isLoading = true;
  String _selectedView = 'grid'; // 'grid', 'list'
  GooglePhotosService? _apiService;
  
  // Multi-select functionality
  bool _isSelectionMode = false;
  final Set<String> _selectedPhotoIds = {};

  @override
  void initState() {
    super.initState();
    _loadAlbumPhotos();
  }

  Future<void> _loadAlbumPhotos() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final apiService = GooglePhotosService();
      final selectedAccount = widget.accounts.firstWhere(
        (account) => account.email == widget.selectedAccount,
        orElse: () => widget.accounts.first,
      );

      final photos = await apiService.getPhotosInAlbum(selectedAccount, widget.album['id']);
      
      setState(() {
        _photos = photos;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error loading album photos: $e');
      setState(() {
        _isLoading = false;
      });
      
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to load album photos: ${e.toString()}'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final albumTitle = widget.album['title'] ?? 'Album';
    
    return Scaffold(
      appBar: AppBar(
        title: Text(albumTitle, overflow: TextOverflow.ellipsis),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
        actions: _isSelectionMode ? [
          IconButton(
            icon: const Icon(Icons.select_all),
            onPressed: _toggleSelectAll,
            tooltip: 'Select All',
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: _moveSelectedToTrash,
            tooltip: 'Move to Trash',
          ),
          IconButton(
            icon: const Icon(Icons.close),
            onPressed: _exitSelectionMode,
            tooltip: 'Cancel',
          ),
        ] : [
          IconButton(
            icon: Icon(_selectedView == 'grid' ? Icons.view_list : Icons.grid_view),
            onPressed: () {
              setState(() {
                _selectedView = _selectedView == 'grid' ? 'list' : 'grid';
              });
            },
            tooltip: 'Change View',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadAlbumPhotos,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _photos.isEmpty
                ? _buildEmptyState()
                : _buildPhotosContent(),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.photo_library_outlined,
            size: 80,
            color: Colors.blue.shade400,
          ),
          const SizedBox(height: 16),
          Text(
            'No Photos in Album',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Photos uploaded to this album will appear here',
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey.shade500,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildPhotosContent() {
    return _selectedView == 'grid'
        ? _buildPhotosGrid()
        : _buildPhotosList();
  }

  Widget _buildPhotosGrid() {
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemCount: _photos.length,
      itemBuilder: (context, index) {
        final photo = _photos[index];
        return _buildPhotoGridItem(photo);
      },
    );
  }

  Widget _buildPhotosList() {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _photos.length,
      itemBuilder: (context, index) {
        final photo = _photos[index];
        return _buildPhotoListItem(photo);
      },
    );
  }

  Widget _buildPhotoGridItem(PhotoItem photo) {
    final isSelected = _selectedPhotoIds.contains(photo.id);
    return GestureDetector(
      onTap: () {
        if (_isSelectionMode) {
          _togglePhotoSelection(photo.id);
        } else {
          _openPhotoViewer(photo);
        }
      },
      onLongPress: () => _onPhotoLongPress(photo),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              spreadRadius: 1,
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
          border: Border.all(
            color: isSelected ? Theme.of(context).colorScheme.primary : Colors.transparent,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            children: [
              Image.network(
                photo.thumbnailUrl,
                width: double.infinity,
                height: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) {
                  return Container(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? Colors.grey.shade900
                        : Colors.grey.shade300,
                    child: Icon(
                      Icons.broken_image,
                      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
                    ),
                  );
                },
              ),
              // Selection indicator
              if (_isSelectionMode)
                Positioned(
                  top: 4,
                  left: 4,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: isSelected ? Theme.of(context).colorScheme.primary : Theme.of(context).cardColor,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSelected ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4),
                        width: 2,
                      ),
                    ),
                    child: Icon(
                      isSelected ? Icons.check : Icons.radio_button_unchecked,
                      color: isSelected ? Colors.white : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4),
                      size: 16,
                    ),
                  ),
                ),
              if (photo.mediaType == 'VIDEO')
                Positioned(
                  bottom: 4,
                  left: 4,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.7),
                      borderRadius: BorderRadius.circular(4),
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
        ),
      ),
    );
  }

  Widget _buildPhotoListItem(PhotoItem photo) {
    final isSelected = _selectedPhotoIds.contains(photo.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: isSelected ? 4 : 1,
      color: isSelected ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.1) : Theme.of(context).cardColor,
      child: InkWell(
        onTap: () {
          if (_isSelectionMode) {
            _togglePhotoSelection(photo.id);
          } else {
            _openPhotoViewer(photo);
          }
        },
        onLongPress: () => _onPhotoLongPress(photo),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              // Photo thumbnail
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: isSelected ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.2),
                      width: isSelected ? 2 : 1,
                    ),
                  ),
                  child: Image.network(
                    photo.thumbnailUrl,
                    width: 60,
                    height: 60,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) {
                      return Container(
                        width: 60,
                        height: 60,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.grey.shade900
                            : Colors.grey.shade300,
                        child: Icon(
                          Icons.image,
                          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4),
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // Photo details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      photo.name,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: isSelected ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurface,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${photo.width} × ${photo.height} • ${photo.mediaType}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Created ${_formatDate(photo.createdAt)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5),
                      ),
                    ),
                  ],
                ),
              ),
              // Selection indicator
              if (_isSelectionMode)
                Icon(
                  isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: isSelected ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4),
                  size: 24,
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _openPhotoViewer(PhotoItem photo) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text(photo.name, overflow: TextOverflow.ellipsis),
            backgroundColor: Theme.of(context).colorScheme.primary,
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
          ),
          backgroundColor: Colors.black,
          body: Center(
            child: InteractiveViewer(
              maxScale: 5,
              child: Image.network(
                (photo.thumbnailUrl.isNotEmpty
                      ? (photo.thumbnailUrl.contains('=')
                          ? photo.thumbnailUrl.replaceFirst(RegExp(r'=.*'), '=w1600')
                          : '${photo.thumbnailUrl}=w1600')
                      : photo.url),
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) {
                  return Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('Unable to load image', style: const TextStyle(color: Colors.white70)),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _onPhotoLongPress(PhotoItem photo) {
    setState(() {
      _isSelectionMode = true;
      _selectedPhotoIds.add(photo.id);
    });
  }

  void _togglePhotoSelection(String photoId) {
    setState(() {
      if (_selectedPhotoIds.contains(photoId)) {
        _selectedPhotoIds.remove(photoId);
        if (_selectedPhotoIds.isEmpty) {
          _isSelectionMode = false;
        }
      } else {
        _selectedPhotoIds.add(photoId);
      }
    });
  }

  void _toggleSelectAll() {
    setState(() {
      if (_selectedPhotoIds.length == _photos.length) {
        _selectedPhotoIds.clear();
      } else {
        _selectedPhotoIds.addAll(_photos.map((p) => p.id));
      }
    });
  }

  void _moveSelectedToTrash() {
    if (_selectedPhotoIds.isEmpty) return;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Move to Phozi Trash'),
        content: Text('Move ${_selectedPhotoIds.length} selected photo(s) to the Phozi Trash album?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              _moveMultipleToPhoziTrash();
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
            child: const Text('Move to Trash'),
          ),
        ],
      ),
    );
  }

  void _moveMultipleToPhoziTrash() async {
    final selectedPhotoIds = List<String>.from(_selectedPhotoIds);
    final selectedAccount = widget.accounts.firstWhere(
      (account) => account.email == widget.selectedAccount,
      orElse: () => widget.accounts.first,
    );

    try {
      final api = GooglePhotosService();
      final ok = await api.movePhotosToTrash(selectedAccount, selectedPhotoIds, null);
      if (ok && mounted) {
        setState(() {
          _selectedPhotoIds.clear();
          _isSelectionMode = false;
        });
        
        // Refresh the photos list
        await _loadAlbumPhotos();
        
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Moved ${selectedPhotoIds.length} photo(s) to Phozi Trash'),
            backgroundColor: Colors.orange,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to move to trash: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _exitSelectionMode() {
    setState(() {
      _isSelectionMode = false;
      _selectedPhotoIds.clear();
    });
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
}
