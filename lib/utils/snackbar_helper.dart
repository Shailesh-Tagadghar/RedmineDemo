import 'package:flutter/material.dart';

// A global key so snackbars can be triggered from anywhere (controllers,
// services) without needing a BuildContext passed around, while avoiding
// GetX's Get.showSnackbar entirely.
//
// Get.showSnackbar() throws a null-check crash inside
// SnackbarController._configureOverlay whenever its internal Overlay
// isn't ready — a known GetX fragility. ScaffoldMessenger is Flutter's own
// mechanism and doesn't have this failure mode.
final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

void showAppSnackbar({
  required String title,
  required String message,
  bool isError = false,
}) {
  final messenger = scaffoldMessengerKey.currentState;

  if (messenger == null) {
    debugPrint("Snackbar suppressed (no ScaffoldMessenger attached yet): "
        "$title - $message");
    return;
  }

  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
      duration: Duration(seconds: isError ? 4 : 3),
      behavior: SnackBarBehavior.floating,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          Text(message, style: const TextStyle(color: Colors.white)),
        ],
      ),
    ),
  );
}