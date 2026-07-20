import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:io';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'index_service.dart';
import 'hash_util.dart';
import 'google_oauth2_account_manager.dart';

/// Enhanced cloud data mapping service that provides efficient hash-based indexing
/// for all cloud data across multiple accounts with duplicate detection
class CloudDataMappingService {
  static final CloudDataMappingService _instance = CloudDataMappingService._internal();
  factory CloudDataMappingService() => _instance;
  CloudDataMappingService._internal();

  Database? _db;
  final IndexService _indexService = IndexService();
  
  /// Get database instance (for device mapping)
  Database? get database => _db;

  Future<void> init() async {
    if (_db != null) return;
    await _indexService.init();
    // Get database instance from IndexService
    final dbPath = await getDatabasesPath();
    final filePath = p.join(dbPath, 'phozi_cloud_index.db');
    _db = await openDatabase(filePath);
    await _ensureMappingSchema();
  }
  
  /// Check if a file fingerprint exists in cloud for a specific account (for Smart Clean)
  /// Returns true if the file is backed up in cloud, false otherwise
  Future<bool> checkCloudFingerprintExists({
    required String fingerprint,
    required String accountId,
  }) async {
    if (_db == null) {
      // Ensure database is initialized before querying
      await init();
    }
    final db = _db;
    if (db == null) return false;

    // Query for fingerprint in cloud accounts (excluding device)
    // Check both file_fingerprint and md5_checksum fields
    final result = await db.query(
      'account_data_mapping',
      where: '''
        (file_fingerprint = ? OR md5_checksum = ?) 
        AND account_id = ? 
        AND provider != ?
      ''',
      whereArgs: [fingerprint, fingerprint, accountId, 'device'],
      limit: 1,
    );
    
    final exists = result.isNotEmpty;
    if (exists) {
      debugPrint('[CLOUD_MAPPING] Fingerprint found in cloud for account: $accountId');
    } else {
      debugPrint('[CLOUD_MAPPING] Fingerprint NOT found in cloud for account: $accountId');
    }
    
    return exists;
  }

