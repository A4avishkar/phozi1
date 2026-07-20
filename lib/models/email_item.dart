import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'dart:convert' as utf8_convert;

class EmailItem {
  final String id;
  final String threadId;
  final String subject;
  final String snippet;
  final String from;
  final List<String> to;
  final List<String> cc;
  final List<String> bcc;
  final DateTime date;
  final bool isRead;
  final bool isStarred;
  final bool isImportant;
  final List<String> labels;
  final bool hasAttachments;
  final int attachmentCount;
  final String? body;
  final String? htmlBody;
  final String accountEmail;
  final Map<String, dynamic> headers;

  EmailItem({
    required this.id,
    required this.threadId,
    required this.subject,
    required this.snippet,
    required this.from,
    required this.to,
    required this.cc,
    required this.bcc,
    required this.date,
    required this.isRead,
    required this.isStarred,
    required this.isImportant,
    required this.labels,
    required this.hasAttachments,
    required this.attachmentCount,
    this.body,
    this.htmlBody,
    required this.accountEmail,
    required this.headers,
  });

  factory EmailItem.fromGmailApi(Map<String, dynamic> json, String accountEmail) {
    final headers = json['payload']?['headers'] ?? [];
    final headerMap = <String, dynamic>{};
    
    for (final header in headers) {
      headerMap[header['name']] = header['value'];
    }

    final to = _parseEmailList(headerMap['To'] ?? '');
    final cc = _parseEmailList(headerMap['Cc'] ?? '');
    final bcc = _parseEmailList(headerMap['Bcc'] ?? '');
    
    return EmailItem(
      id: json['id'] ?? '',
      threadId: json['threadId'] ?? '',
      subject: headerMap['Subject'] ?? 'No Subject',
      snippet: json['snippet'] ?? '',
      from: headerMap['From'] ?? 'Unknown Sender',
      to: to,
      cc: cc,
      bcc: bcc,
      date: _parseEmailDate(json, headerMap),
      isRead: !(json['labelIds']?.contains('UNREAD') ?? false),
      isStarred: json['labelIds']?.contains('STARRED') ?? false,
      isImportant: json['labelIds']?.contains('IMPORTANT') ?? false,
      labels: List<String>.from(json['labelIds'] ?? []),
      hasAttachments: _hasAttachments(json['payload']),
      attachmentCount: _countAttachments(json['payload']),
      body: _extractEmailBody(json['payload'])['text'],
      htmlBody: _extractEmailBody(json['payload'])['html'],
      accountEmail: accountEmail,
      headers: headerMap,
    );
  }

  static List<String> _parseEmailList(String emailString) {
    if (emailString.isEmpty) return [];
    
    // Simple email parsing - can be enhanced
    final emails = emailString.split(',').map((e) => e.trim()).toList();
    return emails.where((e) => e.contains('@')).toList();
  }

  static bool _hasAttachments(Map<String, dynamic>? payload) {
    if (payload == null) return false;
    
    if (payload['parts'] != null) {
      for (final part in payload['parts']) {
        if (part['filename'] != null && part['filename'].isNotEmpty) {
          return true;
        }
        if (part['parts'] != null) {
          if (_hasAttachments(part)) return true;
        }
      }
    }
    
    return payload['filename'] != null && payload['filename'].isNotEmpty;
  }

  static int _countAttachments(Map<String, dynamic>? payload) {
    if (payload == null) return 0;
    
    int count = 0;
    
    if (payload['parts'] != null) {
      for (final part in payload['parts']) {
        if (part['filename'] != null && part['filename'].isNotEmpty) {
          count++;
        }
        if (part['parts'] != null) {
          count += _countAttachments(part);
        }
      }
    } else if (payload['filename'] != null && payload['filename'].isNotEmpty) {
      count = 1;
    }
    
    return count;
  }
  
  /// Parse email date properly from Gmail API
  static DateTime _parseEmailDate(Map<String, dynamic> json, Map<String, dynamic> headerMap) {
    try {
      final dateHeader = headerMap['Date'] ?? '';
      if (dateHeader.isNotEmpty) {
        // Try to parse the RFC 2822 date format from Gmail
        return DateTime.parse(dateHeader).toLocal();
      } else {
        // Fallback to internal date from Gmail API (milliseconds since epoch)
        final internalDate = json['internalDate'];
        if (internalDate != null) {
          return DateTime.fromMillisecondsSinceEpoch(int.parse(internalDate));
        } else {
          debugPrint('[GMAIL] Warning: No date found for message ${json['id']}, using current time');
          return DateTime.now();
        }
      }
    } catch (e) {
      debugPrint('[GMAIL] Error parsing date for message ${json['id']}: $e');
      // Try internal date as backup
      try {
        final internalDate = json['internalDate'];
        if (internalDate != null) {
          return DateTime.fromMillisecondsSinceEpoch(int.parse(internalDate));
        } else {
          return DateTime.now();
        }
      } catch (e2) {
        debugPrint('[GMAIL] Error parsing internal date: $e2, using current time');
        return DateTime.now();
      }
    }
  }
  
