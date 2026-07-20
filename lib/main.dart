import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:app_links/app_links.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'login_screen.dart';
import 'dashboard_screen.dart';
import 'services/google_oauth2_account_manager.dart';
import 'services/cloud_data_background_service.dart';
import 'services/device_mapping_notification_service.dart';
import 'services/index_service.dart';
import 'services/task_state_manager.dart';
import 'auto_backup_manager.dart';
import 'permission_handler.dart';
import 'models/backup_config.dart';
import 'services/oauth_config.dart';
import 'services/theme_service.dart';
import 'services/connectivity_service.dart';
import 'widgets/no_internet_dialog.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

final themeService = ThemeService();

void main() async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    
    // Start critical initializations in parallel to minimize splash screen time
    // WorkManager MUST be initialized here before any task scheduling calls.
    final initTasks = <Future>[
      // SharedPreferences is needed for most things
      SharedPreferences.getInstance(),
      // IndexService is needed for data mapping
      IndexService().init(),
      // Notifications and background manager
      DeviceMappingNotificationService.initialize(),
      AutoBackupManager.initialize(),
      // WorkManager MUST be awaited — scheduling tasks before this throws PlatformException
      CloudDataBackgroundService.initialize().catchError((e) => debugPrint('[MAIN] Workmanager init error: $e')),
    ];

    await Future.wait(initTasks);
    await CloudDataBackgroundService.log('Phozi app initialized');
  } catch (e, stack) {
    debugPrint('[MAIN] Fatal initialization error: $e\n$stack');
  }
  
  runApp(const MyApp());
}

Future<void> _rescheduleBackups() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('backup_configs');
    if (raw != null && raw.isNotEmpty) {
      final configs = BackupConfigService.decodeList(raw);
      await CloudDataBackgroundService.rescheduleAllBackupConfigs(configs);
    }
  } catch (e) {
    debugPrint('[MAIN] Error rescheduling backup configs: $e');
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: themeService,
      builder: (context, _) {
        return MaterialApp(
          title: 'Phozi - Google Photos Manager',
          themeMode: themeService.themeMode,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: Colors.deepPurple,
              brightness: Brightness.light,
            ),
            scaffoldBackgroundColor: Colors.white,
            appBarTheme: const AppBarTheme(
              backgroundColor: Colors.white,
              foregroundColor: Colors.black,
              elevation: 0,
            ),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: Colors.deepPurple,
              brightness: Brightness.dark,
            ),
            scaffoldBackgroundColor: const Color(0xFF0F1117),
            cardColor: const Color(0xFF151821), // Deeper dark for cards
            appBarTheme: const AppBarTheme(
              backgroundColor: Color(0xFF0F1117),
              foregroundColor: Colors.white,
              elevation: 0,
            ),
          ),
          home: const OAuth2Demo(),
        );
      },
    );
  }
}

class OAuth2Demo extends StatefulWidget {
  const OAuth2Demo({super.key});

  @override
  State<OAuth2Demo> createState() => _OAuth2DemoState();
}

class _OAuth2DemoState extends State<OAuth2Demo> {
  bool _isSigningIn = false;
  String? _status;
  bool _checkingAccounts = true;
  bool _hasAccounts = false;
  bool _hasPermissions = false;
  bool _isRequestingPermissions = false;

  // Local secure storage for reading the PKCE code_verifier used in older flows.
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  StreamSubscription<ConnectivityResult>? _connectivitySub;

  // Lifecycle observer — automatically hands off active foreground tasks to
  // WorkManager when the user switches away from the app.
  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();

    // Lifecycle observer: when user switches away, auto-hand off active tasks
    // to WorkManager so they finish in the background.
    _lifecycleListener = AppLifecycleListener(
      onStateChange: _onLifecycleStateChange,
    );


