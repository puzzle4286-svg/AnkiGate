import 'package:flutter/material.dart';

import 'linux/updater.dart';
import 'settings_screen.dart' show appVersion;

/// Linux: checks once per start whether a newer AnkiGate is on GitHub and, if so,
/// offers it in a bar at the bottom; Update installs it and restarts the app.
Future<void> offerUpdate(GlobalKey<ScaffoldMessengerState> messenger) async {
  final updater = Updater.find(appVersion);
  final latest = await updater?.newerVersion();
  if (updater == null || latest == null) return;

  void show(String text, {String? action, VoidCallback? onPressed}) {
    messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          behavior: SnackBarBehavior.floating,
          duration: action == null ? const Duration(seconds: 8) : const Duration(days: 1),
          showCloseIcon: action != null,
          action: action == null ? null : SnackBarAction(label: action, onPressed: onPressed!),
        ),
      );
  }

  show(
    'AnkiGate $latest is available.',
    action: 'Update',
    onPressed: () async {
      show('Updating to AnkiGate $latest…');
      final error = await updater.install();
      if (error != null) {
        show('Could not update: $error');
        return;
      }
      await updater.restart();
    },
  );
}
