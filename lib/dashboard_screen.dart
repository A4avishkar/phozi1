import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:battery_plus/battery_plus.dart';


import 'services/dashboard_account_manager.dart';
import 'widgets/dashboard_tab_widget.dart';
import 'uploaded_photos_screen.dart';
import 'drive_analysis_dashboard.dart';
import 'widgets/clean_avatar_widget.dart';
import 'models/google_account.dart';
import 'screens/settings_screen.dart';

import 'screens/data_mapping_screen.dart';
import 'screens/device_duplicates_screen.dart';
import 'screens/backup_configs_screen.dart';
import 'smart_file_manager_screen.dart';
import 'services/cloud_data_background_service.dart';
import 'main.dart' show themeService;
import 'photo_collection_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  int _selectedIndex = 0;
  final DashboardAccountManager _accountManager = DashboardAccountManager();
  bool _isLoading = true;
  String _appVersion = '';
  String _deviceInfo = '';
  String _connectivityStatus = 'Unknown';
  String _batteryLevel = 'Unknown';
  
  bool get isDark => Theme.of(context).brightness == Brightness.dark;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _accountManager.addListener(_onAccountManagerChanged);
    _initializeDashboard();
  }

  void _onAccountManagerChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _accountManager.removeListener(_onAccountManagerChanged);
    _accountManager.dispose();
    super.dispose();
  }

  Future<void> _initializeDashboard() async {
    await _loadSystemInfo();
    await _accountManager.initialize();
    
    // Cloud mapping is now handled manually or via WorkManager schedule
    
    setState(() {
      _isLoading = false;
    });
  }

  Future<void> _loadSystemInfo() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      if (!mounted) return;
      _appVersion = packageInfo.version;

      final deviceInfo = DeviceInfoPlugin();
      if (Theme.of(context).platform == TargetPlatform.android) {
        final androidInfo = await deviceInfo.androidInfo;
        if (!mounted) return;
        _deviceInfo = '${androidInfo.brand} ${androidInfo.model}';
      } else if (Theme.of(context).platform == TargetPlatform.iOS) {
        final iosInfo = await deviceInfo.iosInfo;
        if (!mounted) return;
        _deviceInfo = '${iosInfo.name} ${iosInfo.model}';
      }

      final rawConnectivity = await Connectivity().checkConnectivity();
      final results = rawConnectivity is List<ConnectivityResult>
          ? rawConnectivity as List<ConnectivityResult>
          : [rawConnectivity as ConnectivityResult];
      _connectivityStatus = _getConnectivityString(
        results.isNotEmpty ? results.first : ConnectivityResult.none,
      );

      final battery = Battery();
      final batteryLevel = await battery.batteryLevel;
      if (!mounted) return;
      _batteryLevel = '$batteryLevel%';
    } catch (e) {
      debugPrint('Error loading system info: $e');
    }
  }

  String _getConnectivityString(ConnectivityResult result) {
    switch (result) {
      case ConnectivityResult.wifi:
        return 'WiFi';
      case ConnectivityResult.mobile:
        return 'Mobile';
      case ConnectivityResult.ethernet:
        return 'Ethernet';
      case ConnectivityResult.vpn:
        return 'VPN';
      case ConnectivityResult.bluetooth:
        return 'Bluetooth';
      case ConnectivityResult.other:
        return 'Other';
      case ConnectivityResult.none:
        return 'No Connection';
    }
  }


  Future<void> _refreshDashboard() async {
    await Future.wait([
      _loadSystemInfo(),
      _accountManager.refreshAccounts(),
    ]);
  }
      
  void _onTabChanged(int index) {
      setState(() {
      _selectedIndex = index;
      });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(),
      ),
    );
  }

    final width = MediaQuery.of(context).size.width;
    final useRail = width >= 900;

    return Scaffold(
      appBar: _buildAppBar(),
      body: useRail ? _buildBodyWithRail() : _buildBody(),
      bottomNavigationBar: _buildBottomNavigationBar(),
      drawer: useRail ? null : _buildDrawer(context),
    );
  }

  PreferredSizeWidget? _buildAppBar() {
    // Don't show AppBar for tabs that have their own AppBar
    // Drive (index 1), Mapping (index 3), and Photos (index 4) have their own AppBars
    if (_selectedIndex == 1 || _selectedIndex == 3 || _selectedIndex == 4) {
      return null;
    }
    
    return AppBar(
      elevation: 0,
      toolbarHeight: 48,
      backgroundColor: isDark ? const Color(0xFF1A1D2E) : Colors.white,
      foregroundColor: isDark ? Colors.white : Colors.black87,
      flexibleSpace: isDark 
        ? Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.black,
                  Color(0xFF2C2C2C),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          )
        : null,
      title: Text(
        _getTabTitle(),
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 20,
          letterSpacing: 0.5,
          color: isDark ? Colors.white : Colors.black87,
        ),
      ),
      iconTheme: IconThemeData(
        color: isDark ? Colors.white : Colors.black87,
      ),
    );
  }

  String _getTabTitle() {
    switch (_selectedIndex) {
      case 0:
        return 'Dashboard';
      case 1:
        return 'Drive';
      case 2:
        return 'Backup Schedules';
      case 3:
        return 'Mapping';
      default:
        return 'Dashboard';
    }
  }

  Widget _buildBody() {
    return IndexedStack(
      index: _selectedIndex,
              children: [
        DashboardTabWidget(
          accountManager: _accountManager,
          onAddAccount: _accountManager.addAccountFlow,
        ),
        DriveAnalysisDashboard(files: const [], accountManager: _accountManager),
        BackupConfigsScreen(),
        const DataMappingScreen(),
        // Side-only destination for Photos & Video (drawer / rail only)
        PhotoCollectionScreen(
          accounts: _accountManager.accounts,
        ),
      ],
    );
  }

  Widget _buildBodyWithRail() {
    return Row(
      children: [
        _buildNavigationRail(),
        const VerticalDivider(width: 1),
        Expanded(child: _buildBody()),
      ],
    );
  }

  Widget _buildNavigationRail() {
    // Include drawer-only items as rail destinations for desktop/tablet
    final destinations = const <NavigationRailDestination>[
      NavigationRailDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: Text('Dashboard')),
      NavigationRailDestination(icon: Icon(Icons.folder_outlined), selectedIcon: Icon(Icons.folder), label: Text('Drive')),
      NavigationRailDestination(icon: Icon(Icons.schedule_outlined), selectedIcon: Icon(Icons.schedule), label: Text('Backups')),
      NavigationRailDestination(icon: Icon(Icons.analytics_outlined), selectedIcon: Icon(Icons.analytics), label: Text('Mapping')),
      NavigationRailDestination(icon: Icon(Icons.photo_library_outlined), selectedIcon: Icon(Icons.photo_library), label: Text('Photos')),
    ];

    final bool extended = MediaQuery.of(context).size.width >= 1200;

    return NavigationRail(
      selectedIndex: _selectedIndex.clamp(0, destinations.length - 1),
      onDestinationSelected: (int index) {
        setState(() {
          _selectedIndex = index;
        });
      },
      labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.selected,
      extended: extended,
      useIndicator: true,
      leading: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Tooltip(
          message: 'Phozi',
          child: CircleAvatar(
            backgroundColor: Colors.transparent,
            radius: 24, // Increased
            child: Image.asset('assets/logo.png', width: 48, height: 48),
          ),
        ),
      ),
      trailing: Padding(
        padding: const EdgeInsets.all(8),
        child: extended
            ? SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _showLogoutDialog,
                  icon: const Icon(Icons.logout),
                  label: const Text('Logout all accounts'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              )
            : Tooltip(
                message: 'Logout all accounts',
                child: IconButton(
                  icon: const Icon(Icons.logout),
                  color: Colors.redAccent,
                  onPressed: _showLogoutDialog,
                ),
              ),
      ),
      destinations: destinations,
    );
  }

  Widget _buildBottomNavigationBar() {
    // Clamp index to valid range for bottom nav (0-3)
    // Indices 4-5 are drawer-only screens (Photo & Video, Advanced)
    final clampedIndex = _selectedIndex.clamp(0, 3);
    final bgColor = isDark ? const Color(0xFF1A1D2E) : Colors.white;
    
    return Container(
      color: bgColor,
      child: SafeArea(
        child: BottomNavigationBar(
          elevation: 0,
          type: BottomNavigationBarType.fixed,
          currentIndex: clampedIndex,
          onTap: _onTabChanged,
          selectedItemColor: Colors.blue,
          unselectedItemColor: isDark ? Colors.grey.shade500 : Colors.grey,
          backgroundColor: bgColor,
          iconSize: 20,
          selectedFontSize: 11,
          unselectedFontSize: 11,
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.dashboard),
              label: 'Dashboard',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.folder),
              label: 'Drive',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.schedule_rounded),
              label: 'Backups',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.analytics),
              label: 'Mapping',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDrawer(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final drawerWidth = MediaQuery.of(context).size.width >= 600 ? 304.0 : MediaQuery.of(context).size.width * 0.8;
    
    return Drawer(
      width: drawerWidth,
      child: ClipRRect(
        borderRadius: const BorderRadius.only(
          topRight: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
        child: Container(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    // Modern Header with Gradient
                    Container(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            Colors.black,
                            Color(0xFF2C2C2C),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.3),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Uploading character image - centered and larger
                          Center(
                            child: Image.asset(
                              'assets/logo.png',
                              width: 200, // Reduced from 260
                              height: 200,
                              fit: BoxFit.contain,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 8),

                    // Account Section
                    if (_accountManager.accounts.isEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Colors.green.shade50, Colors.green.shade100],
                            ),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.green.shade200),
                          ),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            leading: Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.green,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(Icons.login, color: Colors.white, size: 24),
                            ),
                            title: const Text(
                              'Login to Google',
                              style: TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: const Text(
                              'Get started with your account',
                              style: TextStyle(fontSize: 12),
                            ),
                            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                            onTap: () {
                              Navigator.pop(context);
                              _showLoginDialog();
                            },
                          ),
                        ),
                      ),
                    ] else ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                        child: Text(
                          'ACCOUNT',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                      _buildModernMenuItem(
                        icon: Icons.account_circle_rounded,
                        iconColor: Colors.blue,
                        title: 'Account Management',
                        subtitle: '${_accountManager.accounts.length} account(s)',
                        onTap: () {
                          Navigator.pop(context);
                          _showAccountManagement(context);
                        },
                      ),
                      _buildModernMenuItem(
                        icon: Icons.person_add_rounded,
                        iconColor: Colors.green,
                        title: 'Add Account',
                        subtitle: 'Connect another account',
                        onTap: () async {
                          Navigator.pop(context);
                          await _accountManager.addAccountFlow();
                          setState(() {});
                        },
                      ),
                    ],

                    const SizedBox(height: 8),
                    Divider(height: 1, color: Colors.grey.shade300),
                    const SizedBox(height: 8),

                    // Navigation Section
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: Text(
                        'NAVIGATION',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                    _buildModernMenuItem(
                      icon: Icons.dashboard_rounded,
                      iconColor: Colors.blue,
                      title: 'Dashboard',
                      isSelected: _selectedIndex == 0,
                      onTap: () {
                        _onTabChanged(0);
                        Navigator.pop(context);
                      },
                    ),
                    _buildModernMenuItem(
                      icon: Icons.photo_library_rounded,
                      iconColor: Colors.purple,
                      title: 'Photo & Video',
                      isSelected: _selectedIndex == 4,
                      onTap: () {
                        setState(() { _selectedIndex = 4; });
                        Navigator.pop(context);
                      },
                    ),
                    _buildModernMenuItem(
                      icon: Icons.folder_rounded,
                      iconColor: Colors.orange,
                      title: 'Drive',
                      isSelected: _selectedIndex == 1,
                      onTap: () {
                        _onTabChanged(1);
                        Navigator.pop(context);
                      },
                    ),
                    _buildModernMenuItem(
                      icon: Icons.schedule_rounded,
                      iconColor: Colors.cyan,
                      title: 'Backups',
                      isSelected: _selectedIndex == 2,
                      onTap: () {
                        _onTabChanged(2);
                        Navigator.pop(context);
                      },
                    ),

                    const SizedBox(height: 8),
                    Divider(height: 1, color: Colors.grey.shade300),
                    const SizedBox(height: 8),

                    // Tools Section
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: Text(
                        'TOOLS',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                    _buildModernMenuItem(
                      icon: Icons.find_in_page_rounded,
                      iconColor: Colors.orange,
                      title: 'Duplicates',
                      subtitle: 'Find duplicate files',
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const DeviceDuplicatesScreen(),
                          ),
                        );
                      },
                    ),
                    _buildModernMenuItem(
                      icon: Icons.cleaning_services_rounded,
                      iconColor: Colors.red,
                      title: 'Cleanup',
                      subtitle: 'Smart file manager',
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const SmartFileManagerScreen(),
                          ),
                        );
                      },
                    ),


                    const SizedBox(height: 8),
                    Divider(height: 1, color: Colors.grey.shade300),
                    const SizedBox(height: 8),

                    // Settings Section
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: Text(
                        'MORE',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                    _buildModernMenuItem(
                      icon: Icons.settings_rounded,
                      iconColor: Colors.blueGrey,
                      title: 'Settings',
                      onTap: () {
                        Navigator.pop(context);
                        _showSettings(context);
                      },
                    ),
                    _buildModernMenuItem(
                      icon: Icons.help_rounded,
                      iconColor: Colors.indigo,
                      title: 'Help & Support',
                      onTap: () {
                        Navigator.pop(context);
                        _showHelpSupport(context);
                      },
                    ),
                    _buildModernMenuItem(
                      icon: Icons.info_rounded,
                      iconColor: Colors.lightBlue,
                      title: 'About',
                      onTap: () {
                        Navigator.pop(context);
                        _showAboutDialog();
                      },
                    ),

                    const SizedBox(height: 8),
                    Divider(height: 1, color: isDark ? Colors.white10 : Colors.grey.shade300),
                    const SizedBox(height: 8),

                    // Theme Section
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: Text(
                        'APPEARANCE',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                    ListenableBuilder(
                      listenable: themeService,
                      builder: (context, _) {
                        return _buildModernMenuItem(
                          icon: themeService.isDarkMode ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                          iconColor: themeService.isDarkMode ? Colors.amber : Colors.blue,
                          title: themeService.isDarkMode ? 'Dark Mode' : 'Light Mode',
                          subtitle: 'Toggle app theme',
                          onTap: () {
                            themeService.toggleTheme();
                          },
                        );
                      },
                    ),
                    
                    // Logout Section
                    const SizedBox(height: 8),
                    Divider(height: 1, color: Colors.grey.shade300),
                    const SizedBox(height: 8),
                    
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
                          _showLogoutDialog();
                        },
                        icon: const Icon(Icons.logout_rounded, size: 20),
                        label: const Text(
                          'Logout All Accounts',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red.shade500,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 52),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          elevation: 2,
                          shadowColor: Colors.red.withValues(alpha: 0.3),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildModernMenuItem({
    required IconData icon,
    required Color iconColor,
    required String title,
    String? subtitle,
    bool isSelected = false,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: isSelected 
                  ? iconColor.withValues(alpha: 0.1) 
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: isSelected
                  ? Border.all(color: iconColor.withValues(alpha: 0.3), width: 1)
                  : null,
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: isSelected 
                        ? iconColor 
                        : iconColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    icon,
                    color: isSelected ? Colors.white : iconColor,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                          color: isSelected ? iconColor : (isDark ? Colors.grey.shade300 : Colors.grey.shade800),
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (isSelected)
                  Icon(
                    Icons.chevron_right_rounded,
                    color: iconColor,
                    size: 20,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showAboutDialog() {
    showAboutDialog(
      context: context,
      applicationName: 'Phozi',
      applicationVersion: _appVersion,
      applicationIcon: Image.asset('assets/logo.png', width: 80, height: 80),
                children: [
        Text('Device: $_deviceInfo'),
        Text('Connectivity: $_connectivityStatus'),
        Text('Battery: $_batteryLevel'),
        
      ],
    );
  }

  void _showSettings(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SettingsScreen(
          accountManager: _accountManager,
          onShowAccountManagement: () => _showAccountManagement(context),
          appVersion: _appVersion,
          deviceInfo: _deviceInfo,
          connectivityStatus: _connectivityStatus,
          batteryLevel: _batteryLevel,
        ),
      ),
    );
  }

  void _showHelpSupport(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Help & Support'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.book),
                title: const Text('User Guide'),
                onTap: () {
                  Navigator.pop(context);
                  _showUserGuide(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.question_answer),
                title: const Text('FAQ'),
                onTap: () {
                  Navigator.pop(context);
                  _showFAQ(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.contact_support),
                title: const Text('Contact Support'),
                onTap: () {
                  Navigator.pop(context);
                  _showContactSupport(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.bug_report),
                title: const Text('Report Bug'),
                onTap: () {
                  Navigator.pop(context);
                  _showBugReport(context);
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showAccountManagement(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        height: MediaQuery.of(context).size.height * 0.7,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E2235) : Colors.white,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(28),
            topRight: Radius.circular(28),
          ),
        ),
        child: Column(
          children: [
            // Drag Handle
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: isDark ? Colors.white24 : Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 24),

            // Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  Text(
                    'Account Management',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : Colors.grey.shade900,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${_accountManager.accounts.length} active',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.blue.shade300 : Colors.blue.shade700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Account List
            Expanded(
              child: _accountManager.accounts.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.person_off_rounded, size: 64, color: Colors.grey.shade300),
                          const SizedBox(height: 16),
                          Text(
                            'No accounts connected',
                            style: TextStyle(color: isDark ? Colors.grey.shade400 : Colors.grey.shade600, fontSize: 16),
                          ),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: _accountManager.accounts.length,
                      separatorBuilder: (context, index) => Divider(height: 1, color: isDark ? Colors.white10 : Colors.grey.shade100),
                      itemBuilder: (context, index) {
                        final account = _accountManager.accounts[index];
                        return Container(
                          decoration: BoxDecoration(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: ListTile(
                            contentPadding: const EdgeInsets.all(12),
                            leading: CleanAvatar(
                              account: account,
                              radius: 24,
                            ),
                            title: Text(
                              account.displayName.isNotEmpty ? account.displayName : 'Google User',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                account.email,
                                style: TextStyle(color: isDark ? Colors.grey.shade400 : Colors.grey.shade600, fontSize: 13),
                              ),
                            ),
                            trailing: IconButton(
                              icon: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.red.withValues(alpha: 0.1),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(Icons.delete_sweep_rounded,
                                    color: Colors.red.shade400, size: 20),
                              ),
                              onPressed: () =>
                                  _confirmRemoveAccount(context, account),
                            ),
                          ),
                        );
                      },
                    ),
            ),

            // Footer / Add Account
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, size: 20),
                      label: const Text('Close'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        side: BorderSide(color: isDark ? Colors.white10 : Colors.grey.shade300),
                        foregroundColor: isDark ? Colors.grey.shade300 : Colors.grey.shade800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        Navigator.pop(context);
                        await _accountManager.addAccountFlow();
                        setState(() {});
                      },
                      icon: const Icon(Icons.add_rounded, size: 20),
                      label: const Text('Add New'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue.shade600,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmRemoveAccount(BuildContext context, GoogleAccount account) async {
    final bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('Remove Account?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.warning_amber_rounded, size: 48, color: Colors.orange),
            const SizedBox(height: 16),
            Text(
              'This will disconnect the account from Phozi. You can always add it back later.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 14,
                  color: isDark ? Colors.grey.shade400 : Colors.blueGrey),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade100,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  CleanAvatar(account: account, radius: 16),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      account.email,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: isDark ? Colors.white : Colors.black,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Cancel', style: TextStyle(color: Colors.grey.shade600)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade600,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _accountManager.removeAccount(account);
      if (context.mounted) {
        Navigator.pop(context); // Close the bottom sheet
        _refreshDashboard();
      }
    }
  }





  void _showUserGuide(BuildContext context) {
    _showComingSoon(context, 'User Guide');
  }

  void _showFAQ(BuildContext context) {
    _showComingSoon(context, 'FAQ');
  }

  void _showContactSupport(BuildContext context) {
    _showComingSoon(context, 'Contact Support');
  }

  void _showBugReport(BuildContext context) {
    _showComingSoon(context, 'Report Bug');
  }

  void _showComingSoon(BuildContext context, String title) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: const Text('This feature is coming soon in a future update.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }



  void _showLoginDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Google Account Login'),
        content: const Text(
          'To use Phozi app features, you need to authenticate with your Google account. '
          'This will allow you to access Google Photos and Google Drive.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              _navigateToLogin();
            },
            child: const Text('Continue to Login'),
          ),
        ],
      ),
    );
  }

  void _navigateToLogin() async {
    // Use the account manager's add account flow
    await _accountManager.addAccountFlow();
    setState(() {
      // Refresh UI after account addition
    });
  }



  void _showLogoutDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Logout'),
        content: const Text(
          'Are you sure you want to logout from all Google accounts? '
          'You will need to login again to access Google Photos and Drive features.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(context);
              await _logoutAllAccounts();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.white,
            ),
            child: const Text('Logout'),
          ),
        ],
      ),
    );
  }

  Future<void> _logoutAllAccounts() async {
    try {
      // Clear all accounts from the account manager
      await _accountManager.clearAllAccounts();
      
      // Refresh the dashboard
      setState(() {
        // Trigger a rebuild to show updated account status
      });
      
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Successfully logged out from all accounts'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error logging out: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
}
