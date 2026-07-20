import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:convert';
import '../models/google_account.dart';
import 'package:http/http.dart' as http;
import 'account_folder_initializer.dart';

/// Result of exchanging an OAuth code for tokens and adding the account.
class OAuthExchangeResult {
  final GoogleAccount? account;
  final String? errorMessage;
  OAuthExchangeResult({this.account, this.errorMessage});
  bool get isSuccess => account != null;
}

class GoogleOAuth2AccountManager {
  static final GoogleOAuth2AccountManager _instance = GoogleOAuth2AccountManager._internal();
  factory GoogleOAuth2AccountManager() => _instance;
  GoogleOAuth2AccountManager._internal();

  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  final List<GoogleAccount> _accounts = [];
  Future<void>? _loadFuture;

  static const String _accountsIndexKey = 'accounts_index';
  static String _accountKey(String email) => 'account_$email';
  static String _failedAttemptsKey(String email) => 'failed_attempts_$email';

  List<GoogleAccount> get accounts => List.unmodifiable(_accounts);

  /// Track failed refresh attempts for an account
  Future<void> _incrementFailedAttempts(String email) async {
    final attemptsKey = _failedAttemptsKey(email);
    final currentAttempts = await _storage.read(key: attemptsKey);
    final attempts = (currentAttempts != null ? int.tryParse(currentAttempts) : 0) ?? 0;
    await _storage.write(key: attemptsKey, value: (attempts + 1).toString());
    debugPrint('[DEBUG] Failed attempts for $email: ${attempts + 1}');
  }

  /// Get current failed attempts for an account
  Future<int> _getFailedAttempts(String email) async {
    final attemptsKey = _failedAttemptsKey(email);
    final currentAttempts = await _storage.read(key: attemptsKey);
    return (currentAttempts != null ? int.tryParse(currentAttempts) : 0) ?? 0;
  }

  /// Get current failed attempts for an account (public method for debugging)
  Future<int> getFailedAttempts(String email) async {
    return await _getFailedAttempts(email);
  }

  /// Reset failed attempts for an account
  Future<void> _resetFailedAttempts(String email) async {
    final attemptsKey = _failedAttemptsKey(email);
    await _storage.write(key: attemptsKey, value: '0');
    debugPrint('[DEBUG] Reset failed attempts for $email');
  }

  /// Reset all failed attempts (for debugging)
  Future<void> resetAllFailedAttempts() async {
    debugPrint('[DEBUG] Resetting all failed attempts...');
    for (final account in _accounts) {
      await _resetFailedAttempts(account.email);
    }
    debugPrint('[DEBUG] All failed attempts reset');
  }

  /// Check if account should be removed due to too many failed attempts
  Future<bool> _shouldRemoveAccount(String email) async {
    final attempts = await _getFailedAttempts(email);
    
    // Only remove after 10 failed attempts (very conservative)
    if (attempts >= 10) {
      debugPrint('[DEBUG] Account $email has $attempts failed attempts, will remove');
      return true;
    }
    return false;
  }

  Future<void> loadAccounts() async {
    if (_loadFuture != null) {
      debugPrint('[DEBUG] loadAccounts already in progress, returning existing future...');
      return _loadFuture;
    }
    
    _loadFuture = _loadAccountsInternal();
    try {
      await _loadFuture;
    } finally {
      _loadFuture = null;
    }
  }

