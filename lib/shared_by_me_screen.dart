import 'package:flutter/material.dart';
import 'models/drive_file.dart';
import 'models/google_account.dart';
import 'services/google_oauth2_account_manager.dart';
import 'services/google_api_service.dart';
import 'services/google_drive_service.dart';
import 'drive_screen.dart' show DriveFile; // Reuse DriveFile model and preview helpers
import 'widgets/clean_avatar_widget.dart';
import 'utils/network_util.dart';
import 'dart:io';
import 'package:open_filex/open_filex.dart';

class SharedByMeScreen extends StatefulWidget {
  const SharedByMeScreen({super.key});

  @override
  State<SharedByMeScreen> createState() => _SharedByMeScreenState();
}

class _SharedByMeScreenState extends State<SharedByMeScreen> {
  final List<DriveFile> _allFiles = [];
  List<DriveFile> _sharedFiles = [];
  List<GoogleAccount> _accounts = [];
  bool _loading = true;
  String _searchQuery = '';
  final Set<String> _selectedAccountEmails = <String>{};
  bool _isGridView = true;
  bool _showSearchBar = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; });
    await GoogleOAuth2AccountManager().loadAccounts();
    _accounts = GoogleOAuth2AccountManager().accounts;
    final List<DriveFile> files = [];
    for (final account in _accounts) {
      try {
        final driveItems = await GoogleDriveService().getDriveFiles(account);
        for (final item in driveItems) {
          files.add(DriveFile.fromJson(item, account.email));
        }
      } catch (_) {}
    }
    _allFiles.clear();
    _allFiles.addAll(files);
    _applyFilter();
    setState(() { _loading = false; });
  }

  void _applyFilter() {
    final query = _searchQuery.toLowerCase();
    List<DriveFile> filtered = _allFiles.where((f) => f.isSharedByMe).toList();
    if (_selectedAccountEmails.isNotEmpty) {
      filtered = filtered.where((f) => _selectedAccountEmails.contains(f.accountEmail)).toList();
    }
    if (query.isNotEmpty) {
      filtered = filtered.where((f) => f.name.toLowerCase().contains(query)).toList();
    }
    filtered.sort((a, b) {
      final aDate = a.modifiedTime ?? a.createdTime ?? DateTime(1900);
      final bDate = b.modifiedTime ?? b.createdTime ?? DateTime(1900);
      return -aDate.compareTo(bDate);
    });
    setState(() { _sharedFiles = filtered; });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: _showSearchBar
            ? TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Search shared files...',
                  border: InputBorder.none,
                ),
                onChanged: (v) {
                  _searchQuery = v;
                  _applyFilter();
                },
              )
            : const Text('Shared by Me'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
          // Sort menu
          PopupMenuButton<String>(
            tooltip: 'Sort',
            onSelected: (value) {
              switch (value) {
                case 'date_asc':
                  _sharedFiles.sort((a, b) {
                    final aDate = a.modifiedTime ?? a.createdTime ?? DateTime(1900);
                    final bDate = b.modifiedTime ?? b.createdTime ?? DateTime(1900);
                    int c = aDate.compareTo(bDate);
                    if (c == 0) c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
                    return c;
                  });
                  break;
                case 'date_desc':
                  _sharedFiles.sort((a, b) {
                    final aDate = a.modifiedTime ?? a.createdTime ?? DateTime(1900);
                    final bDate = b.modifiedTime ?? b.createdTime ?? DateTime(1900);
                    int c = bDate.compareTo(aDate);
                    if (c == 0) c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
                    return c;
                  });
                  break;
                case 'name_asc':
                  _sharedFiles.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
                  break;
                case 'name_desc':
                  _sharedFiles.sort((a, b) => b.name.toLowerCase().compareTo(a.name.toLowerCase()));
                  break;
                case 'size_asc':
                  _sharedFiles.sort((a, b) {
                    int c = (a.size ?? 0).compareTo(b.size ?? 0);
                    if (c == 0) c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
                    return c;
                  });
                  break;
                case 'size_desc':
                  _sharedFiles.sort((a, b) {
                    int c = (b.size ?? 0).compareTo(a.size ?? 0);
                    if (c == 0) c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
                    return c;
                  });
                  break;
              }
              setState(() {});
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'date_desc', child: Text('Date (Newest First)')),
              PopupMenuItem(value: 'date_asc', child: Text('Date (Oldest First)')),
              PopupMenuDivider(),
              PopupMenuItem(value: 'name_asc', child: Text('Name (A–Z)')),
              PopupMenuItem(value: 'name_desc', child: Text('Name (Z–A)')),
              PopupMenuDivider(),
              PopupMenuItem(value: 'size_desc', child: Text('Size (Largest First)')),
              PopupMenuItem(value: 'size_asc', child: Text('Size (Smallest First)')),
            ],
            icon: const Icon(Icons.sort),
          ),
          IconButton(
            tooltip: _isGridView ? 'List view' : 'Grid view',
            icon: Icon(_isGridView ? Icons.view_list : Icons.grid_view),
            onPressed: () => setState(() => _isGridView = !_isGridView),
          ),
          if (!_showSearchBar)
            IconButton(
              tooltip: 'Search',
              icon: const Icon(Icons.search),
              onPressed: () => setState(() => _showSearchBar = true),
            )
          else
            IconButton(
              tooltip: 'Close search',
              icon: const Icon(Icons.close),
              onPressed: () => setState(() {
                _showSearchBar = false;
                _searchQuery = '';
                _applyFilter();
              }),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_accounts.isNotEmpty)
            Container(
              height: 106,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
                border: Border(
                  bottom: BorderSide(color: Colors.grey.shade200, width: 0.5),
                ),
              ),
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: _accounts.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    final bool isSelected = _selectedAccountEmails.isEmpty;
                    return Container(
                      width: 77,
                      margin: const EdgeInsets.only(right: 12),
                      child: GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedAccountEmails.clear();
                            _applyFilter();
                          });
                        },
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Stack(
                              children: [
                                SizedBox(
                                  width: 52,
                                  height: 52,
                                  child: CleanAvatar(
                                    radius: 26,
                                    backgroundColor: Colors.grey.shade100,
                                    showBorder: true,
                                    borderColor: isSelected ? Theme.of(context).primaryColor : Colors.grey.shade300,
                                    borderWidth: isSelected ? 2 : 1,
                                    fallbackIcon: Icon(
                                      Icons.people,
                                      size: 20,
                                      color: isSelected ? Theme.of(context).primaryColor : Colors.grey.shade600,
                                    ),
                                  ),
                                ),
                                if (isSelected)
                                  Positioned(
                                    bottom: 0,
                                    right: 0,
                                    child: Container(
                                      padding: const EdgeInsets.all(2),
                                      decoration: BoxDecoration(
                                        color: Theme.of(context).primaryColor,
                                        shape: BoxShape.circle,
                                        border: Border.all(color: Colors.white, width: 1),
                                      ),
                                      child: const Icon(Icons.check, color: Colors.white, size: 10),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'All',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: isSelected ? Theme.of(context).primaryColor : Colors.grey.shade700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    );
                  } else {
                    final account = _accounts[index - 1];
                    final isSelected = _selectedAccountEmails.contains(account.email);
                    return Container(
                      width: 77,
                      margin: EdgeInsets.only(right: index == _accounts.length ? 0 : 12),
                      child: GestureDetector(
                        onTap: () {
                          setState(() {
                            if (isSelected) {
                              _selectedAccountEmails.remove(account.email);
                            } else {
                              _selectedAccountEmails.add(account.email);
                            }
                            _applyFilter();
                          });
                        },
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Stack(
                              children: [
                                SizedBox(
                                  width: 52,
                                  height: 52,
                                  child: CleanAvatar(
                                    account: account,
                                    radius: 26,
                                    backgroundColor: Colors.grey.shade100,
                                    textColor: isSelected ? Theme.of(context).primaryColor : Colors.blueGrey,
                                    showBorder: true,
                                    borderColor: isSelected ? Theme.of(context).primaryColor : Colors.grey.shade300,
                                    borderWidth: isSelected ? 2 : 1,
                                  ),
                                ),
                                if (isSelected)
                                  Positioned(
                                    bottom: 0,
                                    right: 0,
                                    child: Container(
                                      padding: const EdgeInsets.all(2),
                                      decoration: BoxDecoration(
                                        color: Theme.of(context).primaryColor,
                                        shape: BoxShape.circle,
                                        border: Border.all(color: Colors.white, width: 1),
                                      ),
                                      child: const Icon(Icons.check, color: Colors.white, size: 10),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              account.displayName.isNotEmpty ? account.displayName : account.email.split('@')[0],
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: isSelected ? Theme.of(context).primaryColor : Colors.grey.shade700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                },
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: const SizedBox.shrink(),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _sharedFiles.isEmpty
                    ? const Center(child: Text('No files shared by you.'))
                    : _isGridView
                        ? GridView.builder(
                            padding: const EdgeInsets.all(16),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              mainAxisSpacing: 16,
                              crossAxisSpacing: 16,
                              childAspectRatio: 0.85,
                            ),
                            itemCount: _sharedFiles.length,
                            itemBuilder: (context, index) {
                              final item = _sharedFiles[index];
                              return _buildGridItem(context, item);
                            },
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(12),
                            itemCount: _sharedFiles.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final item = _sharedFiles[index];
                              return _buildListItem(context, item);
                            },
                          ),
          ),
        ],
      ),
    );
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  Widget _buildGridItem(BuildContext context, DriveFile item) {
    final isFolder = item.isFolderLike;
    return InkWell(
      onTap: () => _showAccessAndActions(context, item),
      child: Card(
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isFolder ? Icons.folder_shared : Icons.share,
                    color: isFolder ? Colors.amber : Colors.green,
                    size: 24,
                  ),
                  const Spacer(),
                  const Icon(Icons.people, size: 16, color: Colors.green),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, height: 1.2),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isFolder ? 'Folder' : item.mimeType,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: Colors.grey[600], fontSize: 10),
                    ),
                    const Spacer(),
                    if (!isFolder)
                      Text(
                        _formatFileSize(item.size ?? 0),
                        style: TextStyle(color: Colors.grey[700], fontSize: 10, fontWeight: FontWeight.w500),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildListItem(BuildContext context, DriveFile item) {
    final isFolder = item.isFolderLike;
    return ListTile(
      onTap: () => _showAccessAndActions(context, item),
      leading: Icon(isFolder ? Icons.folder_shared : Icons.insert_drive_file, color: isFolder ? Colors.amber : Colors.blue),
      title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(isFolder ? 'Folder' : item.mimeType, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.more_horiz),
    );
  }

  Future<void> _showAccessAndActions(BuildContext context, DriveFile file) async {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return _AccessBottomSheet(
          file: file,
          onOpenWith: () async {
            Navigator.pop(ctx);
            await _openWithExternalApp(file);
          },
        );
      },
    );
  }

  Future<void> _openWithExternalApp(DriveFile file) async {
    try {
      if (file.webContentLink == null || file.webContentLink!.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No downloadable link for this file')),
        );
        return;
      }
      final bytes = await NetworkUtil.fetchUrlBytes(file.webContentLink!);
      if (bytes == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to download file')),
        );
        return;
      }
      final dir = await Directory.systemTemp.createTemp('shared_open_');
      final safeName = file.name.replaceAll('/', '_');
      final path = '${dir.path}/$safeName';
      final out = File(path);
      await out.writeAsBytes(bytes);
      await OpenFilex.open(out.path);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Open failed: $e')),
      );
    }
  }
}