    _checkForExistingAccounts();
    _setupConnectivityListener();
  }

  void _setupConnectivityListener() {
    _connectivitySub = ConnectivityService().onConnectivityChanged.listen((result) {
      if (result == ConnectivityResult.none) {
        if (mounted) {
          NoInternetDialog.show(context);
        }
      }
    });

    // Initial check
    ConnectivityService().hasInternet().then((hasInternet) {
      if (!hasInternet && mounted) {
        NoInternetDialog.show(context);
      }
    });
  }

  /// Called whenever the Flutter app lifecycle state changes.
  /// On [AppLifecycleState.paused] (user switched to another app or pressed Home)
  /// we automatically hand active foreground tasks off to WorkManager.
  Future<void> _onLifecycleStateChange(AppLifecycleState state) async {
    // Handle both paused (Home button) AND detached (swiped from Recents).
    // Without detached, removing the app from the recent-apps list kills the
    // foreground mapping run with no WorkManager handoff.
    if (state != AppLifecycleState.paused &&
        state != AppLifecycleState.detached) return;

    final tsm = TaskStateManager.instance;

    // ── Device mapping handoff ────────────────────────────────────────────
    if (tsm.hasActiveTask(ActiveTaskType.deviceMapping)) {
      debugPrint('[LIFECYCLE] App paused with device mapping running — handing off to WorkManager');

      // Signal the foreground run to stop gracefully.
      tsm.deviceMappingCancelNotifier?.value = true;
      tsm.endTask(ActiveTaskType.deviceMapping);

      // Schedule a WorkManager task with the same options the user selected.
      try {
        await CloudDataBackgroundService.scheduleDeviceMappingInBackground(
          includePhotos: tsm.deviceMappingIncludePhotos,
          includeVideos: tsm.deviceMappingIncludeVideos,
          includeDocuments: tsm.deviceMappingIncludeDocuments,
          mapHiddenFiles: tsm.deviceMappingMapHiddenFiles,
        );
        // Show a persistent notification so the user knows work continues.
        await DeviceMappingNotificationService.showBackgroundHandoffNotification();
        debugPrint('[LIFECYCLE] Device mapping handed off to WorkManager successfully');
      } catch (e) {
        debugPrint('[LIFECYCLE] Failed to schedule device mapping WorkManager task: $e');
      } finally {
        tsm.clearDeviceMappingOptions();
      }
    }

      // ── Cloud mapping handoff ─────────────────────────────────────────────
      if (tsm.hasActiveTask(ActiveTaskType.cloudMapping)) {
        debugPrint('[LIFECYCLE] App paused with cloud mapping running — handing off to WorkManager');

        // Ask the foreground run to stop at the next safe checkpoint.
        tsm.cloudMappingCancelNotifier?.value = true;
        tsm.endTask(ActiveTaskType.cloudMapping);

        try {
          // Schedule a manual cloud-mapping WorkManager task so the job
          // continues even if the foreground isolate is killed.
          await CloudDataBackgroundService.scheduleManualCloudMappingImmediate();
          // Ensure there is a persistent notification indicating work continues.
          await DeviceMappingNotificationService.startCloudMapping();
          debugPrint('[LIFECYCLE] Cloud mapping handed off to WorkManager successfully');
        } catch (e) {
          debugPrint('[LIFECYCLE] Failed to schedule cloud mapping WorkManager task: $e');
        } finally {
          tsm.clearCloudMappingOptions();
        }
      }
  }

  Future<void> _updateAccountState() async {
    await GoogleOAuth2AccountManager().loadAccounts();
    final accounts = GoogleOAuth2AccountManager().accounts;
    
    if (mounted) {
      setState(() {
        _hasAccounts = accounts.isNotEmpty;
        _checkingAccounts = false;
      });
    }
  }

  Future<void> _checkForExistingAccounts() async {
    try {
      await GoogleOAuth2AccountManager().loadAccounts();
      final accounts = GoogleOAuth2AccountManager().accounts;
      
      // Validate all accounts to ensure they're still working
      if (accounts.isNotEmpty) {
        // Temporarily disable aggressive validation to prevent unnecessary removal
        // await GoogleOAuth2AccountManager().validateAllAccounts();
        
        // Reload accounts after validation
        await GoogleOAuth2AccountManager().loadAccounts();
        final validatedAccounts = GoogleOAuth2AccountManager().accounts;
        
        if (validatedAccounts.isNotEmpty) {
          // Check and refresh tokens if needed
          for (final account in validatedAccounts) {
            try {
              final now = DateTime.now();
              final expiresAt = account.expiresAt;
              final timeUntilExpiry = expiresAt.difference(now);
              
              if (timeUntilExpiry.inMinutes < 10) {
                final refreshedAccount = await GoogleOAuth2AccountManager().refreshTokenIfNeeded(account);
                if (refreshedAccount != null) {
                  debugPrint('[DEBUG] Successfully refreshed token for ${account.email}');
                }
              }
            } catch (e) {
              debugPrint('[DEBUG] Error checking/refreshing token for ${account.email}: $e');
            }
          }
          
          await _updatePermissionState();
          
          setState(() {
            _hasAccounts = true;
            _checkingAccounts = false;
          });
          
          if (!_hasPermissions) {
            _requestMandatoryPermissions();
          }
        } else {
          setState(() {
            _hasAccounts = false;
            _checkingAccounts = false;
          });
        }
      } else {
        setState(() {
          _hasAccounts = false;
          _checkingAccounts = false;
        });
      }
    } catch (e) {
      debugPrint('[DEBUG] Error during account check: $e');
      setState(() {
        _hasAccounts = false;
        _checkingAccounts = false;
      });
    }
  }

  Future<void> _login() async {
    setState(() {
      _isSigningIn = true;
      _status = null;
    });
    
    await _checkForExistingAccounts();
    
    setState(() {
      _isSigningIn = false;
    });
  }

  Future<void> _updatePermissionState() async {
    final hasAll = await PermissionService.hasAllCriticalPermissions();
    if (mounted) {
      setState(() => _hasPermissions = hasAll);
    }
  }

  Future<void> _requestMandatoryPermissions() async {
    if (_isRequestingPermissions) return;
    setState(() => _isRequestingPermissions = true);

    bool photoGranted = await PermissionService.checkPhotoPermission();
    if (!photoGranted) {
      photoGranted = await PermissionService.requestPhotoPermission();
    }

    if (!photoGranted) {
      await _showMandatoryDialog(
        'Media Access Required',
        'Phozi cannot manage your photos without permission. Please allow access to photos.',
      );
      setState(() => _isRequestingPermissions = false);
      return;
    }

    bool notifyGranted = await PermissionService.requestNotificationPermission();
    if (!notifyGranted) {
      await _showMandatoryDialog(
        'Notifications Required',
        'Phozi uses notifications to keep you updated on backup progress. Please allow notifications.',
      );
      setState(() => _isRequestingPermissions = false);
      return;
    }

    bool batteryGranted = await PermissionService.isBatteryOptimizationIgnored();
    if (!batteryGranted) {
      batteryGranted = await PermissionService.requestIgnoreBatteryOptimization();
    }

    if (!batteryGranted) {
      await _showMandatoryDialog(
        'Background Access Required',
        'To ensure reliable scheduled backups, Phozi needs background battery access. Please choose "Unrestricted".',
      );
      setState(() => _isRequestingPermissions = false);
      return;
    }

    await _updatePermissionState();
    setState(() => _isRequestingPermissions = false);
  }

  Future<void> _showMandatoryDialog(String title, String content) async {
    if (!mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Try Again'),
          ),
        ],
      ),
    );
  }


  @override
  void dispose() {
    _lifecycleListener.dispose();

    _connectivitySub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingAccounts) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Checking accounts...'),
            ],
          ),
        ),
      );
    }
    if (_hasAccounts && _hasPermissions) {
      return const DashboardScreen();
    }
    if (_hasAccounts && !_hasPermissions) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.security, size: 64, color: Colors.blue),
              const SizedBox(height: 24),
              const Text(
                'Permissions Required',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 40),
                child: Text(
                  'Please grant all permissions to continue using Phozi.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.black54),
                ),
              ),
              const SizedBox(height: 32),
              ElevatedButton(
                onPressed: _requestMandatoryPermissions,
                child: const Text('Grant Permissions'),
              ),
            ],
          ),
        ),
      );
    }
    return LoginScreen(
      isSigningIn: _isSigningIn,
      onSignIn: _login,
      status: _status,
    );
  }
}