  Future<void> _loadAccountsInternal() async {
    try {
      debugPrint('[DEBUG] Loading accounts...');
      
      // Clean up any duplicate accounts in storage first
      await cleanupDuplicateAccounts();
      
      final indexJson = await _storage.read(key: _accountsIndexKey);
      debugPrint('[DEBUG] Raw index JSON from storage: $indexJson');
      
      if (indexJson == null) {
        debugPrint('[DEBUG] No accounts index found.');
        _accounts.clear();
        return;
      }

      final decoded = json.decode(indexJson);
      final List<String> emails = (decoded is List)
          ? List<String>.from(decoded.whereType<String>())
          : <String>[];
      debugPrint('[DEBUG] Found emails in index: $emails');

      // Clear existing accounts
      _accounts.clear();
      final Set<String> loadedEmails = <String>{};

      for (final email in emails) {
        if (loadedEmails.contains(email)) {
          debugPrint('[DEBUG] Skipping duplicate email: $email');
          continue;
        }
        
        final accJson = await _storage.read(key: _accountKey(email));
        debugPrint('[DEBUG] Raw account JSON for $email: ${accJson?.substring(0, accJson.length > 100 ? 100 : accJson.length)}...');
        
        if (accJson != null) {
          try {
            final account = GoogleAccount.fromJson(json.decode(accJson));
            debugPrint('[DEBUG] Successfully parsed account for $email, expires at: ${account.expiresAt}');
            
            // Check if token is expired and try to refresh it immediately
            if (isTokenValid(account)) {
              _accounts.add(account);
              loadedEmails.add(email);
              debugPrint('[DEBUG] Loaded valid account: $email');
            } else {
              debugPrint('[DEBUG] Token for $email is expired, attempting refresh...');
              final refreshedAccount = await refreshTokenIfNeeded(account);
              if (refreshedAccount != null) {
                _accounts.add(refreshedAccount);
                loadedEmails.add(email);
                debugPrint('[DEBUG] Successfully refreshed and loaded account: $email');
              } else {
                debugPrint('[DEBUG] Failed to refresh token for $email, but keeping account for retry');
                // Keep the account even if refresh fails, don't remove immediately
                _accounts.add(account);
                loadedEmails.add(email);
              }
            }
          } catch (e) {
            debugPrint('[DEBUG] Error loading account $email: $e');
            // Don't remove corrupted account immediately, give it a chance to be fixed
            try {
              final account = GoogleAccount.fromJson(json.decode(accJson));
              _accounts.add(account);
              loadedEmails.add(email);
              debugPrint('[DEBUG] Added account $email despite parsing error, will retry later');
            } catch (parseError) {
              debugPrint('[DEBUG] Completely failed to parse account $email, removing from storage');
              await removeAccount(email);
            }
          }
        } else {
          debugPrint('[DEBUG] No data found for email: $email');
          // Remove orphaned email from index
          await _removeEmailFromIndex(email);
        }
      }
      
      // Remove any duplicates that might have been added
      final uniqueAccounts = <GoogleAccount>[];
      final seenEmails = <String>{};
      
      for (final account in _accounts) {
        if (!seenEmails.contains(account.email)) {
          uniqueAccounts.add(account);
          seenEmails.add(account.email);
        } else {
          debugPrint('[DEBUG] Removing duplicate account: ${account.email}');
        }
      }
      
      _accounts.clear();
      _accounts.addAll(uniqueAccounts);
      
      debugPrint('[DEBUG] Final loaded accounts: ${_accounts.map((a) => a.email).toList()}');
      debugPrint('[DEBUG] Total accounts loaded: ${_accounts.length}');
    } catch (e) {
      debugPrint('[DEBUG] Error in _loadAccountsInternal: $e');
      rethrow;
    }
  }

  Future<void> _removeEmailFromIndex(String email) async {
    final indexJson = await _storage.read(key: _accountsIndexKey);
    if (indexJson != null) {
      final List emails = json.decode(indexJson);
      emails.remove(email);
      await _storage.write(key: _accountsIndexKey, value: json.encode(emails));
      debugPrint('[DEBUG] Removed orphaned email from index: $email');
    }
  }

  /// Exchange authorization code for tokens, fetch user info, add account.
  /// Returns the new account on success, or null with [errorMessage] set on failure.
  static const String _exchangeCodeUrl = 'https://avishkar.site/api/exchange-code';
  static const String _peopleMeUrl = 'https://people.googleapis.com/v1/people/me?personFields=names,emailAddresses,photos';

