import 'dart:convert';

/// Represents a single backup configuration
class BackupConfig {
  final String id;
  String name;

  // File type flags
  bool includePhotos;
  bool includeVideos;
  bool includeDocuments;
  bool includeOtherFiles;

  // Per-folder selections (folder name → selected)
  Map<String, bool> selectedPhotoFolders;
  Map<String, bool> selectedVideoFolders;
  Map<String, bool> selectedDocumentFolders;

  String frequency; // hourly, daily, weekly, monthly, manual
  String backupTime; // HH:mm
  String destination; // google_drive, google_photos
  bool wifiOnly;
  bool chargingOnly;
  bool isEnabled;

  // Advanced options
  bool autoDeleteAfterBackup;
  bool saveMetadata;
  bool compressFiles;

  // Specific filesystem folder paths (full path, backed up with entire tree)
  List<String> specificFolderPaths;

  // Specific filesystem file paths (individual files)
  List<String> specificFilePaths;

  // Account selection per schedule
  // When true, any connected account with enough free space may be used.
  // When false, only accounts listed in [accountEmails] are considered.
  bool useAnyAccount;
  List<String> accountEmails;

  DateTime? lastRun;
  DateTime createdAt;

  BackupConfig({
    required this.id,
    required this.name,
    this.includePhotos = false,
    this.includeVideos = false,
    this.includeDocuments = false,
    this.includeOtherFiles = false,
    Map<String, bool>? selectedPhotoFolders,
    Map<String, bool>? selectedVideoFolders,
    Map<String, bool>? selectedDocumentFolders,
    required this.frequency,
    required this.backupTime,
    required this.destination,
    required this.wifiOnly,
    required this.chargingOnly,
    required this.isEnabled,
    this.autoDeleteAfterBackup = false,
    this.saveMetadata = true,
    this.compressFiles = false,
    this.useAnyAccount = true,
    List<String>? accountEmails,
    List<String>? specificFolderPaths,
    List<String>? specificFilePaths,
    this.lastRun,
    required this.createdAt,
  })  : selectedPhotoFolders = selectedPhotoFolders ?? {},
        selectedVideoFolders = selectedVideoFolders ?? {},
        selectedDocumentFolders = selectedDocumentFolders ?? {},
        specificFolderPaths = specificFolderPaths ?? [],
        specificFilePaths = specificFilePaths ?? [],
        accountEmails = accountEmails ?? [];

