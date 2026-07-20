import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class CloudIndexEntry {
  final String fileFingerprint; // full SHA-256
  final String? fastFingerprint; // optional cached fast fp
  final String? md5Checksum; // optional MD5 for Drive compatibility
  final int sizeBytes;
  final int lastModifiedMs;
  final String mediaType; // photo|video|doc|other
  final String pathRelative;
  final String provider; // photos|drive
  final String accountId; // email or subject
  final String? cloudItemId; // mediaItemId or fileId
  final int firstBackedUpAtMs;
  final int lastConfirmedAtMs;
  final String confidence; // strong|weak

  CloudIndexEntry({
    required this.fileFingerprint,
    this.fastFingerprint,
    this.md5Checksum,
    required this.sizeBytes,
    required this.lastModifiedMs,
    required this.mediaType,
    required this.pathRelative,
    required this.provider,
    required this.accountId,
    this.cloudItemId,
    required this.firstBackedUpAtMs,
    required this.lastConfirmedAtMs,
    required this.confidence,
  });

  Map<String, Object?> toMap() => {
        'file_fingerprint': fileFingerprint,
        'fast_fingerprint': fastFingerprint,
        'md5_checksum': md5Checksum,
        'size_bytes': sizeBytes,
        'last_modified_ms': lastModifiedMs,
        'media_type': mediaType,
        'path_relative': pathRelative,
        'provider': provider,
        'account_id': accountId,
        'cloud_item_id': cloudItemId,
        'first_backed_up_at_ms': firstBackedUpAtMs,
        'last_confirmed_at_ms': lastConfirmedAtMs,
        'confidence': confidence,
      };

  static CloudIndexEntry fromMap(Map<String, Object?> map) => CloudIndexEntry(
        fileFingerprint: map['file_fingerprint'] as String,
        fastFingerprint: map['fast_fingerprint'] as String?,
        md5Checksum: map['md5_checksum'] as String?,
        sizeBytes: map['size_bytes'] as int,
        lastModifiedMs: map['last_modified_ms'] as int,
        mediaType: map['media_type'] as String,
        pathRelative: map['path_relative'] as String,
        provider: map['provider'] as String,
        accountId: map['account_id'] as String,
        cloudItemId: map['cloud_item_id'] as String?,
        firstBackedUpAtMs: map['first_backed_up_at_ms'] as int,
        lastConfirmedAtMs: map['last_confirmed_at_ms'] as int,
        confidence: map['confidence'] as String,
      );
}

class IndexService {
  static final IndexService _instance = IndexService._internal();
  factory IndexService() => _instance;
  IndexService._internal();

  Database? _db;

  Future<void> init() async {
    if (_db != null) return;
    final dbPath = await getDatabasesPath();
    final filePath = p.join(dbPath, 'phozi_cloud_index.db');
    _db = await openDatabase(
      filePath,
      version: 3, // Incremented version to 3
      onCreate: (db, version) async {
        await _ensureSchema(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE cloud_index ADD COLUMN md5_checksum TEXT');
        }
        if (oldVersion < 3) {
          await _createTaskQueueTable(db);
        }
      },
      onOpen: (db) async {
        await _ensureSchema(db);
      },
    );
  }

