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
      rule: CountRule.fromNative(m['rule'] as String),
    );
  }

  static Future<void> save(GateSettings s) => _channel.invokeMethod('saveSettings', {
        'deckId': s.deckId,
        'deckName': s.deckName,
        'blocked': s.blocked.toList(),
        'required': s.required,
        'rule': s.rule.nativeName,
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
  const AppInfo({required this.package, required this.label, required this.icon});
  final String package;
  final String label;
  final Uint8List icon;
}

/// Names match the Kotlin enum in GatePrefs.kt.
enum CountRule {
  easy('EASY', 'Easy'),
  goodOrEasy('GOOD_OR_EASY', 'Good or Easy'),
  any('ANY', 'Any');

  const CountRule(this.nativeName, this.label);
  final String nativeName;
  final String label;

  static CountRule fromNative(String name) =>
      values.firstWhere((r) => r.nativeName == name, orElse: () => easy);
}

class GateSettings {
  GateSettings({
    required this.deckId,
    required this.deckName,
    required this.blocked,
    required this.required,
    required this.rule,
  });

  int deckId;
  String deckName;
  Set<String> blocked;
  int required;
  CountRule rule;
}
