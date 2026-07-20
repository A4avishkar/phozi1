import 'package:flutter/foundation.dart';
import 'dart:async';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;

/// Service to manage the Smart Clean queue for background file deletion operations
/// Provides persistent storage so operations can continue after app closure or device reboot
class SmartCleanQueueService {
  static final SmartCleanQueueService _instance = SmartCleanQueueService._internal();
  factory SmartCleanQueueService() => _instance;
  SmartCleanQueueService._internal();

  Database? _db;

  /// Initialize the queue database
  Future<void> init() async {
    if (_db != null) return;

    final dbPath = await getDatabasesPath();
    final filePath = p.join(dbPath, 'smart_clean_queue.db');

    _db = await openDatabase(
      filePath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE smart_clean_queue (
            id TEXT PRIMARY KEY,
            file_path TEXT NOT NULL,
            file_fingerprint TEXT,
            status TEXT NOT NULL,
            progress INTEGER DEFAULT 0,
            created_at INTEGER NOT NULL,
            error TEXT
          )
        ''');

        // Create index for efficient status queries
        await db.execute('CREATE INDEX idx_queue_status ON smart_clean_queue(status)');
      },
    );

    debugPrint('[SMART_CLEAN_QUEUE] Database initialized');
  }

  /// Add files to the deletion queue
  Future<void> addToQueue(List<String> filePaths) async {
    await init();
    final db = _db!;
    final now = DateTime.now().millisecondsSinceEpoch;

    final batch = db.batch();
    for (final filePath in filePaths) {
      final id = '${DateTime.now().millisecondsSinceEpoch}_${filePath.hashCode}';
      batch.insert(
        'smart_clean_queue',
        {
          'id': id,
          'file_path': filePath,
          'file_fingerprint': null,
          'status': 'pending',
          'progress': 0,
          'created_at': now,
          'error': null,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await batch.commit(noResult: true);
    debugPrint('[SMART_CLEAN_QUEUE] Added ${filePaths.length} items to queue');
  }

  /// Get all pending queue items
  Future<List<SmartCleanQueueItem>> getQueue() async {
    await init();
    final db = _db!;

    final results = await db.query(
      'smart_clean_queue',
      where: 'status != ?',
      whereArgs: ['completed'],
      orderBy: 'created_at ASC',
    );

    return results.map((row) => SmartCleanQueueItem.fromMap(row)).toList();
  }

  /// Get queue items by status
  Future<List<SmartCleanQueueItem>> getQueueByStatus(String status) async {
    await init();
    final db = _db!;

    final results = await db.query(
      'smart_clean_queue',
      where: 'status = ?',
      whereArgs: [status],
      orderBy: 'created_at ASC',
    );

    return results.map((row) => SmartCleanQueueItem.fromMap(row)).toList();
  }

  /// Update the status of a queue item
  Future<void> updateStatus(String itemId, String status, {String? error}) async {
    await init();
    final db = _db!;

    await db.update(
      'smart_clean_queue',
      {
        'status': status,
        'error': error,
      },
      where: 'id = ?',
      whereArgs: [itemId],
    );

    debugPrint('[SMART_CLEAN_QUEUE] Updated item $itemId to status: $status');
  }

  /// Update the fingerprint of a queue item
  Future<void> updateFingerprint(String itemId, String fingerprint) async {
    await init();
    final db = _db!;

    await db.update(
      'smart_clean_queue',
      {'file_fingerprint': fingerprint},
      where: 'id = ?',
      whereArgs: [itemId],
    );
  }

  /// Update the progress of a queue item
  Future<void> updateProgress(String itemId, int progress) async {
    await init();
    final db = _db!;

    await db.update(
      'smart_clean_queue',
      {'progress': progress},
      where: 'id = ?',
      whereArgs: [itemId],
    );
  }

  /// Mark a queue item as completed
  Future<void> markCompleted(String itemId) async {
    await updateStatus(itemId, 'completed');
  }

  /// Mark a queue item as failed
  Future<void> markFailed(String itemId, String error) async {
    await updateStatus(itemId, 'failed', error: error);
  }

  /// Clear all completed items from the queue
  Future<void> clearCompleted() async {
    await init();
    final db = _db!;

    final deletedCount = await db.delete(
      'smart_clean_queue',
      where: 'status = ?',
      whereArgs: ['completed'],
    );

    debugPrint('[SMART_CLEAN_QUEUE] Cleared $deletedCount completed items');
  }

  /// Get total count of items in queue
  Future<int> getQueueCount() async {
    await init();
    final db = _db!;

    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM smart_clean_queue WHERE status != ?',
      ['completed'],
    );

    return result.first['count'] as int;
  }

  /// Get statistics about the queue
  Future<QueueStats> getStats() async {
    await init();
    final db = _db!;

    final result = await db.rawQuery('''
      SELECT 
        status,
        COUNT(*) as count
      FROM smart_clean_queue
      GROUP BY status
    ''');

    int pending = 0;
    int uploading = 0;
    int deleting = 0;
    int completed = 0;
    int failed = 0;

    for (final row in result) {
      final status = row['status'] as String;
      final count = row['count'] as int;

      switch (status) {
        case 'pending':
          pending = count;
          break;
        case 'uploading':
          uploading = count;
          break;
        case 'deleting':
          deleting = count;
          break;
        case 'completed':
          completed = count;
          break;
        case 'failed':
          failed = count;
          break;
      }
    }

    return QueueStats(
      pending: pending,
      uploading: uploading,
      deleting: deleting,
      completed: completed,
      failed: failed,
    );
  }

  /// Delete a specific queue item
  Future<void> deleteItem(String itemId) async {
    await init();
    final db = _db!;

    await db.delete(
      'smart_clean_queue',
      where: 'id = ?',
      whereArgs: [itemId],
    );
  }

  /// Clear the entire queue (use with caution)
  Future<void> clearAll() async {
    await init();
    final db = _db!;

    await db.delete('smart_clean_queue');
    debugPrint('[SMART_CLEAN_QUEUE] Cleared entire queue');
  }
}

/// Data model for queue items
class SmartCleanQueueItem {
  final String id;
  final String filePath;
  final String? fileFingerprint;
  final String status;
  final int progress;
  final int createdAt;
  final String? error;

  SmartCleanQueueItem({
    required this.id,
    required this.filePath,
    this.fileFingerprint,
    required this.status,
    required this.progress,
    required this.createdAt,
    this.error,
  });

  factory SmartCleanQueueItem.fromMap(Map<String, dynamic> map) {
    return SmartCleanQueueItem(
      id: map['id'] as String,
      filePath: map['file_path'] as String,
      fileFingerprint: map['file_fingerprint'] as String?,
      status: map['status'] as String,
      progress: map['progress'] as int,
      createdAt: map['created_at'] as int,
      error: map['error'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'file_path': filePath,
      'file_fingerprint': fileFingerprint,
      'status': status,
      'progress': progress,
      'created_at': createdAt,
      'error': error,
    };
  }
}

/// Queue statistics
class QueueStats {
  final int pending;
  final int uploading;
  final int deleting;
  final int completed;
  final int failed;

  QueueStats({
    required this.pending,
    required this.uploading,
    required this.deleting,
    required this.completed,
    required this.failed,
  });

  int get total => pending + uploading + deleting + completed + failed;
  int get inProgress => uploading + deleting;
}
