import 'package:flutter/material.dart';
import 'dart:async';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'services/google_oauth2_account_manager.dart';
import 'services/oauth_login_service.dart';
import 'services/oauth_config.dart';
import 'services/pkce_util.dart';

class LoginScreen extends StatefulWidget {
  final bool isSigningIn;
  final VoidCallback onSignIn;
  final String? status;
  const LoginScreen({
    super.key,
    required this.isSigningIn,
    required this.onSignIn,
    this.status,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  late AnimationController _floatController;
  late Animation<double> _floatAnimation;
  
  // Hidden account login state
  final _storage = const FlutterSecureStorage();
  final _emailController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _showHiddenAccountLogin = false;
  bool _showWebView = false;
  bool _hasExistingAccounts = false;
  late WebViewController _webViewController;
  String? _codeVerifier;
  String? _currentEmail;

  @override
  void initState() {
    super.initState();
    _floatController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2500),
    )..repeat(reverse: true);
    _floatAnimation = Tween<double>(begin: 0, end: 12).animate(
      CurvedAnimation(parent: _floatController, curve: Curves.easeInOut),
    );
    _initializeWebView();
    _checkForExistingAccounts();
  }
  
  void _initializeWebView() {
    _webViewController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent('Mozilla/5.0 (Linux; Android 10; Mobile; rv:81.0) Gecko/81.0 Firefox/81.0')
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) {
            if (request.url.startsWith('https://phozi-465915.web.app/index.html')) {
              final uri = Uri.parse(request.url);
              final code = uri.queryParameters['code'];
              
              if (code != null) {
                _handleAuthorizationCode(code);
                return NavigationDecision.prevent;
              }
            }
            return NavigationDecision.navigate;
          },
        ),
      );
  }

  Future<void> _checkForExistingAccounts() async {
    await GoogleOAuth2AccountManager().loadAccounts();
    final accounts = GoogleOAuth2AccountManager().accounts;
    
    setState(() {
      _hasExistingAccounts = accounts.isNotEmpty;
    });
    
    if (accounts.isNotEmpty) {
      debugPrint('[LOGIN] Found ${accounts.length} existing accounts, user is already logged in');
      // If user has accounts, trigger the sign in callback
      widget.onSignIn();
    } else {
      debugPrint('[LOGIN] No existing accounts found');
    }
  }

  @override
  void dispose() {
    _floatController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _startGoogleOAuth2Flow() async {
    try {
      final result = await OAuthLoginService.startLoginFlow();

      if (!mounted) return;

      if (result.isSuccess) {
        // Notify the app that sign-in is effectively complete
        widget.onSignIn();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Successfully added account: ${result.account?.email ?? 'Unknown'}'),
            backgroundColor: Colors.green,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.errorMessage ?? 'Authentication failed'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to start authentication: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
  
  Future<void> _startHiddenAccountLogin() async {
    if (_formKey.currentState?.validate() != true) return;
    
    final email = _emailController.text.trim();
    
    // Check if account already exists
    await GoogleOAuth2AccountManager().loadAccounts();
    final existingAccounts = GoogleOAuth2AccountManager().accounts;
    final accountExists = existingAccounts.any((account) => account.email.toLowerCase() == email.toLowerCase());
    
    if (accountExists) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Account $email is already added'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    
    try {
      final pkce = generatePkcePair();
      _codeVerifier = pkce.codeVerifier;
      _currentEmail = email;
      
      final cv = _codeVerifier;
      if (cv != null) await _storage.write(key: 'pkce_code_verifier', value: cv);
      
      final authUrl = OAuthConfig.buildAuthUrl(
        codeChallenge: pkce.codeChallenge,
        loginHint: email,
      );
      
      await _webViewController.loadRequest(Uri.parse(authUrl.toString()));
      
      setState(() {
        _showWebView = true;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to start hidden account login: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
  
  Future<void> _handleAuthorizationCode(String code) async {
    setState(() {
      _showWebView = false;
    });

    final codeVerifier = _codeVerifier;
    if (codeVerifier == null || codeVerifier.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Session expired. Please start sign-in again from the login screen.'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }

    final result = await GoogleOAuth2AccountManager().exchangeCodeAndAddAccount(
      code,
      codeVerifier,
      OAuthConfig.redirectUri,
    );
    
    if (!mounted) return;
    
    if (result.isSuccess) {
      widget.onSignIn();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Successfully added account: ${result.account?.email ?? 'Unknown'}'),
          backgroundColor: Colors.green,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.errorMessage ?? 'Authentication failed'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
  
  void _cancelWebView() {
    setState(() {
      _showWebView = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_showWebView) {
      return _buildWebViewScreen();
    }
    
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Responsive values: scale with screen, clamped for small/large devices
    final mediaQuery = MediaQuery.of(context);
    final size = mediaQuery.size;
    final width = size.width;
    final padding = mediaQuery.padding;
    final shortestSide = size.shortestSide;
    
    final horizontalPadding = shortestSide.clamp(280.0, 600.0) * 0.04 + 8.0;
    final topLogoSize = (shortestSide * 0.6).clamp(280.0, 400.0); // Increased size
    final welcomeSize = (width * 0.22).clamp(80.0, 120.0);
    final titleFontSize = (width * 0.065).clamp(22.0, 30.0);
    final subtitleFontSize = (width * 0.04).clamp(14.0, 18.0);
    final bodyFontSize = (width * 0.035).clamp(12.0, 16.0);
    final viewportHeight = size.height - padding.top - padding.bottom;

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isDark 
              ? [
                  const Color(0xFF0F1117),
                  const Color(0xFF1A1D2E),
                  const Color(0xFF0F1117),
                ]
              : [
                  const Color(0xFFF5F5F5),
                  Colors.white,
                  const Color(0xFFF5F5F5),
                ],
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              24,
              horizontalPadding,
              32,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: viewportHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(height: viewportHeight * 0.02),
                  AnimatedBuilder(
                    animation: _floatAnimation,
                    builder: (context, child) {
                      return Transform.translate(
                        offset: Offset(0, -_floatAnimation.value),
                        child: child,
                      );
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        boxShadow: [
                          BoxShadow(
                            color: Colors.blue.withValues(alpha: 0.2),
                            blurRadius: 20,
                            spreadRadius: 2,
                            offset: const Offset(0, 8),
                          ),
                        ],
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: Image.asset(
                          'assets/logo.png',
                          height: topLogoSize,
                          width: topLogoSize,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => Icon(
                            Icons.photo_library,
                            size: topLogoSize * 0.7,
                            color: isDark ? Colors.blue.shade100 : Colors.black,
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: viewportHeight * 0.03),
                  Text(
                    'Welcome to Phozi',
                    style: TextStyle(
                      fontSize: titleFontSize,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.grey.shade100 : Colors.black,
                    ),
                  ),
                  SizedBox(height: viewportHeight * 0.015),
                  Text(
                    'Unified Google Photos Manager',
                    style: TextStyle(
                      fontSize: subtitleFontSize,
                      color: isDark ? Colors.grey.shade400 : Colors.grey,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  SizedBox(height: viewportHeight * 0.01),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: width * 0.02),
                    child: Text(
                      'Manage multiple accounts • Detect duplicates • Smart upload',
                      style: TextStyle(
                        fontSize: bodyFontSize,
                        color: isDark ? Colors.grey.shade500 : Colors.grey,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  SizedBox(height: viewportHeight * 0.05),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        child: ElevatedButton.icon(
                          onPressed: widget.isSigningIn ? null : _startGoogleOAuth2Flow,
                          icon: widget.isSigningIn
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : Image.asset(
                                  'assets/googlelogo.png',
                                  width: (width * 0.06).clamp(22.0, 28.0),
                                  height: (width * 0.06).clamp(22.0, 28.0),
                                  fit: BoxFit.contain,
                                  errorBuilder: (_, __, ___) => const Icon(Icons.login, size: 24),
                                ),
                          label: Text(widget.isSigningIn ? 'Signing in...' : 'Sign in with Google'),
                          style: ElevatedButton.styleFrom(
                            padding: EdgeInsets.symmetric(
                              horizontal: (width * 0.08).clamp(28.0, 40.0),
                              vertical: 16,
                            ),
                            backgroundColor: const Color(0xFF2C2C2C),
                            foregroundColor: Colors.white,
                            elevation: 4,
                            shadowColor: Colors.black.withValues(alpha: 0.3),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: width * 0.03),
                      Transform.rotate(
                        angle: -0.12,
                        child: Image.asset(
                          'assets/welcome.png',
                          height: welcomeSize,
                          width: welcomeSize,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      ),
                    ],
                  ),
                  if (widget.status != null) ...[
                    SizedBox(height: viewportHeight * 0.02),
                    Text(widget.status!, style: const TextStyle(color: Colors.black54)),
                  ],
                  
                  // Hidden Account Login - Available for all users
                  SizedBox(height: viewportHeight * 0.02),
                  TextButton.icon(
                      onPressed: () {
                        setState(() {
                          _showHiddenAccountLogin = !_showHiddenAccountLogin;
                        });
                      },
                      icon: Icon(_showHiddenAccountLogin ? Icons.expand_less : Icons.expand_more),
                      label: Text(
                        _showHiddenAccountLogin ? 'Hide Advanced Login' : 'Having trouble? Try Advanced Login',
                        style: TextStyle(fontSize: bodyFontSize),
                      ),
                    ),
                    
                    if (_showHiddenAccountLogin) ...[
                      SizedBox(height: viewportHeight * 0.02),
                      Container(
                        padding: EdgeInsets.all(horizontalPadding),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.orange.withValues(alpha: 0.1) : Colors.orange.shade50,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: isDark ? Colors.orange.withValues(alpha: 0.3) : Colors.orange.shade200),
                        ),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.info_outline, color: Colors.orange.shade700, size: 20),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Hidden Account Login',
                                      style: TextStyle(
                                        fontSize: subtitleFontSize,
                                        fontWeight: FontWeight.bold,
                                        color: isDark ? Colors.orange.shade300 : Colors.orange.shade700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 8),
                              Text(
                                'Use this if your account doesn\'t appear in the device picker. Enter your email below:',
                                style: TextStyle(
                                  fontSize: bodyFontSize,
                                  color: isDark ? Colors.orange.shade200 : Colors.orange.shade700,
                                ),
                              ),
                              SizedBox(height: 16),
                              TextFormField(
                                controller: _emailController,
                                decoration: InputDecoration(
                                  labelText: 'Email Address',
                                  hintText: 'example@gmail.com',
                                  prefixIcon: const Icon(Icons.email),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  filled: true,
                                  fillColor: isDark ? const Color(0xFF1A1D2E) : Colors.white,
                                ),
                                keyboardType: TextInputType.emailAddress,
                                validator: (value) {
                                  if (value == null || value.isEmpty) {
                                    return 'Please enter an email address';
                                  }
                                  if (!RegExp(r'^[\w\-\.]+@([\w\-]+\.)+[\w\-]{2,4}$').hasMatch(value)) {
                                    return 'Please enter a valid email address';
                                  }
                                  return null;
                                },
                              ),
                              SizedBox(height: 16),
                              ElevatedButton.icon(
                                onPressed: widget.isSigningIn ? null : _startHiddenAccountLogin,
                                icon: widget.isSigningIn
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      )
                                    : const Icon(Icons.login),
                                label: Text(widget.isSigningIn ? 'Signing in...' : 'Login with Email'),
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 16),
                                  backgroundColor: Colors.orange,
                                  foregroundColor: Colors.white,
                                  elevation: 4,
                                  shadowColor: Colors.orange.withValues(alpha: 0.3),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  
                  SizedBox(height: viewportHeight * 0.03),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
  
  Widget _buildWebViewScreen() {
    return Scaffold(
      appBar: AppBar(
        title: Text('Login - $_currentEmail'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.close),
            onPressed: _cancelWebView,
            tooltip: 'Cancel',
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            color: Colors.blue.shade50,
            child: Row(
              children: [
                Icon(Icons.security, color: Colors.blue.shade700),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Complete the Google login below',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.blue.shade700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: WebViewWidget(controller: _webViewController),
          ),
        ],
      ),
    );
  }
} 