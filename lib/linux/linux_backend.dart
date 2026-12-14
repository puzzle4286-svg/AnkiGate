import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import '../native.dart';
import 'anki_connect.dart';
import 'desktop_apps.dart';
import 'gate_files.dart';
import 'window_tracker.dart';

/// The Linux side of [Native]: settings in a file the gate daemon reads, Anki desktop
/// through AnkiConnect, apps from their .desktop files.
class LinuxBackend implements NativeBackend {
  final _anki = AnkiConnect();

  @override
  Future<GateStatus> status() async => GateStatus(
    // On GNOME, "on" also takes the window-tracking extension (installed by Turn on).
    serviceEnabled:
        GateFiles.runningDaemon() != null &&
        (!WindowTracker.isGnome || WindowTracker.installed || _extensionSource == null),
    ankiInstalled: AnkiLauncher.installed,
    // Anki itself needn't be open: the gate starts it when needed.
    ankiPermission: AnkiLauncher.hasAnkiConnect || await _anki.reachable(),
    needsRelogin: WindowTracker.isGnome && WindowTracker.installed && !await _trackerRunning(),
  );

  static String? _exeOf(int pid) {
    try {
      return Link('/proc/$pid/exe').targetSync();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> popupPlacementPending() async {
    if (!WindowTracker.isGnome) return false;
    final t = WindowTracker();
    try {
      return await t.supports('ShowBanner') == false;
    } finally {
      await t.close();
    }
  }

  static Future<bool> _trackerRunning() async {
    try {
      final t = WindowTracker();
      final ok = await t.windows() != null;
      await t.close();
      return ok;
    } catch (_) {
      return false;
    }
  }

  /// The GNOME Shell extension: next to the app in a build, or in the source tree.
  static Directory? get _extensionSource {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    for (final dir in [
      '$exeDir/gnome-extension/${WindowTracker.uuid}',
      'linux/gnome-extension/${WindowTracker.uuid}',
    ]) {
      if (File('$dir/extension.js').existsSync()) return Directory(dir);
    }
    return null;
  }

  @override
  Future<bool> requestAnkiPermission() => _anki.reachable();

  @override
  Future<void> setIconStyle(String style) async {}

  @override
  Future<void> setBannerColors(int background, int text) async =>
      GateFiles.writeBannerColors(background, text);

  /// The daemon sits next to the app's executable (see tool/build_linux.sh).
  static File get daemonExecutable =>
      File('${File(Platform.resolvedExecutable).parent.path}/anki_gate_daemon');

  @override
  Future<void> enableBlocking() async {
    final daemon = daemonExecutable;
    if (!daemon.existsSync()) {
      throw StateError(
        'The gate (${daemon.path}) is missing. Build AnkiGate with tool/build_linux.sh.',
      );
    }
    // On GNOME the gate needs the Shell extension to see which window you open.
    final extension = _extensionSource;
    if (WindowTracker.isGnome && extension != null && !await _trackerRunning()) {
      await WindowTracker.install(extension);
    }
    final autostart = GateFiles.autostartFile;
    autostart.parent.createSync(recursive: true);
    autostart.writeAsStringSync('''[Desktop Entry]
Type=Application
Name=AnkiGate gate
Comment=Blocks apps until you have answered your Anki cards
Exec="${daemon.path}"
Icon=io.github.puzzle4286svg.anki_gate
NoDisplay=true
X-GNOME-Autostart-enabled=true
''');
    // An older gate may still be running (e.g. replaced by a reinstall, which shows as
    // "(deleted)"): restart it, so this build's gate runs.
    final old = GateFiles.runningDaemon();
    if (old != null && _exeOf(old) != daemon.resolveSymbolicLinksSync()) {
      Process.killPid(old, ProcessSignal.sigterm);
      for (var i = 0; i < 20 && GateFiles.runningDaemon() != null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    if (GateFiles.runningDaemon() == null) {
      await Process.start(daemon.path, const [], mode: ProcessStartMode.detached);
      // Give it a moment to write its PID, so the status shows it running.
      for (var i = 0; i < 20 && GateFiles.runningDaemon() == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  }

  @override
  Future<void> openAnki() async {
    await AnkiLauncher.launch();
    // Wait for AnkiConnect, so the caller's refresh sees the decks.
    for (var i = 0; i < 40 && !await _anki.reachable(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  /// From Anki when it is open (and remembered); otherwise the remembered list, without
  /// due counts (they'd be out of date).
  @override
  Future<List<Deck>> decks() async {
    if (await _anki.reachable()) {
      final decks = await _anki.decks();
      try {
        GateFiles.decksFile.parent.createSync(recursive: true);
        GateFiles.decksFile.writeAsStringSync(
          jsonEncode([
            for (final d in decks) {'id': d.id, 'name': d.name},
          ]),
        );
      } catch (_) {}
      return [for (final d in decks) Deck(id: d.id, name: d.name, due: d.due)];
    }
    try {
      final list = jsonDecode(GateFiles.decksFile.readAsStringSync()) as List;
      return [
        for (final m in list.cast<Map<String, dynamic>>())
          Deck(id: (m['id'] as num).toInt(), name: m['name'] as String, due: -1),
      ];
    } catch (_) {
      return [];
    }
  }

  @override
  Future<List<AppInfo>> apps() => Isolate.run(
    () => [
      for (final a in installedApps())
        AppInfo(package: a.id, label: a.name, icon: iconPng(a.icon), essential: a.essential),
    ],
  );

  @override
  Future<GateSettings> settings() async => GateFiles.readSettings();

  @override
  Future<void> save(GateSettings s) async => GateFiles.writeSettings(s);
}
