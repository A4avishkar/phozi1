import 'package:flutter/material.dart';
import 'google_oauth2_account_manager.dart';

class AuthService {
  static Future<bool> isAuthenticated() async {
    final accountManager = GoogleOAuth2AccountManager();
    await accountManager.loadAccounts();
    return accountManager.accounts.isNotEmpty;
  }

  static Future<void> signOut() async {
    final accountManager = GoogleOAuth2AccountManager();
    await accountManager.loadAccounts();
    for (final account in accountManager.accounts.toList()) {
      await accountManager.removeAccount(account.email);
    }
  }

  static Future<String?> getAccessToken() async {
    final accountManager = GoogleOAuth2AccountManager();
    await accountManager.loadAccounts();
    final accounts = accountManager.accounts;
    return accounts.isNotEmpty ? accounts.first.accessToken : null;
  }

  // Get all Google account emails for DriveManager
  List<String> getAllAccounts() {
    try {
      final accountManager = GoogleOAuth2AccountManager();
      return accountManager.accounts.map((account) => account.email).toList();
    } catch (e) {
      debugPrint('❌ Error getting accounts from AuthService: $e');
      return <String>[];
    }
  }
}
