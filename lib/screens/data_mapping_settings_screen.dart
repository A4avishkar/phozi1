import 'package:flutter/material.dart';
import '../services/settings_service.dart';
import '../services/cloud_data_background_service.dart';
import '../widgets/cloud_data_mapping_widgets.dart';

class DataMappingSettingsScreen extends StatefulWidget {
  const DataMappingSettingsScreen({super.key});

  @override
  State<DataMappingSettingsScreen> createState() => _DataMappingSettingsScreenState();
}

class _DataMappingSettingsScreenState extends State<DataMappingSettingsScreen> {
  final SettingsService _settingsService = SettingsService();
  String _selectedFrequency = 'daily';
  bool _isAutoCloudMappingEnabled = false;
  bool _isAutoDeviceMappingEnabled = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final frequency = await _settingsService.getDataMappingFrequency();
    final cloudEnabled = await _settingsService.getAutomaticCloudMappingEnabled();
    final deviceEnabled = await _settingsService.getAutomaticDeviceMappingEnabled();
    if (mounted) {
      setState(() {
        _selectedFrequency = frequency;
        _isAutoCloudMappingEnabled = cloudEnabled;
        _isAutoDeviceMappingEnabled = deviceEnabled;
        _isLoading = false;
      });
    }
  }

  Future<void> _toggleCloudMapping(bool value) async {
    setState(() => _isAutoCloudMappingEnabled = value);
    await _settingsService.setAutomaticCloudMappingEnabled(value);
    
    final mappingManager = CloudDataMappingManager();
    if (value || _isAutoDeviceMappingEnabled) {
      await mappingManager.startAutomaticMapping();
    } else {
      mappingManager.stopAutomaticMapping();
    }
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(value ? 'Automatic cloud mapping enabled' : 'Automatic cloud mapping disabled'),
          backgroundColor: value ? Colors.green.shade600 : Colors.orange.shade600,
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    }
  }

  Future<void> _toggleDeviceMapping(bool value) async {
    setState(() => _isAutoDeviceMappingEnabled = value);
    await _settingsService.setAutomaticDeviceMappingEnabled(value);
    
    final mappingManager = CloudDataMappingManager();
    if (value || _isAutoCloudMappingEnabled) {
      await mappingManager.startAutomaticMapping();
    } else {
      mappingManager.stopAutomaticMapping();
    }
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(value ? 'Automatic device mapping enabled' : 'Automatic device mapping disabled'),
          backgroundColor: value ? Colors.green.shade600 : Colors.orange.shade600,
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    }
  }

  Future<void> _saveSettings(String frequency) async {
    setState(() => _selectedFrequency = frequency);
    await _settingsService.setDataMappingFrequency(frequency);
    
    // Update the preference (no periodic task to update)
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Frequency updated to every ${_getFrequencyLabel(frequency).toLowerCase()}'),
          backgroundColor: Colors.green.shade600,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
    }
  }

  String _getFrequencyLabel(String frequency) {
    switch (frequency) {
      case 'daily':
        return 'Day';
      case 'weekly':
        return 'Week';
      case 'monthly':
        return 'Month';
      default:
        return frequency;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text(
          'Scheduling Settings',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        elevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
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
                    Colors.blue.shade800,
                    Colors.blue.shade500,
                    Colors.white,
                  ],
          ),
        ),
        child: SafeArea(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator(color: Colors.white))
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CloudDataMappingCard(
                        title: 'Automatic Background Refresh',
                        child: Column(
                          children: [
                            SwitchListTile(
                              title: const Text(
                                'Cloud Data Refresh',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                              subtitle: const Text(
                                'Automatically refresh mapping for cloud accounts',
                                style: TextStyle(fontSize: 12),
                              ),
                              value: _isAutoCloudMappingEnabled,
                              secondary: Icon(
                                Icons.cloud_sync,
                                color: _isAutoCloudMappingEnabled ? Colors.blue : Colors.grey,
                              ),
                              onChanged: _toggleCloudMapping,
                              activeColor: Colors.blue,
                            ),
                            const Divider(height: 1, indent: 56),
                            SwitchListTile(
                              title: const Text(
                                'Device Data Refresh',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                              subtitle: const Text(
                                'Automatically scan and index local device files',
                                style: TextStyle(fontSize: 12),
                              ),
                              value: _isAutoDeviceMappingEnabled,
                              secondary: Icon(
                                Icons.phonelink_setup,
                                color: _isAutoDeviceMappingEnabled ? Colors.blue : Colors.grey,
                              ),
                              onChanged: _toggleDeviceMapping,
                              activeColor: Colors.blue,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      CloudDataMappingCard(
                        title: 'Data Mapping Frequency',
                        child: Column(
                          children: [
                            _buildFrequencyOption(
                              title: 'Every Day',
                              subtitle: 'Run mapping once every 24 hours',
                              value: 'daily',
                              icon: Icons.today,
                            ),
                            const Divider(height: 1, indent: 56),
                            _buildFrequencyOption(
                              title: 'Every Week',
                              subtitle: 'Run mapping once every 7 days',
                              value: 'weekly',
                              icon: Icons.calendar_view_week,
                            ),
                            const Divider(height: 1, indent: 56),
                            _buildFrequencyOption(
                              title: 'Every Month',
                              subtitle: 'Run mapping once every 30 days',
                              value: 'monthly',
                              icon: Icons.calendar_month,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8.0),
                        child: Text(
                          'Background mapping ensures your cloud and device data stats are always up to date even when the app is closed.',
                          style: TextStyle(
                            color: isDark ? Colors.white70 : Colors.blueGrey.shade600,
                            fontSize: 13,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildFrequencyOption({
    required String title,
    required String subtitle,
    required String value,
    required IconData icon,
  }) {
    final isSelected = _selectedFrequency == value;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      leading: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: isSelected 
              ? Colors.blue.withValues(alpha: 0.15) 
              : (isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade100),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          icon,
          color: isSelected ? Colors.blue : (isDark ? Colors.white70 : Colors.grey),
          size: 24,
        ),
      ),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
          color: isDark ? Colors.white : Colors.black87,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          fontSize: 12,
          color: isDark ? Colors.white70 : Colors.grey.shade600,
        ),
      ),
      trailing: isSelected
          ? const Icon(Icons.check_circle, color: Colors.blue)
          : null,
      onTap: () => _saveSettings(value),
    );
  }
}
