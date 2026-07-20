import 'package:flutter/material.dart';

import 'google_oauth2_account_manager.dart';
import 'oauth_login_service.dart';
import '../models/google_account.dart';

class DashboardAccountManager extends ChangeNotifier {
  List<GoogleAccount> accounts = [];
  bool _isLoadingAccounts = false;

  bool get isLoadingAccounts => _isLoadingAccounts;

  Future<void> initialize() async {
    await loadAccounts();
    // Removed automatic refresh timer to prevent unwanted screen refreshes
    // Users can manually refresh using pull-to-refresh or refresh buttons
  }


  Future<void> refreshAccounts() async {
    debugPrint('[ACCOUNT_MANAGER] Refreshing accounts...');
    await loadAccounts();
  }

  Future<void> loadAccounts() async {
    if (_isLoadingAccounts) {
      debugPrint('[ACCOUNT_MANAGER] Already loading accounts, skipping...');
      return;
    }

    _isLoadingAccounts = true;
    notifyListeners();

    try {
      debugPrint('[ACCOUNT_MANAGER] Loading accounts...');
      await GoogleOAuth2AccountManager().loadAccounts();
      
      // Get all accounts first
      final allAccounts = GoogleOAuth2AccountManager().accounts;
      final validAccounts = <GoogleAccount>[];
      
      debugPrint('[ACCOUNT_MANAGER] Found ${allAccounts.length} accounts to validate');
      
      for (final account in allAccounts) {
        try {
          // First check if token is expired locally
          final now = DateTime.now();
          final timeUntilExpiry = account.expiresAt.difference(now);
          
          debugPrint('[ACCOUNT_MANAGER] Account ${account.email}: expires in ${timeUntilExpiry.inMinutes} minutes');
          
          // If token expires within 5 minutes, try to refresh it first
          if (timeUntilExpiry.inMinutes < 5) {
            debugPrint('[ACCOUNT_MANAGER] Token for ${account.email} is expiring soon, attempting refresh...');
            final refreshedAccount = await GoogleOAuth2AccountManager().refreshTokenIfNeeded(account);
            if (refreshedAccount != null) {
              debugPrint('[ACCOUNT_MANAGER] Successfully refreshed token for ${account.email}');
              validAccounts.add(refreshedAccount);
              continue;
            } else {
              debugPrint('[ACCOUNT_MANAGER] Failed to refresh token for ${account.email}, but keeping account');
              // Keep the account even if refresh fails, don't remove immediately
              validAccounts.add(account);
              continue;
            }
          }
          
          // For now, don't test tokens aggressively - just keep all accounts
          // This prevents unnecessary removal due to temporary issues
          validAccounts.add(account);
          debugPrint('[ACCOUNT_MANAGER] Keeping account ${account.email} without aggressive validation');
          
        } catch (e) {
          debugPrint('[ACCOUNT_MANAGER] Error processing account ${account.email}: $e');
          // Don't immediately remove on error, give it another chance
          validAccounts.add(account);
        }
      }
      
      // Only remove accounts that have been consistently failing for multiple cycles
      // For now, don't remove any accounts automatically
      debugPrint('[ACCOUNT_MANAGER] Keeping all accounts for now, will retry validation later');
      
      accounts = validAccounts;
      _isLoadingAccounts = false;
      notifyListeners();
      
      debugPrint('[ACCOUNT_MANAGER] Loaded ${accounts.length} accounts: ${accounts.map((a) => a.email).toList()}');
      
    } catch (e) {
      debugPrint('[ACCOUNT_MANAGER] Error loading accounts: $e');
      _isLoadingAccounts = false;
      notifyListeners();
    }
  }

  Future<void> addAccountFlow() async {
    try {
      final result = await OAuthLoginService.startLoginFlow();

      if (result.isSuccess) {
        // Refresh accounts so UI sees the new one
        await loadAccounts();
      } else {
        logError('Add account flow failed', result.errorMessage);
      }
    } catch (e) {
      logError('Exception during addAccountFlow', e);
    }
  }

  void logError(String message, [Object? error]) {
    debugPrint('ERROR: $message${error != null ? ' - $error' : ''}');
  }

  void _logError(String message, dynamic error) {
    debugPrint('[ACCOUNT_MANAGER ERROR] $message: $error');
  }

  Future<void> clearAllAccounts() async {
    debugPrint('[ACCOUNT_MANAGER] Clearing all accounts...');
    try {
      // Clear accounts from the underlying OAuth2 account manager
      await GoogleOAuth2AccountManager().clearAllAccounts();
      
      // Clear local accounts list
      accounts.clear();
      
      // Notify listeners
      notifyListeners();
      
      debugPrint('[ACCOUNT_MANAGER] All accounts cleared successfully');
    } catch (e) {
      debugPrint('[ACCOUNT_MANAGER ERROR] Failed to clear accounts: $e');
      rethrow;
    }
  }

  Future<void> removeAccount(GoogleAccount account) async {
    debugPrint('[ACCOUNT_MANAGER] Removing account: ${account.email}');
    try {
      // Remove account from the underlying OAuth2 account manager
      await GoogleOAuth2AccountManager().removeAccount(account.email);
      
      // Remove from local accounts list
      accounts.removeWhere((a) => a.email == account.email);
      
      // Notify listeners
      notifyListeners();
      
      debugPrint('[ACCOUNT_MANAGER] Account ${account.email} removed successfully');
    } catch (e) {
      debugPrint('[ACCOUNT_MANAGER ERROR] Failed to remove account ${account.email}: $e');
      rethrow;
    }
  }
}
