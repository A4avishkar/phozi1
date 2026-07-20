import 'email_item.dart';

class EmailThread {
  final String id;
  final String subject;
  final List<EmailItem> emails;
  final DateTime lastUpdated;
  final bool hasUnread;
  final int unreadCount;
  final String accountEmail;
  final List<String> labels;

  EmailThread({
    required this.id,
    required this.subject,
    required this.emails,
    required this.lastUpdated,
    required this.hasUnread,
    required this.unreadCount,
    required this.accountEmail,
    required this.labels,
  });

  factory EmailThread.fromEmails(List<EmailItem> threadEmails) {
    if (threadEmails.isEmpty) {
      throw ArgumentError('Cannot create thread from empty email list');
    }

    final firstEmail = threadEmails.first;
    final sortedEmails = List<EmailItem>.from(threadEmails)
      ..sort((a, b) => b.date.compareTo(a.date)); // Most recent first

    final unreadEmails = threadEmails.where((email) => !email.isRead).toList();
    final allLabels = <String>{};
    
    for (final email in threadEmails) {
      allLabels.addAll(email.labels);
    }

    return EmailThread(
      id: firstEmail.threadId,
      subject: firstEmail.subject,
      emails: sortedEmails,
      lastUpdated: sortedEmails.first.date,
      hasUnread: unreadEmails.isNotEmpty,
      unreadCount: unreadEmails.length,
      accountEmail: firstEmail.accountEmail,
      labels: allLabels.toList(),
    );
  }

  EmailItem get latestEmail => emails.first;
  EmailItem get firstEmail => emails.last;
  
  bool get isStarred => emails.any((email) => email.isStarred);
  bool get isImportant => emails.any((email) => email.isImportant);
  bool get hasAttachments => emails.any((email) => email.hasAttachments);

  String get participants {
    final allParticipants = <String>{};
    
    for (final email in emails) {
      allParticipants.add(email.from);
      allParticipants.addAll(email.to);
      allParticipants.addAll(email.cc);
      allParticipants.addAll(email.bcc);
    }
    
    // Remove the current user's email
    allParticipants.remove(accountEmail);
    
    return allParticipants.join(', ');
  }

  String get snippet {
    if (emails.isEmpty) return '';
    
    // Try to get snippet from latest email, fallback to subject
    final latest = emails.first;
    if (latest.snippet.isNotEmpty) {
      return latest.snippet;
    }
    
    return latest.subject;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'subject': subject,
    'emails': emails.map((e) => e.toJson()).toList(),
    'lastUpdated': lastUpdated.toIso8601String(),
    'hasUnread': hasUnread,
    'unreadCount': unreadCount,
    'accountEmail': accountEmail,
    'labels': labels,
  };

  factory EmailThread.fromJson(Map<String, dynamic> json) => EmailThread(
    id: json['id'],
    subject: json['subject'],
    emails: (json['emails'] as List).map((e) => EmailItem.fromJson(e)).toList(),
    lastUpdated: DateTime.parse(json['lastUpdated']),
    hasUnread: json['hasUnread'],
    unreadCount: json['unreadCount'],
    accountEmail: json['accountEmail'],
    labels: List<String>.from(json['labels']),
  );

  EmailThread copyWith({
    String? id,
    String? subject,
    List<EmailItem>? emails,
    DateTime? lastUpdated,
    bool? hasUnread,
    int? unreadCount,
    String? accountEmail,
    List<String>? labels,
  }) {
    return EmailThread(
      id: id ?? this.id,
      subject: subject ?? this.subject,
      emails: emails ?? this.emails,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      hasUnread: hasUnread ?? this.hasUnread,
      unreadCount: unreadCount ?? this.unreadCount,
      accountEmail: accountEmail ?? this.accountEmail,
      labels: labels ?? this.labels,
    );
  }
}
