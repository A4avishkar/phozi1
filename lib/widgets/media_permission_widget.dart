import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

class MediaPermissionWidget extends StatefulWidget {
  final Widget child; // The widget to show if permission is granted

  const MediaPermissionWidget({super.key, required this.child});

  @override
  State<MediaPermissionWidget> createState() => _MediaPermissionWidgetState();
}

class _MediaPermissionWidgetState extends State<MediaPermissionWidget> {
  bool? _hasPermission;

  @override
  void initState() {
    super.initState();
    _checkPermission();
  }

  Future<void> _checkPermission() async {
    var status = await Permission.photos.status;
    if (!status.isGranted) {
      status = await Permission.photos.request();
    }
    // For older Android versions
    if (!status.isGranted) {
      status = await Permission.storage.request();
    }
    setState(() {
      _hasPermission = status.isGranted;
    });
  }

  void _openSettings() {
    openAppSettings();
  }

  @override
  Widget build(BuildContext context) {
    if (_hasPermission == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_hasPermission == true) {
      return widget.child;
    }
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.lock, size: 48, color: Colors.red),
          const SizedBox(height: 16),
          const Text(
            'Permission denied.\nPlease allow access to device media.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _checkPermission,
            child: const Text('Try Again'),
          ),
          TextButton(
            onPressed: _openSettings,
            child: const Text('Open App Settings'),
          ),
        ],
      ),
    );
  }
}