  Future<void> _ensureMappingSchema() async {
    final db = _db!;
    
    // Create account data mapping table for efficient account-specific queries
    await db.execute('''
      CREATE TABLE IF NOT EXISTS account_data_mapping (
        account_id TEXT NOT NULL,
        file_fingerprint TEXT NOT NULL,
        provider TEXT NOT NULL,
        cloud_item_id TEXT,
        path_relative TEXT NOT NULL,
        size_bytes INTEGER NOT NULL,
        media_type TEXT NOT NULL,
        last_modified_ms INTEGER NOT NULL,
        first_seen_at_ms INTEGER NOT NULL,
        last_verified_at_ms INTEGER NOT NULL,
        is_duplicate INTEGER NOT NULL DEFAULT 0,
        duplicate_group_id TEXT,
        PRIMARY KEY (account_id, provider, cloud_item_id, path_relative),
        FOREIGN KEY (file_fingerprint) REFERENCES cloud_index(file_fingerprint) ON DELETE CASCADE
      );
    ''');

    // Migration: Update Primary Key for same-account duplicate support
    // We check if the table has the old PK structure by checking if a unique index or PK exists on (account_id, file_fingerprint, provider)
    // Actually, it's easier to check if we can insert a duplicate fingerprint for the same account.
    // However, a more robust way is to check the table definition.
    
    // For simplicity in this environment, if we detect the old PK, we'll recreate the table.
    // We can check if file_fingerprint is part of the PK.
    final pkCheck = await db.rawQuery('PRAGMA table_info(account_data_mapping);');
    final fingerprintInPk = pkCheck.any((c) => (c['name'] as String?) == 'file_fingerprint' && (c['pk'] as int) > 0);
    
    if (fingerprintInPk) {
      debugPrint('[CLOUD_MAPPING] Migrating account_data_mapping table to new primary key...');
      await db.transaction((txn) async {
        // 1. Create temporary table
        await txn.execute('''
          CREATE TABLE account_data_mapping_new (
            account_id TEXT NOT NULL,
            file_fingerprint TEXT NOT NULL,
            provider TEXT NOT NULL,
            cloud_item_id TEXT,
            path_relative TEXT NOT NULL,
            size_bytes INTEGER NOT NULL,
            media_type TEXT NOT NULL,
            last_modified_ms INTEGER NOT NULL,
            first_seen_at_ms INTEGER NOT NULL,
            last_verified_at_ms INTEGER NOT NULL,
            is_duplicate INTEGER NOT NULL DEFAULT 0,
            duplicate_group_id TEXT,
            md5_checksum TEXT,
            PRIMARY KEY (account_id, provider, cloud_item_id, path_relative)
          );
        ''');
        
        // 2. Copy data (ignoring conflicts just in case)
        await txn.execute('''
          INSERT OR IGNORE INTO account_data_mapping_new 
          SELECT account_id, file_fingerprint, provider, cloud_item_id, path_relative, 
                 size_bytes, media_type, last_modified_ms, first_seen_at_ms, 
                 last_verified_at_ms, is_duplicate, duplicate_group_id, md5_checksum
          FROM account_data_mapping;
        ''');
        
        // 3. Drop old table
        await txn.execute('DROP TABLE account_data_mapping;');
        
        // 4. Rename new table
        await txn.execute('ALTER TABLE account_data_mapping_new RENAME TO account_data_mapping;');
      });
      debugPrint('[CLOUD_MAPPING] Migration completed successfully');
    }

    // Migration: Add md5_checksum column only if it doesn't already exist (for existing databases)
    final columns = await db.rawQuery('PRAGMA table_info(account_data_mapping);');
    final hasMd5 = columns.any((c) => (c['name'] as String?) == 'md5_checksum');
    if (!hasMd5) {
      await db.execute('ALTER TABLE account_data_mapping ADD COLUMN md5_checksum TEXT');
      debugPrint('[CLOUD_MAPPING] Added md5_checksum column to account_data_mapping');
    } else {
      debugPrint('[CLOUD_MAPPING] md5_checksum column already exists, skipping migration');
    }
    
    // Create duplicate groups table for efficient duplicate management
    await db.execute('''
      CREATE TABLE IF NOT EXISTS duplicate_groups (
        group_id TEXT PRIMARY KEY,
        file_fingerprint TEXT NOT NULL,
        total_count INTEGER NOT NULL,
        accounts_count INTEGER NOT NULL,
        providers_count INTEGER NOT NULL,
        total_size_bytes INTEGER NOT NULL,
        created_at_ms INTEGER NOT NULL,
        last_updated_ms INTEGER NOT NULL
      );
    ''');

    // Create device_tags table for tagging device files
    await db.execute('''
      CREATE TABLE IF NOT EXISTS device_tags (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        file_fingerprint TEXT NOT NULL,
        md5_checksum TEXT,
        tag_name TEXT NOT NULL,
        created_at_ms INTEGER NOT NULL,
        UNIQUE(file_fingerprint, tag_name),
        FOREIGN KEY (file_fingerprint) REFERENCES account_data_mapping(file_fingerprint) ON DELETE CASCADE
      );
    ''');

    // Create indexes for efficient queries
    await db.execute('CREATE INDEX IF NOT EXISTS idx_account_mapping_account ON account_data_mapping(account_id);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_account_mapping_fingerprint ON account_data_mapping(file_fingerprint);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_account_mapping_md5 ON account_data_mapping(md5_checksum);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_account_mapping_duplicate ON account_data_mapping(is_duplicate);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_duplicate_groups_fingerprint ON duplicate_groups(file_fingerprint);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_duplicate_groups_count ON duplicate_groups(total_count);');
    
    // Performance indexes for incremental sync
    await db.execute('CREATE INDEX IF NOT EXISTS idx_account_mapping_lookup ON account_data_mapping(account_id, cloud_item_id);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_account_mapping_verified ON account_data_mapping(account_id, last_verified_at_ms);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_account_mapping_fingerprint_account ON account_data_mapping(file_fingerprint, account_id);');
    
    // Indexes for device_tags
    await db.execute('CREATE INDEX IF NOT EXISTS idx_device_tags_fingerprint ON device_tags(file_fingerprint);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_device_tags_md5 ON device_tags(md5_checksum);');
  }

