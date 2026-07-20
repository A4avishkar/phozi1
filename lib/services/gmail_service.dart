import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/google_account.dart';
import 'google_api_service.dart';

/// Specialized service for Gmail API
class GmailService {
  static final GmailService _instance = GmailService._internal();
  factory GmailService() => _instance;
  GmailService._internal();

  final GoogleApiService _baseApi = GoogleApiService();

  static const List<String> gmailScopes = [
    'https://www.googleapis.com/auth/gmail.readonly',
    'https://www.googleapis.com/auth/gmail.send',
    'https://www.googleapis.com/auth/gmail.modify',
    'https://www.googleapis.com/auth/gmail.compose',
  ];

  Future<List<Map<String, dynamic>>> getGmailMessages(GoogleAccount account, {
    int maxResults = 50,
    String? query,
    String? labelIds,
  }) async {
    final token = await _baseApi.getValidToken(account);
    if (token == null) throw Exception('No valid token');

    var url = 'https://gmail.googleapis.com/gmail/v1/users/me/messages?maxResults=$maxResults';
    if (query != null && query.isNotEmpty) url += '&q=${Uri.encodeComponent(query)}';
    if (labelIds != null && labelIds.isNotEmpty) url += '&labelIds=${Uri.encodeComponent(labelIds)}';

    final response = await http.get(Uri.parse(url), headers: {'Authorization': 'Bearer $token'});
    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      return List<Map<String, dynamic>>.from(data['messages'] ?? []);
    }
    return [];
  }

  Future<Map<String, dynamic>> getGmailMessage(GoogleAccount account, String messageId) async {
    final token = await _baseApi.getValidToken(account);
    if (token == null) throw Exception('No valid token');

    final response = await http.get(
      Uri.parse('https://gmail.googleapis.com/gmail/v1/users/me/messages/$messageId?format=full'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode == 200) return json.decode(response.body);
    throw Exception('Failed to fetch message');
  }

  Future<bool> sendGmailMessage(GoogleAccount account, {
    required String to,
    String? cc,
    String? bcc,
    required String subject,
    required String body,
    bool isHtml = false,
  }) async {
    final token = await _baseApi.getValidToken(account);
    if (token == null) return false;

    final buffer = StringBuffer();
    buffer.writeln('From: ${account.email}');
    buffer.writeln('To: $to');
    if (cc != null) buffer.writeln('Cc: $cc');
    if (bcc != null) buffer.writeln('Bcc: $bcc');
    buffer.writeln('Subject: $subject');
    buffer.writeln('Content-Type: ${isHtml ? "text/html" : "text/plain"}; charset=UTF-8');
    buffer.writeln();
    buffer.writeln(body);

    final encoded = base64.encode(utf8.encode(buffer.toString())).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');

    final response = await http.post(
      Uri.parse('https://gmail.googleapis.com/gmail/v1/users/me/messages/send'),
      headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: json.encode({'raw': encoded}),
    );
    return response.statusCode == 200;
  }
}