  /// Extract email body content from Gmail API payload
  static Map<String, String?> _extractEmailBody(Map<String, dynamic>? payload) {
    if (payload == null) return {'text': null, 'html': null};
    
    String? textBody;
    String? htmlBody;
    
    // Function to decode base64url data
    String? decodeBody(String? data) {
      if (data == null || data.isEmpty) return null;
      try {
        // Gmail uses base64url encoding, replace characters and add padding
        String normalized = data.replaceAll('-', '+').replaceAll('_', '/');
        while (normalized.length % 4 != 0) {
          normalized += '=';
        }
        final bytes = base64.decode(normalized);
        return utf8.decode(bytes);
      } catch (e) {
        debugPrint('[GMAIL] Error decoding body: $e');
        return null;
      }
    }
    
    // Function to recursively search for text/html parts
    void searchParts(Map<String, dynamic> part) {
      final mimeType = part['mimeType'] ?? '';
      final body = part['body'];
      
      if (mimeType == 'text/plain' && body?['data'] != null) {
        textBody ??= decodeBody(body['data']);
      } else if (mimeType == 'text/html' && body?['data'] != null) {
        htmlBody ??= decodeBody(body['data']);
      } else if (part['parts'] != null) {
        // Multipart message, search recursively
        for (final subPart in part['parts']) {
          searchParts(subPart);
        }
      }
    }
    
    // Start searching from the payload
    searchParts(payload);
    
    return {'text': textBody, 'html': htmlBody};
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'threadId': threadId,
    'subject': subject,
    'snippet': snippet,
    'from': from,
    'to': to,
    'cc': cc,
    'bcc': bcc,
    'date': date.toIso8601String(),
    'isRead': isRead,
    'isStarred': isStarred,
    'isImportant': isImportant,
    'labels': labels,
    'hasAttachments': hasAttachments,
    'attachmentCount': attachmentCount,
    'body': body,
    'htmlBody': htmlBody,
    'accountEmail': accountEmail,
    'headers': headers,
  };

  factory EmailItem.fromJson(Map<String, dynamic> json) => EmailItem(
    id: json['id'],
    threadId: json['threadId'],
    subject: json['subject'],
    snippet: json['snippet'],
    from: json['from'],
    to: List<String>.from(json['to']),
    cc: List<String>.from(json['cc']),
    bcc: List<String>.from(json['bcc']),
    date: DateTime.parse(json['date']),
    isRead: json['isRead'],
    isStarred: json['isStarred'],
    isImportant: json['isImportant'],
    labels: List<String>.from(json['labels']),
    hasAttachments: json['hasAttachments'],
    attachmentCount: json['attachmentCount'],
    body: json['body'],
    htmlBody: json['htmlBody'],
    accountEmail: json['accountEmail'],
    headers: Map<String, dynamic>.from(json['headers']),
  );

  EmailItem copyWith({
    String? id,
    String? threadId,
    String? subject,
    String? snippet,
    String? from,
    List<String>? to,
    List<String>? cc,
    List<String>? bcc,
    DateTime? date,
    bool? isRead,
    bool? isStarred,
    bool? isImportant,
    List<String>? labels,
    bool? hasAttachments,
    int? attachmentCount,
    String? body,
    String? htmlBody,
    String? accountEmail,
    Map<String, dynamic>? headers,
  }) {
    return EmailItem(
      id: id ?? this.id,
      threadId: threadId ?? this.threadId,
      subject: subject ?? this.subject,
      snippet: snippet ?? this.snippet,
      from: from ?? this.from,
      to: to ?? this.to,
      cc: cc ?? this.cc,
      bcc: bcc ?? this.bcc,
      date: date ?? this.date,
      isRead: isRead ?? this.isRead,
      isStarred: isStarred ?? this.isStarred,
      isImportant: isImportant ?? this.isImportant,
      labels: labels ?? this.labels,
      hasAttachments: hasAttachments ?? this.hasAttachments,
      attachmentCount: attachmentCount ?? this.attachmentCount,
      body: body ?? this.body,
      htmlBody: htmlBody ?? this.htmlBody,
      accountEmail: accountEmail ?? this.accountEmail,
      headers: headers ?? this.headers,
    );
  }
}
