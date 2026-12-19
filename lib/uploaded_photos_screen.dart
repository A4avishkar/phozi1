import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'models/photo_item.dart';
import 'models/google_account.dart';
import 'services/google_api_service.dart';
import 'services/google_photos_service.dart';
import 'services/folder_upload_service.dart';
import 'utils/metadata_extractor.dart';
import 'phozi_albums_screen.dart';
import 'widgets/folder_upload_progress_dialog.dart';

class UploadedPhotosScreen extends StatefulWidget {
  final List<GoogleAccount> accounts;

  const UploadedPhotosScreen({
    super.key,
    required this.accounts,
  });

  @override
  State<UploadedPhotosScreen> createState() => _UploadedPhotosScreenState();
}

class _UploadedPhotosScreenState extends State<UploadedPhotosScreen> {
  List<PhotoItem> _uploadedPhotos = [];
  List<PhotoItem> _allUploadedPhotos = [];
  bool _isLoading = true;
  String _selectedView = 'grid'; // 'grid', 'list', 'list_grouped'
  String _selectedAccount = '';
  final Set<String> _selectedAccounts = {}; // For multi-account selection
  String _mediaType = 'all'; // 'all', 'photos', 'videos'
  GooglePhotosService? _apiService;
  
  // Multi-select functionality
  bool _isSelectionMode = false;
  final Set<String> _selectedPhotoIds = {};
  
  // Folder upload state
  bool _cancelFolderUpload = false;
  
  // Filter and sort state
  // Filter and sort state
  String _currentSort = 'recent'; // 'recent', 'oldest', 'name_asc', 'name_desc', 'size_large', 'size_small'
  String _currentFilter = 'all'; // 'all', 'photos', 'videos'

  @override
  void initState() {
    super.initState();
    if (widget.accounts.isNotEmpty) {
      // Default to 'All' accounts (empty string = all) so all photos appear on first load
      _selectedAccount = '';
      _loadUploadedPhotos();
    }
  }