  Future<OAuthExchangeResult> exchangeCodeAndAddAccount(
    String code,
    String codeVerifier,
    String redirectUri,
  ) async {
    try {
      debugPrint('[OAUTH] Exchanging code at: $_exchangeCodeUrl');
      final response = await http.post(
        Uri.parse(_exchangeCodeUrl),
        headers: {
          'Content-Type': 'application/json',
          'User-Agent': 'Phozi/1.0 (Android)',
          'Accept': 'application/json',
        },
        body: json.encode({
          'code': code,
          'code_verifier': codeVerifier,
          'redirect_uri': redirectUri,
        }),
      );
      if (response.statusCode != 200) {
        debugPrint('[OAUTH] Token exchange failed. Status: ${response.statusCode}');
        debugPrint('[OAUTH] Response headers: ${response.headers}');
        debugPrint('[OAUTH] Response body: ${response.body}');
        return OAuthExchangeResult(
          errorMessage: 'Token exchange failed (${response.statusCode}): ${response.body}',
        );
      }
      final tokens = json.decode(response.body);
      final accessToken = tokens['access_token'];
      final refreshToken = tokens['refresh_token'];
      final expiresIn = tokens['expires_in'] ?? 3600;
      if (accessToken == null) {
        return OAuthExchangeResult(errorMessage: 'No access token in response');
      }
      final userInfoResp = await http.get(
        Uri.parse(_peopleMeUrl),
        headers: {'Authorization': 'Bearer $accessToken'},
      );
      if (userInfoResp.statusCode != 200) {
        return OAuthExchangeResult(
          errorMessage: 'Failed to get user info: ${userInfoResp.statusCode}',
        );
      }
      final data = json.decode(userInfoResp.body);
      final email = data['emailAddresses']?[0]?['value'] ?? '';
      final displayName = data['names']?[0]?['displayName'] ?? '';
      final photoUrl = data['photos']?[0]?['url'] ?? '';
      final account = GoogleAccount(
        email: email,
        displayName: displayName,
        photoUrl: photoUrl,
        accessToken: accessToken,
        refreshToken: refreshToken ?? '',
        expiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
      );
      await addAccount(account);
      return OAuthExchangeResult(account: account);
    } catch (e) {
      return OAuthExchangeResult(errorMessage: e.toString());
    }
  }

  Future<void> addAccount(GoogleAccount account) async {
    debugPrint('[DEBUG] Adding account: ${account.email}');
    
    // Check if account already exists
    final existingAccount = _accounts.where((a) => a.email == account.email).firstOrNull;
    if (existingAccount != null) {
      debugPrint('[DEBUG] Account ${account.email} already exists, updating instead of adding');
      // Update the existing account with new tokens
      _accounts.remove(existingAccount);
    }
    
    // Add the new/updated account
    _accounts.add(account);
    
    // Save the account data
    await _storage.write(key: _accountKey(account.email), value: json.encode(account.toJson()));
    
    // Save the updated accounts index (list of emails) - ensure no duplicates
    final emailSet = _accounts.map((a) => a.email).toSet().toList();
    await _storage.write(key: _accountsIndexKey, value: json.encode(emailSet));
    
    debugPrint('[DEBUG] Accounts index after add: $emailSet');
    debugPrint('[DEBUG] Total accounts in memory: ${_accounts.length}');
    
    // Initialize folders for new account (fire-and-forget, don't block login)
    // Only initialize if this is a new account (not an update)
    if (existingAccount == null) {
      debugPrint('[DEBUG] Initializing folders for new account: ${account.email}');
      AccountFolderInitializer().initializeFoldersForAccount(account).catchError((error) {
        debugPrint('[DEBUG] Folder initialization failed for ${account.email}: $error');
        // Failure is logged but doesn't affect login - will retry on next app launch
      });
    }
  }

  Future<void> removeAccount(String email) async {
    debugPrint('[DEBUG] Removing account: $email');
    _accounts.removeWhere((a) => a.email == email);
    await _storage.delete(key: _accountKey(email));
    
    // Update the accounts index
    final emailSet = _accounts.map((a) => a.email).toSet().toList();
    await _storage.write(key: _accountsIndexKey, value: json.encode(emailSet));
    
    // Keep removed account's data in SQL; UI filters by current accounts so it won't be shown
    debugPrint('[DEBUG] Account removed: $email (mapped data kept in SQL, hidden from UI)');
  }

