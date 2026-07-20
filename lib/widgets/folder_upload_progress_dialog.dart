import 'package:flutter/material.dart';

/// Dialog showing progress of folder upload
class FolderUploadProgressDialog extends StatefulWidget {
  final int totalFiles;
  final VoidCallback onCancel;

  const FolderUploadProgressDialog({
    super.key,
    required this.totalFiles,
    required this.onCancel,
  });

  @override
  State<FolderUploadProgressDialog> createState() =>
      FolderUploadProgressDialogState();
}

class FolderUploadProgressDialogState
    extends State<FolderUploadProgressDialog> {
  int currentFile = 0;
  String currentFileName = '';
  int uploadedCount = 0;
  int failedCount = 0;

  void updateProgress(int current, String fileName) {
    if (mounted) {
      setState(() {
        currentFile = current;
        currentFileName = fileName;
      });
    }
  }

  void incrementUploaded() {
    if (mounted) {
      setState(() {
        uploadedCount++;
      });
    }
  }

  void incrementFailed() {
    if (mounted) {
      setState(() {
        failedCount++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress =
        widget.totalFiles > 0 ? currentFile / widget.totalFiles : 0.0;

    return WillPopScope(
      onWillPop: () async => false, // Prevent back button
      child: AlertDialog(
        title: Row(
          children: [
            Icon(Icons.cloud_upload, color: Colors.blue),
            SizedBox(width: 12),
            Expanded(child: Text('Uploading Folder')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Progress bar
            LinearProgressIndicator(
              value: progress,
              backgroundColor: Colors.grey[300],
              valueColor: AlwaysStoppedAnimation<Color>(Colors.blue),
            ),
            SizedBox(height: 16),

            // File counter
            Text(
              'File $currentFile of ${widget.totalFiles}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
            SizedBox(height: 8),

            // Current file name
            Text(
              currentFileName,
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey[600],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            SizedBox(height: 16),

            // Success/Failure counts
            Row(
              children: [
                Icon(Icons.check_circle, color: Colors.green, size: 16),
                SizedBox(width: 4),
                Text('$uploadedCount uploaded'),
                SizedBox(width: 16),
                if (failedCount > 0) ...[
                  Icon(Icons.error, color: Colors.red, size: 16),
                  SizedBox(width: 4),
                  Text('$failedCount failed'),
                ],
              ],
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: widget.onCancel,
            icon: Icon(Icons.cancel),
            label: Text('Cancel'),
            style: TextButton.styleFrom(
              foregroundColor: Colors.red,
            ),
          ),
        ],
      ),
    );
  }
}
