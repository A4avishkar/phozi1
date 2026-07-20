import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';

import 'oauth_config.dart';
import 'pkce_util.dart';
import 'google_oauth2_account_manager.dart';

/// High-level OAuth2 + PKCE login helper that:
/// - Generates PKCE pair
/// - Launches browser-based Google login
/// - Captures the final redirect via custom scheme
/// - Exchanges code for tokens and adds/updates the account.
class OAuthLoginService {
  OAuthLoginService._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  /// Start the OAuth2 login flow.
  ///
  /// [loginHint] is optional and can be used to suggest a specific email
  /// address (useful for "hidden account" scenarios).
  static Future<OAuthExchangeResult> startLoginFlow({
    String? loginHint,
  }) async {
    try {
      // 1. Generate PKCE pair
      final pkce = generatePkcePair();

      // Persist code_verifier so the backend call can validate correctly
      await _storage.write(key: 'pkce_code_verifier', value: pkce.codeVerifier);

      // 2. Build Google auth URL
      final authUrl = OAuthConfig.buildAuthUrl(
        codeChallenge: pkce.codeChallenge,
        loginHint: loginHint,
      );

      if (kDebugMode) {
        debugPrint('[OAUTH] Starting browser auth flow...');
        debugPrint('[OAUTH] Auth URL: ${authUrl.toString().substring(0, 120)}...');
      }

      // 3. Launch external browser / custom tab and wait for callback URL
      final resultUrl = await FlutterWebAuth2.authenticate(
        url: authUrl.toString(),
        callbackUrlScheme: OAuthConfig.callbackUrlScheme,
      );

      // 4. Extract authorization code from final redirect
      final uri = Uri.parse(resultUrl);
      final code = uri.queryParameters['code'];

      if (code == null || code.isEmpty) {
        if (kDebugMode) {
          debugPrint('[OAUTH] No authorization code found in callback URL: $resultUrl');
        }
        return OAuthExchangeResult(
          errorMessage: 'No authorization code returned from Google.',
        );
      }

      if (kDebugMode) {
        debugPrint('[OAUTH] Received authorization code from callback.');
      }

      // 5. Exchange code for tokens via backend and add/update account
      final result = await GoogleOAuth2AccountManager().exchangeCodeAndAddAccount(
        code,
        pkce.codeVerifier,
        OAuthConfig.redirectUri,
      );

      // 6. Clean up PKCE verifier after use
      await _storage.delete(key: 'pkce_code_verifier');

      if (kDebugMode) {
        if (result.isSuccess) {
          debugPrint('[OAUTH] Account added/updated: ${result.account!.email}');
        } else {
          debugPrint('[OAUTH] Token exchange failed: ${result.errorMessage}');
        }
      }

      return result;
    } catch (e, stack) {
      if (kDebugMode) {
        debugPrint('[OAUTH] Exception during login flow: $e');
        debugPrint('[OAUTH] Stack: $stack');
      }

      // Clean up on error as well
      await _storage.delete(key: 'pkce_code_verifier');

      String errorMessage = 'Authentication failed: $e';
      
      // Prettify common platform exceptions
      final errorStr = e.toString();
      if (errorStr.contains('CANCELED') || errorStr.contains('User canceled')) {
        errorMessage = 'Login was canceled by user.';
      } else if (errorStr.contains('no_code')) {
        errorMessage = 'No authorization code returned from Google.';
      }

      return OAuthExchangeResult(
        errorMessage: errorMessage,
      );
    }
  }
}