  Future<void> clearAllAccounts() async {
    debugPrint('[DEBUG] Clearing all accounts');
    
    // Remove all accounts from memory
    final accountEmails = _accounts.map((a) => a.email).toList();
    _accounts.clear();
    
    // Remove all accounts from storage
    for (final email in accountEmails) {
      await _storage.delete(key: _accountKey(email));
    }
    
    // Clear the accounts index
    await _storage.delete(key: _accountsIndexKey);
    
    debugPrint('[DEBUG] All accounts cleared');
  }

  Future<GoogleAccount?> getAccount(String email) async {
    final accJson = await _storage.read(key: _accountKey(email));
    if (accJson != null) {
      try {
        return GoogleAccount.fromJson(json.decode(accJson));
      } catch (e) {
        debugPrint('[DEBUG] Error parsing account data for $email: $e');
        return null;
      }
    }
    return null;
  }

  /// Refresh the Google OAuth2 token using the web client credentials
  Future<Map<String, dynamic>?> refreshGoogleToken(String refreshToken) async {
    try {
      final response = await http.post(
        Uri.parse('https://avishkar.site/api/refresh-token'),
        headers: {
          'Content-Type': 'application/json',
          'User-Agent': 'Phozi/1.0 (Android)',
          'Accept': 'application/json',
        },
        body: json.encode({
          'refresh_token': refreshToken,
        }),
      );
      
      if (response.statusCode == 200) {
        final tokens = json.decode(response.body);
        return tokens;
      } else {
        debugPrint('[OAUTH] Refresh failed. Status: ${response.statusCode}');
        debugPrint('[OAUTH] Body: ${response.body}');
        // Check for specific Google errors that indicate revoked permissions
        final errorBody = json.decode(response.body);
        final error = errorBody['error'];
        final permanentFailure = errorBody['permanent_failure'] ?? false;
        
        if (error == 'invalid_grant' || error == 'invalid_client' || permanentFailure) {
          debugPrint('[DEBUG] Token refresh failed with $error - this indicates revoked permissions');
          // This is a permanent failure, should remove account
          return {'permanent_failure': true, 'error': error};
        } else {
          debugPrint('[DEBUG] Token refresh failed: ${response.statusCode} - ${response.body}');
          debugPrint('[DEBUG] This might be a temporary error, will retry later');
          return {'permanent_failure': false, 'error': error};
        }
      }
    } catch (e) {
      return {'permanent_failure': false, 'error': 'network_error'};
    }
  }

  /// Refresh token if needed before API calls
  /// User should not need to re-login unless the refresh token is revoked or missing.
  Future<GoogleAccount?> refreshTokenIfNeeded(GoogleAccount account) async {
    debugPrint('[DEBUG] Checking if token needs refresh for ${account.email}');
    debugPrint('[DEBUG] Token expires at: ${account.expiresAt}');
    debugPrint('[DEBUG] Current time: ${DateTime.now()}');
    
    // Refresh if token expires within 10 minutes (less aggressive to avoid conflicts)
    if (DateTime.now().isBefore(account.expiresAt.subtract(const Duration(minutes: 10)))) {
      debugPrint('[DEBUG] Token for ${account.email} is still valid');
      return account;
    }
    
    debugPrint('[DEBUG] Token for ${account.email} needs refresh');
    
    try {
      final tokens = await refreshGoogleToken(account.refreshToken);
      if (tokens != null && tokens['access_token'] != null && tokens['expires_in'] != null) {
        // Success! Reset failed attempts
        await _resetFailedAttempts(account.email);
        
        final updated = GoogleAccount(
          email: account.email,
          displayName: account.displayName,
          photoUrl: account.photoUrl,
          accessToken: tokens['access_token'],
          refreshToken: tokens['refresh_token'] ?? account.refreshToken,
          expiresAt: DateTime.now().add(Duration(seconds: tokens['expires_in'])),
        );
        await addAccount(updated);
        debugPrint('[DEBUG] Token refreshed for ${account.email}');
        return updated;
      } else {
        // Check if this is a permanent failure
        final isPermanentFailure = tokens?['permanent_failure'] ?? false;
        
        if (isPermanentFailure) {
          debugPrint('[DEBUG] Permanent failure detected for ${account.email}, incrementing failed attempts');
          await _incrementFailedAttempts(account.email);
        } else {
          debugPrint('[DEBUG] Temporary failure for ${account.email}, not incrementing failed attempts');
        }
        
        // Only increment failed attempts if we got a specific error response
        // Don't increment for network errors or temporary failures
        final currentAttempts = await _getFailedAttempts(account.email);
        debugPrint('[DEBUG] Current failed attempts for ${account.email}: $currentAttempts');
        
        // Check if we should remove the account (only after 10 attempts - very conservative)
        if (currentAttempts >= 10) {
          debugPrint('[DEBUG] Removing account ${account.email} due to too many failed attempts');
          await removeAccount(account.email);
          return null;
        }
        
        // Don't immediately remove account, give it another chance
        // Only remove if we get specific Google errors indicating revoked permissions
        return account;
      }
    } catch (e) {
      debugPrint('[DEBUG] Token refresh error for ${account.email}: $e');
      // Don't increment failed attempts on network errors
      // Don't immediately remove account on network errors, give it another chance
      return account;
    }
  }

