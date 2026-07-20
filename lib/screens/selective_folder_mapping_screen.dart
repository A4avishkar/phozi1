import 'package:flutter/material.dart';
import '../services/device_data_mapping_service.dart';
import '../models/photo_folder_info.dart';

class SelectiveFolderMappingScreen extends StatefulWidget {
  const SelectiveFolderMappingScreen({super.key});

  @override
  State<SelectiveFolderMappingScreen> createState() => _SelectiveFolderMappingScreenState();
}

class _SelectiveFolderMappingScreenState extends State<SelectiveFolderMappingScreen> {
  final DeviceDataMappingService _mappingService = DeviceDataMappingService();
  
  List<PhotoFolderInfo> _folders = [];
  Set<String> _selectedFolderIds = {};
  bool _loading = true;
  bool _mapping = false;
  String? _currentFolder;
  int _currentFolderIndex = 0;
  int _totalFolders = 0;

  @override
  void initState() {
    super.initState();
    _loadFolders();
  }

  Future<void> _loadFolders() async {
    setState(() => _loading = true);
    
    try {
      final folders = await _mappingService.getPhotoFolders();
      if (!mounted) return;
      setState(() {
        _folders = folders;
        _loading = false;
      });

    } catch (e) {
      debugPrint('[ERROR] Failed to load folders: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error loading folders: $e')),
        );
      }
      if (mounted) {
        setState(() => _loading = false);
      }

    }
  }

  void _toggleFolder(String folderId) {
    setState(() {
      if (_selectedFolderIds.contains(folderId)) {
        _selectedFolderIds.remove(folderId);
      } else {
        _selectedFolderIds.add(folderId);
      }
    });
  }

  void _selectAll() {
    setState(() {
      _selectedFolderIds = _folders.map((f) => f.id).toSet();
    });
  }

  void _clearAll() {
    setState(() {
      _selectedFolderIds.clear();
    });
  }

  Future<void> _mapSelectedFolders() async {
    if (_selectedFolderIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select at least one folder')),
      );
      return;
    }

    setState(() {
      _mapping = true;
      _totalFolders = _selectedFolderIds.length;
      _currentFolderIndex = 0;
    });

    try {
      await _mappingService.mapSelectedPhotoFolders(
        _selectedFolderIds.toList(),
        (folderName, current, total) {
          if (mounted) {
            setState(() {
              _currentFolder = folderName;
              _currentFolderIndex = current;
              _totalFolders = total;
            });
          }
        },
      );


      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ Mapping completed successfully!'),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      debugPrint('[ERROR] Failed to map folders: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _mapping = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.transparent,
        flexibleSpace: ClipRRect(
          child: BackdropFilter(
            filter: ColorFilter.mode(
              Colors.white.withValues(alpha: 0.1),
              BlendMode.overlay,
            ),
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.blue.shade700.withValues(alpha: 0.8),
                    Colors.purple.shade700.withValues(alpha: 0.8),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
          ),
        ),
        title: const Text(
          'Select Photo Folders',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        foregroundColor: Colors.white,
      ),
      body: Container(
        decoration: BoxDecoration(
          color: isDark ? Colors.black : null,
          gradient: isDark 
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.blue.shade50.withValues(alpha: 0.5),
                  Colors.white,
                  Colors.purple.shade50.withValues(alpha: 0.3),
                ],
              ),
        ),
        child: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _mapping
                  ? _buildMappingProgress()
                  : _buildFolderList(),
        ),
      ),
      bottomNavigationBar: _mapping
          ? null
          : _buildBottomBar(),
    );
  }

  Widget _buildMappingProgress() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final progress = _totalFolders > 0 ? _currentFolderIndex / _totalFolders : 0.0;
    
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 24),
            Text(
              'Mapping Folders',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: isDark ? Colors.white : null,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Folder $_currentFolderIndex of $_totalFolders',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: isDark ? Colors.white70 : null,
              ),
            ),
            if (_currentFolder != null) ...[
              const SizedBox(height: 8),
              Text(
                _currentFolder!,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: isDark ? Colors.blue.shade200 : Colors.deepPurple,
                      fontWeight: FontWeight.bold,
                    ),
              ),
            ],
            const SizedBox(height: 24),
            LinearProgressIndicator(value: progress),
            const SizedBox(height: 8),
            Text(
              '${(progress * 100).toStringAsFixed(0)}%',
              style: TextStyle(color: isDark ? Colors.white : null),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFolderList() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_folders.isEmpty) {
      return const Center(
        child: Text('No photo folders found'),
      );
    }

    return Column(
      children: [
        // Header with instructions
        Container(
          padding: const EdgeInsets.all(16),
          color: isDark ? Colors.blue.shade900.withValues(alpha: 0.3) : Colors.blue.shade50,
          child: Row(
            children: [
              Icon(Icons.info_outline, color: isDark ? Colors.blue.shade200 : Colors.blue.shade700),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Select folders to map. This helps debug mapping issues by testing one folder at a time.',
                  style: TextStyle(color: isDark ? Colors.white70 : Colors.blue.shade700),
                ),
              ),
            ],
          ),
        ),
        
        // Selection controls
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Text(
                '${_selectedFolderIds.length} of ${_folders.length} selected',
                style: TextStyle(fontWeight: FontWeight.bold, color: isDark ? Colors.white : null),
              ),
              const Spacer(),
              TextButton(
                onPressed: _selectAll,
                child: const Text('Select All'),
              ),
              TextButton(
                onPressed: _clearAll,
                child: const Text('Clear All'),
              ),
            ],
          ),
        ),
        
        const Divider(height: 1),
        
        // Folder list
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _folders.length,
            itemBuilder: (context, index) {
              final folder = _folders[index];
              final isSelected = _selectedFolderIds.contains(folder.id);
              
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: isDark 
                    ? (isSelected ? Colors.blue.shade900.withValues(alpha: 0.3) : Theme.of(context).cardColor)
                    : (isSelected ? Colors.blue.shade50.withValues(alpha: 0.8) : Colors.white),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isSelected ? Colors.blue.shade200 : (isDark ? Colors.grey.withValues(alpha: 0.1) : Colors.grey.shade100),
                    width: 1.5,
                  ),
                  boxShadow: isDark ? [] : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: CheckboxListTile(
                  value: isSelected,
                  onChanged: (bool? value) {
                    if (value != null) {
                      _toggleFolder(folder.id);
                    }
                  },
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  title: Text(
                    folder.name,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: isSelected ? (isDark ? Colors.blue.shade100 : Colors.blue.shade900) : (isDark ? Colors.white : Colors.blueGrey.shade900),
                    ),
                  ),
                  subtitle: Text(
                    '${folder.photoCount} photos',
                    style: TextStyle(
                      color: isSelected ? (isDark ? Colors.blue.shade200 : Colors.blue.shade700) : (isDark ? Colors.white70 : Colors.grey.shade600),
                      fontWeight: isSelected ? FontWeight.w500 : FontWeight.normal,
                    ),
                  ),
                  secondary: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isSelected 
                        ? (isDark ? Colors.blue.shade700 : Colors.blue.shade600) 
                        : (isDark ? Colors.blue.shade900.withValues(alpha: 0.2) : Colors.blue.shade50),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      _getFolderIcon(folder.name),
                      color: isSelected ? Colors.white : (isDark ? Colors.blue.shade200 : Colors.blue.shade700),
                      size: 20,
                    ),
                  ),
                  activeColor: Colors.blue.shade600,
                  checkColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildBottomBar() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F1117) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.1),
              blurRadius: 20,
              offset: const Offset(0, -10),
            ),
          ],
        ),
      child: SafeArea(
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              colors: _selectedFolderIds.isEmpty
                  ? [Colors.grey.shade400, Colors.grey.shade500]
                  : [Colors.blue.shade600, Colors.purple.shade600],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: _selectedFolderIds.isNotEmpty ? [
              BoxShadow(
                color: Colors.blue.withValues(alpha: 0.3),
                blurRadius: 15,
                offset: const Offset(0, 8),
              ),
            ] : [],
          ),
          child: ElevatedButton.icon(
            onPressed: _selectedFolderIds.isEmpty ? null : _mapSelectedFolders,
            icon: const Icon(Icons.check_circle_rounded, size: 20),
            label: Text(
              _selectedFolderIds.isEmpty
                  ? 'Select folders to map'
                  : 'Map ${_selectedFolderIds.length} Selective Folder${_selectedFolderIds.length == 1 ? '' : 's'}',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                letterSpacing: 0.5,
              ),
            ),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              backgroundColor: Colors.transparent,
              foregroundColor: Colors.white,
              shadowColor: Colors.transparent,
              disabledForegroundColor: Colors.white70,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
        ),
      ),
    );
  }

  IconData _getFolderIcon(String folderName) {
    final name = folderName.toLowerCase();
    
    if (name.contains('camera')) return Icons.camera_alt;
    if (name.contains('whatsapp')) return Icons.chat;
    if (name.contains('screenshot')) return Icons.screenshot;
    if (name.contains('download')) return Icons.download;
    if (name.contains('instagram')) return Icons.photo_camera;
    if (name.contains('facebook')) return Icons.facebook;
    if (name.contains('telegram')) return Icons.telegram;
    
    return Icons.folder;
  }
}
