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
    );
  }

  static Future<void> save(GateSettings s) => _channel.invokeMethod('saveSettings', {
        'deckId': s.deckId,
        'deckName': s.deckName,
        'blocked': s.blocked.toList(),
        'required': s.required,
        'minEase': s.minEase,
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

  /// What counts when this is the lowest rating that counts.
  String get countsText => switch (this) {
        Rating.again => 'Every answer counts',
        Rating.hard => 'Hard, Good and Easy count',
        Rating.good => 'Good and Easy count',
        Rating.easy => 'Only Easy counts',
      };
}

class GateSettings {
  GateSettings({
    required this.deckId,
    required this.deckName,
    required this.blocked,
    required this.required,
    required this.minEase,
  });

  int deckId;
  String deckName;
  Set<String> blocked;
  int required;
  /// Lowest rating that counts, as an AnkiDroid ease (1 Again … 4 Easy).
  int minEase;
}
