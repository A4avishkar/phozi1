import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'dart:io';
import '../services/cloud_data_mapping_service.dart';
import '../services/google_oauth2_account_manager.dart';
import '../widgets/cloud_data_mapping_widgets.dart';
import '../services/cloud_data_background_service.dart';
import '../services/cloud_data_integration_service.dart';
import '../services/device_data_mapping_service.dart';
import '../services/device_media_service.dart';
import '../services/task_state_manager.dart';
import 'selective_folder_mapping_screen.dart';
import 'data_mapping_settings_screen.dart';
import '../services/settings_service.dart';
import '../services/device_mapping_notification_service.dart';

/// Custom loading dialog for device mapping: rotating background, character image, Cancel / Continue in background.
enum MappingMode {
  all,    // Map all folders
  custom, // Use custom folder selection
}

class DeviceMappingLoadingDialog extends StatefulWidget {
  final VoidCallback? onCancel;
  final VoidCallback? onContinueInBackground;

  const DeviceMappingLoadingDialog({
    super.key,
    this.onCancel,
    this.onContinueInBackground,
  });

  @override
  State<DeviceMappingLoadingDialog> createState() => _DeviceMappingLoadingDialogState();
}

class _DeviceMappingLoadingDialogState extends State<DeviceMappingLoadingDialog>
    with SingleTickerProviderStateMixin {
  late AnimationController _rotationController;

  @override
  void initState() {
    super.initState();
    _rotationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();
  }

  @override
  void dispose() {
    _rotationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 340, maxHeight: 480),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: const [
              Color(0xFF212121),
              Color(0xFF323232),
              Color(0xFF212121),
            ],
          ),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.4),
              blurRadius: 30,
              spreadRadius: 5,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Stack(
            children: [
              // Animated gradient overlay
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _rotationController,
                  builder: (context, child) {
                    return Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Colors.white.withValues(alpha: 0.1),
                            Colors.transparent,
                            Colors.white.withValues(alpha: 0.05),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              // Main content
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Rotating background + character on top
                    SizedBox(
                      height: 260,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          // Pulsing glow effect
                          AnimatedBuilder(
                            animation: _rotationController,
                            builder: (context, child) {
                              return Container(
                                width: 240,
                                height: 240,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: [
                                      Colors.white.withValues(alpha: 0.2 * (0.5 + 0.5 * (_rotationController.value % 0.5) * 2)),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                          SizedBox(
                            width: 220,
                            height: 220,
                            child: RotationTransition(
                              turns: _rotationController,
                              child: Image.asset(
                                'assets/loading/background.png',
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                          Positioned(
                            child: Image.asset(
                              'assets/loading/char.png',
                              width: 250,
                              height: 250,
                              fit: BoxFit.contain,
                            ),
                          ),
                          // Cancel button at top-left corner
                          Positioned(
                            top: 0,
                            left: 0,
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.red.withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: TextButton.icon(
                                onPressed: () {
                                  widget.onCancel?.call();
                                  Navigator.of(context).pop();
                                },
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                ),
                                icon: Icon(Icons.close, size: 18),
                                label: Text(
                                  'Cancel device mapping',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Title text with better styling
                    Text(
                      'Mapping Device Data',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                        shadows: [
                          Shadow(
                            color: Colors.black.withValues(alpha: 0.3),
                            offset: Offset(0, 2),
                            blurRadius: 4,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'This may take a few minutes',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.9),
                        fontSize: 14,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 16),
                    // Continue button
                    Center(
                      child: Container(
                        width: double.infinity,
                        height: 50,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Color(0xFF4facfe),
                              Color(0xFF00f2fe),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(25),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.4),
                              blurRadius: 12,
                              offset: Offset(0, 6),
                            ),
                          ],
                        ),
                        child: ElevatedButton(
                          onPressed: () {
                            widget.onContinueInBackground?.call();
                            Navigator.of(context).pop();
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            foregroundColor: Colors.white,
                            shadowColor: Colors.transparent,
                            elevation: 0,
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(25),
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.cloud_queue, size: 18),
                              SizedBox(width: 8),
                              Text(
                                'Continue in Background',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DataMappingScreen extends StatefulWidget {
  const DataMappingScreen({super.key});

  @override
  State<DataMappingScreen> createState() => _DataMappingScreenState();
}

class _DataMappingScreenState extends State<DataMappingScreen>
    with TickerProviderStateMixin {
  final CloudDataMappingService _mappingService = CloudDataMappingService();
  final GoogleOAuth2AccountManager _accountManager = GoogleOAuth2AccountManager();
  final DeviceDataMappingService _deviceMappingService = DeviceDataMappingService();
  
  late TabController _tabController;
  bool _isLoading = true;
  String? _errorMessage;
  
  // Data
  List<AccountDataStats> _accountStats = [];
  CrossAccountAnalysis? _crossAccountAnalysis;
  List<DuplicateGroup> _duplicateGroups = [];
  // Compare tab partitioned lists
  List<DuplicateGroup> _cloudOnlyDuplicates = [];
  List<DuplicateGroup> _cloudDeviceDuplicates = [];
  int _compareSubView = 0; // 0 = Cloud↔Cloud, 1 = Cloud↔Device
  DateTime? _lastCloudMappingAt;
  DateTime? _lastDeviceMappingAt;
  DateTime? _lastCustomScanAt;
  bool _isCloudMapping = false;
  bool _isDeviceMapping = false;
  bool _includePhotos = true;
  bool _includeVideos = true;
  bool _includeDocuments = true;
  bool _includeOtherFiles = true;
  bool _mapHiddenFiles = false;
  bool _mapDeviceDataToggle = true;
  bool _isAutoCloudMappingEnabled = false;
  bool _isAutoDeviceMappingEnabled = false;
  String _dataMappingFrequency = 'daily';
  final SettingsService _settingsService = SettingsService();
  List<String> _photoFolderNames = [];
  List<String> _videoFolderNames = [];
  List<String> _documentFolderNames = [];
  Map<String, int> _photoFolderCounts = {};
  Map<String, int> _videoFolderCounts = {};
  Map<String, int> _documentFolderCounts = {};
  Map<String, bool> _selectedPhotoFolders = {};
  Map<String, bool> _selectedVideoFolders = {};
  Map<String, bool> _selectedDocumentFolders = {};
  MappingMode _mappingMode = MappingMode.all;
  
  // Expansion state for collapsible categories
  bool _photosExpanded = false;
  bool _videosExpanded = false;
  bool _documentsExpanded = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _initializeData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _initializeData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await _mappingService.init();
      await _accountManager.loadAccounts();
      
      // Only show data for current accounts + device (removed accounts' data stays in SQL but is hidden)
      final visibleAccountIds = Set<String>.from(_accountManager.accounts.map((a) => a.email))..add('device');
      // Cloud-only: exclude device so Cloud Data Summary shows only cloud totals
      final cloudOnlyAccountIds = Set<String>.from(_accountManager.accounts.map((a) => a.email));

      // Load account statistics (only current accounts)
      _accountStats = [];
      for (final account in _accountManager.accounts) {
        final stats = await _mappingService.getAccountStats(account.email);
        _accountStats.add(stats);
      }
      
      // Load cross-account analysis (cloud accounts only — exclude device for Cloud Data Summary)
      if (cloudOnlyAccountIds.isEmpty) {
        _crossAccountAnalysis = CrossAccountAnalysis(
          totalAccounts: 0,
          totalFiles: 0,
          uniqueFiles: 0,
          duplicateGroups: 0,
          potentialStorageSavings: 0,
        );
      } else {
        _crossAccountAnalysis = await _mappingService.getCrossAccountAnalysis(visibleAccountIds: cloudOnlyAccountIds);
      }
      
      // Load duplicate groups (only groups that include visible accounts)
      _duplicateGroups = await _mappingService.getDuplicateGroups(visibleAccountIds: visibleAccountIds);
      
      // Load device statistics
      await _deviceMappingService.getDeviceStats();

      // Load last run times (background + manual mapping)
      _lastCloudMappingAt = await DataMappingLastRun.getLastCloudMappingTime();
      _lastDeviceMappingAt = await DataMappingLastRun.getLastDeviceMappingTime();
      _lastCustomScanAt = await DataMappingLastRun.getLastDeviceCustomMappingTime();
      
      // Load scheduler settings
      _isAutoCloudMappingEnabled = await _settingsService.getAutomaticCloudMappingEnabled();
      _isAutoDeviceMappingEnabled = await _settingsService.getAutomaticDeviceMappingEnabled();
      _dataMappingFrequency = await _settingsService.getDataMappingFrequency();

      // Load device folder previews for UI (photos, videos, documents)
      // Keep this lightweight: use album metadata only, do NOT iterate every media file.
      try {
        // Photos: just album name + count (no asset iteration per file)
        final photoFolders = await _deviceMappingService.getPhotoFolders();
        _photoFolderNames =
            photoFolders.map((f) => f.name).toSet().toList()..sort();
        _photoFolderCounts = {};
        _selectedPhotoFolders = {};
        for (final folder in photoFolders) {
          _photoFolderCounts.update(
            folder.name,
            (v) => v + folder.photoCount,
            ifAbsent: () => folder.photoCount,
          );
          _selectedPhotoFolders.putIfAbsent(folder.name, () => _includePhotos);
        }

        // Videos: use quick album listing instead of scanning every video
        final videoAlbums = await DeviceMediaService.listVideoAlbumsQuick();
        _videoFolderNames = videoAlbums.map((a) => a.name).toList()..sort();
        _videoFolderCounts = {
          for (final album in videoAlbums) album.name: album.count,
        };
        _selectedVideoFolders = {
          for (final name in _videoFolderNames) name: _includeVideos,
        };

        // Documents: small directory scan just to get folder counts
        final docFolders = await _discoverDocumentFolders();
        _documentFolderNames = docFolders.keys.toList()..sort();
        _documentFolderCounts = docFolders;
        _selectedDocumentFolders = {
          for (final name in _documentFolderNames) name: _includeDocuments,
        };
      } catch (e) {
        if (kDebugMode) {
          debugPrint('Error loading device folder previews: $e');
        }
      }
      
      // Partition duplicate groups into Cloud↔Cloud vs Cloud↔Device
      await _partitionDuplicateGroups();

      setState(() {
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Failed to load cloud data mapping: $e';
      });
    }
  }

  /// Partition _duplicateGroups into cloud-only vs cloud+device lists.
  /// A Cloud↔Device group has at least one entry with provider == 'device'
  /// AND at least one cloud entry. Everything else is Cloud↔Cloud.
  Future<void> _partitionDuplicateGroups() async {
    final cloudOnly = <DuplicateGroup>[];
    final cloudDevice = <DuplicateGroup>[];

    await _mappingService.init();
    
    for (final group in _duplicateGroups) {
      try {
        final entries = await _mappingService.getDuplicateEntries(group.groupId);
        final hasDevice = entries.any((e) => e.provider == 'device');
        final hasCloud = entries.any((e) => e.provider != 'device');

        if (hasDevice && hasCloud) {
          cloudDevice.add(group);
        } else if (hasCloud && !hasDevice) {
          // Only add to Cloud-only if there are NO device entries in the group
          cloudOnly.add(group);
        }
        // Groups with ONLY hasDevice (device-to-device) are ignored in the Compare tab
      } catch (e) {
        debugPrint('Error partitioning group ${group.groupId}: $e');
      }
    }

    setState(() {
      _cloudOnlyDuplicates = cloudOnly;
      _cloudDeviceDuplicates = cloudDevice;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.transparent,
        toolbarHeight: 40,
        flexibleSpace: ClipRRect(
          child: BackdropFilter(
            filter: isDark 
              ? ColorFilter.mode(
                  Colors.black.withValues(alpha: 0.2),
                  BlendMode.overlay,
                )
              : ColorFilter.mode(
                  Colors.white.withValues(alpha: 0.1),
                  BlendMode.overlay,
                ),
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isDark
                    ? [
                        const Color(0xFF1A1D2E).withValues(alpha: 0.9),
                        const Color(0xFF0F1117).withValues(alpha: 0.9),
                      ]
                    : [
                        const Color(0xFF212121).withValues(alpha: 0.8),
                        const Color(0xFF323232).withValues(alpha: 0.8),
                      ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
          ),
        ),
        title: const Text(
          'Data Mapping',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            letterSpacing: 0.5,
            color: Colors.white,
          ),
        ),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const DataMappingSettingsScreen(),
                ),
              );
            },
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(45),
          child: TabBar(
            controller: _tabController,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white60,
            indicatorColor: Colors.white,
            indicatorWeight: 2,
            indicatorSize: TabBarIndicatorSize.label,
            labelPadding: EdgeInsets.zero,
            labelStyle: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 11,
            ),
            unselectedLabelStyle: const TextStyle(
              fontWeight: FontWeight.w500,
              fontSize: 11,
            ),
            tabs: const [
              Tab(
                height: 40,
                icon: Icon(Icons.phone_android_rounded, size: 14),
                iconMargin: EdgeInsets.only(bottom: 2),
                text: 'Device',
              ),
              Tab(
                height: 40,
                icon: Icon(Icons.cloud_rounded, size: 14),
                iconMargin: EdgeInsets.only(bottom: 2),
                text: 'Cloud',
              ),
              Tab(
                height: 40,
                icon: Icon(Icons.compare_arrows_rounded, size: 14),
                iconMargin: EdgeInsets.only(bottom: 2),
                text: 'Compare',
              ),
            ],
          ),
        ),
      ),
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
                  Colors.blue.shade50.withValues(alpha: 0.5),
                  Colors.white,
                  Colors.purple.shade50.withValues(alpha: 0.3),
                ],
          ),
        ),
        child: SafeArea(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : _errorMessage != null
                  ? _buildErrorWidget()
                  : TabBarView(
                      controller: _tabController,
                      children: [
                        RefreshIndicator(
                          onRefresh: _initializeData,
                          child: _buildDeviceTab(),
                        ),
                        RefreshIndicator(
                          onRefresh: _initializeData,
                          child: _buildCloudTab(),
                        ),
                        _buildCompareTab(),
                      ],
                    ),
        ),
      ),
    );
  }

  Widget _buildErrorWidget() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline, size: 64, color: Colors.red[300]),
          const SizedBox(height: 16),
          Text(
            'Error Loading Data',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(
            _errorMessage!,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Colors.red[600],
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: _initializeData,
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceTab() {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      color: isDark ? Colors.transparent : Colors.grey[50],
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildDeviceProgressFlow(theme),
            const SizedBox(height: 16),
            _buildBackgroundRefreshStatus(theme),
            const SizedBox(height: 16),
            _buildTopToggleRow(theme),
            const SizedBox(height: 16),
            _buildCustomSections(theme),
            const SizedBox(height: 24),
            _buildDeviceActions(theme),
          ],
        ),
      ),
    );
  }

  Widget _buildCloudTab() {
    final analysis = _crossAccountAnalysis;
    if (analysis == null) {
      return const Center(child: Text('No cloud data available'));
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Last run time for cloud
          CloudDataMappingCard(
            title: 'Background Mapping',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildStatRow('Cloud mapping last run', _formatLastRun(_lastCloudMappingAt)),
                _buildStatRow('Device mapping last run', _formatLastRun(_lastDeviceMappingAt)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _buildMiniStatus(
                      label: 'Cloud Refresh', 
                      isActive: _isAutoCloudMappingEnabled,
                      isDark: Theme.of(context).brightness == Brightness.dark,
                    ),
                    const SizedBox(width: 8),
                    _buildMiniStatus(
                      label: 'Device Refresh', 
                      isActive: _isAutoDeviceMappingEnabled,
                      isDark: Theme.of(context).brightness == Brightness.dark,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: _isCloudMapping ? null : _startManualCloudMapping,
                  icon: _isCloudMapping
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.cloud_sync),
                  label: Text(_isCloudMapping ? 'Mapping...' : 'Manual Cloud Mapping'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue[600],
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 50),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Cloud summary
          CloudDataMappingCard(
            title: 'Cloud Data Summary',
            child: Column(
              children: [
                _buildStatRow('Total Accounts', '${analysis.totalAccounts}'),
                _buildStatRow('Total Files', '${analysis.totalFiles}'),
                _buildStatRow('Unique Files', '${analysis.uniqueFiles}'),
                _buildStatRow('Duplicate Groups', '${analysis.duplicateGroups}'),
                _buildStatRow('Duplicate Percentage', '${analysis.duplicatePercentage.toStringAsFixed(1)}%'),
                _buildStatRow('Potential Savings', analysis.formattedSavings),
              ],
            ),
          ),
          
          const SizedBox(height: 16),
          
          // Account breakdown
          CloudDataMappingCard(
            title: 'Cloud Accounts',
            child: ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _accountStats.length,
              itemBuilder: (context, index) {
                final stats = _accountStats[index];
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Colors.blue[100],
                    child: Text(stats.accountId[0].toUpperCase()),
                  ),
                  title: Text(stats.accountId),
                  subtitle: Text('${stats.totalFiles} files, ${stats.formattedTotalSize}'),
                  trailing: Text('${stats.duplicatePercentage.toStringAsFixed(1)}%'),
                  onTap: () {
                    _showAccountFiles(stats.accountId);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompareTab() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeList = _compareSubView == 0 ? _cloudOnlyDuplicates : _cloudDeviceDuplicates;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        // ── Category selector ─────────────────────────────────────────────
        _buildCompareSelector(isDark),
        const SizedBox(height: 12),

        // ── Category description banner ────────────────────────────────────
        _buildCompareBanner(isDark),
        const SizedBox(height: 12),

        // ── Duplicate group list ───────────────────────────────────────────
        if (activeList.isEmpty)
          ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: MediaQuery.of(context).size.height * 0.4,
            ),
            child: _buildCompareEmpty(isDark),
          )
        else
          ...activeList.asMap().entries.map((entry) {
            final index = entry.key;
            final group = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: CloudDataMappingCard(
                title: _compareSubView == 0
                    ? 'Cloud Duplicate ${index + 1}'
                    : 'Cloud & Device Duplicate ${index + 1}',
                child: DuplicateGroupWidget(
                  group: group,
                  onViewDetails: () => _showDuplicateDetails(group.groupId),
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildCompareSelector(bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E2235) : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(18),
      ),
      padding: const EdgeInsets.all(5),
      child: Row(
        children: [
          _buildCompareChip(
            index: 0,
            icon: Icons.cloud_rounded,
            label: 'Cloud ↔ Cloud',
            count: _cloudOnlyDuplicates.length,
            color: Colors.blue,
            isDark: isDark,
          ),
          const SizedBox(width: 6),
          _buildCompareChip(
            index: 1,
            icon: Icons.devices_rounded,
            label: 'Cloud ↔ Device',
            count: _cloudDeviceDuplicates.length,
            color: Colors.purple,
            isDark: isDark,
          ),
        ],
      ),
    );
  }

  Widget _buildCompareChip({
    required int index,
    required IconData icon,
    required String label,
    required int count,
    required Color color,
    required bool isDark,
  }) {
    final selected = _compareSubView == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _compareSubView = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            gradient: selected
                ? LinearGradient(
                    colors: [color.withValues(alpha: 0.85), color],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : null,
            color: selected ? null : Colors.transparent,
            borderRadius: BorderRadius.circular(13),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    )
                  ]
                : null,
          ),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          child: Column(
            children: [
              Icon(
                icon,
                size: 22,
                color: selected
                    ? Colors.white
                    : (isDark ? Colors.grey.shade400 : Colors.grey.shade600),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight:
                      selected ? FontWeight.bold : FontWeight.w500,
                  color: selected
                      ? Colors.white
                      : (isDark
                          ? Colors.grey.shade400
                          : Colors.grey.shade700),
                ),
              ),
              const SizedBox(height: 2),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: selected
                      ? Colors.white.withValues(alpha: 0.25)
                      : (isDark
                          ? Colors.white10
                          : Colors.grey.shade200),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: selected
                        ? Colors.white
                        : (isDark
                            ? Colors.grey.shade300
                            : Colors.grey.shade700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompareBanner(bool isDark) {
    final isCloud = _compareSubView == 0;
    final color = isCloud ? Colors.blue : Colors.purple;
    final description = isCloud
        ? 'Files duplicated within or across your cloud accounts — '
            'including the same file uploaded multiple times to one account, '
            'or the same file stored in separate Google accounts.'
        : 'Files that exist both in your cloud (any account) and on this '
            'device — meaning you have a local copy and a cloud copy of the '
            'same file.';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.12 : 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isCloud ? Icons.cloud_rounded : Icons.devices_rounded,
            color: color,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              description,
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.grey.shade300 : Colors.grey.shade700,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompareEmpty(bool isDark) {
    final isCloud = _compareSubView == 0;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            isCloud ? Icons.cloud_done_rounded : Icons.mobile_friendly_rounded,
            size: 72,
            color: isDark ? Colors.grey.shade700 : Colors.grey.shade300,
          ),
          const SizedBox(height: 16),
          Text(
            isCloud
                ? 'No cloud duplicates found'
                : 'No cloud & device duplicates found',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Text(
              isCloud
                  ? 'Run a cloud mapping scan to detect duplicates across your accounts.'
                  : 'Run both device and cloud mapping scans to detect overlapping files.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.grey.shade600 : Colors.grey.shade500,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Format last run time for display (e.g. "2 hours ago", "Never").
  String _formatLastRun(DateTime? dt) {
    if (dt == null) return 'Never';
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours < 24) return '${diff.inHours} hours ago';
    if (diff.inDays < 7) return '${diff.inDays} days ago';
    return '${dt.day}/${dt.month}/${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  Widget _buildStatRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  bool get _hasAnyDeviceTypeSelected {
    // In "Map All Device Data" mode, always enable the button
    if (_mappingMode == MappingMode.all) {
      return _mapDeviceDataToggle;
    }
    
    // In "Custom Map" mode, check if at least one category or folder is selected
    return _mapDeviceDataToggle &&
        (
          _includePhotos ||
          _includeVideos ||
          _includeDocuments ||
          _includeOtherFiles ||
          _selectedPhotoFolders.values.any((v) => v) ||
          _selectedVideoFolders.values.any((v) => v) ||
          _selectedDocumentFolders.values.any((v) => v)
        );
  }

  Future<Map<String, int>> _discoverDocumentFolders() async {
    // Only implemented for Android paths used by device mapping service
    if (!Platform.isAndroid) return {};

    const basePath = '/storage/emulated/0';
    final dirs = [
      Directory('$basePath/Download'),
      Directory('$basePath/Downloads'),
      Directory('$basePath/Documents'),
      Directory('$basePath/DCIM'),
    ];

    final folderCounts = <String, int>{};

    try {
      for (final dir in dirs) {
        if (!await dir.exists()) continue;

        await for (final entity in dir.list(recursive: true, followLinks: false)) {
          if (entity is File) {
            final path = entity.path.toLowerCase();
            final ext = path.split('.').last;
            if (DeviceDataMappingService.documentExtensions.contains(ext)) {
              final parentName = entity.parent.path.split('/').last;
              folderCounts.update(parentName, (v) => v + 1,
                  ifAbsent: () => 1);
            }
          }

          // Avoid scanning too deeply for UI-only preview
          if (folderCounts.length > 30) break;
        }
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('Error discovering document folders: $e');
      }
    }

    return folderCounts;
  }

  Widget _buildDeviceProgressFlow(ThemeData theme) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
        boxShadow: [
          BoxShadow(
            color: Colors.blue.withValues(alpha: 0.08),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ColorFilter.mode(
            Colors.white.withValues(alpha: 0.4),
            BlendMode.srcOver,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.history_rounded, color: Colors.blue.shade700, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      'Recent Scans',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                        color: Colors.blueGrey.shade900,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // Full Scan timestamp
                _buildScanTimeItem(
                  theme: theme,
                  title: 'Full Device Scan',
                  time: _lastDeviceMappingAt,
                  icon: Icons.phone_android_rounded,
                  color: Colors.blue,
                ),
                const SizedBox(height: 12),
                // Custom Scan timestamp
                _buildScanTimeItem(
                  theme: theme,
                  title: 'Selective Scan',
                  time: _lastCustomScanAt,
                  icon: Icons.tune_rounded,
                  color: Colors.purple,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildScanTimeItem({
    required ThemeData theme,
    required String title,
    required DateTime? time,
    required IconData icon,
    required MaterialColor color,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.shade50.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.shade100.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [color.shade400, color.shade700],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.2),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: Colors.blueGrey.shade800,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  time != null ? _formatLastRun(time) : 'No scans yet',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.grey.shade600,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          if (time != null)
            Icon(Icons.check_circle_rounded, color: Colors.green.shade400, size: 18),
        ],
      ),
    );
  }

  Widget _buildBackgroundRefreshStatus(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: _isAutoDeviceMappingEnabled 
            ? Colors.green.withValues(alpha: isDark ? 0.15 : 0.08)
            : Colors.orange.withValues(alpha: isDark ? 0.15 : 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _isAutoDeviceMappingEnabled 
              ? Colors.green.withValues(alpha: 0.3)
              : Colors.orange.withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          Icon(
            _isAutoDeviceMappingEnabled ? Icons.auto_mode_rounded : Icons.pause_circle_outline_rounded,
            color: _isAutoDeviceMappingEnabled ? Colors.green : Colors.orange,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isAutoDeviceMappingEnabled ? 'Automatic Refresh Active' : 'Automatic Refresh Paused',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: _isAutoDeviceMappingEnabled ? Colors.green.shade800 : Colors.orange.shade800,
                  ),
                ),
                Text(
                  _isAutoDeviceMappingEnabled 
                      ? 'Mapping runs every ${_getFrequencyLabel(_dataMappingFrequency).toLowerCase()}'
                      : 'Enable in settings to keep data up to date',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 10,
                    color: _isAutoDeviceMappingEnabled ? Colors.green.shade700 : Colors.orange.shade700,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const DataMappingSettingsScreen()),
              ).then((_) => _initializeData());
            },
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              'Settings',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: _isAutoDeviceMappingEnabled ? Colors.green.shade600 : Colors.orange.shade600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _getFrequencyLabel(String frequency) {
    switch (frequency) {
      case 'daily': return 'Day';
      case 'weekly': return 'Week';
      case 'monthly': return 'Month';
      default: return frequency;
    }
  }

  Widget _buildMiniStatus({required String label, required bool isActive, required bool isDark}) {
    final color = isActive ? Colors.green : Colors.orange;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.2 : 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(isActive ? Icons.check_circle : Icons.pause_circle_filled, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: isActive 
                  ? (isDark ? Colors.green.shade300 : Colors.green.shade800) 
                  : (isDark ? Colors.orange.shade300 : Colors.orange.shade800),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopToggleRow(ThemeData theme) {
    return Column(
      children: [
        _buildToggleCard(
          theme: theme,
          title: 'Map Hidden Files',
          subtitle: 'Include dot-prefixed and system folders (can be large)',
          value: _mapHiddenFiles,
          onChanged: (value) {
            setState(() {
              _mapHiddenFiles = value;
            });
          },
        ),
        const SizedBox(height: 10),
        _buildToggleCard(
          theme: theme,
          title: 'Map Device Data',
          subtitle: 'Scan photos, videos and documents',
          value: _mapDeviceDataToggle,
          onChanged: (value) {
            setState(() {
              _mapDeviceDataToggle = value;
            });
          },
        ),
      ],
    );
  }

  Widget _buildToggleCard({
    required ThemeData theme,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      decoration: BoxDecoration(
        color: value ? Colors.blue.shade50.withValues(alpha: 0.8) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: value ? Colors.blue.shade200 : Colors.transparent,
          width: 2,
        ),
        boxShadow: [
          BoxShadow(
            color: value 
                ? Colors.blue.withValues(alpha: 0.1) 
                : Colors.black.withValues(alpha: 0.03),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: value ? Colors.blue.shade600 : Colors.grey.shade100,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  value ? Icons.check_rounded : Icons.radio_button_unchecked_rounded,
                  color: value ? Colors.white : Colors.grey.shade400,
                  size: 20,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: value ? Colors.blue.shade900 : Colors.blueGrey.shade900,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: value ? Colors.blue.shade700 : Colors.grey.shade600,
                        fontWeight: value ? FontWeight.w500 : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: value,
                onChanged: onChanged,
                activeTrackColor: Colors.blue.shade600,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCustomSections(ThemeData theme) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.tune_rounded, color: Colors.blue.shade700, size: 20),
              const SizedBox(width: 8),
              Text(
                'Selection Mode',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                  color: Colors.blueGrey.shade900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Choose how you want to map your device data.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: Colors.grey.shade600,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 16),
          // Mode selection
          Container(
            decoration: BoxDecoration(
              color: Colors.grey[100],
              borderRadius: BorderRadius.circular(16),
            ),
            padding: const EdgeInsets.all(6),
            child: Row(
              children: [
                _buildModeOption(
                  theme: theme,
                  mode: MappingMode.all,
                  label: 'Full Scan',
                  icon: Icons.all_inclusive_rounded,
                ),
                const SizedBox(width: 8),
                _buildModeOption(
                  theme: theme,
                  mode: MappingMode.custom,
                  label: 'Selective',
                  icon: Icons.dashboard_customize_rounded,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Only show category options when Custom mode is selected
          if (_mappingMode == MappingMode.custom) ...[
            _buildCategorySection(
              theme: theme,
              icon: Icons.photo_library_outlined,
              title: 'Photos',
              selectAllLabel: 'Select All Photos',
              includeFlag: _includePhotos,
              onIncludeChanged: (v) {
                setState(() {
                  _includePhotos = v;
                  // Apply select-all to individual folders too
                  _selectedPhotoFolders
                      .updateAll((key, value) => v);
                });
              },
              items: _photoFolderNames,
              isExpanded: _photosExpanded,
              onToggleExpanded: () {
                setState(() {
                  _photosExpanded = !_photosExpanded;
                });
              },
              counts: _photoFolderCounts,
              selection: _selectedPhotoFolders,
            ),
            const SizedBox(height: 10),
            _buildCategorySection(
              theme: theme,
              icon: Icons.video_library_outlined,
              title: 'Videos',
              selectAllLabel: 'Select All Videos',
              includeFlag: _includeVideos,
              onIncludeChanged: (v) {
                setState(() {
                  _includeVideos = v;
                  _selectedVideoFolders
                      .updateAll((key, value) => v);
                });
              },
              items: _videoFolderNames,
              isExpanded: _videosExpanded,
              onToggleExpanded: () {
                setState(() {
                  _videosExpanded = !_videosExpanded;
                });
              },
              counts: _videoFolderCounts,
              selection: _selectedVideoFolders,
            ),
            const SizedBox(height: 10),
            _buildCategorySection(
              theme: theme,
              icon: Icons.folder_open,
              title: 'Documents',
              selectAllLabel: 'Select All Documents',
              includeFlag: _includeDocuments,
              onIncludeChanged: (v) {
                setState(() {
                  _includeDocuments = v;
                  _selectedDocumentFolders
                      .updateAll((key, value) => v);
                });
              },
              items: _documentFolderNames,
              isExpanded: _documentsExpanded,
              onToggleExpanded: () {
                setState(() {
                  _documentsExpanded = !_documentsExpanded;
                });
              },
              counts: _documentFolderCounts,
              selection: _selectedDocumentFolders,
            ),
            const SizedBox(height: 10),
            _buildOtherFilesSection(theme),
          ],
        ],
      ),
    );
  }

  Widget _buildCategorySection({
    required ThemeData theme,
    required IconData icon,
    required String title,
    required String selectAllLabel,
    required bool includeFlag,
    required ValueChanged<bool> onIncludeChanged,
    required List<String> items,
    required bool isExpanded,
    required VoidCallback onToggleExpanded,
    Map<String, int>? counts,
    Map<String, bool>? selection,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      decoration: BoxDecoration(
        color: isExpanded ? Colors.grey.shade50 : Colors.white.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isExpanded ? Colors.blue.shade200 : Colors.grey.shade200,
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Clickable header
          InkWell(
            onTap: onToggleExpanded,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isExpanded ? Colors.blue.shade600 : Colors.blueGrey.shade50,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      icon, 
                      size: 18, 
                      color: isExpanded ? Colors.white : Colors.blueGrey,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: isExpanded ? Colors.blue.shade800 : Colors.grey.shade900,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
                  // Item count badge
                  if (items.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: isExpanded ? Colors.blue.shade100 : Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${items.length}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: isExpanded ? Colors.blue.shade700 : Colors.grey.shade700,
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  const SizedBox(width: 12),
                  // Animated chevron
                  AnimatedRotation(
                    turns: isExpanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.expand_more_rounded,
                      color: isExpanded ? Colors.blue.shade600 : Colors.grey.shade400,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Expandable content
          AnimatedSize(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
            child: isExpanded
                ? Padding(
                    padding: const EdgeInsets.only(left: 12, right: 12, bottom: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Divider(height: 1),
                        const SizedBox(height: 8),
                        // Select All checkbox
                        Row(
                          children: [
                            _buildRoundedCheckbox(includeFlag, (v) => onIncludeChanged(v ?? false)),
                            const SizedBox(width: 8),
                            Text(
                              selectAllLabel,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w500,
                                color: Colors.grey.shade800,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        // Individual folders
                        Column(
                          children: items
                              .map(
                                (name) => Container(
                                  margin: const EdgeInsets.only(top: 6),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              name,
                                              style: theme.textTheme.bodySmall?.copyWith(
                                                color: Colors.grey.shade800,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                            if ((counts?[name] ?? 0) > 0)
                                              Padding(
                                                padding: const EdgeInsets.only(top: 2),
                                                child: Text(
                                                  '${counts![name]} items',
                                                  style: theme.textTheme.bodySmall?.copyWith(
                                                    fontSize: 11,
                                                    color: Colors.grey.shade500,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      _buildRoundedCheckbox(
                                        selection != null ? (selection[name] ?? includeFlag) : includeFlag,
                                        (v) {
                                          if (selection == null) return;
                                          if (v == null) return;
                                          
                                          setState(() {
                                            // Toggle only this folder - DON'T call onIncludeChanged
                                            // because it will updateAll folders to the same value
                                            selection[name] = v;
                                          });
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildOtherFilesSection(ThemeData theme) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.grey[50],
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Icon(Icons.insert_drive_file_outlined, size: 20, color: Colors.blueGrey),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Other Files',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade900,
              ),
            ),
          ),
          _buildRoundedCheckbox(
            _includeOtherFiles,
            (v) {
              setState(() {
                _includeOtherFiles = v ?? true;
              });
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceActions(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              colors: _hasAnyDeviceTypeSelected 
                  ? [Colors.blue.shade600, Colors.purple.shade600]
                  : [Colors.grey.shade400, Colors.grey.shade500],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: _hasAnyDeviceTypeSelected ? [
              BoxShadow(
                color: Colors.blue.withValues(alpha: 0.3),
                blurRadius: 16,
                offset: const Offset(0, 8),
              ),
            ] : [],
          ),
          child: ElevatedButton.icon(
            onPressed: _hasAnyDeviceTypeSelected ? _startDeviceMapping : null,
            icon: const Icon(Icons.rocket_launch_rounded, size: 20),
            label: const Text(
              'Start Mapping Process',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                letterSpacing: 0.5,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.transparent,
              foregroundColor: Colors.white,
              shadowColor: Colors.transparent,
              minimumSize: const Size(double.infinity, 56),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
        ),
        // Only show Custom Photo Folders button when Custom mode is selected
        if (_mappingMode == MappingMode.custom) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const SelectiveFolderMappingScreen(),
                ),
              ).then((_) => _initializeData());
            },
            icon: const Icon(Icons.folder_special_outlined),
            label: const Text('Custom Photo Folders'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildModeOption({
    required ThemeData theme,
    required MappingMode mode,
    required String label,
    required IconData icon,
  }) {
    final isSelected = _mappingMode == mode;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _mappingMode = mode),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: isSelected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 8,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : [],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: isSelected ? Colors.blue.shade700 : Colors.grey.shade500,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected ? Colors.blue.shade700 : Colors.grey.shade600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRoundedCheckbox(bool value, ValueChanged<bool?> onChanged) {
    return Transform.scale(
      scale: 0.9,
      child: Checkbox(
        value: value,
        onChanged: onChanged,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
        side: BorderSide(
          color: Colors.blueGrey.withValues(alpha: 0.5),
          width: 1.4,
        ),
        activeColor: Colors.blue.shade600,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }

  Future<void> _startManualCloudMapping() async {
    if (_isCloudMapping) return;

    // Start a foreground cloud-mapping run with notifications. If the app is
    // backgrounded, the lifecycle handler in main.dart will hand this off to
    // WorkManager so it can continue.
    final tsm = TaskStateManager.instance;
    final cancelNotifier = ValueNotifier<bool>(false);
    tsm.cloudMappingCancelNotifier = cancelNotifier;
    tsm.startTask(ActiveTaskType.cloudMapping);

    setState(() {
      _isCloudMapping = true;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Starting cloud mapping in foreground...'),
        backgroundColor: Colors.blue,
      ),
    );

    try {
      final integrationService = CloudDataIntegrationService();
      final completed = await integrationService.mapAllCloudData(
        showNotifications: true,
        cancelRequested: cancelNotifier,
      );
      if (completed) {
        await DataMappingLastRun.saveLastCloudMappingTime();
        final updated = await DataMappingLastRun.getLastCloudMappingTime();
        if (mounted) {
          setState(() {
            _lastCloudMappingAt = updated;
          });
        } else {
          _lastCloudMappingAt = updated;
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to run cloud mapping: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isCloudMapping = false;
        });
      }
      tsm.endTask(ActiveTaskType.cloudMapping);
      tsm.clearCloudMappingOptions();
    }
  }

  Future<void> _startDeviceMapping() async {
    if (_isDeviceMapping) return;

    try {
      // Determine what to include based on mapping mode
      final bool includePhotos =
          _mappingMode == MappingMode.all ? true : _includePhotos;
      final bool includeVideos =
          _mappingMode == MappingMode.all ? true : _includeVideos;
      final bool includeDocuments =
          _mappingMode == MappingMode.all ? true : _includeDocuments;

      // Track this foreground run so lifecycle can hand it off to WorkManager
      final cancelNotifier = ValueNotifier<bool>(false);
      final tsm = TaskStateManager.instance;
      tsm.setDeviceMappingOptions(
        includePhotos: includePhotos,
        includeVideos: includeVideos,
        includeDocuments: includeDocuments,
        mapHiddenFiles: _mapHiddenFiles,
        cancelNotifier: cancelNotifier,
      );
      tsm.startTask(ActiveTaskType.deviceMapping);

      setState(() {
        _isDeviceMapping = true;
      });

      // Show rich loading dialog with Cancel / Continue in background actions
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => DeviceMappingLoadingDialog(
          onCancel: () {
            cancelNotifier.value = true;
            tsm.endTask(ActiveTaskType.deviceMapping);
            tsm.clearDeviceMappingOptions();
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Device mapping cancelled'),
                  backgroundColor: Colors.orange,
                ),
              );
            }
          },
          onContinueInBackground: () async {
            cancelNotifier.value = true;
            try {
              await CloudDataBackgroundService.scheduleDeviceMappingInBackground(
                includePhotos: includePhotos,
                includeVideos: includeVideos,
                includeDocuments: includeDocuments,
                mapHiddenFiles: _mapHiddenFiles,
              );
              await DeviceMappingNotificationService
                  .showBackgroundHandoffNotification();
            } catch (e) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Failed to continue in background: $e',
                    ),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            } finally {
              tsm.endTask(ActiveTaskType.deviceMapping);
              tsm.clearDeviceMappingOptions();
            }
          },
        ),
      );

      // Run the actual mapping work in the foreground with notifications
      final deviceService = DeviceDataMappingService();
      final completed = await deviceService.mapDeviceData(
        cancelRequested: cancelNotifier,
        fromBackground: false,
        showNotifications: true,
        includePhotos: includePhotos,
        includeVideos: includeVideos,
        includeDocuments: includeDocuments,
        mapHiddenFiles: _mapHiddenFiles,
      );
      if (completed) {
        if (_mappingMode == MappingMode.all) {
          await DataMappingLastRun.saveLastDeviceMappingTime();
          final updated = await DataMappingLastRun.getLastDeviceMappingTime();
          if (mounted) {
            setState(() {
              _lastDeviceMappingAt = updated;
            });
          } else {
            _lastDeviceMappingAt = updated;
          }
        } else if (_mappingMode == MappingMode.custom) {
          await DataMappingLastRun.saveLastDeviceCustomMappingTime();
          final updated = await DataMappingLastRun.getLastDeviceCustomMappingTime();
          if (mounted) {
            setState(() {
              _lastCustomScanAt = updated;
            });
          } else {
            _lastCustomScanAt = updated;
          }
        }
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Device mapping completed'),
            backgroundColor: Color(0xFF6C63FF),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to start device mapping: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isDeviceMapping = false;
        });
      }
      final tsm = TaskStateManager.instance;
      if (tsm.hasActiveTask(ActiveTaskType.deviceMapping)) {
        tsm.endTask(ActiveTaskType.deviceMapping);
        tsm.clearDeviceMappingOptions();
      }
    }
  }

  void _showAccountFiles(String accountId) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => AccountFilesScreen(accountId: accountId),
      ),
    );
  }

  void _showDuplicateDetails(String groupId) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => DuplicateDetailsScreen(groupId: groupId),
      ),
    );
  }
}

class AccountFilesScreen extends StatefulWidget {
  final String accountId;

  const AccountFilesScreen({super.key, required this.accountId});

  @override
  State<AccountFilesScreen> createState() => _AccountFilesScreenState();
}

class _AccountFilesScreenState extends State<AccountFilesScreen> {
  final CloudDataMappingService _mappingService = CloudDataMappingService();
  List<AccountDataEntry> _files = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadAccountFiles();
  }

  Future<void> _loadAccountFiles() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await _mappingService.init();
      final files = await _mappingService.getAccountData(accountId: widget.accountId);
      setState(() {
        _files = files;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Failed to load files: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Files - ${widget.accountId}'),
        backgroundColor: Colors.blue[600],
        foregroundColor: Colors.white,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
              ? Center(child: Text('Error: $_errorMessage'))
              : ListView.builder(
                  itemCount: _files.length,
                  itemBuilder: (context, index) {
                    final file = _files[index];
                    return ListTile(
                      leading: Icon(
                        _getFileIcon(file.mediaType),
                        color: file.isDuplicate ? Colors.orange : Colors.blue,
                      ),
                      title: Text(file.pathRelative),
                      subtitle: Text('${_formatBytes(file.sizeBytes)} • ${file.provider}'),
                      trailing: file.isDuplicate
                          ? const Icon(Icons.copy_all, color: Colors.orange)
                          : null,
                    );
                  },
                ),
    );
  }

  IconData _getFileIcon(String mediaType) {
    switch (mediaType.toLowerCase()) {
      case 'photo':
        return Icons.image;
      case 'video':
        return Icons.videocam;
      case 'doc':
        return Icons.description;
      default:
        return Icons.insert_drive_file;
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)}GB';
  }
}

class AccountDuplicatesScreen extends StatefulWidget {
  final String accountId;

  const AccountDuplicatesScreen({super.key, required this.accountId});

  @override
  State<AccountDuplicatesScreen> createState() => _AccountDuplicatesScreenState();
}

class _AccountDuplicatesScreenState extends State<AccountDuplicatesScreen> {
  final CloudDataMappingService _mappingService = CloudDataMappingService();
  List<AccountDataEntry> _duplicates = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadAccountDuplicates();
  }

  Future<void> _loadAccountDuplicates() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await _mappingService.init();
      final duplicates = await _mappingService.getAccountData(
        accountId: widget.accountId,
        duplicatesOnly: true,
      );
      setState(() {
        _duplicates = duplicates;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Failed to load duplicates: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Duplicates - ${widget.accountId}'),
        backgroundColor: Colors.orange[600],
        foregroundColor: Colors.white,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
              ? Center(child: Text('Error: $_errorMessage'))
              : _duplicates.isEmpty
                  ? const Center(child: Text('No duplicates found'))
                  : ListView.builder(
                      itemCount: _duplicates.length,
                      itemBuilder: (context, index) {
                        final duplicate = _duplicates[index];
                        return ListTile(
                          leading: const Icon(Icons.copy_all, color: Colors.orange),
                          title: Text(duplicate.pathRelative),
                          subtitle: Text('${_formatBytes(duplicate.sizeBytes)} • ${duplicate.provider}'),
                          trailing: Text(duplicate.duplicateGroupId ?? ''),
                        );
                      },
                    ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)}GB';
  }
}

class DuplicateDetailsScreen extends StatefulWidget {
  final String groupId;

  const DuplicateDetailsScreen({super.key, required this.groupId});

  @override
  State<DuplicateDetailsScreen> createState() => _DuplicateDetailsScreenState();
}

class _DuplicateDetailsScreenState extends State<DuplicateDetailsScreen> {
  final CloudDataMappingService _mappingService = CloudDataMappingService();
  List<AccountDataEntry> _duplicateEntries = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadDuplicateDetails();
  }

  Future<void> _loadDuplicateDetails() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      await _mappingService.init();
      final entries = await _mappingService.getDuplicateEntries(widget.groupId);
      setState(() {
        _duplicateEntries = entries;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Failed to load duplicate details: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Duplicate Details'),
        backgroundColor: Colors.red[600],
        foregroundColor: Colors.white,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
              ? Center(child: Text('Error: $_errorMessage'))
              : ListView.builder(
                  itemCount: _duplicateEntries.length,
                  itemBuilder: (context, index) {
                    final entry = _duplicateEntries[index];
                    return ListTile(
                      leading: const Icon(Icons.copy_all, color: Colors.red),
                      title: Text(entry.pathRelative),
                      subtitle: Text('${entry.accountId} • ${entry.provider} • ${_formatBytes(entry.sizeBytes)}'),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete),
                        onPressed: () => _showDeleteConfirmation(entry),
                      ),
                    );
                  },
                ),
    );
  }

  void _showDeleteConfirmation(AccountDataEntry entry) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Duplicate'),
        content: Text('Are you sure you want to delete this duplicate file?\n\n${entry.pathRelative}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              // TODO: Implement delete functionality
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)}GB';
  }
}

