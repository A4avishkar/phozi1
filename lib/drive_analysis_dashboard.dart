import 'package:flutter/material.dart';
import 'models/drive_file.dart';
import 'package:flutter/foundation.dart';
import 'package:fl_chart/fl_chart.dart';
import 'drive_screen.dart'; // for DriveFile and DriveScreen
import 'models/google_account.dart';
import 'services/google_oauth2_account_manager.dart';
import 'services/google_api_service.dart';
import 'services/google_drive_service.dart';
import 'widgets/clean_avatar_widget.dart';
import 'services/dashboard_account_manager.dart';

class DriveAnalysisDashboard extends StatefulWidget {
  final List<DriveFile> files;
  final DashboardAccountManager? accountManager;
  const DriveAnalysisDashboard({super.key, required this.files, this.accountManager});

  @override
  State<DriveAnalysisDashboard> createState() => _DriveAnalysisDashboardState();
}

class _DriveAnalysisDashboardState extends State<DriveAnalysisDashboard>
    with TickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  VoidCallback? _accountListener;
  
  bool get isDark => Theme.of(context).brightness == Brightness.dark;

  String? _selectedAccountEmail;
  final Set<String> _selectedAccountEmails = <String>{};
  List<GoogleAccount> _accounts = [];
  final Map<String, Map<String, dynamic>> _storageQuotas = {};
