import 'dart:convert';
import 'dart:io';

import '../gate_model.dart';

/// Where the Linux app and the gate daemon keep their data. The app writes
/// settings.json; the daemon reads it and keeps its own state in state.json.
class GateFiles {
  static String get _home => Platform.environment['HOME'] ?? '';

  static String get configDir =>
      '${Platform.environment['XDG_CONFIG_HOME'] ?? '$_home/.config'}/anki_gate';

  static String get stateDir =>
      '${Platform.environment['XDG_STATE_HOME'] ?? '$_home/.local/state'}/anki_gate';

  static File get settingsFile => File('$configDir/settings.json');
  static File get stateFile => File('$stateDir/state.json');
  static File get pidFile => File('$stateDir/daemon.pid');

  /// The deck list as last read from Anki, for when Anki isn't running.
  static File get decksFile => File('$stateDir/decks.json');

  /// XDG autostart entry that starts the daemon at login.
  static File get autostartFile => File(
    '${Platform.environment['XDG_CONFIG_HOME'] ?? '$_home/.config'}'
    '/autostart/io.github.puzzle4286svg.anki_gate.daemon.desktop',
  );

  static GateSettings readSettings() {
    try {
      return GateSettings.fromJson(jsonDecode(settingsFile.readAsStringSync()) as Map);
    } catch (_) {
      return GateSettings.fromJson(const {});
    }
  }

  static void writeSettings(GateSettings s) =>
      _writeAtomic(settingsFile, const JsonEncoder.withIndent('  ').convert(s.toJson()));

  /// The popup's colours, from the app's theme: {"background": ARGB, "text": ARGB}.
  static File get bannerFile => File('$configDir/banner.json');

  static void writeBannerColors(int background, int text) {
    final json = jsonEncode({'background': background, 'text': text});
    try {
      if (bannerFile.readAsStringSync() == json) return;
    } catch (_) {}
    _writeAtomic(bannerFile, json);
  }

  /// (background, text) as ARGB, or null if the app hasn't written them yet.
  static (int, int)? readBannerColors() {
    try {
      final m = jsonDecode(bannerFile.readAsStringSync()) as Map;
      return ((m['background'] as num).toInt(), (m['text'] as num).toInt());
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> readState() {
    try {
      return Map<String, dynamic>.from(jsonDecode(stateFile.readAsStringSync()) as Map);
    } catch (_) {
      return {};
    }
  }

  static void writeState(Map<String, Object?> state) => _writeAtomic(stateFile, jsonEncode(state));

  /// Writes through a temporary file, so a reader never sees half a file.
  static void _writeAtomic(File f, String content) {
    f.parent.createSync(recursive: true);
    final tmp = File('${f.path}.tmp');
    tmp.writeAsStringSync(content, flush: true);
    tmp.renameSync(f.path);
  }

  /// The running daemon's PID, or null if it isn't running.
  static int? runningDaemon() {
    try {
      final pid = int.parse(pidFile.readAsStringSync().trim());
      final cmd = File('/proc/$pid/cmdline').readAsStringSync();
      return cmd.contains('anki_gate_daemon') ? pid : null;
    } catch (_) {
      return null;
    }
  }
}
