import 'dart:convert';
import 'package:crypto/crypto.dart';

class DriveFile {
  final String id;
  final String name;
  final String mimeType;
  final String? iconLink;
  final String? thumbnailLink;
  final DateTime? createdTime;
  final DateTime? modifiedTime;
  final int size;
  final String accountEmail;
  final List<String>? parents;
  final String? webContentLink;
  final bool isShortcut;
  final String? shortcutTargetId;
  final String? shortcutTargetMimeType;
  final bool shared;
  final List<String>? sharedWithEmails; // Emails of people this file is shared with
  final bool ownedByMe;
  
  DriveFile({
    required this.id,
    required this.name,
    required this.mimeType,
    this.iconLink,
    this.thumbnailLink,
    this.createdTime,
    this.modifiedTime,
    required this.size,
    required this.accountEmail,
    this.parents,
    this.webContentLink,
    this.isShortcut = false,
    this.shortcutTargetId,
    this.shortcutTargetMimeType,
    this.shared = false,
    this.sharedWithEmails,
    this.ownedByMe = false,
  });
  
  factory DriveFile.fromJson(Map<String, dynamic> json, String accountEmail) {
    final rawSize = json['size'];
    final parsedSize = rawSize != null ? (rawSize is int ? rawSize : int.tryParse(rawSize.toString()) ?? 0) : 0;
    
    // Extract owners' emails if provided
    List<String>? ownerEmails;
    try {
      if (json['owners'] is List) {
        ownerEmails = (json['owners'] as List)
            .map<String?>((o) => (o is Map && o['emailAddress'] is String) ? o['emailAddress'] as String : null)
            .whereType<String>()
            .toList();
      }
    } catch (_) {
      ownerEmails = null;
    }

    // Extract sharedWithEmails from permissions - improved parsing
    List<String>? sharedWith;
    try {
      if (json['permissions'] is List) {
        final permissions = json['permissions'] as List;
        sharedWith = permissions
            .where((p) => p is Map && p['emailAddress'] is String && p['emailAddress'] != accountEmail)
            .map<String>((p) => p['emailAddress'] as String)
            .toList();
        
        // Also check for any permission that's not the owner
        if (ownerEmails != null) {
          final nonOwnerPermissions = permissions
              .where((p) => p is Map && p['emailAddress'] is String && !ownerEmails!.contains(p['emailAddress']))
              .map<String>((p) => p['emailAddress'] as String)
              .toList();
          sharedWith = <String>{...sharedWith, ...nonOwnerPermissions}.toList();
        }
      } else if (json['sharedWithEmails'] != null) {
        sharedWith = List<String>.from(json['sharedWithEmails']);
      }
    } catch (_) {
      sharedWith = null;
    }

    // Determine ownership more robustly
    bool ownedByMe = false;
    
    // Primary check: Google Drive's ownedByMe flag
    if (json['ownedByMe'] == true) {
      ownedByMe = true;
    } else if (ownerEmails != null && ownerEmails.contains(accountEmail)) {
      // Secondary check: if current account is in owners list
      ownedByMe = true;
    } else if (json['ownedByMe'] == false) {
      // Explicitly not owned by me
      ownedByMe = false;
    } else if (json['ownedByMe'] == null && ownerEmails != null && ownerEmails.isNotEmpty) {
      // If ownedByMe is null but we have owner emails, check if current account is owner
      ownedByMe = ownerEmails.contains(accountEmail);
    } else {
      // Default to false for shared files when ownership is unclear
      ownedByMe = false;
    }
    
    // Shared flag from API (fast path); fallback to whether any non-owner permission exists
    final bool sharedFlag = (json['shared'] == true) || ((sharedWith?.isNotEmpty) == true);
    
    return DriveFile(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      mimeType: json['mimeType'] ?? 'application/octet-stream',
      iconLink: json['iconLink'],
      thumbnailLink: json['thumbnailLink'],
      createdTime: json['createdTime'] != null ? DateTime.parse(json['createdTime']) : null,
      modifiedTime: json['modifiedTime'] != null ? DateTime.parse(json['modifiedTime']) : null,
      size: parsedSize,
      accountEmail: accountEmail,
      parents: json['parents'] != null ? List<String>.from(json['parents']) : null,
      webContentLink: json['webContentLink'],
      isShortcut: json['mimeType'] == 'application/vnd.google-apps.shortcut',
      shortcutTargetId: (json['shortcutDetails'] != null) ? json['shortcutDetails']['targetId'] as String? : null,
      shortcutTargetMimeType: (json['shortcutDetails'] != null) ? json['shortcutDetails']['targetMimeType'] as String? : null,
      shared: sharedFlag,
      sharedWithEmails: sharedWith,
      ownedByMe: ownedByMe,
    );
  }
  
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'mimeType': mimeType,
      'iconLink': iconLink,
      'thumbnailLink': thumbnailLink,
      'createdTime': createdTime?.toIso8601String(),
      'modifiedTime': modifiedTime?.toIso8601String(),
      'size': size,
      'accountEmail': accountEmail,
      'parents': parents,
      'webContentLink': webContentLink,
      'isShortcut': isShortcut,
      'shortcutTargetId': shortcutTargetId,
      'shortcutTargetMimeType': shortcutTargetMimeType,
      'shared': shared,
      'sharedWithEmails': sharedWithEmails,
    };
  }
  
  // Generate hash for duplicate detection (by name and size)
  String get hash {
    // Use name and size for duplicate detection
    // Also include mimeType to avoid false positives
    final data = '${name.toLowerCase()}_${size}_$mimeType';
    return sha256.convert(utf8.encode(data)).toString();
  }

  bool get isFolderLike {
    if (mimeType.contains('folder')) return true;
    if (isShortcut && (shortcutTargetMimeType?.contains('folder') ?? false)) return true;
    return false;
  }

  String get effectiveFolderId {
    if (isShortcut && (shortcutTargetMimeType?.contains('folder') ?? false)) {
      return shortcutTargetId ?? id;
    }
    return id;
  }

  // Check if this file is shared with others by the current user
  bool get isSharedByMe {
    // Only files owned by the current user can be shared by them
    if (!ownedByMe) return false;
    // Trust API shared flag primarily
    if (shared) return true;
    // Fallback: Check if there are any shared emails (excluding the owner)
    return (sharedWithEmails != null && sharedWithEmails!.isNotEmpty);
  }

  // Check if this file is shared TO the current user (not owned by them)
  bool get isSharedToMe {
    // Files not owned by the current user but accessible to them
    // If the file appears in your drive but you don't own it, it's shared to you
    return !ownedByMe;
  }
}
