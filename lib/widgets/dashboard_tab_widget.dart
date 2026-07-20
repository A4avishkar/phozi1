import 'package:flutter/material.dart';
import '../services/dashboard_account_manager.dart';
import '../services/google_drive_service.dart';
import 'clean_avatar_widget.dart';

class DashboardTabWidget extends StatefulWidget {
  final DashboardAccountManager accountManager;
  final VoidCallback onAddAccount;

  const DashboardTabWidget({
    super.key,
    required this.accountManager,
    required this.onAddAccount,
  });

  @override
  State<DashboardTabWidget> createState() => _DashboardTabWidgetState();
}

class _DashboardTabWidgetState extends State<DashboardTabWidget> {
  Map<String, Map<String, dynamic>> _storageQuotas = {};
  bool _isLoadingQuotas = false;
  String? _selectedAccountEmail; // null = All accounts

  bool get isDark => Theme.of(context).brightness == Brightness.dark;

  @override
  void initState() {
    super.initState();
    widget.accountManager.addListener(_onAccountManagerChanged);
    _loadStorageQuotas();
  }

  @override
  void dispose() {
    widget.accountManager.removeListener(_onAccountManagerChanged);
    super.dispose();
  }

  void _onAccountManagerChanged() {
    if (mounted) {
      setState(() {});
      _loadStorageQuotas();
    }
  }

