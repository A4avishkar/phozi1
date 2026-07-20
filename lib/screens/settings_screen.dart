import 'package:flutter/material.dart';
import '../services/settings_service.dart';
import '../services/dashboard_account_manager.dart';
import '../main.dart' show themeService;

class SettingsScreen extends StatefulWidget {
  final DashboardAccountManager accountManager;
  final VoidCallback onShowAccountManagement;
  final String appVersion;
  final String deviceInfo;
  final String connectivityStatus;
  final String batteryLevel;

  const SettingsScreen({
    super.key,
    required this.accountManager,
    required this.onShowAccountManagement,
    required this.appVersion,
    required this.deviceInfo,
    required this.connectivityStatus,
    required this.batteryLevel,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final SettingsService _settings = SettingsService();

  // Loaded settings values
  bool _autoBackupEnabled = false;
  String _uploadQuality = 'original';
  bool _compressImages = false;
  bool _compressVideos = false;
  double _maxImageSize = 10.0;
  double _maxVideoSize = 100.0;
  bool _showUploadProgress = true;
  String _dataMappingFrequency = 'daily';
  bool _automaticCloudMappingEnabled = false;

  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final autoBackup = await _settings.getAutoBackupEnabled();
    final uploadQuality = await _settings.getUploadQuality();
    final compressImages = await _settings.getCompressImages();
    final compressVideos = await _settings.getCompressVideos();
    final maxImageSize = await _settings.getMaxImageSize();
    final maxVideoSize = await _settings.getMaxVideoSize();
    final showProgress = await _settings.getShowUploadProgress();
    final frequency = await _settings.getDataMappingFrequency();
    final autoCloud = await _settings.getAutomaticCloudMappingEnabled();

    if (mounted) {
      setState(() {
        _autoBackupEnabled = autoBackup;
        _uploadQuality = uploadQuality;
        _compressImages = compressImages;
        _compressVideos = compressVideos;
        _maxImageSize = maxImageSize;
        _maxVideoSize = maxVideoSize;
        _showUploadProgress = showProgress;
        _dataMappingFrequency = frequency;
        _automaticCloudMappingEnabled = autoCloud;
        _isLoading = false;
      });
    }
  }

  // ─── helpers ─────────────────────────────────────────────────────────────

  bool get _isDark => Theme.of(context).brightness == Brightness.dark;

  Color get _cardColor => _isDark ? const Color(0xFF1E2235) : Colors.white;
  Color get _bgColor =>
      _isDark ? const Color(0xFF0F1117) : Colors.grey.shade50;
  Color get _labelColor =>
      _isDark ? Colors.grey.shade400 : Colors.grey.shade600;
  Color get _textColor =>
      _isDark ? Colors.grey.shade100 : Colors.grey.shade900;

  // ─── build ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      appBar: _buildAppBar(),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _buildBody(),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      elevation: 0,
      flexibleSpace: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Colors.black, Color(0xFF2C2C2C)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
      ),
      title: const Text(
        'Settings',
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 20,
          letterSpacing: 0.4,
          color: Colors.white,
        ),
      ),
      foregroundColor: Colors.white,
      backgroundColor: Colors.transparent,
    );
  }

  Widget _buildBody() {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      children: [
        // ── Appearance ──────────────────────────────────────────────────────
        _sectionHeader('Appearance', Icons.palette_rounded),
        _settingsCard([
          ListenableBuilder(
            listenable: themeService,
            builder: (_, __) => _buildSwitchTile(
              icon: themeService.isDarkMode
                  ? Icons.dark_mode_rounded
                  : Icons.light_mode_rounded,
              iconColor:
                  themeService.isDarkMode ? Colors.amber : Colors.blue,
              title: 'Dark Mode',
              subtitle: 'Toggle between light and dark theme',
              value: themeService.isDarkMode,
              onChanged: (_) => themeService.toggleTheme(),
            ),
          ),
        ]),
        const SizedBox(height: 20),

        // ── Backup ──────────────────────────────────────────────────────────
        _sectionHeader('Backup', Icons.cloud_upload_rounded),
        _settingsCard([
          _buildSwitchTile(
            icon: Icons.backup_rounded,
            iconColor: Colors.green,
            title: 'Auto Backup',
            subtitle: 'Automatically back up new photos & videos',
            value: _autoBackupEnabled,
            onChanged: (v) async {
              setState(() => _autoBackupEnabled = v);
              await _settings.setAutoBackupEnabled(v);
            },
          ),
          _divider(),
          _buildSwitchTile(
            icon: Icons.notifications_active_rounded,
            iconColor: Colors.orange,
            title: 'Show Upload Progress',
            subtitle: 'Display notifications during backup',
            value: _showUploadProgress,
            onChanged: (v) async {
              setState(() => _showUploadProgress = v);
              await _settings.setShowUploadProgress(v);
            },
          ),
          _divider(),
          _buildDropdownTile(
            icon: Icons.high_quality_rounded,
            iconColor: Colors.purple,
            title: 'Upload Quality',
            subtitle: 'File quality when uploading to cloud',
            value: _uploadQuality,
            items: const [
              DropdownMenuItem(value: 'original', child: Text('Original')),
              DropdownMenuItem(value: 'high', child: Text('High')),
              DropdownMenuItem(value: 'medium', child: Text('Medium')),
            ],
            onChanged: (v) async {
              if (v == null) return;
              setState(() => _uploadQuality = v);
              await _settings.setUploadQuality(v);
            },
          ),
          _divider(),
          _buildSwitchTile(
            icon: Icons.image_rounded,
            iconColor: Colors.teal,
            title: 'Compress Images',
            subtitle: 'Reduce image size before uploading',
            value: _compressImages,
            onChanged: (v) async {
              setState(() => _compressImages = v);
              await _settings.setCompressImages(v);
            },
          ),
          _divider(),
          _buildSwitchTile(
            icon: Icons.videocam_rounded,
            iconColor: Colors.deepOrange,
            title: 'Compress Videos',
            subtitle: 'Reduce video size before uploading',
            value: _compressVideos,
            onChanged: (v) async {
              setState(() => _compressVideos = v);
              await _settings.setCompressVideos(v);
            },
          ),
          _divider(),
          _buildSliderTile(
            icon: Icons.photo_size_select_large_rounded,
            iconColor: Colors.indigo,
            title: 'Max Image Size',
            subtitle: '${_maxImageSize.toStringAsFixed(0)} MB',
            value: _maxImageSize,
            min: 1,
            max: 50,
            divisions: 49,
            onChanged: (v) => setState(() => _maxImageSize = v),
            onChangeEnd: (v) async {
              await _settings.setMaxImageSize(v);
            },
          ),
          _divider(),
          _buildSliderTile(
            icon: Icons.video_settings_rounded,
            iconColor: Colors.deepPurple,
            title: 'Max Video Size',
            subtitle: '${_maxVideoSize.toStringAsFixed(0)} MB',
            value: _maxVideoSize,
            min: 10,
            max: 500,
            divisions: 49,
            onChanged: (v) => setState(() => _maxVideoSize = v),
            onChangeEnd: (v) async {
              await _settings.setMaxVideoSize(v);
            },
          ),
        ]),
        const SizedBox(height: 20),

        // ── Data Mapping ────────────────────────────────────────────────────
        _sectionHeader('Data Mapping', Icons.analytics_rounded),
        _settingsCard([
          _buildSwitchTile(
            icon: Icons.cloud_sync_rounded,
            iconColor: Colors.cyan,
            title: 'Automatic Cloud Mapping',
            subtitle: 'Periodically index your cloud data in the background',
            value: _automaticCloudMappingEnabled,
            onChanged: (v) async {
              setState(() => _automaticCloudMappingEnabled = v);
              await _settings.setAutomaticCloudMappingEnabled(v);
            },
          ),
          _divider(),
          _buildDropdownTile(
            icon: Icons.schedule_rounded,
            iconColor: Colors.blue,
            title: 'Mapping Frequency',
            subtitle: 'How often to scan cloud data',
            value: _dataMappingFrequency,
            items: const [
              DropdownMenuItem(value: 'daily', child: Text('Daily')),
              DropdownMenuItem(value: 'weekly', child: Text('Weekly')),
              DropdownMenuItem(value: 'monthly', child: Text('Monthly')),
            ],
            onChanged: (v) async {
              if (v == null) return;
              setState(() => _dataMappingFrequency = v);
              await _settings.setDataMappingFrequency(v);
            },
          ),
        ]),
        const SizedBox(height: 20),

        // ── Accounts ────────────────────────────────────────────────────────
        _sectionHeader('Accounts', Icons.manage_accounts_rounded),
        _settingsCard([
          _buildTapTile(
            icon: Icons.people_rounded,
            iconColor: Colors.blue,
            title: 'Manage Accounts',
            subtitle:
                '${widget.accountManager.accounts.length} account(s) connected',
            onTap: () {
              Navigator.pop(context);
              widget.onShowAccountManagement();
            },
          ),
        ]),
        const SizedBox(height: 20),

        // ── Privacy & Security ───────────────────────────────────────────────
        _sectionHeader('Privacy & Security', Icons.security_rounded),
        _settingsCard([
          _buildTapTile(
            icon: Icons.refresh_rounded,
            iconColor: Colors.orange,
            title: 'Re-authenticate',
            subtitle: 'Clear all accounts and sign in again with updated permissions',
            onTap: _showReAuthDialog,
          ),
        ]),
        const SizedBox(height: 20),

        // ── About ────────────────────────────────────────────────────────────
        _sectionHeader('About', Icons.info_rounded),
        _settingsCard([
          _buildInfoTile(
              icon: Icons.apps_rounded,
              iconColor: Colors.blueGrey,
              title: 'App Version',
              value: widget.appVersion.isEmpty ? '—' : widget.appVersion),
          _divider(),
          _buildInfoTile(
              icon: Icons.phone_android_rounded,
              iconColor: Colors.blueGrey,
              title: 'Device',
              value: widget.deviceInfo.isEmpty ? '—' : widget.deviceInfo),
          _divider(),
          _buildInfoTile(
              icon: Icons.wifi_rounded,
              iconColor: Colors.blueGrey,
              title: 'Connectivity',
              value: widget.connectivityStatus),
          _divider(),
          _buildInfoTile(
              icon: Icons.battery_std_rounded,
              iconColor: Colors.blueGrey,
              title: 'Battery',
              value: widget.batteryLevel),
        ]),
        const SizedBox(height: 32),
      ],
    );
  }

  // ─── section / card helpers ───────────────────────────────────────────────

  Widget _sectionHeader(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: _labelColor),
          const SizedBox(width: 6),
          Text(
            title.toUpperCase(),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: _labelColor,
              letterSpacing: 1.1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _settingsCard(List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        color: _cardColor,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: _isDark ? 0.3 : 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(children: children),
    );
  }

  Widget _divider() => Divider(
        height: 1,
        indent: 56,
        endIndent: 16,
        color: _isDark ? Colors.white10 : Colors.grey.shade100,
      );

  // ─── item builders ────────────────────────────────────────────────────────

  Widget _buildSwitchTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: _iconBox(icon, iconColor),
      title: Text(title,
          style: TextStyle(
              fontWeight: FontWeight.w600, fontSize: 15, color: _textColor)),
      subtitle: Text(subtitle,
          style: TextStyle(fontSize: 12, color: _labelColor)),
      trailing: Switch.adaptive(
        value: value,
        onChanged: onChanged,
        activeTrackColor: Colors.blue.shade600,
      ),
    );
  }

  Widget _buildDropdownTile<T>({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: _iconBox(icon, iconColor),
      title: Text(title,
          style: TextStyle(
              fontWeight: FontWeight.w600, fontSize: 15, color: _textColor)),
      subtitle: Text(subtitle,
          style: TextStyle(fontSize: 12, color: _labelColor)),
      trailing: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          items: items,
          onChanged: onChanged,
          style: TextStyle(
              color: Colors.blue.shade700, fontWeight: FontWeight.w600),
          dropdownColor: _cardColor,
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  Widget _buildSliderTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onChangeEnd,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _iconBox(icon, iconColor),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(title,
                        style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                            color: _textColor)),
                    Text(subtitle,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Colors.blue.shade600)),
                  ],
                ),
                Slider.adaptive(
                  value: value,
                  min: min,
                  max: max,
                  divisions: divisions,
                  activeColor: Colors.blue.shade600,
                  onChanged: onChanged,
                  onChangeEnd: onChangeEnd,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTapTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: _iconBox(icon, iconColor),
      title: Text(title,
          style: TextStyle(
              fontWeight: FontWeight.w600, fontSize: 15, color: _textColor)),
      subtitle: Text(subtitle,
          style: TextStyle(fontSize: 12, color: _labelColor)),
      trailing: Icon(Icons.chevron_right_rounded, color: _labelColor),
      onTap: onTap,
    );
  }

  Widget _buildInfoTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String value,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: _iconBox(icon, iconColor),
      title: Text(title,
          style: TextStyle(
              fontWeight: FontWeight.w600, fontSize: 15, color: _textColor)),
      trailing: Text(value,
          style: TextStyle(
              fontSize: 13,
              color: _labelColor,
              fontWeight: FontWeight.w500)),
    );
  }

  Widget _iconBox(IconData icon, Color color) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, color: color, size: 20),
    );
  }

  // ─── dialogs ─────────────────────────────────────────────────────────────

  Future<void> _showReAuthDialog() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Re-authenticate?'),
        content: const Text(
          'This will remove all saved accounts and take you back to the login screen. '
          'You will need to sign in again with updated permissions.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.orange),
            child: const Text('Re-authenticate'),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      await widget.accountManager.clearAllAccounts();
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    }
  }
}