  /// Check if an account's token is valid and not expired
  bool isTokenValid(GoogleAccount account) {
    final isValid = DateTime.now().isBefore(account.expiresAt.subtract(const Duration(minutes: 2)));
    debugPrint('[DEBUG] Token validity check for ${account.email}: $isValid (expires at ${account.expiresAt})');
    return isValid;
  }

  /// Get a valid account (refresh if needed)
  Future<GoogleAccount?> getValidAccount(String email) async {
    final account = await getAccount(email);
    if (account == null) return null;
    
    if (isTokenValid(account)) {
      return account;
    } else {
      return await refreshTokenIfNeeded(account);
    }
  }

  /// Clean up duplicate accounts from storage
  Future<void> cleanupDuplicateAccounts() async {
    debugPrint('[DEBUG] Cleaning up duplicate accounts...');
    final indexJson = await _storage.read(key: _accountsIndexKey);
    if (indexJson == null) return;
    
    final List emails = json.decode(indexJson);
    final uniqueEmails = emails.toSet().toList();
    
    if (uniqueEmails.length != emails.length) {
      debugPrint('[DEBUG] Found duplicates in storage, cleaning up...');
      await _storage.write(key: _accountsIndexKey, value: json.encode(uniqueEmails));
      debugPrint('[DEBUG] Cleaned up accounts index: $uniqueEmails');
    }
  }

  /// Validate all accounts and remove invalid ones
  Future<void> validateAllAccounts() async {
    debugPrint('[DEBUG] Validating all accounts...');
    final accountsToRemove = <String>[];
    
    for (final account in _accounts) {
      try {
        // Test the token by making a simple API call
        final response = await http.get(
          Uri.parse('https://people.googleapis.com/v1/people/me?personFields=names'),
          headers: {'Authorization': 'Bearer ${account.accessToken}'},
        );
        
        if (response.statusCode != 200) {
          debugPrint('[DEBUG] Account ${account.email} has invalid token, will attempt refresh');
          // Try to refresh the token before removing
          final refreshedAccount = await refreshTokenIfNeeded(account);
          if (refreshedAccount == null || refreshedAccount.accessToken == account.accessToken) {
            debugPrint('[DEBUG] Account ${account.email} failed refresh, but keeping for now');
            // Don't remove immediately, give it multiple chances
            // Only remove if we get a specific error indicating revoked permissions
          } else {
            debugPrint('[DEBUG] Account ${account.email} refreshed successfully');
          }
        } else {
          debugPrint('[DEBUG] Account ${account.email} is valid');
        }
      } catch (e) {
        debugPrint('[DEBUG] Error validating account ${account.email}: $e');
        // Don't remove on network errors, give it another chance
        debugPrint('[DEBUG] Keeping account ${account.email} despite validation error');
      }
    }
    
    // Only remove accounts that have been consistently failing for multiple cycles
    // For now, don't remove any accounts automatically
    debugPrint('[DEBUG] Keeping all accounts for now, will retry validation later');
  }
}