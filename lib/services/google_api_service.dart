import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/google_account.dart';
import 'google_oauth2_account_manager.dart';

/// Custom exception for Google Photos API errors
class GooglePhotosApiException implements Exception {
  final String title;
  final String message;
  
  GooglePhotosApiException(this.title, this.message);
  
  @override
  String toString() => '$title: $message';
}

/// Base service for accessing Google APIs
/// Handles core authentication and low-level API communication.
class GoogleApiService {
  // Singleton pattern
  static final GoogleApiService _instance = GoogleApiService._internal();
  factory GoogleApiService() => _instance;
  GoogleApiService._internal();

  /// Get a valid token for an account (refresh if needed)
  Future<String?> getValidToken(GoogleAccount account) async {
    if (GoogleOAuth2AccountManager().isTokenValid(account)) {
      return account.accessToken;
    }
    
    final refreshedAccount = await GoogleOAuth2AccountManager().refreshTokenIfNeeded(account);
    if (refreshedAccount != null) {
      return refreshedAccount.accessToken;
    }
    
    return null;
  }

  /// Make an API call with automatic token refresh
  Future<http.Response> makeApiCall(
    String url,
    GoogleAccount account,
    Map<String, String> headers,
  ) async {
    final token = await getValidToken(account);
    if (token == null) {
      throw Exception('Failed to get valid token for ${account.email}');
    }

    var response = await http.get(Uri.parse(url), headers: headers);
    
    if (response.statusCode == 401) {
      final refreshedAccount = await GoogleOAuth2AccountManager().refreshTokenIfNeeded(account);
      if (refreshedAccount != null) {
        final newHeaders = Map<String, String>.from(headers);
        newHeaders['Authorization'] = 'Bearer ${refreshedAccount.accessToken}';
        response = await http.get(Uri.parse(url), headers: newHeaders);
      }
    }
    
    return response;
  }

  /// Test if an account's token is valid
  Future<bool> testAccountToken(GoogleAccount account) async {
    try {
      final response = await makeApiCall(
        'https://people.googleapis.com/v1/people/me?personFields=names',
        account,
        {'Authorization': 'Bearer ${account.accessToken}'},
      );
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }
}
