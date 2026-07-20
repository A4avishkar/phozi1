import 'package:flutter/material.dart';

/// Shows the trouble (cloud) image with problem title and message.
/// Use for no connection, network errors, or any generic problem state.
class ProblemStateWidget extends StatelessWidget {
  /// Short title (e.g. "No connection", "Something went wrong").
  final String title;

  /// Detailed problem message to display below the title.
  final String message;

  /// Optional retry callback; if set, a Retry button is shown.
  final VoidCallback? onRetry;

  /// Optional custom action (e.g. "Open Settings") instead of or in addition to retry.
  final Widget? action;

  /// Height of the trouble image. Default 160.
  final double imageHeight;

  const ProblemStateWidget({
    super.key,
    required this.title,
    required this.message,
    this.onRetry,
    this.action,
    this.imageHeight = 160,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image.asset(
              'assets/trouble/trouble.png',
              height: imageHeight,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => Icon(
                Icons.cloud_off,
                size: imageHeight,
                color: Colors.grey.shade400,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade700,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey.shade600,
              ),
              textAlign: TextAlign.center,
            ),
            if (action != null || onRetry != null) ...[
              const SizedBox(height: 24),
              if (action != null) action!,
              if (action != null && onRetry != null) const SizedBox(height: 12),
              if (onRetry != null)
                ElevatedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
