import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import 'gate_model.dart';
import 'linux/linux_backend.dart';

export 'gate_model.dart';

/// Talks to the platform side, which owns the gate, the Anki API and the stored
/// settings: MainActivity.kt on Android, the gate daemon's files on Linux.
class Native {
  static final NativeBackend _backend = Platform.isLinux ? LinuxBackend() : _AndroidBackend();

  /// Linux desktop (Anki + AnkiConnect) rather than Android (AnkiDroid).
  static bool get isDesktop => Platform.isLinux;

  /// The Anki app the gate studies in.
  static String get ankiName => isDesktop ? 'Anki' : 'AnkiDroid';

  static Future<GateStatus> status() => _backend.status();
  static Future<bool> requestAnkiPermission() => _backend.requestAnkiPermission();

  /// Switches the launcher icon to the style's version (flat, neon, grayscale). Takes
  /// effect once the app is in the background. Android only.
  static Future<void> setIconStyle(String style) => _backend.setIconStyle(style);

  /// The gate's popup colours (ARGB), taken from the app's theme so the popup matches it.
  static Future<void> setBannerColors(int background, int text) =>
      _backend.setBannerColors(background, text);

  /// Android: opens Accessibility settings. Linux: starts the gate daemon, also at login.
  static Future<void> enableBlocking() => _backend.enableBlocking();

  /// Linux (GNOME): the popup can't be moved yet, because GNOME is still running the
  /// window-tracking extension from before an update (until the next login).
  static Future<bool> popupPlacementPending() =>
      _backend.popupPlacementPending().catchError((_) => false);

  /// Linux: starts Anki (needed for AnkiConnect).
  static Future<void> openAnki() => _backend.openAnki();
  static Future<List<Deck>> decks() => _backend.decks();
  static Future<List<AppInfo>> apps() => _backend.apps();
  static Future<GateSettings> settings() => _backend.settings();
  static Future<void> save(GateSettings s) => _backend.save(s);
}

abstract class NativeBackend {
  Future<GateStatus> status();
  Future<bool> requestAnkiPermission();
  Future<void> setIconStyle(String style);
  Future<void> setBannerColors(int background, int text);
  Future<bool> popupPlacementPending();
  Future<void> enableBlocking();
  Future<void> openAnki();
  Future<List<Deck>> decks();
  Future<List<AppInfo>> apps();
  Future<GateSettings> settings();
  Future<void> save(GateSettings s);
}

class _AndroidBackend implements NativeBackend {
  static const _channel = MethodChannel('anki_gate/native');

  @override
  Future<GateStatus> status() async {
    final m = Map<String, dynamic>.from(await _channel.invokeMethod('status'));
    return GateStatus(
      serviceEnabled: m['serviceEnabled'] as bool,
      ankiInstalled: m['ankiInstalled'] as bool,
      ankiPermission: m['ankiPermission'] as bool,
    );
  }

  @override
  Future<bool> requestAnkiPermission() async =>
      (await _channel.invokeMethod<bool>('requestAnkiPermission')) ?? false;

  @override
  Future<void> setIconStyle(String style) => _channel.invokeMethod('setIconStyle', style);

  @override
  Future<void> setBannerColors(int background, int text) =>
      _channel.invokeMethod('setBannerColors', {'background': background, 'text': text});

  @override
  Future<bool> popupPlacementPending() async => false;

  @override
  Future<void> enableBlocking() => _channel.invokeMethod('openAccessibilitySettings');

  @override
  Future<void> openAnki() async {}

  @override
  Future<List<Deck>> decks() async {
    final list = await _channel.invokeListMethod<dynamic>('decks') ?? [];
    return list.map((e) {
      final m = Map<String, dynamic>.from(e);
      return Deck(
        id: (m['id'] as num).toInt(),
        name: m['name'] as String,
        due: (m['due'] as num).toInt(),
      );
    }).toList();
  }

  @override
  Future<List<AppInfo>> apps() async {
    final list = await _channel.invokeListMethod<dynamic>('apps') ?? [];
    return list.map((e) {
      final m = Map<String, dynamic>.from(e);
      return AppInfo(
        package: m['package'] as String,
        label: m['label'] as String,
        icon: m['icon'] as Uint8List?,
        essential: m['essential'] as bool? ?? false,
      );
    }).toList();
  }

  @override
  Future<GateSettings> settings() async =>
      GateSettings.fromJson(Map<String, dynamic>.from(await _channel.invokeMethod('settings')));

  @override
  Future<void> save(GateSettings s) => _channel.invokeMethod('saveSettings', s.toJson());
}

class GateStatus {
  const GateStatus({
    required this.serviceEnabled,
    required this.ankiInstalled,
    required this.ankiPermission,
    this.needsRelogin = false,
  });

  /// Android: the Accessibility service is on. Linux: the gate daemon is running.
  final bool serviceEnabled;
  final bool ankiInstalled;

  /// Android: AnkiDroid API permission. Linux: AnkiConnect answers (Anki is open).
  final bool ankiPermission;

  /// Linux (GNOME): the window-tracking extension is installed but GNOME loads it only
  /// at the next login. Until then locked apps are paused instead.
  final bool needsRelogin;

  bool get ready => serviceEnabled && ankiInstalled && ankiPermission && !needsRelogin;
}

class Deck {
  const Deck({required this.id, required this.name, required this.due});
  final int id;
  final String name;
  final int due;
}

class AppInfo {
  const AppInfo({
    required this.package,
    required this.label,
    required this.icon,
    this.essential = false,
  });

  /// Android package name, or the .desktop file id on Linux.
  final String package;
  final String label;

  /// PNG bytes, or null when there is none (the list shows a generic icon).
  final Uint8List? icon;

  /// Phone, settings, terminal or the home screen: "Select all" leaves these alone.
  final bool essential;
}