  /// Map all cloud data for a specific account with hash indexing
  /// Duplicates are detected but NOT automatically deleted
  Future<void> mapAccountData({
    required String accountId,
    required String provider,
    required List<Map<String, dynamic>> cloudItems,
  }) async {
    final db = _db!;
    final now = DateTime.now().millisecondsSinceEpoch;
    
    debugPrint('[CLOUD_MAPPING] Mapping ${cloudItems.length} items for account: $accountId, provider: $provider');

    // Track which fingerprints changed for incremental duplicate detection
    final changedFingerprints = <String>{};

    for (final item in cloudItems) {
      try {
        final fileFingerprint = item['file_fingerprint'] as String;
        final cloudItemId = item['cloud_item_id'] as String?;
        final pathRelative = item['path_relative'] as String;
        final sizeBytes = item['size_bytes'] as int;
        final mediaType = item['media_type'] as String;
        final lastModifiedMs = item['last_modified_ms'] as int;

        // Check if this specific item already exists for this account
        final existing = await db.query(
          'account_data_mapping',
          where: 'account_id = ? AND provider = ? AND cloud_item_id = ? AND path_relative = ?',
          whereArgs: [accountId, provider, cloudItemId, pathRelative],
          limit: 1,
        );

        // Track as changed if it's new or updated
        if (existing.isEmpty) {
          changedFingerprints.add(fileFingerprint);
        }

        // Insert or update account data mapping (no duplicate detection)
        await db.insert(
          'account_data_mapping',
          {
            'account_id': accountId,
            'file_fingerprint': fileFingerprint,
            'provider': provider,
            'cloud_item_id': cloudItemId,
            'path_relative': pathRelative,
            'size_bytes': sizeBytes,
            'media_type': mediaType,
            'last_modified_ms': lastModifiedMs,
            'first_seen_at_ms': existing.isNotEmpty ? existing.first['first_seen_at_ms'] : now,
            'last_verified_at_ms': now,
            'is_duplicate': 0,
            'duplicate_group_id': null,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      } catch (e) {
        debugPrint('[ERROR] Failed to map item for account $accountId: $e');
      }
    }

    // Update duplicate detection ONLY for changed fingerprints (incremental)
    await _updateDuplicateDetection(changedFingerprints: changedFingerprints);
    debugPrint('[CLOUD_MAPPING] Completed mapping for account: $accountId');
  }

  /// Delete a single mapping entry (e.g. after recheck confirms item is gone from cloud/device).
  Future<void> deleteAccountDataEntry({
    required String accountId,
    required String fileFingerprint,
    required String provider,
  }) async {
    final db = _db!;
    await db.delete(
      'account_data_mapping',
      where: 'account_id = ? AND file_fingerprint = ? AND provider = ?',
      whereArgs: [accountId, fileFingerprint, provider],
    );
  }

  /// Remove duplicate_groups that no longer have any entries in account_data_mapping.
  Future<void> cleanupOrphanedDuplicateGroups() async {
    final db = _db!;
    await db.rawDelete('''
      DELETE FROM duplicate_groups 
      WHERE group_id NOT IN (
        SELECT DISTINCT duplicate_group_id FROM account_data_mapping 
        WHERE duplicate_group_id IS NOT NULL
      )
    ''');
  }
  
  /// Run full duplicate detection across ALL accounts
  /// This is needed to detect cross-account duplicates (e.g., device file uploaded to cloud)
  Future<void> runFullDuplicateDetection() async {
    await _updateDuplicateDetection(changedFingerprints: null);
  }

  /// Get all mapped data for a specific account
  Future<List<AccountDataEntry>> getAccountData({
    required String accountId,
    String? provider,
    bool duplicatesOnly = false,
    String? mediaType,
  }) async {
    final db = _db!;
    
    String whereClause = 'account_id = ?';
    List<dynamic> whereArgs = [accountId];
    
    if (provider != null) {
      whereClause += ' AND provider = ?';
      whereArgs.add(provider);
    }
    
    if (duplicatesOnly) {
      whereClause += ' AND is_duplicate = 1';
    }
    
    if (mediaType != null) {
      whereClause += ' AND media_type = ?';
      whereArgs.add(mediaType);
    }

    final rows = await db.query(
      'account_data_mapping',
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'last_modified_ms DESC',
    );

    return rows.map(AccountDataEntry.fromMap).toList();
  }

  /// Get duplicate groups across all accounts.
  /// When [visibleAccountIds] is provided, only returns groups that have at least one entry in those accounts.
  Future<List<DuplicateGroup>> getDuplicateGroups({
    int minCount = 2,
    String? mediaType,
    int? minSizeBytes,
    Set<String>? visibleAccountIds,
  }) async {
    final db = _db!;

    if (visibleAccountIds != null && visibleAccountIds.isNotEmpty) {
      final accountList = visibleAccountIds.toList();
      final placeholders = List.filled(accountList.length, '?').join(',');
      String subWhere = 'a.account_id IN ($placeholders)';
      List<dynamic> args = [...accountList];
      if (mediaType != null) {
        subWhere += ' AND a.media_type = ?';
        args.add(mediaType);
      }
      final rows = await db.rawQuery('''
        SELECT DISTINCT dg.* FROM duplicate_groups dg
        INNER JOIN account_data_mapping a ON a.duplicate_group_id = dg.group_id
        WHERE $subWhere AND dg.total_count >= ?
        ${minSizeBytes != null ? 'AND dg.total_size_bytes >= ?' : ''}
        ORDER BY dg.total_count DESC, dg.total_size_bytes DESC
      ''', [...args, minCount, if (minSizeBytes != null) minSizeBytes]);
      return rows.map(DuplicateGroup.fromMap).toList();
    }

    String whereClause = 'total_count >= ?';
    List<dynamic> whereArgs = [minCount];
    if (mediaType != null) {
      whereClause += ' AND file_fingerprint IN (SELECT file_fingerprint FROM account_data_mapping WHERE media_type = ?)';
      whereArgs.add(mediaType);
    }
    if (minSizeBytes != null) {
      whereClause += ' AND total_size_bytes >= ?';
      whereArgs.add(minSizeBytes);
    }
    final rows = await db.query(
      'duplicate_groups',
      where: whereClause,
      whereArgs: whereArgs,
      orderBy: 'total_count DESC, total_size_bytes DESC',
    );
    return rows.map(DuplicateGroup.fromMap).toList();
  }

  /// Get detailed duplicate entries for a specific group
  Future<List<AccountDataEntry>> getDuplicateEntries(String groupId) async {
    final db = _db!;
    
    final rows = await db.query(
      'account_data_mapping',
      where: 'duplicate_group_id = ?',
      whereArgs: [groupId],
      orderBy: 'account_id, provider',
    );

    return rows.map(AccountDataEntry.fromMap).toList();
  }

  /// Get account statistics and data overview
  Future<AccountDataStats> getAccountStats(String accountId) async {
    final db = _db!;
    
    // Get total files count
    final totalFilesResult = await db.rawQuery('''
      SELECT COUNT(*) as count FROM account_data_mapping WHERE account_id = ?
    ''', [accountId]);
    final totalFiles = totalFilesResult.first['count'] as int;

    // Get duplicates count
    final duplicatesResult = await db.rawQuery('''
      SELECT COUNT(*) as count FROM account_data_mapping 
      WHERE account_id = ? AND is_duplicate = 1
    ''', [accountId]);
    final duplicatesCount = duplicatesResult.first['count'] as int;

    // Get total size
    final sizeResult = await db.rawQuery('''
      SELECT SUM(size_bytes) as total_size FROM account_data_mapping WHERE account_id = ?
    ''', [accountId]);
    final totalSizeBytes = sizeResult.first['total_size'] as int? ?? 0;

    // Get media type breakdown
    final mediaTypeResult = await db.rawQuery('''
      SELECT media_type, COUNT(*) as count, SUM(size_bytes) as size
      FROM account_data_mapping 
      WHERE account_id = ?
      GROUP BY media_type
    ''', [accountId]);

    final mediaTypeBreakdown = <String, MediaTypeStats>{};
    for (final row in mediaTypeResult) {
      final mediaType = row['media_type'] as String;
      final count = row['count'] as int;
      final size = row['size'] as int? ?? 0;
      mediaTypeBreakdown[mediaType] = MediaTypeStats(
        count: count,
        totalSizeBytes: size,
      );
    }

    // Get provider breakdown
    final providerResult = await db.rawQuery('''
      SELECT provider, COUNT(*) as count, SUM(size_bytes) as size
      FROM account_data_mapping 
      WHERE account_id = ?
      GROUP BY provider
    ''', [accountId]);

    final providerBreakdown = <String, ProviderStats>{};
    for (final row in providerResult) {
      final provider = row['provider'] as String;
      final count = row['count'] as int;
      final size = row['size'] as int? ?? 0;
      providerBreakdown[provider] = ProviderStats(
        count: count,
        totalSizeBytes: size,
      );
    }

    return AccountDataStats(
      accountId: accountId,
      totalFiles: totalFiles,
      duplicatesCount: duplicatesCount,
      totalSizeBytes: totalSizeBytes,
      mediaTypeBreakdown: mediaTypeBreakdown,
      providerBreakdown: providerBreakdown,
    );
  }

  /// Update duplicate detection across all accounts (incremental version)
  /// Only recalculates for changed fingerprints to improve performance
  Future<void> _updateDuplicateDetection({Set<String>? changedFingerprints}) async {
    final db = _db!;
    
    if (changedFingerprints != null && changedFingerprints.isEmpty) {
      debugPrint('[CLOUD_MAPPING] No fingerprints changed, skipping duplicate detection');
      return;
    }
    
    // If specific fingerprints changed, only update those
    if (changedFingerprints != null) {
      debugPrint('[CLOUD_MAPPING] Incremental duplicate detection for ${changedFingerprints.length} fingerprints');
      
      for (final fingerprint in changedFingerprints) {
        await _updateDuplicateDetectionForFingerprint(db, fingerprint);
      }
    } else {
      // Full recalculation (fallback for initial sync or major changes)
      debugPrint('[CLOUD_MAPPING] Full duplicate detection recalculation');
      
      // Reset all duplicate flags
      await db.update('account_data_mapping', {'is_duplicate': 0, 'duplicate_group_id': null});
      
      // Find files that exist in multiple accounts/providers (using MD5 or SHA-256)
      final duplicateFiles = await db.rawQuery('''
        SELECT 
          COALESCE(md5_checksum, file_fingerprint) as checksum,
          md5_checksum IS NOT NULL as is_md5,
          COUNT(*) as count,
          COUNT(DISTINCT account_id) as accounts_count
        FROM account_data_mapping
        GROUP BY COALESCE(md5_checksum, file_fingerprint)
        HAVING count > 1
      ''');
      
      // DEBUG: Log duplicate detection stats
      final totalMd5 = await db.rawQuery('SELECT COUNT(*) as count FROM account_data_mapping WHERE md5_checksum IS NOT NULL AND md5_checksum != ""');
      final totalFiles = await db.rawQuery('SELECT COUNT(*) as count FROM account_data_mapping');
      debugPrint('[DUPLICATE_DEBUG] Total files: ${totalFiles.first['count']}, Files with MD5: ${totalMd5.first['count']}, Potential duplicates: ${duplicateFiles.length}');

      for (final duplicateFile in duplicateFiles) {
        final checksum = duplicateFile['checksum'] as String;
        final isMd5 = (duplicateFile['is_md5'] as int) == 1;
        final count = duplicateFile['count'] as int;
        debugPrint('[DUPLICATE_DEBUG] Found duplicate: ${checksum.substring(0, 8)}..., Type: ${isMd5 ? "MD5" : "SHA256"}, Count: $count');
        await _updateDuplicateDetectionForFingerprint(db, checksum, isMd5: isMd5);
      }
      
      debugPrint('[CLOUD_MAPPING] Updated duplicate detection: ${duplicateFiles.length} duplicate groups found');
    }
  }
  
  /// Update duplicate detection for a specific checksum (MD5 or SHA-256)
  Future<void> _updateDuplicateDetectionForFingerprint(Database db, String checksum, {bool isMd5 = false}) async {
    // Determine which column to query based on checksum type
    final whereClause = isMd5 ? 'md5_checksum = ?' : 'file_fingerprint = ?';
    
    // Count occurrences of this checksum
    final countResult = await db.rawQuery('''
      SELECT COUNT(*) as count, COUNT(DISTINCT account_id) as accounts_count
      FROM account_data_mapping
      WHERE $whereClause
    ''', [checksum]);
    
    final count = countResult.first['count'] as int;
    final accountsCount = countResult.first['accounts_count'] as int;
    
    if (count <= 1) {
      // Not a duplicate - clear any existing duplicate group
      await db.update(
        'account_data_mapping',
        {'is_duplicate': 0, 'duplicate_group_id': null},
        where: whereClause,
        whereArgs: [checksum],
      );
      
      // Remove orphaned duplicate group if exists
      await db.delete(
        'duplicate_groups',
        where: 'file_fingerprint = ?',
        whereArgs: [checksum],
      );
      return;
    }
    
    // Check if duplicate group already exists
    final existingGroup = await db.query(
      'duplicate_groups',
      where: 'file_fingerprint = ?',
      whereArgs: [checksum],
      limit: 1,
    );
    
    String groupId;
    if (existingGroup.isNotEmpty) {
      // Reuse existing group ID
      groupId = existingGroup.first['group_id'] as String;
    } else {
      // Generate new group ID
      groupId = 'dup_${checksum.substring(0, 8)}_${DateTime.now().millisecondsSinceEpoch}';
    }
    
    // Get total size for this duplicate group
    final sizeResult = await db.rawQuery('''
      SELECT SUM(size_bytes) as total_size FROM account_data_mapping 
      WHERE $whereClause
    ''', [checksum]);
    final totalSize = sizeResult.first['total_size'] as int? ?? 0;
    
    // Create or update duplicate group record
    await db.insert(
      'duplicate_groups',
      {
        'group_id': groupId,
        'file_fingerprint': checksum,  // Store checksum (MD5 or SHA-256)
        'total_count': count,
        'accounts_count': accountsCount,
        'providers_count': 1, // Simplified for now
        'total_size_bytes': totalSize,
        'created_at_ms': existingGroup.isNotEmpty ? existingGroup.first['created_at_ms'] : DateTime.now().millisecondsSinceEpoch,
        'last_updated_ms': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    
    // Mark all entries for this checksum as duplicates
    await db.update(
      'account_data_mapping',
      {'is_duplicate': 1, 'duplicate_group_id': groupId},
      where: whereClause,
      whereArgs: [checksum],
    );
  }

  /// Get cross-account duplicate analysis.
  /// When [visibleAccountIds] is provided, only counts rows for those accounts (e.g. current + device);
  /// removed accounts' data stays in SQL but is not shown.
  Future<CrossAccountAnalysis> getCrossAccountAnalysis({Set<String>? visibleAccountIds}) async {
    final db = _db;
    if (db == null) {
      return CrossAccountAnalysis(
        totalAccounts: 0,
        totalFiles: 0,
        uniqueFiles: 0,
        duplicateGroups: 0,
        potentialStorageSavings: 0,
      );
    }
    final filterByAccounts = visibleAccountIds != null && visibleAccountIds.isNotEmpty;
    final accountList = filterByAccounts ? visibleAccountIds.toList() : <String>[];

    String accountFilter = '';
    List<dynamic> accountArgs = [];
    if (filterByAccounts) {
      accountFilter = ' WHERE account_id IN (${List.filled(accountList.length, '?').join(',')})';
      accountArgs = accountList;
    }

    // Total accounts (distinct in filtered set)
    final accountsResult = filterByAccounts
        ? await db.rawQuery(
            'SELECT COUNT(DISTINCT account_id) as count FROM account_data_mapping$accountFilter',
            accountArgs,
          )
        : await db.rawQuery('SELECT COUNT(DISTINCT account_id) as count FROM account_data_mapping');
    final totalAccounts = accountsResult.first['count'] as int;

    // Total files
    final totalFilesResult = filterByAccounts
        ? await db.rawQuery(
            'SELECT COUNT(*) as count FROM account_data_mapping$accountFilter',
            accountArgs,
          )
        : await db.rawQuery('SELECT COUNT(*) as count FROM account_data_mapping');
    final totalFiles = totalFilesResult.first['count'] as int;

    // Unique files (non-duplicates)
    final uniqueClause = filterByAccounts
        ? ' WHERE is_duplicate = 0 AND account_id IN (${List.filled(accountList.length, '?').join(',')})'
        : ' WHERE is_duplicate = 0';
    final uniqueArgs = filterByAccounts ? accountArgs : [];
    final uniqueFilesResult = await db.rawQuery(
      'SELECT COUNT(*) as count FROM account_data_mapping$uniqueClause',
      uniqueArgs,
    );
    final uniqueFiles = uniqueFilesResult.first['count'] as int;

    // Duplicate groups: only those that have at least one entry in visible accounts
    String dupGroupsQuery;
    List<dynamic> dupGroupsArgs;
    if (filterByAccounts) {
      dupGroupsQuery = '''
        SELECT COUNT(DISTINCT dg.group_id) as count
        FROM duplicate_groups dg
        INNER JOIN account_data_mapping a ON a.duplicate_group_id = dg.group_id
        WHERE a.account_id IN (${List.filled(accountList.length, '?').join(',')})
      ''';
      dupGroupsArgs = accountList;
    } else {
      dupGroupsQuery = 'SELECT COUNT(*) as count FROM duplicate_groups';
      dupGroupsArgs = [];
    }
    final duplicateGroupsResult = await db.rawQuery(dupGroupsQuery, dupGroupsArgs);
    final duplicateGroups = duplicateGroupsResult.first['count'] as int;

    // Potential savings (only from those duplicate groups)
    String savingsQuery;
    List<dynamic> savingsArgs;
    if (filterByAccounts) {
      savingsQuery = '''
        SELECT COALESCE(SUM((dg.total_count - 1) * (dg.total_size_bytes / dg.total_count)), 0) as savings
        FROM duplicate_groups dg
        INNER JOIN account_data_mapping a ON a.duplicate_group_id = dg.group_id
        WHERE a.account_id IN (${List.filled(accountList.length, '?').join(',')})
      ''';
      savingsArgs = accountList;
    } else {
      savingsQuery = '''
        SELECT COALESCE(SUM((total_count - 1) * (total_size_bytes / total_count)), 0) as savings
        FROM duplicate_groups
      ''';
      savingsArgs = [];
    }
    final savingsResult = await db.rawQuery(savingsQuery, savingsArgs);
    final potentialSavings = (savingsResult.first['savings'] as num?)?.toInt() ?? 0;

    return CrossAccountAnalysis(
      totalAccounts: totalAccounts,
      totalFiles: totalFiles,
      uniqueFiles: uniqueFiles,
      duplicateGroups: duplicateGroups,
      potentialStorageSavings: potentialSavings,
    );
  }

  /// Clean up old data and optimize database
  Future<void> cleanupAndOptimize() async {
    final db = _db!;
    
    // Remove orphaned duplicate groups
    await db.rawDelete('''
      DELETE FROM duplicate_groups 
      WHERE group_id NOT IN (
        SELECT DISTINCT duplicate_group_id FROM account_data_mapping 
        WHERE duplicate_group_id IS NOT NULL
      )
    ''');
    
    // Vacuum database for optimization
    await db.execute('VACUUM');
    
    debugPrint('[CLOUD_MAPPING] Database cleanup and optimization completed');
  }

  /// Add a tag to a device file (by fingerprint or MD5)
  Future<void> addDeviceTag({
    required String fingerprint,
    String? md5Checksum,
    required String tagName,
  }) async {
    final db = _db!;
    final now = DateTime.now().millisecondsSinceEpoch;
    
    await db.insert(
      'device_tags',
      {
        'file_fingerprint': fingerprint,
        'md5_checksum': md5Checksum,
        'tag_name': tagName,
        'created_at_ms': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Remove a tag from a device file
  Future<void> removeDeviceTag({
    required String fingerprint,
    required String tagName,
  }) async {
    final db = _db!;
    await db.delete(
      'device_tags',
      where: 'file_fingerprint = ? AND tag_name = ?',
      whereArgs: [fingerprint, tagName],
    );
  }

  /// Get all tags for a device file
  Future<List<String>> getDeviceTags(String fingerprint) async {
    final db = _db!;
    final rows = await db.query(
      'device_tags',
      where: 'file_fingerprint = ?',
      whereArgs: [fingerprint],
      columns: ['tag_name'],
    );
    return rows.map((row) => row['tag_name'] as String).toList();
  }

  /// Check if a fingerprint has any tags
  Future<bool> hasDeviceTags(String fingerprint) async {
    final db = _db!;
    final result = await db.query(
      'device_tags',
      where: 'file_fingerprint = ?',
      whereArgs: [fingerprint],
      limit: 1,
    );
    return result.isNotEmpty;
  }

  /// Get all fingerprints that have tags (for a specific fingerprint or MD5)
  Future<Set<String>> getTaggedFingerprints({String? fingerprint, String? md5Checksum}) async {
    final db = _db!;
    List<Map<String, Object?>> rows;
    
    if (fingerprint != null) {
      rows = await db.query(
        'device_tags',
        where: 'file_fingerprint = ?',
        whereArgs: [fingerprint],
        columns: ['file_fingerprint'],
      );
    } else if (md5Checksum != null) {
      rows = await db.query(
        'device_tags',
        where: 'md5_checksum = ?',
        whereArgs: [md5Checksum],
        columns: ['file_fingerprint'],
      );
    } else {
      rows = await db.query(
        'device_tags',
        columns: ['file_fingerprint'],
      );
    }
    
    return rows.map((row) => row['file_fingerprint'] as String).toSet();
  }
}

/// Data model for account-specific data entries
class AccountDataEntry {
  final String accountId;
  final String fileFingerprint;
  final String provider;
  final String? cloudItemId;
  final String pathRelative;
  final int sizeBytes;
  final String mediaType;
  final int lastModifiedMs;
  final int firstSeenAtMs;
  final int lastVerifiedAtMs;
  final bool isDuplicate;
  final String? duplicateGroupId;

  AccountDataEntry({
    required this.accountId,
    required this.fileFingerprint,
    required this.provider,
    required this.cloudItemId,
    required this.pathRelative,
    required this.sizeBytes,
    required this.mediaType,
    required this.lastModifiedMs,
    required this.firstSeenAtMs,
    required this.lastVerifiedAtMs,
    required this.isDuplicate,
    required this.duplicateGroupId,
  });

  Map<String, Object?> toMap() => {
    'account_id': accountId,
    'file_fingerprint': fileFingerprint,
    'provider': provider,
    'cloud_item_id': cloudItemId,
    'path_relative': pathRelative,
    'size_bytes': sizeBytes,
    'media_type': mediaType,
    'last_modified_ms': lastModifiedMs,
    'first_seen_at_ms': firstSeenAtMs,
    'last_verified_at_ms': lastVerifiedAtMs,
    'is_duplicate': isDuplicate ? 1 : 0,
    'duplicate_group_id': duplicateGroupId,
  };

  static AccountDataEntry fromMap(Map<String, Object?> map) => AccountDataEntry(
    accountId: map['account_id'] as String,
    fileFingerprint: map['file_fingerprint'] as String,
    provider: map['provider'] as String,
    cloudItemId: map['cloud_item_id'] as String?,
    pathRelative: map['path_relative'] as String,
    sizeBytes: map['size_bytes'] as int,
    mediaType: map['media_type'] as String,
    lastModifiedMs: map['last_modified_ms'] as int,
    firstSeenAtMs: map['first_seen_at_ms'] as int,
    lastVerifiedAtMs: map['last_verified_at_ms'] as int,
    isDuplicate: (map['is_duplicate'] as int) == 1,
    duplicateGroupId: map['duplicate_group_id'] as String?,
  );
}

/// Data model for duplicate groups
class DuplicateGroup {
  final String groupId;
  final String fileFingerprint;
  final int totalCount;
  final int accountsCount;
  final int providersCount;
  final int totalSizeBytes;
  final int createdAtMs;
  final int lastUpdatedMs;

  DuplicateGroup({
    required this.groupId,
    required this.fileFingerprint,
    required this.totalCount,
    required this.accountsCount,
    required this.providersCount,
    required this.totalSizeBytes,
    required this.createdAtMs,
    required this.lastUpdatedMs,
  });

  Map<String, Object?> toMap() => {
    'group_id': groupId,
    'file_fingerprint': fileFingerprint,
    'total_count': totalCount,
    'accounts_count': accountsCount,
    'providers_count': providersCount,
    'total_size_bytes': totalSizeBytes,
    'created_at_ms': createdAtMs,
    'last_updated_ms': lastUpdatedMs,
  };

  static DuplicateGroup fromMap(Map<String, Object?> map) => DuplicateGroup(
    groupId: map['group_id'] as String,
    fileFingerprint: map['file_fingerprint'] as String,
    totalCount: map['total_count'] as int,
    accountsCount: map['accounts_count'] as int,
    providersCount: map['providers_count'] as int,
    totalSizeBytes: map['total_size_bytes'] as int,
    createdAtMs: map['created_at_ms'] as int,
    lastUpdatedMs: map['last_updated_ms'] as int,
  );
}

/// Statistics for account data
class AccountDataStats {
  final String accountId;
  final int totalFiles;
  final int duplicatesCount;
  final int totalSizeBytes;
  final Map<String, MediaTypeStats> mediaTypeBreakdown;
  final Map<String, ProviderStats> providerBreakdown;

  AccountDataStats({
    required this.accountId,
    required this.totalFiles,
    required this.duplicatesCount,
    required this.totalSizeBytes,
    required this.mediaTypeBreakdown,
    required this.providerBreakdown,
  });

  double get duplicatePercentage => totalFiles > 0 ? (duplicatesCount / totalFiles) * 100 : 0;
  String get formattedTotalSize => _formatBytes(totalSizeBytes);
  String get formattedSavings => _formatBytes((totalSizeBytes * duplicatePercentage / 100).round());
}

class MediaTypeStats {
  final int count;
  final int totalSizeBytes;

  MediaTypeStats({required this.count, required this.totalSizeBytes});
}

class ProviderStats {
  final int count;
  final int totalSizeBytes;

  ProviderStats({required this.count, required this.totalSizeBytes});
}

/// Cross-account analysis data
class CrossAccountAnalysis {
  final int totalAccounts;
  final int totalFiles;
  final int uniqueFiles;
  final int duplicateGroups;
  final int potentialStorageSavings;

  CrossAccountAnalysis({
    required this.totalAccounts,
    required this.totalFiles,
    required this.uniqueFiles,
    required this.duplicateGroups,
    required this.potentialStorageSavings,
  });

  double get duplicatePercentage => totalFiles > 0 ? ((totalFiles - uniqueFiles) / totalFiles) * 100 : 0;
  String get formattedSavings => _formatBytes(potentialStorageSavings);
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '${bytes}B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)}GB';
}