class _AccessBottomSheet extends StatefulWidget {
  final DriveFile file;
  final Future<void> Function() onOpenWith;
  const _AccessBottomSheet({required this.file, required this.onOpenWith});
  @override
  State<_AccessBottomSheet> createState() => _AccessBottomSheetState();
}

class _AccessBottomSheetState extends State<_AccessBottomSheet> {
  bool _loading = true;
  List<Map<String, dynamic>> _activities = const [];

  @override
  void initState() {
    super.initState();
    _loadActivities();
  }

  Future<void> _loadActivities() async {
    setState(() { _loading = true; });
    try {
      final account = GoogleOAuth2AccountManager().accounts.firstWhere(
        (a) => a.email == widget.file.accountEmail,
        orElse: () => GoogleOAuth2AccountManager().accounts.first,
      );
      final items = await GoogleDriveService().getDriveFileActivity(account, widget.file.id, pageSize: 20);
      setState(() { _activities = items; _loading = false; });
    } catch (e) {
      setState(() { _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sharedWith = widget.file.sharedWithEmails ?? const <String>[];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text(widget.file.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(widget.file.mimeType, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: const Text('People with access', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
            if (sharedWith.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Text('Only you (no external shares found).'),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: sharedWith.map((e) => Chip(label: Text(e))).toList(),
                ),
              ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 6, 16, 0),
              child: Text('Access history', style: TextStyle(fontWeight: FontWeight.w600)),
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(children: [SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)), SizedBox(width: 8), Text('Loading...')]),
              )
            else if (_activities.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text('No recent activity available'),
              )
            else
              SizedBox(
                height: 180,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  itemCount: _activities.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final a = _activities[index];
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.history),
                      title: Text('${a['actor']} • ${a['action']}'),
                      subtitle: a['time'] != null ? Text(a['time']) : null,
                    );
                  },
                ),
              ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: const Text('Open with device app'),
              onTap: widget.onOpenWith,
            ),
          ],
        ),
      ),
    );
  }
}