  factory BackupConfig.create({
    required String name,
    bool includePhotos = false,
    bool includeVideos = false,
    bool includeDocuments = false,
    bool includeOtherFiles = false,
    Map<String, bool>? selectedPhotoFolders,
    Map<String, bool>? selectedVideoFolders,
    Map<String, bool>? selectedDocumentFolders,
    String frequency = 'daily',
    String backupTime = '02:00',
    String destination = 'google_drive',
    bool wifiOnly = true,
    bool chargingOnly = false,
    bool autoDeleteAfterBackup = false,
    bool saveMetadata = true,
    bool compressFiles = false,
    bool useAnyAccount = true,
    List<String>? accountEmails,
    List<String>? specificFolderPaths,
    List<String>? specificFilePaths,
  }) {
    return BackupConfig(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: name,
      includePhotos: includePhotos,
      includeVideos: includeVideos,
      includeDocuments: includeDocuments,
      includeOtherFiles: includeOtherFiles,
      selectedPhotoFolders: selectedPhotoFolders ?? {},
      selectedVideoFolders: selectedVideoFolders ?? {},
      selectedDocumentFolders: selectedDocumentFolders ?? {},
      frequency: frequency,
      backupTime: backupTime,
      destination: destination,
      wifiOnly: wifiOnly,
      chargingOnly: chargingOnly,
      isEnabled: true,
      autoDeleteAfterBackup: autoDeleteAfterBackup,
      saveMetadata: saveMetadata,
      compressFiles: compressFiles,
      specificFolderPaths: specificFolderPaths ?? [],
      specificFilePaths: specificFilePaths ?? [],
      useAnyAccount: useAnyAccount,
      accountEmails: accountEmails ?? const [],
      createdAt: DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'includePhotos': includePhotos,
        'includeVideos': includeVideos,
        'includeDocuments': includeDocuments,
        'includeOtherFiles': includeOtherFiles,
        'selectedPhotoFolders': selectedPhotoFolders,
        'selectedVideoFolders': selectedVideoFolders,
        'selectedDocumentFolders': selectedDocumentFolders,
        'frequency': frequency,
        'backupTime': backupTime,
        'destination': destination,
        'wifiOnly': wifiOnly,
        'chargingOnly': chargingOnly,
        'isEnabled': isEnabled,
        'autoDeleteAfterBackup': autoDeleteAfterBackup,
        'saveMetadata': saveMetadata,
        'compressFiles': compressFiles,
        'specificFolderPaths': specificFolderPaths,
        'specificFilePaths': specificFilePaths,
        'useAnyAccount': useAnyAccount,
        'accountEmails': accountEmails,
        'lastRun': lastRun?.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
      };

  factory BackupConfig.fromJson(Map<String, dynamic> json) => BackupConfig(
        id: json['id'] as String,
        name: json['name'] as String,
        includePhotos: json['includePhotos'] as bool? ?? false,
        includeVideos: json['includeVideos'] as bool? ?? false,
        includeDocuments: json['includeDocuments'] as bool? ?? false,
        includeOtherFiles: json['includeOtherFiles'] as bool? ?? false,
        selectedPhotoFolders: _mapFromJson(json['selectedPhotoFolders']),
        selectedVideoFolders: _mapFromJson(json['selectedVideoFolders']),
        selectedDocumentFolders: _mapFromJson(json['selectedDocumentFolders']),
        frequency: json['frequency'] as String? ?? 'daily',
        backupTime: json['backupTime'] as String? ?? '02:00',
        destination: json['destination'] as String? ?? 'google_drive',
        wifiOnly: json['wifiOnly'] as bool? ?? true,
        chargingOnly: json['chargingOnly'] as bool? ?? false,
        isEnabled: json['isEnabled'] as bool? ?? true,
        autoDeleteAfterBackup: json['autoDeleteAfterBackup'] as bool? ?? false,
        saveMetadata: json['saveMetadata'] as bool? ?? true,
        compressFiles: json['compressFiles'] as bool? ?? false,
        specificFolderPaths: List<String>.from(json['specificFolderPaths'] ?? []),
        specificFilePaths: List<String>.from(json['specificFilePaths'] ?? []),
        useAnyAccount: json['useAnyAccount'] as bool? ?? true,
        accountEmails: List<String>.from(json['accountEmails'] ?? []),
        lastRun: json['lastRun'] != null ? DateTime.parse(json['lastRun'] as String) : null,
        createdAt: DateTime.parse(json['createdAt'] as String),
      );

  static Map<String, bool> _mapFromJson(dynamic raw) {
    if (raw == null) return {};
    final map = raw as Map<String, dynamic>;
    return map.map((k, v) => MapEntry(k, v as bool));
  }

  BackupConfig copyWith({
    String? id,
    String? name,
    bool? includePhotos,
    bool? includeVideos,
    bool? includeDocuments,
    bool? includeOtherFiles,
    Map<String, bool>? selectedPhotoFolders,
    Map<String, bool>? selectedVideoFolders,
    Map<String, bool>? selectedDocumentFolders,
    String? frequency,
    String? backupTime,
    String? destination,
    bool? wifiOnly,
    bool? chargingOnly,
    bool? isEnabled,
    bool? autoDeleteAfterBackup,
    bool? saveMetadata,
    bool? compressFiles,
    List<String>? specificFolderPaths,
    List<String>? specificFilePaths,
    bool? useAnyAccount,
    List<String>? accountEmails,
    DateTime? lastRun,
    DateTime? createdAt,
  }) {
    return BackupConfig(
      id: id ?? this.id,
      name: name ?? this.name,
      includePhotos: includePhotos ?? this.includePhotos,
      includeVideos: includeVideos ?? this.includeVideos,
      includeDocuments: includeDocuments ?? this.includeDocuments,
      includeOtherFiles: includeOtherFiles ?? this.includeOtherFiles,
      selectedPhotoFolders: selectedPhotoFolders ?? Map.from(this.selectedPhotoFolders),
      selectedVideoFolders: selectedVideoFolders ?? Map.from(this.selectedVideoFolders),
      selectedDocumentFolders: selectedDocumentFolders ?? Map.from(this.selectedDocumentFolders),
      frequency: frequency ?? this.frequency,
      backupTime: backupTime ?? this.backupTime,
      destination: destination ?? this.destination,
      wifiOnly: wifiOnly ?? this.wifiOnly,
      chargingOnly: chargingOnly ?? this.chargingOnly,
      isEnabled: isEnabled ?? this.isEnabled,
      autoDeleteAfterBackup: autoDeleteAfterBackup ?? this.autoDeleteAfterBackup,
      saveMetadata: saveMetadata ?? this.saveMetadata,
      compressFiles: compressFiles ?? this.compressFiles,
      specificFolderPaths: specificFolderPaths ?? List.from(this.specificFolderPaths),
      specificFilePaths: specificFilePaths ?? List.from(this.specificFilePaths),
      useAnyAccount: useAnyAccount ?? this.useAnyAccount,
      accountEmails: accountEmails ?? List.from(this.accountEmails),
      lastRun: lastRun ?? this.lastRun,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  /// Human-readable summary of what's being backed up
  String get contentSummary {
    final parts = <String>[];
    if (includePhotos) parts.add('Photos');
    if (includeVideos) parts.add('Videos');
    if (includeDocuments) parts.add('Documents');
    if (includeOtherFiles) parts.add('Other');
    if (specificFolderPaths.isNotEmpty) {
      parts.add('${specificFolderPaths.length} custom folder${specificFolderPaths.length == 1 ? '' : 's'}');
    }
    if (specificFilePaths.isNotEmpty) {
      parts.add('${specificFilePaths.length} individual file${specificFilePaths.length == 1 ? '' : 's'}');
    }
    return parts.isEmpty ? 'Nothing selected' : parts.join(', ');
  }

  String get frequencyLabel {
    switch (frequency) {
      case 'hourly': return 'Every Hour';
      case 'daily': return 'Every Day';
      case 'weekly': return 'Every Week';
      case 'monthly': return 'Every Month';
      case 'manual': return 'Manual Only';
      default: return frequency;
    }
  }

  String get destinationLabel {
    switch (destination) {
      case 'google_drive': return 'Google Drive';
      case 'google_photos': return 'Google Photos';
      default: return destination;
    }
  }
}

/// Service to persist and load backup configurations
class BackupConfigService {

  static Future<List<BackupConfig>> loadAll() async {
    try {
      return [];
    } catch (_) {
      return [];
    }
  }

  static String encodeList(List<BackupConfig> configs) {
    return jsonEncode(configs.map((c) => c.toJson()).toList());
  }

  static List<BackupConfig> decodeList(String json) {
    final List<dynamic> list = jsonDecode(json);
    return list.map((e) => BackupConfig.fromJson(e as Map<String, dynamic>)).toList();
  }
}
