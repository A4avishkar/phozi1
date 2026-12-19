import 'package:flutter/material.dart';
import 'package:phozi/models/google_account.dart';
import 'package:phozi/services/google_photos_service.dart';
import 'package:phozi/services/google_drive_service.dart';
import 'package:phozi/services/google_api_service.dart';
import 'package:phozi/widgets/loading_states.dart';

class TrashManagementScreen extends StatefulWidget {
  final GoogleAccount account;

  const TrashManagementScreen({
    super.key,
    required this.account,
  });

  @override
  State<TrashManagementScreen> createState() => _TrashManagementScreenState();
}

class _TrashManagementScreenState extends State<TrashManagementScreen> {
  final GooglePhotosService _apiService = GooglePhotosService();
  final GoogleDriveService _driveService = GoogleDriveService();
  bool _isLoading = true;
  Map<String, dynamic>? _storageInfo;
  List<Map<String, dynamic>> _albums = [];
  String? _trashAlbumId;
  List<dynamic> _trashPhotos = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      setState(() {
        _isLoading = true;
        _error = null;
      });

      // Load storage info and albums
      final storageInfo = await _driveService.getDriveStorageQuota(widget.account);
      final albums = await _apiService.listAlbums(widget.account);
      
      // Find trash album
      String? trashAlbumId;
      for (final album in albums) {
        if (album['title'].toLowerCase().contains('trash') || 
            album['title'].toLowerCase().contains('deleted')) {
          trashAlbumId = album['id'];
          break;
        }
      }

      // Load trash photos if trash album exists
      List<dynamic> trashPhotos = [];
      if (trashAlbumId != null) {
        try {
          final photos = await _apiService.getPhotosInAlbum(widget.account, trashAlbumId);
          trashPhotos = photos.map((photo) => {
            'id': photo.id,
            'name': photo.name,
            'thumbnailUrl': photo.thumbnailUrl,
            'size': photo.size,
            'createdAt': photo.createdAt,
          }).toList();
        } catch (e) {
          debugPrint('Error loading trash photos: $e');
        }
      }

      setState(() {
        _storageInfo = storageInfo;
        _albums = albums;
        _trashAlbumId = trashAlbumId;
        _trashPhotos = trashPhotos;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _createTrashAlbum() async {
    try {
      setState(() => _isLoading = true);
      
      final trashAlbum = await _apiService.createAlbum(
        widget.account,
        'Phozi Trash',
      );
      
      if (trashAlbum != null) {
        await _loadData(); // Reload data to show new album
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Trash album created successfully!')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error creating trash album: $e')),
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _openGooglePhotos() async {
    final url = 'https://photos.google.com';
    // You can use url_launcher package to open this URL
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Please visit $url to manually delete photos'),
        action: SnackBarAction(
          label: 'Copy URL',
          onPressed: () {
            // Copy URL to clipboard
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Trash Management')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 64, color: Colors.red),
              const SizedBox(height: 16),
              Text('Error: $_error', textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _loadData,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Trash Management'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadData,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // API Limitations Info Card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.info_outline, color: Colors.blue),
                        const SizedBox(width: 8),
                        Text(
                          GooglePhotosService.getApiLimitationsInfo()['title']!,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      GooglePhotosService.getApiLimitationsInfo()['description']!,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      GooglePhotosService.getApiLimitationsInfo()['limitations']!,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
            
            const SizedBox(height: 16),
            
            // Storage Info Card
            if (_storageInfo != null) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Storage Information',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildStorageInfoRow('App-Created Photos', '${_storageInfo!['appCreatedPhotos']['count']}'),
                      _buildStorageInfoRow('Total Size', '${_storageInfo!['appCreatedPhotos']['sizeInMB']} MB'),
                      _buildStorageInfoRow('Albums', '${_storageInfo!['albums']}'),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            
            // Trash Album Section
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Trash Album',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (_trashAlbumId == null)
                          ElevatedButton(
                            onPressed: _createTrashAlbum,
                            child: const Text('Create Trash Album'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    
                    if (_trashAlbumId != null) ...[
                      Text('Photos in trash: ${_trashPhotos.length}'),
                      const SizedBox(height: 8),
                      if (_trashPhotos.isNotEmpty) ...[
                        SizedBox(
                          height: 200,
                          child: ListView.builder(
                            scrollDirection: Axis.horizontal,
                            itemCount: _trashPhotos.length,
                            itemBuilder: (context, index) {
                              final photo = _trashPhotos[index];
                              return Container(
                                width: 120,
                                margin: const EdgeInsets.only(right: 8),
                                child: Column(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: Image.network(
                                        photo['thumbnailUrl'],
                                        width: 120,
                                        height: 120,
                                        fit: BoxFit.cover,
                                        errorBuilder: (context, error, stackTrace) {
                                          return Container(
                                            width: 120,
                                            height: 120,
                                            color: Colors.grey[300],
                                            child: const Icon(Icons.image),
                                          );
                                        },
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      photo['name'],
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ] else ...[
                        const Text('No photos in trash'),
                      ],
                    ] else ...[
                      const Text('No trash album found. Create one to organize photos for deletion.'),
                    ],
                  ],
                ),
              ),
            ),
            
            const SizedBox(height: 16),
            
            // User Guidance Card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'How to Permanently Delete Photos',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      GooglePhotosService.getApiLimitationsInfo()['userGuidance']!,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _openGooglePhotos,
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('Open Google Photos'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue,
                          foregroundColor: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStorageInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}