  Future<void> _createTaskQueueTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS background_task_queue (
        id TEXT PRIMARY KEY,
        type TEXT NOT NULL, -- upload|delete
        local_path TEXT NOT NULL,
        account_id TEXT NOT NULL,
        provider TEXT NOT NULL, -- photos|drive
        status TEXT NOT NULL, -- pending|processing|failed|completed
        retry_count INTEGER DEFAULT 0,
        last_error TEXT,
        created_at_ms INTEGER NOT NULL,
        metadata TEXT -- JSON encoded extra data
      )
    ''');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_task_queue_status ON background_task_queue(status)');
  }

  Future<void> _ensureSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS cloud_index (
        file_fingerprint TEXT NOT NULL,
        fast_fingerprint TEXT,
        md5_checksum TEXT,
        size_bytes INTEGER NOT NULL,
        last_modified_ms INTEGER NOT NULL,
        media_type TEXT NOT NULL,
        path_relative TEXT NOT NULL,
        provider TEXT NOT NULL,
        account_id TEXT NOT NULL,
        cloud_item_id TEXT,
        first_backed_up_at_ms INTEGER NOT NULL,
        last_confirmed_at_ms INTEGER NOT NULL,
        confidence TEXT NOT NULL,
        PRIMARY KEY (file_fingerprint, account_id, provider)
      );
    ''');

    await db.execute('CREATE INDEX IF NOT EXISTS idx_cloud_index_fast ON cloud_index(fast_fingerprint);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_cloud_index_path ON cloud_index(path_relative);');
    
    await _createTaskQueueTable(db);
  }

  // --- Task Queue Methods ---

  Future<void> addTask(String type, String localPath, String accountId, String provider, {String? metadata}) async {
    final db = _db!;
    final id = '${DateTime.now().millisecondsSinceEpoch}_${localPath.hashCode}';
    await db.insert('background_task_queue', {
      'id': id,
      'type': type,
      'local_path': localPath,
      'account_id': accountId,
      'provider': provider,
      'status': 'pending',
      'retry_count': 0,
      'created_at_ms': DateTime.now().millisecondsSinceEpoch,
      'metadata': metadata,
    });
  }

  Future<List<Map<String, Object?>>> getPendingTasks({int limit = 50}) async {
    final db = _db!;
    return await db.query(
      'background_task_queue',
      where: 'status = ? OR status = ?',
      whereArgs: ['pending', 'failed'],
      orderBy: 'created_at_ms ASC',
      limit: limit,
    );
  }

  Future<void> updateTaskStatus(String id, String status, {String? error, bool incrementRetry = false}) async {
    final db = _db!;
    final Map<String, dynamic> data = {'status': status};
    if (error != null) data['last_error'] = error;
    if (incrementRetry) {
      await db.execute('UPDATE background_task_queue SET retry_count = retry_count + 1 WHERE id = ?', [id]);
    }
    await db.update('background_task_queue', data, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteTask(String id) async {
    final db = _db!;
    await db.delete('background_task_queue', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> clearCompletedTasks() async {
    final db = _db!;
    await db.delete('background_task_queue', where: 'status = ?', whereArgs: ['completed']);
  }

  Future<void> upsert(CloudIndexEntry entry) async {
    final db = _db!;
    await db.insert(
      'cloud_index',
      entry.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<CloudIndexEntry>> findByFastOrFull({required String accountId, required String provider, String? fastFingerprint, String? fullFingerprint}) async {
    final db = _db!;
    List<Map<String, Object?>> rows;
    if (fullFingerprint != null) {
      rows = await db.query(
        'cloud_index',
        where: 'file_fingerprint = ? AND account_id = ? AND provider = ?',
        whereArgs: [fullFingerprint, accountId, provider],
      );
    } else if (fastFingerprint != null) {
      rows = await db.query(
        'cloud_index',
        where: 'fast_fingerprint = ? AND account_id = ? AND provider = ?',
        whereArgs: [fastFingerprint, accountId, provider],
      );
    } else {
      return [];
    }
    return rows.map(CloudIndexEntry.fromMap).toList();
  }

  Future<bool> isFileBackedUpAcrossAnyAccount({
    required String fullFingerprint,
    String? md5Checksum,
    required List<String> providers,
    required List<String> accountIds,
  }) async {
    final db = _db!;
    if (db == null) return false;

    // 1. Check our own recorded uploads
    String where = '(file_fingerprint = ?';
    List<dynamic> args = [fullFingerprint];
    if (md5Checksum != null && md5Checksum.isNotEmpty) {
      where += ' OR md5_checksum = ?';
      args.add(md5Checksum);
    }
    where += ') AND provider IN (${List.filled(providers.length, '?').join(',')}) AND account_id IN (${List.filled(accountIds.length, '?').join(',')})';
    
    final fullArgs = [...args, ...providers, ...accountIds];

    final rows = await db.query(
      'cloud_index',
      where: where,
      whereArgs: fullArgs,
      limit: 1,
    );
    if (rows.isNotEmpty) return true;

    // 2. Check mapped cloud data (from periodic background sync)
    // We assume the schema in account_data_mapping matches or has these columns
    try {
      final mappingRows = await db.query(
        'account_data_mapping',
        where: where,
        whereArgs: fullArgs,
        limit: 1,
      );
      return mappingRows.isNotEmpty;
    } catch (e) {
      debugPrint('[INDEX] Mapping check skip: $e');
      return false;
    }
  }

  Future<int> deleteByFingerprint(String fullFingerprint) async {
    final db = _db!;
    return db.delete('cloud_index', where: 'file_fingerprint = ?', whereArgs: [fullFingerprint]);
  }

  Future<List<Map<String, Object?>>> getDuplicateGroups({int minTotal = 2}) async {
    final db = _db!;
    final rows = await db.rawQuery('''
      SELECT file_fingerprint,
             COUNT(*) as total_count,
             SUM(CASE WHEN provider = 'drive' THEN 1 ELSE 0 END) as drive_count,
             SUM(CASE WHEN provider = 'photos' THEN 1 ELSE 0 END) as photos_count,
             COUNT(DISTINCT account_id) as accounts_count
      FROM cloud_index
      GROUP BY file_fingerprint
      HAVING total_count >= ?
      ORDER BY total_count DESC
    ''', [minTotal]);
    return rows;
  }

  Future<List<CloudIndexEntry>> getEntriesByFingerprint(String fileFingerprint) async {
    final db = _db!;
    final rows = await db.query(
      'cloud_index',
      where: 'file_fingerprint = ?',
      whereArgs: [fileFingerprint],
    );
    return rows.map(CloudIndexEntry.fromMap).toList();
  }
}
