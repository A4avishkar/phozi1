import 'package:flutter/foundation.dart';

/// Central configuration for Google OAuth2 + PKCE.
///
/// This keeps client id, redirect and scopes in one place so all
/// login flows stay consistent.
class OAuthConfig {
  OAuthConfig._();

  /// Google OAuth2 Web application client id.
  ///
  /// NOTE: This must match the "Web application" client in Google Cloud
  /// Console that has [redirectUri] registered.
  static const String clientId =
      '955738487841-3j97jreejjfl8jfg6tviqfek5dqcqftd.apps.googleusercontent.com';

  /// The HTTPS redirect that Google will call after auth.
  ///
  /// This should be a Firebase Hosting / web page that ultimately redirects
  /// back into the app using the custom scheme below, so that
  /// `flutter_web_auth_2` can capture the final URL.
  static const String redirectUri =
      'https://avishkar.site/phozi/redirect.html';

  /// Custom URL scheme handled by the app (see AndroidManifest intent filter).
  ///
  /// This should match the scheme used by the web redirect page when
  /// it forwards `code=...` back into the app, e.g. `phozi://oauth2redirect`.
  static const String callbackUrlScheme = 'phozi';

  /// Scopes requested for Phozi features (Photos, Drive, Gmail).
  ///
  /// If you later split features, consider requesting narrower scopes
  /// only when needed (incremental auth).
  static const String scopes =
      'openid email profile '
      'https://www.googleapis.com/auth/photoslibrary.readonly.appcreateddata '
      'https://www.googleapis.com/auth/photoslibrary.appendonly '
      'https://www.googleapis.com/auth/photoslibrary.edit.appcreateddata '
      'https://www.googleapis.com/auth/drive';

  /// Helper: build the Google OAuth2 authorization URL with PKCE parameters.
  static Uri buildAuthUrl({
    required String codeChallenge,
    String? loginHint,
  }) {
    final query = <String, String>{
      'client_id': clientId,
      'redirect_uri': redirectUri,
      'response_type': 'code',
      'scope': scopes,
      'code_challenge': codeChallenge,
      'code_challenge_method': 'S256',
      'access_type': 'offline',
      'prompt': 'consent',
      'include_granted_scopes': 'true',
    };

    if (loginHint != null && loginHint.isNotEmpty) {
      query['login_hint'] = loginHint;
    }

    if (kDebugMode) {
      // Safe to log in debug builds – does not include secrets.
      debugPrint('[OAUTH] Auth URL params: ${Map<String, String>.from(query)..remove('scope')}');
    }

    return Uri.https('accounts.google.com', '/o/oauth2/v2/auth', query);
  }
}

