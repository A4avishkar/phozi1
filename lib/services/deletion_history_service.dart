import 'dart:async';
import 'dart:io';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'index_service.dart';
import 'hash_util.dart';

class DeletionHistoryService {
  static final DeletionHistoryService _instance = DeletionHistoryService._internal();
  factory DeletionHistoryService() => _instance;
  DeletionHistoryService._internal();

  Database? _db;

  Future<void> init() async {
    if (_db != null) return;
    // Reuse same database as index
    final dbPath = await getDatabasesPath();
    final filePath = p.join(dbPath, 'phozi_cloud_index.db');
    _db = await openDatabase(
      filePath,
      version: 1,
      onCreate: (db, version) async {
        // Note: index_service already creates its table in onCreate; tables below may be created later via onOpen
      },
      onOpen: (db) async {
        await db.execute('''
          CREATE TABLE IF NOT EXISTS deletion_folders (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            folder_label TEXT NOT NULL,
            root_path TEXT NOT NULL,
            deleted_at_ms INTEGER NOT NULL,
            total_count INTEGER NOT NULL,
            backed_up_count INTEGER NOT NULL
          );
        ''');
        await db.execute('''
          CREATE TABLE IF NOT EXISTS deletion_items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            folder_id INTEGER NOT NULL,
            file_name TEXT NOT NULL,
            size_bytes INTEGER NOT NULL,
            was_backed_up INTEGER NOT NULL,
            provider TEXT,
            account_id TEXT,
            cloud_item_id TEXT,
            path_relative TEXT,
            FOREIGN KEY(folder_id) REFERENCES deletion_folders(id) ON DELETE CASCADE
          );
        ''');
        await db.execute('CREATE INDEX IF NOT EXISTS idx_del_items_folder ON deletion_items(folder_id);');
      },
    );
  }

  Future<int> logFolderDeletion({
    required String folderLabel,
    required String rootPath,
    required int deletedAtMs,
    required List<_DeletionItem> items,
  }) async {
    final db = _db!;
    final backed = items.where((e) => e.wasBackedUp).length;
    final folderId = await db.insert('deletion_folders', {
      'folder_label': folderLabel,
      'root_path': rootPath,
      'deleted_at_ms': deletedAtMs,
      'total_count': items.length,
      'backed_up_count': backed,
    });

    final batch = db.batch();
    for (final it in items) {
      batch.insert('deletion_items', {
        'folder_id': folderId,
        'file_name': it.fileName,
        'size_bytes': it.sizeBytes,
        'was_backed_up': it.wasBackedUp ? 1 : 0,
        'provider': it.provider,
        'account_id': it.accountId,
        'cloud_item_id': it.cloudItemId,
        'path_relative': it.pathRelative,
      });
    }
    await batch.commit(noResult: true);
    return folderId;
  }

  Future<List<Map<String, Object?>>> listDeletions() async {
    final db = _db!;
    return db.query('deletion_folders', orderBy: 'deleted_at_ms DESC');
  }

  Future<List<Map<String, Object?>>> listDeletionItems(int folderId) async {
    final db = _db!;
    return db.query('deletion_items', where: 'folder_id = ?', whereArgs: [folderId]);
  }

  // Helper to build deletion items with cloud lookup via index service
  Future<List<_DeletionItem>> buildItemsForFiles(List<File> files) async {
    await IndexService().init();
    final items = <_DeletionItem>[];
    for (final f in files) {
      try {
        final stat = await f.stat();
        final fast = await HashUtil.computeFastFingerprint(f);
        // Try to find any provider/account match
        final candidatesDrive = await IndexService().findByFastOrFull(accountId: '', provider: 'drive', fastFingerprint: fast);
        final candidatesPhotos = await IndexService().findByFastOrFull(accountId: '', provider: 'photos', fastFingerprint: fast);
        final candidate = [...candidatesDrive, ...candidatesPhotos].isNotEmpty
            ? [...candidatesDrive, ...candidatesPhotos].first
            : null;
        items.add(_DeletionItem(
          fileName: p.basename(f.path),
          sizeBytes: stat.size,
          wasBackedUp: candidate != null,
          provider: candidate?.provider,
          accountId: candidate?.accountId,
          cloudItemId: candidate?.cloudItemId,
          pathRelative: candidate?.pathRelative ?? p.basename(f.path),
        ));
      } catch (_) {}
    }
    return items;
  }
}

class _DeletionItem {
  final String fileName;
  final int sizeBytes;
  final bool wasBackedUp;
  final String? provider;
  final String? accountId;
  final String? cloudItemId;
  final String? pathRelative;

  _DeletionItem({
    required this.fileName,
    required this.sizeBytes,
    required this.wasBackedUp,
    this.provider,
    this.accountId,
    this.cloudItemId,
    this.pathRelative,
  });
}
