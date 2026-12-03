import 'package:flutter/services.dart';

/// Talks to the Android side (MainActivity.kt), which owns the gate service,
/// the AnkiDroid API and the stored settings.
class Native {
  static const _channel = MethodChannel('anki_gate/native');

  static Future<GateStatus> status() async {
    final m = Map<String, dynamic>.from(await _channel.invokeMethod('status'));
    return GateStatus(
      serviceEnabled: m['serviceEnabled'] as bool,
      ankiInstalled: m['ankiInstalled'] as bool,
      ankiPermission: m['ankiPermission'] as bool,
    );
  }

  static Future<bool> requestAnkiPermission() async =>
      (await _channel.invokeMethod<bool>('requestAnkiPermission')) ?? false;

  /// Switches the launcher icon to the style's version (flat, neon, grayscale). Takes
  /// effect once the app is in the background.
  static Future<void> setIconStyle(String style) => _channel.invokeMethod('setIconStyle', style);

  static Future<void> openAccessibilitySettings() =>
      _channel.invokeMethod('openAccessibilitySettings');

  static Future<List<Deck>> decks() async {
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

  static Future<List<AppInfo>> apps() async {
    final list = await _channel.invokeListMethod<dynamic>('apps') ?? [];
    return list.map((e) {
      final m = Map<String, dynamic>.from(e);
      return AppInfo(
        package: m['package'] as String,
        label: m['label'] as String,
        icon: m['icon'] as Uint8List,
        essential: m['essential'] as bool? ?? false,
      );
    }).toList();
  }

  static Future<GateSettings> settings() async {
    final m = Map<String, dynamic>.from(await _channel.invokeMethod('settings'));
    return GateSettings(
      deckId: (m['deckId'] as num).toInt(),
      deckName: m['deckName'] as String,
      blocked: Set<String>.from(m['blocked'] as List),
      required: m['required'] as int,
      minEase: (m['minEase'] as num).toInt(),
      unlockSeconds: (m['unlockSeconds'] as num?)?.toInt() ?? 300,
    );
  }

  static Future<void> save(GateSettings s) => _channel.invokeMethod('saveSettings', {
        'deckId': s.deckId,
        'deckName': s.deckName,
        'blocked': s.blocked.toList(),
        'required': s.required,
        'minEase': s.minEase,
        'unlockSeconds': s.unlockSeconds,
      });
}

class GateStatus {
  const GateStatus({
    required this.serviceEnabled,
    required this.ankiInstalled,
    required this.ankiPermission,
  });

  final bool serviceEnabled;
  final bool ankiInstalled;
  final bool ankiPermission;

  bool get ready => serviceEnabled && ankiInstalled && ankiPermission;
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

  final String package;
  final String label;
  final Uint8List icon;

  /// Phone, settings or the home screen: "Select all" leaves these alone.
  final bool essential;
}

/// AnkiDroid's answer ratings (the "ease"), lowest first.
enum Rating {
  again(1, 'Again'),
  hard(2, 'Hard'),
  good(3, 'Good'),
  easy(4, 'Easy');

  const Rating(this.ease, this.label);
  final int ease;
  final String label;

  static Rating fromEase(int ease) =>
      values.firstWhere((r) => r.ease == ease, orElse: () => easy);
}

class GateSettings {
  GateSettings({
    required this.deckId,
    required this.deckName,
    required this.blocked,
    required this.required,
    required this.minEase,
    this.unlockSeconds = 300,
  });

  int deckId;
  String deckName;
  Set<String> blocked;
  int required;
  /// Lowest rating that counts, as an AnkiDroid ease (1 Again … 4 Easy).
  int minEase;

  /// How long after unlocking an app can be left and reopened without cards, counted
  /// from the unlock. 0 locks it again as soon as it leaves the screen.
  int unlockSeconds;
}

/// The most the unlock period can be: 99h 59m 59s.
const maxUnlockSeconds = 99 * 3600 + 59 * 60 + 59;

/// e.g. "1h 5m", "30s", "0s".
String formatDuration(int seconds) {
  final h = seconds ~/ 3600, m = seconds % 3600 ~/ 60, s = seconds % 60;
  final parts = [if (h > 0) '${h}h', if (m > 0) '${m}m', if (s > 0) '${s}s'];
  return parts.isEmpty ? '0s' : parts.join(' ');
}