  Future<void> _loadUploadedPhotos() async {
    if (widget.accounts.isEmpty) return;

    setState(() {
      _isLoading = true;
    });

    try {
      List<PhotoItem> allPhotos = [];

      if (_selectedAccount.isEmpty) {
        // Load photos from all accounts
        for (final account in widget.accounts) {
          try {
            final apiService = GooglePhotosService();
            final photos = await apiService.getUploadedPhotos(account, source: 'Phozi App');
            // Filter out photos that are in trash albums
            final filteredPhotos = await _filterOutTrashedPhotos(account, photos);
            allPhotos.addAll(filteredPhotos);
          } catch (e) {
            debugPrint('Error loading photos from ${account.email}: $e');
            // Continue with other accounts
          }
        }
      } else {
        // Load photos from selected account only
        final selectedAccount = widget.accounts.firstWhere(
          (account) => account.email == _selectedAccount,
          orElse: () => widget.accounts.first,
        );

        final apiService = GooglePhotosService();
        allPhotos = await apiService.getUploadedPhotos(selectedAccount, source: 'Phozi App');
        // Filter out photos that are in trash albums
        allPhotos = await _filterOutTrashedPhotos(selectedAccount, allPhotos);
      }
      
      setState(() {
        _allUploadedPhotos = allPhotos;
        _filterPhotos();
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error loading uploaded photos: $e');
      setState(() {
        _isLoading = false;
      });
      
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to load uploaded photos: ${e.toString()}'),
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
        title: _isSelectionMode 
          ? Text('${_selectedPhotoIds.length} selected')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Phozi Uploads',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                if (!_isSelectionMode)
                  Text(
                    _getFilterStatusText(),
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                  ),
              ],
            ),
        backgroundColor: Theme.of(context).brightness == Brightness.dark ? Colors.transparent : Colors.white,
        foregroundColor: Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black87,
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
            icon: Icon(_getViewIcon()),
            onPressed: () {
              setState(() {
                _selectedView = _getNextView();
              });
            },
            tooltip: 'Change View',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadUploadedPhotos,
        child: Column(
                    children: [
                      _buildAccountAvatars(),
                      _buildMediaTypeToggle(),
                      Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : (_uploadedPhotos.isEmpty
                      ? _buildEmptyState()
                      : _buildPhotosContent()),
                      ),
                    ],
                  ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          _showUploadOptions(context);
        },
        backgroundColor: Colors.green,
        child: const Icon(Icons.cloud_upload, color: Colors.white),
      ),
    );
  }

  Widget _buildAccountAvatars() {
    return Container(
      height: 80,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: widget.accounts.length + 1, // +1 for "All Accounts"
        itemBuilder: (context, index) {
          if (index == 0) {
            // "All Accounts" option
            return GestureDetector(
              onTap: () {
                setState(() {
                  _selectedAccount = '';
                });
                _loadUploadedPhotos();
              },
              child: Container(
                width: 70,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topCenter,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: _selectedAccount.isEmpty 
                              ? Colors.green 
                              : Colors.grey.shade300,
                          backgroundImage: const AssetImage('assets/ogo.png'),
                          child: null,
                        ),
                        if (_selectedAccount.isEmpty)
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                color: Colors.green,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 2),
                              ),
                              child: const Icon(
                                Icons.check_circle,
                                color: Colors.white,
                                size: 12,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'All',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: _selectedAccount.isEmpty 
                            ? FontWeight.bold 
                            : FontWeight.normal,
                        color: _selectedAccount.isEmpty 
                            ? Colors.green 
                            : Colors.grey.shade600,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    Text(
                      '${widget.accounts.length}',
                      style: TextStyle(
                        fontSize: 8,
                        color: _selectedAccount.isEmpty 
                            ? Colors.blue 
                            : Colors.grey.shade500,
                      ),
                    ),
                  ],
                ),
                ),
              ),
            );
          } else {
            // Individual account
            final account = widget.accounts[index - 1];
            final isSelected = account.email == _selectedAccount;
            
            return GestureDetector(
              onTap: () {
                setState(() {
                  _selectedAccount = account.email;
                });
                _loadUploadedPhotos();
              },
              child: Container(
                width: 70,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topCenter,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundImage: account.photoUrl.isNotEmpty
                              ? NetworkImage(account.photoUrl)
                              : null,
                          child: account.photoUrl.isEmpty
                              ? Text(
                                  account.displayName.isNotEmpty 
                                      ? account.displayName[0].toUpperCase() 
                                      : '?',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                )
                              : null,
                        ),
                        if (isSelected)
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Container(
                              padding: const EdgeInsets.all(2),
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
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      account.displayName.isNotEmpty 
                          ? account.displayName.split(' ').first 
                          : account.email.split('@')[0],
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: isSelected 
                            ? FontWeight.bold 
                            : FontWeight.normal,
                        color: isSelected 
                            ? Colors.blue 
                            : Colors.grey.shade600,
                      ),
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      account.email.split('@')[0],
                      style: TextStyle(
                        fontSize: 8,
                        color: isSelected 
                            ? Colors.blue 
                            : Colors.grey.shade500,
                      ),
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
                ),
              ),
            );
          }
        },
      ),
    );
  }

  Widget _buildMediaTypeToggle() {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(
            child: _buildToggleButton(
              title: 'All',
              icon: Icons.all_inclusive,
              isSelected: _mediaType == 'all',
              onTap: () {
                setState(() {
                  _mediaType = 'all';
                });
                _filterPhotos();
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildToggleButton(
              title: 'Photo',
              icon: Icons.photo,
              isSelected: _mediaType == 'photos',
              onTap: () {
                setState(() {
                  _mediaType = 'photos';
                });
                _filterPhotos();
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildToggleButton(
              title: 'Video',
              icon: Icons.videocam,
              isSelected: _mediaType == 'videos',
              onTap: () {
                setState(() {
                  _mediaType = 'videos';
                });
                _filterPhotos();
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToggleButton({
    required String title,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 40,
        decoration: BoxDecoration(
          color: isSelected 
              ? Colors.green.withValues(alpha: 0.1)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected 
                ? Colors.green
                : Colors.grey.shade300,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 18,
              color: isSelected 
                  ? Colors.green
                  : Colors.grey.shade600,
            ),
            const SizedBox(width: 6),
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: isSelected 
                    ? Colors.green
                    : Colors.grey.shade700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _filterPhotos() {
    setState(() {
      _isLoading = true;
    });

    try {
      // Filter photos based on media type from the full list
      final filteredPhotos = _allUploadedPhotos.where((photo) {
        if (_mediaType == 'all') return true;
        if (_mediaType == 'photos') return photo.mediaType == 'PHOTO';
        if (_mediaType == 'videos') return photo.mediaType == 'VIDEO';
        return true;
      }).toList();

      setState(() {
        _uploadedPhotos = filteredPhotos;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to filter photos: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Widget _buildEmptyState() {
    final emptyLabel = _mediaType == 'photos'
        ? 'No Photos Yet'
        : _mediaType == 'videos'
            ? 'No Videos Yet'
            : 'Nothing to show';
    final emptyHint = _mediaType == 'photos'
        ? 'Photos you upload through Phozi will appear here'
        : _mediaType == 'videos'
            ? 'Videos you upload through Phozi will appear here'
            : 'Upload photos or videos to see them here';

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
            emptyLabel,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            emptyHint,
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey.shade500,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: () {
              setState(() {
                _mediaType = 'all';
              });
              _filterPhotos();
            },
            icon: const Icon(Icons.all_inclusive),
            label: const Text('Show All'),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotosContent() {
    switch (_selectedView) {
      case 'grid':
        return _buildPhotosGrid();
      case 'list_grouped':
        return _buildPhotosListWithDateGroups();
      case 'list':
      default:
        return _buildPhotosList();
    }
  }

  Widget _buildPhotosGrid() {
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemCount: _uploadedPhotos.length,
      itemBuilder: (context, index) {
        final photo = _uploadedPhotos[index];
        return _buildPhotoGridItem(photo);
      },
    );
  }

  Widget _buildPhotosList() {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _uploadedPhotos.length,
      itemBuilder: (context, index) {
        final photo = _uploadedPhotos[index];
        return _buildPhotoListItem(photo);
      },
    );
  }

  Widget _buildPhotosListWithDateGroups() {
    // Group photos by creation date
    final Map<String, List<PhotoItem>> groupedPhotos = {};
    
    for (final photo in _uploadedPhotos) {
      final dateKey = _getDateKey(photo.createdAt);
      if (!groupedPhotos.containsKey(dateKey)) {
        groupedPhotos[dateKey] = [];
      }
      groupedPhotos[dateKey]!.add(photo);
    }
    
    // Sort date keys (most recent first)
    final sortedDateKeys = groupedPhotos.keys.toList()
      ..sort((a, b) => DateTime.parse(b).compareTo(DateTime.parse(a)));
    
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: sortedDateKeys.length,
      itemBuilder: (context, index) {
        final dateKey = sortedDateKeys[index];
        final photosForDate = groupedPhotos[dateKey]!;
        
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Date header
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Theme.of(context).colorScheme.primary.withOpacity(0.3)),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.calendar_today,
                    color: Theme.of(context).colorScheme.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _formatDateHeader(DateTime.parse(dateKey)),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${photosForDate.length} ${photosForDate.length == 1 ? 'item' : 'items'}',
                    style: TextStyle(
                      fontSize: 14,
                      color: Theme.of(context).colorScheme.primary.withOpacity(0.8),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            // Photos for this date
            ...photosForDate.map((photo) => _buildPhotoListItem(photo)),
            // Add spacing between date groups
            if (index < sortedDateKeys.length - 1) const SizedBox(height: 16),
          ],
        );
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
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Theme.of(context).shadowColor.withOpacity(0.05),
              blurRadius: 8,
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
              photo.thumbnailUrl.isNotEmpty
                  ? Image.network(
                      photo.thumbnailUrl,
                      width: double.infinity,
                      height: double.infinity,
                      fit: BoxFit.cover,
                      cacheWidth: 300,
                      filterQuality: FilterQuality.low,
                      loadingBuilder: (context, child, loadingProgress) {
                        if (loadingProgress == null) return child;
                        return Container(
                          color: Theme.of(context).colorScheme.surfaceVariant,
                          child: Center(
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              value: loadingProgress.expectedTotalBytes != null
                                  ? loadingProgress.cumulativeBytesLoaded /
                                      loadingProgress.expectedTotalBytes!
                                  : null,
                            ),
                          ),
                        );
                      },
                      errorBuilder: (context, error, stackTrace) {
                        return Container(
                          color: Theme.of(context).colorScheme.surfaceVariant,
                          child: Icon(
                            Icons.broken_image,
                            color: Theme.of(context).colorScheme.onSurface.withOpacity(0.6),
                          ),
                        );
                      },
                    )
                  : Container(
                      color: Theme.of(context).colorScheme.surfaceVariant,
                      child: Icon(
                        Icons.photo,
                        color: Theme.of(context).colorScheme.onSurface.withOpacity(0.4),
                      ),
                    ),
              Positioned(
                top: 4,
                right: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary.withOpacity(0.8),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'Phozi',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimary,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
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
                        color: isSelected ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurface.withOpacity(0.4),
                        width: 2,
                      ),
                    ),
                    child: Icon(
                      isSelected ? Icons.check : Icons.radio_button_unchecked,
                      color: isSelected ? Theme.of(context).colorScheme.onPrimary : Theme.of(context).colorScheme.onSurface.withOpacity(0.4),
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
                      color: Theme.of(context).cardColor,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Theme.of(context).shadowColor.withOpacity(0.05),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Icon(
                      Icons.play_arrow,
                      color: Theme.of(context).colorScheme.onSurface,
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
      color: isSelected ? Theme.of(context).colorScheme.primary.withOpacity(0.1) : Theme.of(context).cardColor,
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
                      color: isSelected ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurface.withOpacity(0.3),
                      width: isSelected ? 2 : 1,
                    ),
                  ),
                  child: photo.thumbnailUrl.isNotEmpty
                      ? Image.network(
                          photo.thumbnailUrl,
                          width: 60,
                          height: 60,
                          fit: BoxFit.cover,
                          cacheWidth: 120,
                          filterQuality: FilterQuality.low,
                          loadingBuilder: (context, child, loadingProgress) {
                            if (loadingProgress == null) return child;
                            return Container(
                              width: 60,
                              height: 60,
                              color: Theme.of(context).colorScheme.surfaceVariant,
                              child: const Center(
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                ),
                              ),
                            );
                          },
                          errorBuilder: (context, error, stackTrace) {
                            return Container(
                              width: 60,
                              height: 60,
                              color: Theme.of(context).colorScheme.surfaceVariant,
                              child: Icon(Icons.image, color: Theme.of(context).colorScheme.onSurface.withOpacity(0.6)),
                            );
                          },
                        )
                      : Container(
                          width: 60,
                          height: 60,
                          color: Theme.of(context).colorScheme.surfaceVariant,
                          child: Icon(Icons.photo, color: Theme.of(context).colorScheme.onSurface.withOpacity(0.4)),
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
                      color: Theme.of(context).colorScheme.onSurface.withOpacity(0.6),
                    ),
                  ),
                                       const SizedBox(height: 4),
                   Text(
                       'Created ${_formatDate(photo.createdAt)}',
                     style: TextStyle(
                       fontSize: 12,
                         color: Theme.of(context).colorScheme.onSurface.withOpacity(0.5),
                     ),
                   ),
                ],
              ),
            ),
              // Selection indicator
              if (_isSelectionMode)
                Icon(
                  isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: isSelected ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurface.withOpacity(0.4),
                  size: 24,
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showPhotoDetails(BuildContext context, PhotoItem photo) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              children: [
                Image.network(
                  (photo.thumbnailUrl.isNotEmpty
                        ? (photo.thumbnailUrl.contains('=')
                            ? photo.thumbnailUrl
                            : '${photo.thumbnailUrl}=w1080')
                        : photo.url),
                  width: double.infinity,
                  height: 300,
                  fit: BoxFit.cover,
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary.withOpacity(0.8),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'Phozi App',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onPrimary,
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
                    photo.name,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                                     _buildDetailRow('Size', _formatFileSize((photo.fileSize ?? 0))),
                   _buildDetailRow('Type', photo.mediaType),
                   _buildDetailRow('Created', _formatDate(photo.createdAt)),
                   _buildDetailRow('Source', 'Phozi App'),
                  _buildDetailRow('Account', _getSelectedAccount()?.displayName ?? 'Unknown'),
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
                    _handlePhotoAction('share', photo);
                  },
                  style: ElevatedButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.primary),
                  child: const Text('Share'),
                ),
              ],
            ),
          ],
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
            backgroundColor: Theme.of(context).colorScheme.surface,
            foregroundColor: Theme.of(context).colorScheme.onSurface,
          ),
          backgroundColor: Theme.of(context).colorScheme.surface,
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
                    child: Text('Unable to load image', style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withOpacity(0.7))),
                  );
                },
              ),
            ),
          ),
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
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  void _handlePhotoAction(String action, PhotoItem photo) {
    switch (action) {
      case 'view':
        _showPhotoDetails(context, photo);
        break;
      case 'share':
        _sharePhoto(photo);
        break;
      case 'download':
        _downloadPhoto(photo);
        break;
      case 'delete':
        _confirmMoveToTrash(photo);
        break;
    }
  }

  void _sharePhoto(PhotoItem photo) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Sharing ${photo.name}...'),
        duration: const Duration(seconds: 2),
        backgroundColor: Theme.of(context).colorScheme.primary,
      ),
    );
  }

  void _downloadPhoto(PhotoItem photo) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Downloading ${photo.name}...'),
        duration: const Duration(seconds: 2),
        backgroundColor: Colors.green,
      ),
    );
  }

  void _deletePhoto(PhotoItem photo) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Move to Phozi Trash'),
        content: Text('Move "${photo.name}" to the Phozi Trash album? You can permanently delete it later at photos.google.com.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              _movePhotosToPhoziTrash([photo.id]);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
            child: const Text('Move to Trash'),
          ),
        ],
      ),
    );
  }

  void _confirmMoveToTrash(PhotoItem photo) => _deletePhoto(photo);

  Future<void> _movePhotosToPhoziTrash(List<String> photoIds) async {
    try {
      final account = _getSelectedAccount();
      if (account == null) return;

      final api = GooglePhotosService();
      final ok = await api.movePhotosToTrash(account, photoIds, null);
      if (ok && mounted) {
        setState(() {
          for (var id in photoIds) {
            _selectedPhotoIds.remove(id);
          }
          // Exit selection mode if no photos are selected
          if (_selectedPhotoIds.isEmpty) {
            _isSelectionMode = false;
          }
        });
        
        // Refresh the photos list from API to ensure consistency
        await _loadUploadedPhotos();
        
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Moved ${photoIds.length} item(s) to Phozi Trash'),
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

  void _showUploadOptions(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Container(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.onSurface.withOpacity(0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Upload to Phozi',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface.withOpacity(0.8),
              ),
            ),
            const SizedBox(height: 20),
            ListTile(
              leading: Icon(Icons.photo_library, color: Theme.of(context).colorScheme.primary, size: 28),
              title: const Text('Choose from Gallery'),
              subtitle: const Text('Select photos from your device'),
              onTap: () {
                Navigator.pop(context);
                _uploadFromGallery();
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt, color: Colors.green, size: 28),
              title: const Text('Take Photo'),
              subtitle: const Text('Capture a new photo'),
              onTap: () {
                Navigator.pop(context);
                _takePhoto();
              },
            ),
            ListTile(
              leading: const Icon(Icons.folder, color: Colors.orange, size: 28),
              title: const Text('Select Files'),
              subtitle: const Text('Choose files from storage'),
              onTap: () {
                Navigator.pop(context);
                _selectFiles();
              },
            ),
            ListTile(
              leading: const Icon(Icons.folder_open, color: Colors.purple, size: 28),
              title: const Text('Upload Folder'),
              subtitle: const Text('Upload entire folder with subfolders'),
              onTap: () {
                Navigator.pop(context);
                _selectAndUploadFolder();
              },
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  void _uploadFromGallery() async {
    try {
      final ImagePicker picker = ImagePicker();
      final List<XFile> images = await picker.pickMultiImage(
        maxWidth: 1920,
        maxHeight: 1080,
        imageQuality: 85,
      );

      if (images.isNotEmpty) {
        setState(() {
          _isLoading = true;
        });

        // Process each selected image
        for (XFile image in images) {
          await _processAndUploadMedia(image, _selectedAccount, isFromCamera: false);
        }

        setState(() {
          _isLoading = false;
        });

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${images.length} photo(s) uploaded successfully!'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to upload from gallery: $e'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  void _takePhoto() async {
    try {
      final ImagePicker picker = ImagePicker();
      final XFile? photo = await picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1920,
        maxHeight: 1080,
        imageQuality: 85,
      );

      if (photo != null) {
        setState(() {
          _isLoading = true;
        });

        // Mark this as a camera photo explicitly
        await _processAndUploadMedia(photo, _selectedAccount, isFromCamera: true);

        setState(() {
          _isLoading = false;
        });

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Photo captured and uploaded successfully!'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to capture and upload photo: $e'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  void _selectFiles() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['jpg', 'jpeg', 'png', 'gif', 'bmp', 'mp4', 'mov', 'avi', 'mkv'],
        allowMultiple: true,
      );

      if (result != null) {
        setState(() {
          _isLoading = true;
        });

        // Process each selected file
        for (PlatformFile file in result.files) {
          if (file.path != null) {
            await _processAndUploadMedia(XFile(file.path!), _selectedAccount);
          }
        }

        setState(() {
          _isLoading = false;
        });

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${result.files.length} file(s) uploaded successfully!'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to select and upload files: $e'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _processAndUploadMedia(XFile file, String accountEmail, {bool isFromCamera = false}) async {
    try {
      final String extension = path.extension(file.path).toLowerCase();
      final bool isVideo = ['.mp4', '.mov'].contains(extension);
      final String mediaType = isVideo ? 'VIDEO' : 'PHOTO';
      final String mimeType = isVideo ? (extension == '.mp4' ? 'video/mp4' : 'video/quicktime') : 'image/jpeg';

      // Show upload progress
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Uploading ${file.name}...'),
          backgroundColor: Theme.of(context).colorScheme.primary,
          duration: const Duration(seconds: 2),
        ),
      );

      // Get the selected account
      final selectedAccount = widget.accounts.firstWhere(
        (account) => account.email == accountEmail,
        orElse: () => widget.accounts.first,
      );

      // Initialize API service
      final apiService = GooglePhotosService();

      // Read file and extract metadata
      final File mediaFile = File(file.path);
      final bytes = await mediaFile.readAsBytes();

      // Extract comprehensive metadata
      final metadata = await MetadataExtractor.extractMetadata(mediaFile);
      
      // Create a description from the metadata
      final description = MetadataExtractor.createDescription(metadata);
      if (description.isNotEmpty) {
        metadata['description'] = description;
      }

      // Determine source
      String source;
      if (isFromCamera) {
        source = 'Camera';
      } else {
        final metadataSource = _detectSourceFromMetadata(metadata);
        final pathSource = _determineSourceFromPath(file.path);
        
        if (metadataSource != null && metadataSource == 'Camera') {
          source = metadataSource;
        } else {
          source = pathSource;
        }
      }
      
      // Upload to Google Photos
      final uploadResult = await apiService.uploadMedia(
        selectedAccount,
        bytes,
        file.name,
        mimeType,
        source: source,
        metadata: metadata,
      );

      if (uploadResult != null) {
        // Add to local list
        final newItem = PhotoItem(
          id: uploadResult['id'] ?? DateTime.now().millisecondsSinceEpoch.toString(),
          name: file.name,
          url: uploadResult['url'] ?? '',
          thumbnailUrl: uploadResult['thumbnailUrl'] ?? '',
          size: bytes.length / 1024,
          width: isVideo ? 1920 : 0, // Placeholder
          height: isVideo ? 1080 : 0, // Placeholder
          mediaType: mediaType,
          createdAt: metadata['creationTime'] ?? DateTime.now(),
          fileSize: bytes.length,
          source: 'Phozi App',
        );

        setState(() {
          _allUploadedPhotos.insert(0, newItem);
          _filterPhotos();
        });

        // Show success message
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Successfully uploaded ${file.name}'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 3),
          ),
        );

        // Refresh the uploaded photos list
        await _loadUploadedPhotos();
      }
    } catch (e) {
      debugPrint('Error uploading ${file.name}: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to upload ${file.name}: ${e.toString()}'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  bool _isImageFile(String extension) {
    return ['jpg', 'jpeg', 'png', 'gif', 'bmp'].contains(extension.toLowerCase());
  }

  GoogleAccount? _getSelectedAccount() {
    return widget.accounts.firstWhere(
      (account) => account.email == _selectedAccount,
      orElse: () => widget.accounts.first,
    );
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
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

  void _toggleSelectAll() {
    setState(() {
      if (_selectedPhotoIds.length == _uploadedPhotos.length) {
        _selectedPhotoIds.clear();
      } else {
        _selectedPhotoIds.addAll(_uploadedPhotos.map((p) => p.id));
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
              _movePhotosToPhoziTrash(List<String>.from(_selectedPhotoIds));
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
            child: const Text('Move to Trash'),
          ),
        ],
      ),
    );
  }

  void _exitSelectionMode() {
    setState(() {
      _isSelectionMode = false;
      _selectedPhotoIds.clear();
    });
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
        // Exit selection mode if no photos are selected
        if (_selectedPhotoIds.isEmpty) {
          _isSelectionMode = false;
        }
      } else {
        _selectedPhotoIds.add(photoId);
      }
    });
  }

  String _getFilterStatusText() {
    String filterText = '';
    switch (_currentFilter) {
      case 'photos':
        filterText = 'Photos only';
        break;
      case 'videos':
        filterText = 'Videos only';
        break;
      default:
        filterText = 'All media';
    }
    
    String sortText = '';
    switch (_currentSort) {
      case 'recent':
        sortText = ' • Most recent first';
        break;
      case 'oldest':
        sortText = ' • Oldest first';
        break;
      case 'name_asc':
        sortText = ' • Name A-Z';
        break;
      case 'name_desc':
        sortText = ' • Name Z-A';
        break;
      case 'size_large':
        sortText = ' • Largest first';
        break;
      case 'size_small':
        sortText = ' • Smallest first';
        break;
    }
    
    return filterText + sortText;
  }

  void _handleFilterAction(String value) {
    setState(() {
      switch (value) {
        case 'sort_recent':
          _currentSort = 'recent';
          _allUploadedPhotos.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          break;
        case 'sort_oldest':
          _currentSort = 'oldest';
          _allUploadedPhotos.sort((a, b) => a.createdAt.compareTo(b.createdAt));
          break;
        case 'sort_name_asc':
          _currentSort = 'name_asc';
          _allUploadedPhotos.sort((a, b) => a.name.compareTo(b.name));
          break;
        case 'sort_name_desc':
          _currentSort = 'name_desc';
          _allUploadedPhotos.sort((a, b) => b.name.compareTo(a.name));
          break;
        case 'sort_size_large':
          _currentSort = 'size_large';
          _allUploadedPhotos.sort((a, b) => (b.fileSize ?? 0).compareTo(a.fileSize ?? 0));
          break;
        case 'sort_size_small':
          _currentSort = 'size_small';
          _allUploadedPhotos.sort((a, b) => (a.fileSize ?? 0).compareTo(b.fileSize ?? 0));
          break;
        case 'filter_photos_only':
          _currentFilter = 'photos';
          _mediaType = 'photos';
          break;
        case 'filter_videos_only':
          _currentFilter = 'videos';
          _mediaType = 'videos';
          break;
        case 'filter_all':
          _currentFilter = 'all';
          _mediaType = 'all';
          break;
      }
      _filterPhotos();
    });
  }

  /// Filter out photos that are in trash albums
  Future<List<PhotoItem>> _filterOutTrashedPhotos(
    GoogleAccount account,
    List<PhotoItem> photos,
  ) async {
    try {
      final apiService = GooglePhotosService();
      
      // Find the trash album
      final albums = await apiService.listAlbums(account);
      String? trashAlbumId;
      
      // Look for exact match first
      for (final album in albums) {
        if (album['title'] == 'Phozi Trash') {
          trashAlbumId = album['id'];
          break;
        }
      }
      
      // If not found, look for partial matches
      if (trashAlbumId == null) {
        for (final album in albums) {
          if (album['title'].toLowerCase().contains('trash') || 
              album['title'].toLowerCase().contains('deleted')) {
            trashAlbumId = album['id'];
            break;
          }
        }
      }
      
      // If no trash album exists, return all photos
      if (trashAlbumId == null) {
        return photos;
      }
      
      // Get photos in trash album
      final trashPhotos = await apiService.getPhotosInAlbum(account, trashAlbumId);
      final trashPhotoIds = trashPhotos.map((p) => p.id).toSet();
      
      // Filter out photos that are in trash
      return photos.where((photo) => !trashPhotoIds.contains(photo.id)).toList();
    } catch (e) {
      debugPrint('Error filtering trashed photos: $e');
      // If there's an error filtering, return all photos to avoid breaking the UI
      return photos;
    }
  }

  /// Get a date key for grouping photos by date
  String _getDateKey(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  /// Format date header for display
  String _formatDateHeader(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final photoDate = DateTime(date.year, date.month, date.day);
    
    if (photoDate == today) {
      return 'Today';
    } else if (photoDate == yesterday) {
      return 'Yesterday';
    } else {
      // Check if it's within the last 7 days
      final daysDifference = today.difference(photoDate).inDays;
      if (daysDifference < 7) {
        return _getDayName(date.weekday);
      } else {
        // Format as "Month Day, Year" or "Month Day" if it's this year
        final monthName = _getMonthName(date.month);
        if (date.year == now.year) {
          return '$monthName ${date.day}';
        } else {
          return '$monthName ${date.day}, ${date.year}';
        }
      }
    }
  }

  /// Get day name from weekday number
  String _getDayName(int weekday) {
    switch (weekday) {
      case 1: return 'Monday';
      case 2: return 'Tuesday';
      case 3: return 'Wednesday';
      case 4: return 'Thursday';
      case 5: return 'Friday';
      case 6: return 'Saturday';
      case 7: return 'Sunday';
      default: return '';
    }
  }

  /// Get month name from month number
  String _getMonthName(int month) {
    switch (month) {
      case 1: return 'January';
      case 2: return 'February';
      case 3: return 'March';
      case 4: return 'April';
      case 5: return 'May';
      case 6: return 'June';
      case 7: return 'July';
      case 8: return 'August';
      case 9: return 'September';
      case 10: return 'October';
      case 11: return 'November';
      case 12: return 'December';
      default: return '';
    }
  }

  /// Get the appropriate icon for the current view
  IconData _getViewIcon() {
    switch (_selectedView) {
      case 'grid':
        return Icons.view_list;
      case 'list':
        return Icons.view_agenda;
      case 'list_grouped':
        return Icons.grid_view;
      default:
        return Icons.view_list;
    }
  }

  /// Get the next view in the cycle
  String _getNextView() {
    switch (_selectedView) {
      case 'grid':
        return 'list';
      case 'list':
        return 'list_grouped';
      case 'list_grouped':
        return 'grid';
      default:
        return 'grid';
    }
  }

  /// Show the albums screen
  void _showAlbumsScreen() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => PhoziAlbumsScreen(
          accounts: widget.accounts,
          selectedAccount: _selectedAccount,
        ),
      ),
    ).then((_) {
      // Refresh the photos list when returning from albums screen
      _loadUploadedPhotos();
    });
  }

  /// Detect source from photo metadata (EXIF data)
  String? _detectSourceFromMetadata(Map<String, dynamic> metadata) {
    try {
      // Check if this has camera metadata (EXIF data)
      if (metadata.containsKey('cameraInfo')) {
        final cameraInfo = metadata['cameraInfo'];
        if (cameraInfo is Map && cameraInfo.isNotEmpty) {
          // Only mark as camera if we have specific camera info
          if (cameraInfo.containsKey('make') || cameraInfo.containsKey('model') ||
              cameraInfo.containsKey('lens') || cameraInfo.containsKey('focalLength')) {
            debugPrint('[UPLOAD] Detected camera metadata: $cameraInfo');
            return 'Camera';
          }
        }
      }
      
      // Check for other camera indicators - be more specific
      if (metadata.containsKey('make') && metadata.containsKey('model')) {
        final make = metadata['make']?.toString().toLowerCase() ?? '';
        final model = metadata['model']?.toString().toLowerCase() ?? '';
        
        // Only mark as camera if it's actually a camera device
        if (make.contains('canon') || make.contains('nikon') || make.contains('sony') ||
            make.contains('fujifilm') || make.contains('panasonic') || make.contains('olympus') ||
            make.contains('samsung') || make.contains('leica') || make.contains('pentax') ||
            make.contains('gopro') || make.contains('iphone') || make.contains('samsung') ||
            make.contains('huawei') || make.contains('xiaomi') || make.contains('oneplus')) {
          debugPrint('[UPLOAD] Detected camera make/model in metadata: $make $model');
          return 'Camera';
        }
      }
      
      // Check for GPS coordinates (often indicates camera photo)
      if (metadata.containsKey('gpsLatitude') && metadata.containsKey('gpsLongitude')) {
        debugPrint('[UPLOAD] Detected GPS coordinates - likely from camera');
        return 'Camera';
      }
      
      // Check for specific camera EXIF tags
      if (metadata.containsKey('exposureTime') || metadata.containsKey('fNumber') ||
          metadata.containsKey('iso') || metadata.containsKey('focalLength')) {
        debugPrint('[UPLOAD] Detected camera EXIF data');
        return 'Camera';
      }
      
      return null; // Let path detection handle it
    } catch (e) {
      debugPrint('[UPLOAD] Error detecting source from metadata: $e');
      return null;
    }
  }

  /// Determine the source of a file based on its path
  String _determineSourceFromPath(String filePath) {
    final path = filePath.toLowerCase();
    debugPrint('[UPLOAD] Determining source for path: $filePath');
    
    // Camera photos (DCIM folder) - most common case
    if (path.contains('dcim') || path.contains('camera')) {
      debugPrint('[UPLOAD] Detected Camera source');
      return 'Camera';
    }
    
    // Screenshots
    if (path.contains('screenshot') || path.contains('screenshots')) {
      debugPrint('[UPLOAD] Detected Screenshots source');
      return 'Screenshots';
    }
    
    // Downloads
    if (path.contains('download') || path.contains('downloads')) {
      debugPrint('[UPLOAD] Detected Downloads source');
      return 'Downloads';
    }
    
    // Gallery/Pictures
    if (path.contains('picture') || path.contains('gallery') || 
        path.contains('image') || path.contains('photo')) {
      debugPrint('[UPLOAD] Detected Gallery source');
      return 'Gallery';
    }
    
    // Videos
    if (path.contains('video') || path.contains('movies') || 
        path.contains('videos')) {
      debugPrint('[UPLOAD] Detected Videos source');
      return 'Videos';
    }
    
    // Documents
    if (path.contains('document') || path.contains('documents') || 
        path.contains('pdf') || path.contains('doc')) {
      debugPrint('[UPLOAD] Detected Documents source');
      return 'Documents';
    }
    
    // Check if this is a camera photo by examining the metadata or context
    debugPrint('[UPLOAD] Path analysis: $path');
    
    // Only treat cache files as camera if they have very specific camera patterns
    if (path.contains('cache')) {
      // Check for specific camera-related cache patterns
      if (path.contains('camera') || path.contains('dcim')) {
        debugPrint('[UPLOAD] Detected camera cache file');
        return 'Camera';
      }
      
      // Check for scaled files that might be from camera, but be more careful
      if (path.contains('scaled')) {
        // Look for additional camera indicators in the filename
        if (path.contains('img_') || path.contains('photo_') || 
            path.contains('camera_') || path.contains('dsc') ||
            path.contains('pict') || path.contains('img')) {
          debugPrint('[UPLOAD] Detected scaled camera cache file with camera naming pattern');
          return 'Camera';
        }
        
        // If it's just a generic scaled cache file, be conservative
        debugPrint('[UPLOAD] Generic scaled cache file - using Other source');
        return 'Other';
      }
    }
    
    // Check for other camera-related patterns
    if (path.contains('img_') || path.contains('photo_') || path.contains('camera_') ||
        path.contains('dsc') || path.contains('pict')) {
      debugPrint('[UPLOAD] Detected camera naming pattern');
      return 'Camera';
    }
    
    // Default for unknown sources
    debugPrint('[UPLOAD] Using default source: Other');
    return 'Other';
  }

  /// Select and upload an entire folder
  Future<void> _selectAndUploadFolder() async {
    try {
      // Get directory path
      String? selectedDirectory = await FilePicker.platform.getDirectoryPath();
      
      if (selectedDirectory == null) {
        // User canceled the picker
        return;
      }

      debugPrint('[FOLDER_UPLOAD] Selected directory: $selectedDirectory');

      // Show confirmation dialog with folder info
      final shouldProceed = await _showFolderUploadConfirmation(selectedDirectory);
      if (!shouldProceed) return;

      // Start folder upload process
      await _uploadFolder(selectedDirectory);
      
    } catch (e) {
      debugPrint('[FOLDER_UPLOAD] Error selecting folder: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to select folder: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  /// Show confirmation dialog before uploading folder
  Future<bool> _showFolderUploadConfirmation(String folderPath) async {
    try {
      // Scan folder to get file count
      final stats = await FolderUploadService.getFolderStats(folderPath);

      if (!mounted) return false;
      return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Row(
            children: [
              Icon(Icons.folder_open, color: Theme.of(context).colorScheme.secondary),
              SizedBox(width: 12),
              Expanded(child: Text('Upload Folder?')),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                stats.folderName,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              SizedBox(height: 16),
              _buildStatRow(Icons.photo, 'Images', '${stats.imageCount}'),
              _buildStatRow(Icons.videocam, 'Videos', '${stats.videoCount}'),
              _buildStatRow(Icons.insert_drive_file, 'Total Files', '${stats.totalFiles}'),
              _buildStatRow(Icons.folder, 'Subfolders', '${stats.subfolderCount}'),
              _buildStatRow(Icons.storage, 'Total Size', stats.formattedSize),
              SizedBox(height: 16),
              Container(
                padding: EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? Theme.of(context).colorScheme.surfaceVariant
                      : Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? Theme.of(context).colorScheme.onSurface.withOpacity(0.2)
                        : Theme.of(context).colorScheme.onSurface.withOpacity(0.3),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: Theme.of(context).colorScheme.primary, size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Files will be organized into albums based on folder structure.',
                        style: TextStyle(fontSize: 12, color: Colors.blue.shade700),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(context, true),
              icon: Icon(Icons.cloud_upload),
              label: Text('Upload'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.purple,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ) ?? false;
    } catch (e) {
      debugPrint('[FOLDER_UPLOAD] Error showing confirmation: $e');
      return false;
    }
  }

  Widget _buildStatRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: Colors.grey[600]),
          SizedBox(width: 8),
          Text(
            '$label:',
            style: TextStyle(color: Colors.grey[700]),
          ),
          Spacer(),
          Text(
            value,
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  /// Upload all files in a folder
  Future<void> _uploadFolder(String folderPath) async {
    GlobalKey<FolderUploadProgressDialogState> progressKey = GlobalKey();
    
    try {
      // Scan folder for media files
      debugPrint('[FOLDER_UPLOAD] Scanning folder...');
      final mediaFiles = await FolderUploadService.scanFolder(folderPath);
      
      if (mediaFiles.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No media files found in folder'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }

      debugPrint('[FOLDER_UPLOAD] Found ${mediaFiles.length} media files');

      // Show upload progress dialog
        if (!mounted) return;
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => FolderUploadProgressDialog(
          key: progressKey,
          totalFiles: mediaFiles.length,
          onCancel: () {
            _cancelFolderUpload = true;
          },
        ),
      );

      // Upload files with progress tracking
      int uploadedCount = 0;
      int failedCount = 0;
      _cancelFolderUpload = false;

      // Get selected account
      final selectedAccount = widget.accounts.firstWhere(
        (account) => account.email == _selectedAccount,
        orElse: () => widget.accounts.first,
      );

      for (int i = 0; i < mediaFiles.length; i++) {
        if (_cancelFolderUpload) {
          debugPrint('[FOLDER_UPLOAD] Upload canceled by user');
          break;
        }

        final fileInfo = mediaFiles[i];
        
        try {
          // Update progress
          progressKey.currentState?.updateProgress(
            i + 1,
            fileInfo.fileName,
          );

          debugPrint('[FOLDER_UPLOAD] Uploading file ${i + 1}/${mediaFiles.length}: ${fileInfo.fileName}');

          // Upload file to Google Photos with album
          await _uploadFileWithAlbum(
            fileInfo.file,
            fileInfo.folderPath,
            selectedAccount,
          );
          
          uploadedCount++;
          progressKey.currentState?.incrementUploaded();
          
        } catch (e) {
          debugPrint('[FOLDER_UPLOAD] Failed to upload ${fileInfo.relativePath}: $e');
          failedCount++;
          progressKey.currentState?.incrementFailed();
        }
      }

      // Close progress dialog
      if (mounted) {
        Navigator.of(context).pop();
      }

      // Show completion message
      _showUploadCompletionDialog(uploadedCount, failedCount, mediaFiles.length);

      // Refresh photos
      await _loadUploadedPhotos();

    } catch (e) {
      debugPrint('[FOLDER_UPLOAD] Error during folder upload: $e');
      if (mounted) {
        Navigator.of(context).pop(); // Close progress dialog
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Folder upload failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  /// Upload a single file with album organization
  Future<void> _uploadFileWithAlbum(
    File file,
    String folderPath,
    GoogleAccount account,
  ) async {
    try {
      final apiService = GooglePhotosService();
      final bytes = await file.readAsBytes();
      final fileName = path.basename(file.path);
      
      // Determine MIME type
      final extension = path.extension(fileName).toLowerCase();
      String mimeType = 'application/octet-stream';
      if (['.jpg', '.jpeg'].contains(extension)) {
        mimeType = 'image/jpeg';
      } else if (extension == '.png') {
        mimeType = 'image/png';
      } else if (extension == '.gif') {
        mimeType = 'image/gif';
      } else if (extension == '.mp4') {
        mimeType = 'video/mp4';
      } else if (extension == '.mov') {
        mimeType = 'video/quicktime';
      }

      // Extract metadata
      Map<String, dynamic> metadata = {};
      try {
        metadata = await MetadataExtractor.extractMetadata(file);
      } catch (e) {
        debugPrint('[FOLDER_UPLOAD] Could not extract metadata: $e');
      }

      // Determine source/album name from folder path
      String source = folderPath.isNotEmpty ? folderPath : 'Uploaded Folder';
      
      // Upload to Google Photos
      final uploadResult = await apiService.uploadMedia(
        account,
        bytes,
        fileName,
        mimeType,
        source: source,
        metadata: metadata,
      );

      if (uploadResult != null) {
        debugPrint('[FOLDER_UPLOAD] Successfully uploaded: $fileName');
      } else {
        throw Exception('Upload returned null result');
      }
      
    } catch (e) {
      debugPrint('[FOLDER_UPLOAD] Error uploading file: $e');
      rethrow;
    }
  }

  /// Show upload completion dialog
  void _showUploadCompletionDialog(int uploaded, int failed, int total) {
    if (!mounted) return;

    final bool hasFailures = failed > 0;
    final bool wasCanceled = uploaded + failed < total;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: [
            Icon(
              hasFailures ? Icons.warning : Icons.check_circle,
              color: hasFailures ? Colors.orange : Colors.green,
            ),
            SizedBox(width: 12),
            Text(wasCanceled ? 'Upload Canceled' : 'Upload Complete'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildResultRow(Icons.check_circle, 'Uploaded', uploaded, Colors.green),
            if (failed > 0)
              _buildResultRow(Icons.error, 'Failed', failed, Colors.red),
            if (wasCanceled)
              _buildResultRow(Icons.cancel, 'Skipped', total - uploaded - failed, Colors.grey),
            SizedBox(height: 8),
            Divider(),
            SizedBox(height: 8),
            Text(
              'Total: $total files',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('OK'),
          ),
        ],
      ),
    );
  }

  Widget _buildResultRow(IconData icon, String label, int count, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          SizedBox(width: 8),
          Text('$label:'),
          Spacer(),
          Text(
            '$count',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