  Future<void> _loadStorageQuotas() async {
    if (widget.accountManager.accounts.isEmpty) return;
    setState(() => _isLoadingQuotas = true);
    try {
      final apiService = GoogleDriveService();
      final Map<String, Map<String, dynamic>> quotas = {};
      for (final account in widget.accountManager.accounts) {
        try {
          final quota = await apiService.getDriveStorageQuota(account);
          quotas[account.email] = quota;
        } catch (e) {
          // ignore per-account errors
        }
      }
      if (mounted) {
        setState(() {
          _storageQuotas = quotas;
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoadingQuotas = false);
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  @override
  Widget build(BuildContext context) {

    return RefreshIndicator(
      onRefresh: () async {
        await widget.accountManager.refreshAccounts();
        await _loadStorageQuotas();
      },
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
          gradient: isDark 
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFF121212),
                  const Color(0xFF1E1E1E),
                ],
              )
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFFF5F5F5),
                  Colors.white,
                  const Color(0xFFE0E0E0),
                ],
              ),
        ),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 16),
              // Welcome section
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Welcome to',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            color: isDark ? Colors.grey.shade400 : Colors.grey.shade700,
                          ),
                        ),
                        Text(
                          'Phozi',
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.grey.shade300 : Colors.black,
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Your Cloud Management Hub',
                          style: TextStyle(
                            fontSize: 14,
                            color: isDark ? Colors.white70 : Colors.grey.shade600,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Image.asset(
                    'assets/captain.png',
                    width: 140,
                    height: 140,
                    fit: BoxFit.contain,
                  ),
                ],
              ),
            ),

              const SizedBox(height: 20),

              // Connected Accounts section
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.people_rounded,
                      color: isDark ? Colors.grey.shade300 : Colors.black,
                      size: 24,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Connected Accounts',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : Colors.grey.shade800,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '(${widget.accountManager.accounts.length})',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: isDark ? Colors.grey.shade400 : Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              SizedBox(
                height: 110,
                // Removed padding so scroller can touch edges
                child: widget.accountManager.isLoadingAccounts
                    ? const Center(child: CircularProgressIndicator())
                    : widget.accountManager.accounts.isEmpty
                        ? _buildNoAccountsState()
                        : SingleChildScrollView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                            child: Row(
                              children: [
                                CleanAvatarRow(
                                  accounts: widget.accountManager.accounts,
                                  radius: 28,
                                  spacing: 16,
                                  showLabels: true,
                                  selectedEmail: _selectedAccountEmail,
                                  onAccountSelected: (email) {
                                    setState(() {
                                      // Tapping the same account or 'All' deselects
                                      _selectedAccountEmail = (_selectedAccountEmail == email) ? null : email;
                                    });
                                  },
                                  selectedBorderColor: isDark ? Colors.grey.shade300 : Colors.black,
                                  selectedBorderWidth: 2.0,
                                ),
                                // "Add account" tile
                                Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    InkWell(
                                      onTap: widget.onAddAccount,
                                      borderRadius: BorderRadius.circular(30),
                                      child: Container(
                                        width: 60,
                                        height: 60,
                                        decoration: BoxDecoration(
                                          color: isDark ? Colors.white12 : Colors.grey.shade200,
                                          borderRadius: BorderRadius.circular(30),
                                          border: Border.all(
                                            color: isDark ? Colors.white24 : Colors.grey.shade300,
                                            width: 2,
                                          ),
                                        ),
                                        child: Icon(
                                          Icons.add,
                                          color: isDark ? Colors.white70 : Colors.grey.shade600,
                                          size: 26,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Add',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
              ),

              const SizedBox(height: 20),

              // Storage Overview section
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _buildStorageOverview(),
              ),

              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNoAccountsState() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.account_circle_outlined, size: 48, color: isDark ? Colors.grey.shade600 : Colors.grey.shade400),
            const SizedBox(height: 12),
            Text(
              'No accounts connected',
              style: TextStyle(
                fontSize: 16,
                color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
              ),
            ),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              onPressed: widget.onAddAccount,
              icon: const Icon(Icons.add),
              label: const Text('Add Account'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStorageOverview() {
    final accounts = widget.accountManager.accounts;

    // Filter quotas based on selection
    int totalQuota = 0;
    int usedQuota = 0;
    int driveUsed = 0;

    if (_selectedAccountEmail != null) {
      final quota = _storageQuotas[_selectedAccountEmail];
      if (quota != null) {
        totalQuota = int.tryParse(quota['limit']?.toString() ?? '0') ?? 0;
        usedQuota = int.tryParse(quota['usage']?.toString() ?? '0') ?? 0;
        driveUsed = int.tryParse(quota['usageInDrive']?.toString() ?? '0') ?? 0;
      }
    } else {
      // Aggregate quota across all accounts
      for (final quota in _storageQuotas.values) {
        totalQuota += int.tryParse(quota['limit']?.toString() ?? '0') ?? 0;
        usedQuota += int.tryParse(quota['usage']?.toString() ?? '0') ?? 0;
        driveUsed += int.tryParse(quota['usageInDrive']?.toString() ?? '0') ?? 0;
      }
    }

    final double percentage = totalQuota > 0 ? (usedQuota / totalQuota * 100).clamp(0.0, 100.0) : 0.0;
    final bool hasData = totalQuota > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.storage_rounded, color: isDark ? Colors.grey.shade300 : Colors.black, size: 24),
            const SizedBox(width: 8),
            Text(
              'Storage',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : Colors.grey.shade800,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Storage card
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF2C2C2C), Color(0xFF000000)],
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.3),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: accounts.isEmpty
                ? _buildStorageEmptyState()
                : _isLoadingQuotas && !hasData
                    ? _buildStorageLoadingState()
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.cloud_done_rounded, color: Colors.white, size: 28),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _selectedAccountEmail != null ? 'Account Storage' : 'Total Storage',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      _selectedAccountEmail != null 
                                          ? _selectedAccountEmail!
                                          : '${accounts.length} account${accounts.length == 1 ? '' : 's'}',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    hasData ? '${percentage.toStringAsFixed(1)}%' : '--',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 28,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    'used',
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.7),
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          // Progress bar
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: hasData ? percentage / 100 : 0,
                              backgroundColor: Colors.white.withValues(alpha: 0.25),
                              valueColor: AlwaysStoppedAnimation<Color>(
                                percentage > 85
                                    ? Colors.redAccent.shade100
                                    : percentage > 65
                                        ? Colors.orangeAccent.shade100
                                        : Colors.white,
                              ),
                              minHeight: 8,
                            ),
                          ),
                          const SizedBox(height: 12),
                          // Used / Total row
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              _storageInfoPill(
                                Icons.pie_chart_rounded,
                                'Used',
                                hasData ? _formatBytes(usedQuota) : '--',
                              ),
                              _storageInfoPill(
                                Icons.folder_rounded,
                                'Drive',
                                hasData ? _formatBytes(driveUsed) : '--',
                              ),
                              _storageInfoPill(
                                Icons.storage_rounded,
                                'Total',
                                hasData ? _formatBytes(totalQuota) : '--',
                              ),
                            ],
                          ),
                        ],
                      ),
          ),
        ),
      ],
    );
  }

  Widget _storageInfoPill(IconData icon, String label, String value) {
    return Column(
      children: [
        Icon(icon, color: Colors.white70, size: 16),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white60,
            fontSize: 11,
          ),
        ),
      ],
    );
  }

  Widget _buildStorageLoadingState() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Column(
          children: [
            CircularProgressIndicator(color: Colors.white),
            SizedBox(height: 12),
            Text(
              'Loading storage info...',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStorageEmptyState() {
    return Row(
      children: [
        const Icon(Icons.cloud_off_rounded, color: Colors.white54, size: 32),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'No accounts connected',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Add a Google account to see storage info',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.7),
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

}

