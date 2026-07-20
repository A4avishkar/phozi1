import 'package:flutter/material.dart';

/// Centralized snackbar / user feedback helpers.
class FeedbackUtil {
  FeedbackUtil._();

  static void showSnack(
    BuildContext context, {
    required String message,
    bool isError = false,
    Duration duration = const Duration(seconds: 3),
  }) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red : null,
        duration: duration,
      ),
    );
  }

  static void showSuccess(BuildContext context, String message) {
    showSnack(context, message: message, isError: false);
  }

  static void showError(BuildContext context, String message) {
    showSnack(context, message: message, isError: true);
  }
}