// _isLoadingQuotas removed
  bool _isLoadingFiles = false;
  List<DriveFile> _files = [];
  String? _filesError;
  List<String> _lastFetchedAccountEmails = [];
  
  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 1200),
      vsync: this,
    );
    
    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeInOut,
    ));
    
    final mgr = widget.accountManager;
    if (mgr != null) {
      final listener = () { _syncFromAccountManager(); };
      _accountListener = listener;
      mgr.addListener(listener);
      _syncFromAccountManager();
    } else {
      _loadAccounts();
    }
    _animationController.forward();
  }

  @override
  void dispose() {
    _animationController.dispose();
    final mgr = widget.accountManager;
    final listener = _accountListener;
    if (mgr != null && listener != null) {
      mgr.removeListener(listener);
    }
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    debugPrint('[DASHBOARD] Loading accounts...');
    await GoogleOAuth2AccountManager().loadAccounts();
    final loadedAccounts = GoogleOAuth2AccountManager().accounts;
    debugPrint('[DASHBOARD] Loaded ${loadedAccounts.length} accounts: ${loadedAccounts.map((a) => a.email).toList()}');
    setState(() {
      _accounts = loadedAccounts;
    });
    debugPrint('[DASHBOARD] Set state with ${_accounts.length} accounts');
    await _loadDriveFiles(force: true);
    _loadStorageQuotas();
  }

  void _syncFromAccountManager() {
    final mgr = widget.accountManager;
    if (mgr == null) return;
    final loadedAccounts = mgr.accounts;
    
    // Check if account list has actually changed to prevent redundant fetches
    final currentEmails = loadedAccounts.map((a) => a.email).toList();
    currentEmails.sort();
    final lastEmails = List<String>.from(_lastFetchedAccountEmails)..sort();
    
    final bool accountsChanged = currentEmails.length != lastEmails.length || 
        !listEquals(currentEmails, lastEmails);

    debugPrint('[DASHBOARD] Sync from DashboardAccountManager: ${loadedAccounts.length} accounts. Changed: $accountsChanged');
    
    setState(() {
      _accounts = loadedAccounts;
    });

    if (accountsChanged) {
      _loadDriveFiles();
      _loadStorageQuotas();
    }
  }

  Future<void> _loadDriveFiles({bool force = false}) async {
    final currentEmails = _accounts.map((a) => a.email).toList();
    
    if (!force && _files.isNotEmpty) {
      // Guard against redundant fetching if not forced and we already have data
      // This is especially important when listeners fire multiple times
      final lastEmails = List<String>.from(_lastFetchedAccountEmails)..sort();
      final sortedCurrent = List<String>.from(currentEmails)..sort();
      if (listEquals(sortedCurrent, lastEmails)) {
        debugPrint('[DASHBOARD] Skipping Drive file fetch - already loaded for these accounts');
        return;
      }
    }

    setState(() {
      _isLoadingFiles = true;
      _filesError = null;
      // Don't clear _files if we might skip, but here we are committed to fetching
      _files = [];
    });
    
    _lastFetchedAccountEmails = currentEmails;
    try {
      final api = GoogleDriveService();
      final List<DriveFile> collected = [];
      String? firstError;
      for (final account in _accounts) {
        try {
          final raw = await api.getDriveFiles(account);
          for (final item in raw) {
            collected.add(DriveFile.fromJson(item, account.email));
          }
        } catch (e) {
          firstError ??= 'Some accounts failed to load: $e';
        }
      }
      setState(() {
        _files = collected;
      });
      
      if (firstError != null) {
        debugPrint('[DASHBOARD] Drive fetch partial error: $firstError');
      }
    } catch (e) {
      debugPrint('[DASHBOARD] Failed to load Drive files: $e');
    } finally {
      setState(() {
        _isLoadingFiles = false;
      });
    }
  }



  Future<void> _loadStorageQuotas() async {
    setState(() {
    });
    
    try {
      final apiService = GoogleDriveService();
      for (final account in _accounts) {
        try {
          final quota = await apiService.getDriveStorageQuota(account);
          setState(() {
            _storageQuotas[account.email] = quota;
          });
        } catch (e) {
          debugPrint('[DASHBOARD] Failed to load quota for ${account.email}: $e');
        }
      }
    } catch (e) {
      debugPrint('[DASHBOARD] Error loading storage quotas: $e');
    } finally {
      setState(() {
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final filteredFiles = _getFilteredFiles();
    final stats = _calculateStorageStats(filteredFiles);
    
    debugPrint('[DASHBOARD] Building with ${filteredFiles.length} files');
    debugPrint('[DASHBOARD] Accounts available: ${_accounts.length}');
    debugPrint('[DASHBOARD] Stats: $stats');
    
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        toolbarHeight: 48.0,
        title: Text(
          'Drive Analysis',
          style: const TextStyle(color: Colors.white, fontSize: 18.0),
        ),
        backgroundColor: isDark ? const Color(0xFF1A1D2E) : const Color(0xFF3F51B5), // Indigo 500
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: TextButton.icon(
              icon: const Icon(Icons.folder_open, color: Colors.white),
              label: const Text('Open Drive', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (context) => DriveScreen()),
                );
              },
            ),
          ),
        ],
      ),
      body: FadeTransition(
        opacity: _fadeAnimation,
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: () async {
              debugPrint('[DASHBOARD] Pull-to-refresh forced');
              final mgr = widget.accountManager;
              if (mgr != null) {
                await mgr.refreshAccounts();
                await _loadDriveFiles(force: true);
                await _loadStorageQuotas();
              } else {
                await _loadAccounts();
              }
            },
            child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_isLoadingFiles)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            // Removed inline error display as it is now shown in a popup
            // Removed wide CTA; AppBar action provides entry to Drive
            _buildAccountAvatars(),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _buildStorageOverview(stats),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _buildStorageBreakdownPager(stats),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _buildFileTypeBreakdown(stats),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _buildQuickStats(stats),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _buildSharedInfoCard(),
            ),
          ],
        ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildAccountAvatars() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    debugPrint('[DASHBOARD] Building account avatars with ${_accounts.length} accounts');
    if (_accounts.isEmpty) {
      debugPrint('[DASHBOARD] No accounts available, showing loading/empty state');
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Select Account',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.blue.shade200 : const Color(0xFF1A237E),
              ),
            ),
            const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
                color: isDark ? const Color(0xFF151821) : Colors.grey.shade100,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: isDark ? Colors.white10 : Colors.grey.shade300),
            ),
            child: Row(
              children: [
                Icon(Icons.person, color: Colors.grey.shade600),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _isLoadingFiles ? 'Loading accounts...' : 'No accounts found. Please add Google accounts first.',
                    style: TextStyle(
                        color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
  
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text(
          'Select Account',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: isDark ? Colors.blue.shade200 : const Color(0xFF1A237E),
          ),
        ),
      ),
      const SizedBox(height: 12),
      // Make horizontally scrollable if many accounts
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
              // "All" option
              _buildAvatarWithTickIcon(
                account: null,
                label: 'All',
                isSelected: _selectedAccountEmails.isEmpty,
                onTap: () {
                  setState(() {
                    _selectedAccountEmails.clear();
                  });
                },
              ),
              const SizedBox(width: 16),
              // Individual account avatars
              ..._accounts.map((account) {
                final isSelected = _selectedAccountEmails.contains(account.email);
                return Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: _buildAvatarWithTickIcon(
                    account: account,
                    label: account.displayName.isNotEmpty 
                        ? account.displayName 
                        : account.email.split('@')[0],
                    isSelected: isSelected,
                    onTap: () {
                      setState(() {
                        if (isSelected) {
                          _selectedAccountEmails.remove(account.email);
                        } else {
                          _selectedAccountEmails.add(account.email);
                        }
                      });
                    },
                  ),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAvatarWithTickIcon({
    required GoogleAccount? account,
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Stack(
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSelected ? (isDark ? Colors.blue.shade300 : const Color(0xFF1A237E)) : (isDark ? Colors.grey.shade700 : Colors.grey.shade300),
                    width: isSelected ? 3 : 2,
                  ),
                  boxShadow: isSelected ? [
                    BoxShadow(
                      color: const Color(0xFF1A237E).withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ] : null,
                ),
                child: CleanAvatar(
                  account: account,
                  radius: 32,
                  backgroundColor: isDark ? Colors.white12 : Colors.grey.shade200,
                  textColor: isSelected ? (isDark ? Colors.blue.shade200 : const Color(0xFF1A237E)) : (isDark ? Colors.white70 : Colors.blueGrey),
                  fallbackImageAsset: account == null ? 'assets/ogo.png' : null,
                ),
              ),
              if (isSelected)
                Positioned(
                  bottom: 0,
                  right: 0,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.blue.shade400 : const Color(0xFF1A237E),
                      shape: BoxShape.circle,
                      border: Border.all(color: isDark ? Colors.black : Colors.white, width: 1),
                    ),
                    child: const Icon(
                      Icons.check,
                      color: Colors.white,
                      size: 10,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isSelected ? (isDark ? Colors.blue.shade200 : const Color(0xFF1A237E)) : (isDark ? Colors.grey.shade400 : Colors.grey.shade600),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildStorageOverview(Map<String, dynamic> stats) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Aggregate quota across selected accounts (or all if none selected)
    int totalQuota = 0;
    int usedQuota = 0;
    final int accountCount = _selectedAccountEmails.isEmpty ? _accounts.length : _selectedAccountEmails.length;
    final Iterable<Map<String, dynamic>> selectedQuotas = _selectedAccountEmails.isEmpty
        ? _storageQuotas.values
        : _selectedAccountEmails.map((e) => _storageQuotas[e]).where((q) => q != null).cast<Map<String, dynamic>>();
    for (final quota in selectedQuotas) {
      totalQuota += int.tryParse(quota['limit']?.toString() ?? '0') ?? 0;
      usedQuota += int.tryParse(quota['usage']?.toString() ?? '0') ?? 0;
    }
    
    // Use file sizes as used storage if quota is not available
    final fileUsedSize = stats['totalSize'] as int;
    final actualUsedSize = usedQuota > 0 ? usedQuota : fileUsedSize;
    final actualTotalSize = totalQuota > 0 ? totalQuota : fileUsedSize;
    final percentage = actualTotalSize > 0 ? (actualUsedSize / actualTotalSize * 100) : 0.0;
    
    debugPrint('[DASHBOARD] Storage overview - Quota: $totalQuota, Used: $usedQuota, File Size: $fileUsedSize, Percentage: $percentage');
    
    return Card(
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isDark
              ? [const Color(0xFF1A1D2E), const Color(0xFF0F1117)]
              : [const Color(0xFF1A237E), const Color(0xFF3949AB)],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.storage,
                    color: Colors.white,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _selectedAccountEmails.isEmpty ? 'Total Storage' : 'Selected Accounts Storage',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'Accounts: $accountCount',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                        Text(
                          '${_formatFileSize(actualUsedSize)} / ${_formatFileSize(actualTotalSize)}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${percentage.toStringAsFixed(1)}%',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              LinearProgressIndicator(
                value: percentage / 100,
                backgroundColor: Colors.white.withValues(alpha: 0.3),
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                minHeight: 8,
              ),
            ],
          ),
        ),
      ),
    );
  }

// Unused _buildStorageDonut removed

  Widget _buildDonutLegend(int driveUsed, int otherUsed, int unused, int total) {
    List<Widget> items = [];
    if (driveUsed > 0) {
      final pct = total > 0 ? (driveUsed / total * 100) : 0.0;
      items.add(_legendPill('Drive', const Color(0xFF2196F3), '${_formatFileSize(driveUsed)}\n${pct.toStringAsFixed(1)}%'));
    }
    if (otherUsed > 0) {
      final pct = total > 0 ? (otherUsed / total * 100) : 0.0;
      items.add(_legendPill('GPhotos, Gmail etc', const Color(0xFF8E24AA), '${_formatFileSize(otherUsed)}\n${pct.toStringAsFixed(1)}%'));
    }
    if (unused > 0) {
      final pct = total > 0 ? (unused / total * 100) : 0.0;
      items.add(_legendPill('Unused', const Color(0xFFE0E0E0), '${_formatFileSize(unused)}\n${pct.toStringAsFixed(1)}%'));
    }
    return Wrap(spacing: 8, runSpacing: 8, children: items);
  }

  Widget _buildStorageBreakdownPager(Map<String, dynamic> stats) {
    final fileTypes = stats['fileTypes'] as Map<String, int>;
    final fileTotalSize = stats['totalSize'] as int;

    int totalQuota = 0;
    int usedQuota = 0;
    int driveUsed = 0;
    final Iterable<Map<String, dynamic>> selectedQuotas = _selectedAccountEmails.isEmpty
        ? _storageQuotas.values
        : _selectedAccountEmails.map((e) => _storageQuotas[e]).where((q) => q != null).cast<Map<String, dynamic>>();
    for (final quota in selectedQuotas) {
      totalQuota += int.tryParse(quota['limit']?.toString() ?? '0') ?? 0;
      usedQuota += int.tryParse(quota['usage']?.toString() ?? '0') ?? 0;
      driveUsed += int.tryParse(quota['usageInDrive']?.toString() ?? '0') ?? 0;
    }

    final fallbackDriveUsed = fileTotalSize;
    final actualTotalSize = totalQuota > 0 ? totalQuota : (fileTotalSize == 0 ? 1 : fileTotalSize);
    final actualUsedSize = usedQuota > 0 ? usedQuota : fileTotalSize;
    final actualDriveUsed = driveUsed > 0 ? driveUsed : fallbackDriveUsed;
    final otherUsed = (actualUsedSize - actualDriveUsed).clamp(0, actualTotalSize);
    final unused = (actualTotalSize - actualUsedSize).clamp(0, actualTotalSize);

    Widget page1() {
      final List<PieChartSectionData> sections = [
        if (actualDriveUsed > 0)
          PieChartSectionData(color: const Color(0xFF2196F3), value: actualDriveUsed.toDouble(), title: '', radius: 54),
        if (otherUsed > 0)
          PieChartSectionData(color: const Color(0xFF8E24AA), value: otherUsed.toDouble(), title: '', radius: 54),
        if (unused > 0)
          PieChartSectionData(color: const Color(0xFFE0E0E0), value: unused.toDouble(), title: '', radius: 54),
      ];
      return Row(
        children: [
          Expanded(
            flex: 2,
            child: Stack(
              alignment: Alignment.center,
              children: [
                PieChart(
                  PieChartData(
                    sections: sections,
                    sectionsSpace: 2,
                    centerSpaceRadius: 40,
                    startDegreeOffset: -90,
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_formatFileSize(actualUsedSize), style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black)),
                    Text('of ${_formatFileSize(actualTotalSize)}', style: TextStyle(fontSize: 11, color: isDark ? Colors.grey.shade400 : Colors.grey.shade600)),
                    const SizedBox(height: 4),
                    Text('Drive ${_formatFileSize(actualDriveUsed)}', style: TextStyle(fontSize: 10, color: isDark ? Colors.grey.shade500 : Colors.grey.shade600)),
                    Text('Other ${_formatFileSize(otherUsed)}', style: TextStyle(fontSize: 10, color: isDark ? Colors.grey.shade500 : Colors.grey.shade600)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: SingleChildScrollView(
              child: _buildDonutLegend(actualDriveUsed, otherUsed, unused, actualTotalSize),
            ),
          ),
        ],
      );
    }

    Widget page2() {
      final entries = fileTypes.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

      final List<PieChartSectionData> sections = [];
      final List<Widget> legend = [];
      for (final e in entries) {
        if (e.value <= 0) continue;
        final color = _getFileTypeColor(e.key);
        final actualFileSize = e.value.toDouble(); // Use actual file size, not scaled
        sections.add(PieChartSectionData(color: color, value: actualFileSize, title: '', radius: 54));

        final percentOfTotal = actualTotalSize > 0 ? (actualFileSize / actualTotalSize * 100) : 0.0;
        legend.add(_legendPill(
          _getFileTypeDisplayName(e.key),
          color,
          '${_formatFileSize(actualFileSize.toInt())}\n${percentOfTotal.toStringAsFixed(1)}%'
        ));
      }

      return Row(
        children: [
          Expanded(
            flex: 2,
            child: Stack(
              alignment: Alignment.center,
              children: [
                PieChart(
                  PieChartData(
                    sections: sections,
                    sectionsSpace: 2,
                    centerSpaceRadius: 40,
                    startDegreeOffset: -90,
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Drive Components', style: TextStyle(fontSize: 11, color: isDark ? Colors.grey.shade400 : Colors.grey.shade600)),
                    Text(_formatFileSize(fileTotalSize), style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: isDark ? Colors.white : Colors.black)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: SingleChildScrollView(
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: legend,
              ),
            ),
          ),
        ],
      );
    }

    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Storage Breakdown',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.blue.shade100 : const Color(0xFF1A237E),
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: isDark ? Colors.blue.withValues(alpha: 0.2) : const Color(0xFFE8EAF6), borderRadius: BorderRadius.circular(999)),
                  child: Text('Swipe ▶', style: TextStyle(fontSize: 11, color: isDark ? Colors.blue.shade200 : const Color(0xFF1A237E), fontWeight: FontWeight.w600)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 220,
              child: PageView(
                children: [
                  page1(),
                  page2(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _legendPill(String label, Color color, String right) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      constraints: const BoxConstraints(maxWidth: 300),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontWeight: FontWeight.w600, color: isDark ? color.withValues(alpha: 0.9) : color.darken(), fontSize: 11),
                  softWrap: true,
                  maxLines: 2,
                ),
                const SizedBox(height: 2),
                ...right.split('\n').map((line) => Text(
                    line,
                    style: TextStyle(fontSize: 10, color: isDark ? Colors.white70 : Colors.black87),
                    softWrap: true,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  )),
              ],
            ),
          ),
        ],
      ),
    );
  }
 

  Widget _buildFileTypeBreakdown(Map<String, dynamic> stats) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fileTypes = stats['fileTypes'] as Map<String, int>;
    final fileTypeCounts = (stats['fileTypeCounts'] as Map<String, int>? ) ?? const {};
    // Build owned vs shared counts map for display like 2+1
    final Map<String, int> sharedCounts = {};
    final Map<String, int> ownedCounts = {};
    for (final f in _getFilteredFiles()) {
      final type = _getFileType(f.mimeType);
      final isOwned = (f as dynamic).ownedByMe == true;
      if (isOwned) {
        ownedCounts[type] = (ownedCounts[type] ?? 0) + 1;
      } else {
        sharedCounts[type] = (sharedCounts[type] ?? 0) + 1;
      }
    }
    final fileTotalSize = stats['totalSize'] as int;
    
    // Get actual Google Drive quota
    int totalQuota = 0;
    int usedQuota = 0;
    
    if (_selectedAccountEmail != null) {
      // Single account selected
      final quota = _storageQuotas[_selectedAccountEmail];
      if (quota != null) {
        totalQuota = int.tryParse(quota['limit']?.toString() ?? '0') ?? 0;
        usedQuota = int.tryParse(quota['usage']?.toString() ?? '0') ?? 0;
      }
    } else {
      // All accounts - sum up quotas
      for (final quota in _storageQuotas.values) {
        totalQuota = totalQuota + (int.tryParse(quota['limit']?.toString() ?? '0') ?? 0);
        usedQuota = usedQuota + (int.tryParse(quota['usage']?.toString() ?? '0') ?? 0);
      }
    }
    
    // Use file sizes if quota is not available
    // actualUsedSize removed
    final actualTotalSize = totalQuota > 0 ? totalQuota : fileTotalSize;
    
    if (actualTotalSize == 0) return const SizedBox.shrink();

    final sortedTypes = fileTypes.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'File Type Drive Details',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.blue.shade100 : const Color(0xFF1A237E),
                ),
              ),
              const SizedBox(height: 16),
            ...sortedTypes.map((entry) {
              final percentage = actualTotalSize > 0 ? (entry.value / actualTotalSize * 100) : 0.0;
              final color = _getFileTypeColor(entry.key);
              final totalCount = fileTypeCounts[entry.key] ?? 0;
              final owned = ownedCounts[entry.key] ?? totalCount; // fallback
              final shared = sharedCounts[entry.key] ?? 0;
              
              return Padding(
                padding: const EdgeInsets.only(bottom: 12.0),
                child: Row(
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                _getFileTypeDisplayName(entry.key),
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  color: isDark ? Colors.white : Colors.black,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: color.withValues(alpha: 0.4)),
                                ),
                                child: Text(
                                  shared > 0 ? '$owned+$shared' : '$owned',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: color,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            '${_formatFileSize(entry.value)} (${percentage.toStringAsFixed(1)}%)',
                            style: TextStyle(
                              color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      _getFileTypeIcon(entry.key),
                      color: color,
                      size: 20,
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

// Unused _buildDriveComponentsCard removed

  Widget _buildQuickStats(Map<String, dynamic> stats) {
    final totalFiles = stats['totalFiles'] as int;
    final totalSize = stats['totalSize'] as int;
    final fileTypes = stats['fileTypes'] as Map<String, int>;
    
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Quick Stats',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.blue.shade100 : const Color(0xFF1A237E),
                ),
              ),
              const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _buildStatItem(
                    'Total Files',
                    totalFiles.toString(),
                    Icons.folder,
                    const Color(0xFF2196F3),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildStatItem(
                    'Total Size',
                    _formatFileSize(totalSize),
                    Icons.storage,
                    const Color(0xFF4CAF50),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _buildStatItem(
                    'File Types',
                    fileTypes.length.toString(),
                    Icons.category,
                    const Color(0xFFFF9800),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildStatItem(
                    'Avg File Size',
                    totalFiles > 0 ? _formatFileSize(totalSize ~/ totalFiles) : '0 B',
                    Icons.analytics,
                    const Color(0xFF9C27B0),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSharedInfoCard() {
    return Card(
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.info_outline, color: Colors.blue),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Shared Items Not Using Your Storage',
                    style: TextStyle(
                      fontWeight: FontWeight.bold, 
                      fontSize: 14,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Counts like 2+1 mean: 2 files are yours, +1 is shared with you and does not consume your Drive storage. Shared items are counted for totals but excluded from storage usage.',
                    style: TextStyle(fontSize: 12, color: isDark ? Colors.white70 : Colors.black87),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatItem(String label, String value, IconData icon, Color color) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

// Unused _buildPieChartLegend removed

// Unused methods removed to clean up code

  List<DriveFile> _getFilteredFiles() {
    debugPrint('[DASHBOARD] Total files available: ${_files.length}');
    debugPrint('[DASHBOARD] Selected account: $_selectedAccountEmail');
    
    List<DriveFile> filtered;
    if (_selectedAccountEmails.isEmpty) {
      filtered = _files;
      debugPrint('[DASHBOARD] Showing all files: ${filtered.length}');
    } else {
      filtered = _files.where((file) => _selectedAccountEmails.contains(file.accountEmail)).toList();
      debugPrint('[DASHBOARD] Showing files for selected accounts (${_selectedAccountEmails.length}): ${filtered.length}');
    }
    
    return filtered;
  }

  Map<String, dynamic> _calculateStorageStats(List<DriveFile> files) {
    int totalSize = 0;
    int totalFiles = files.length;
    final Map<String, int> fileTypes = {};
    final Map<String, int> fileTypeCounts = {};
    
    debugPrint('[DASHBOARD] Calculating stats for ${files.length} files');
    
    for (final file in files) {
      final size = file.size;
      // Exclude storage size of files not owned by me (shared with me)
      if (file.ownedByMe == false) {
        // count in type counts but do not add to totalSize
      } else {
        totalSize += size;
      }
      
      final fileType = _getFileType(file.mimeType);
      // Always count file types, but for size exclude non-owned files
      if (file.ownedByMe == false) {
        fileTypes[fileType] = (fileTypes[fileType] ?? 0) + 0;
        // Represent counts as "owned+shared" via later display; here keep numeric count separate
        fileTypeCounts[fileType] = (fileTypeCounts[fileType] ?? 0) + 1;
      } else {
        fileTypes[fileType] = (fileTypes[fileType] ?? 0) + size;
        fileTypeCounts[fileType] = (fileTypeCounts[fileType] ?? 0) + 1;
      }
      
    }
    
    // Calculate total storage (assuming 15GB per account for demo)
    final accountCount = _selectedAccountEmails.isEmpty ? _accounts.length : _selectedAccountEmails.length;
    final totalStorage = accountCount * 15 * 1024 * 1024 * 1024; // 15GB per account
    
    debugPrint('[DASHBOARD] Total files: $totalFiles, Total size: $totalSize, File types: $fileTypes');
    
    return {
      'totalSize': totalSize,
      'totalStorage': totalStorage,
      'usedSize': totalSize,
      'totalFiles': totalFiles,
      'fileTypes': fileTypes,
      'fileTypeCounts': fileTypeCounts,
    };
  }

  String _getFileType(String mimeType) {
    if (mimeType.startsWith('image/')) return 'images';
    if (mimeType.startsWith('video/')) return 'videos';
    if (mimeType.startsWith('audio/')) return 'audio';
    if (mimeType == 'application/pdf') return 'pdfs';
    if (mimeType.contains('document') || mimeType.contains('word') || mimeType.contains('excel') || mimeType.contains('powerpoint')) return 'documents';
    if (mimeType.startsWith('application/')) return 'applications';
    if (mimeType.contains('folder')) return 'folders';
    return 'other';
  }

  String _getFileTypeDisplayName(String fileType) {
    switch (fileType) {
      case 'images': return 'Images';
      case 'videos': return 'Videos';
      case 'audio': return 'Audio';
      case 'pdfs': return 'PDFs';
      case 'documents': return 'Documents';
      case 'applications': return 'Applications';
      case 'folders': return 'Folders';
      case 'other': return 'Other';
      default: return fileType;
    }
  }

  Color _getFileTypeColor(String fileType) {
    switch (fileType) {
      case 'images': return const Color(0xFF4CAF50);
      case 'videos': return const Color(0xFF673AB7); // Purple
      case 'audio': return const Color(0xFF9C27B0);
      case 'pdfs': return const Color(0xFFFF5722);
      case 'documents': return const Color(0xFF2196F3);
      case 'applications': return const Color(0xFFFF9800);
      case 'folders': return const Color(0xFFFFC107);
      case 'other': return const Color(0xFF607D8B);
      default: return const Color(0xFF9E9E9E);
    }
  }

  IconData _getFileTypeIcon(String fileType) {
    switch (fileType) {
      case 'images': return Icons.image;
      case 'videos': return Icons.video_file;
      case 'audio': return Icons.audio_file;
      case 'pdfs': return Icons.picture_as_pdf;
      case 'documents': return Icons.description;
      case 'applications': return Icons.apps;
      case 'folders': return Icons.folder;
      case 'other': return Icons.insert_drive_file;
      default: return Icons.file_present;
    }
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}  

// Helper structs and extensions must be top-level in Dart
// Helper classes removed if unused

extension _ColorShade on Color {
  Color darken([double amount = .2]) {
    assert(amount >= 0 && amount <= 1);
    final hsl = HSLColor.fromColor(this);
    final hslDark = hsl.withLightness((hsl.lightness - amount).clamp(0.0, 1.0));
    return hslDark.toColor();
  }
}