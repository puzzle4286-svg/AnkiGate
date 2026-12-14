import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';

/// An app window as GNOME Shell sees it.
class ShellWindow {
  ShellWindow({
    required this.id,
    required this.pid,
    required this.app,
    required this.wmClass,
    required this.minimized,
    required this.focused,
    this.title = '',
  });

  factory ShellWindow.fromJson(Map<String, dynamic> m) => ShellWindow(
    id: int.parse(m['id'] as String),
    pid: (m['pid'] as num?)?.toInt() ?? 0,
    app: m['app'] as String? ?? '',
    wmClass: m['wmClass'] as String? ?? '',
    minimized: m['minimized'] as bool? ?? false,
    focused: m['focused'] as bool? ?? false,
    title: m['title'] as String? ?? '',
  );

  final int id;
  final int pid;

  /// The desktop file id GNOME matched it to, e.g. `firefox_firefox.desktop`; for an
  /// unmatched window something like `window:12`.
  final String app;
  final String wmClass;
  final bool minimized;
  final bool focused;
  final String title;

  /// Desktop file id without ".desktop".
  String get appId => app.endsWith('.desktop') ? app.substring(0, app.length - 8) : app;

  bool get isAnki =>
      const {'anki', 'net.ankiweb.anki'}.contains(appId.toLowerCase()) ||
      wmClass.toLowerCase() == 'anki';
}

/// Talks to AnkiGate's GNOME Shell extension (linux/gnome-extension), which can see the
/// focused window and minimize or maximize windows, also on Wayland.
class WindowTracker {
  WindowTracker() : _client = DBusClient.session() {
    _shell = DBusRemoteObject(_client, name: 'org.gnome.Shell', path: DBusObjectPath(_path));
  }

  static const uuid = 'anki-gate@puzzle4286svg.github.io';
  static const _path = '/io/github/puzzle4286svg/AnkiGate';
  static const _iface = 'io.github.puzzle4286svg.AnkiGate';

  final DBusClient _client;
  late final DBusRemoteObject _shell;

  /// Fires whenever focus moves, or a window opens, closes, minimizes or comes back.
  Stream<void> get changes =>
      DBusRemoteObjectSignalStream(object: _shell, interface: _iface, name: 'Changed');

  /// Every app window, or null if the extension isn't running.
  Future<List<ShellWindow>?> windows() async {
    try {
      final r = await _shell.callMethod(
        _iface,
        'GetWindows',
        const [],
        replySignature: DBusSignature('s'),
      );
      final list = jsonDecode(r.returnValues.first.asString()) as List;
      return [for (final w in list) ShellWindow.fromJson(Map<String, dynamic>.from(w as Map))];
    } catch (_) {
      return null;
    }
  }

  Future<void> minimize(Iterable<int> ids) => _call('Minimize', [_ids(ids)]);

  /// Unminimizes the windows and focuses the first, maximized if [maximize].
  Future<bool> show(Iterable<int> ids, {bool maximize = false}) async {
    try {
      final r = await _shell.callMethod(_iface, 'Show', [
        _ids(ids),
        DBusBoolean(maximize),
      ], replySignature: DBusSignature('b'));
      return r.returnValues.first.asBoolean();
    } catch (_) {
      return false;
    }
  }

  /// Shows [text] in the extension's on-screen banner, in [colors] (background, text;
  /// ARGB) if given, centred at [position] (fractions of the main screen). False if
  /// the extension can't (not running, or an older version without it).
  Future<bool> banner(String text, {(int, int)? colors, (double, double)? position}) async {
    try {
      await _shell.callMethod(_iface, 'ShowBanner', [
        DBusString(text),
        DBusDict.stringVariant({
          if (colors != null) 'background': DBusString(_css(colors.$1)),
          if (colors != null) 'color': DBusString(_css(colors.$2)),
          if (position != null) 'x': DBusDouble(position.$1),
          if (position != null) 'y': DBusDouble(position.$2),
        }),
      ], replySignature: DBusSignature(''));
      return true;
    } catch (_) {
      // An older extension (GNOME reloads it at the next login): without placing.
    }
    if (colors != null) {
      try {
        await _shell.callMethod(_iface, 'BannerStyled', [
          DBusString(text),
          DBusString(_css(colors.$1)),
          DBusString(_css(colors.$2)),
        ], replySignature: DBusSignature(''));
        return true;
      } catch (_) {
        // An extension from before colours (GNOME reloads it at the next login).
      }
    }
    try {
      await _shell.callMethod(_iface, 'Banner', [
        DBusString(text),
      ], replySignature: DBusSignature(''));
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Whether the loaded extension has [method]. GNOME keeps running the extension it
  /// loaded at login, so after an update the new code only runs after logging in
  /// again. Null if the extension isn't running.
  Future<bool?> supports(String method) async {
    try {
      final node = await _shell.introspect();
      final iface = node.interfaces.where((i) => i.name == _iface).firstOrNull;
      if (iface == null) return null;
      return iface.methods.any((m) => m.name == method);
    } catch (_) {
      return null;
    }
  }

  Future<void> close() => _client.close();

  Future<void> _call(String method, List<DBusValue> args) async {
    try {
      await _shell.callMethod(_iface, method, args, replySignature: DBusSignature(''));
    } catch (_) {}
  }

  /// ARGB as a CSS colour, slightly see-through.
  static String _css(int argb) =>
      'rgba(${argb >> 16 & 0xff}, ${argb >> 8 & 0xff}, ${argb & 0xff}, 0.96)';

  static DBusArray _ids(Iterable<int> ids) => DBusArray.uint64(ids);

  // ---- Installing the extension ---------------------------------------------------------

  /// Whether this is a GNOME session, where the extension can be used.
  static bool get isGnome =>
      (Platform.environment['XDG_CURRENT_DESKTOP'] ?? '').toUpperCase().contains('GNOME');

  static String get _installDir =>
      '${Platform.environment['XDG_DATA_HOME'] ?? '${Platform.environment['HOME']}/.local/share'}'
      '/gnome-shell/extensions/$uuid';

  static bool get installed => File('$_installDir/extension.js').existsSync();

  /// Copies the extension from [source] and turns it on. GNOME only picks up a newly
  /// installed extension at the next login (on Wayland), so it is also added to the
  /// enabled list directly.
  static Future<void> install(Directory source) async {
    final dest = Directory(_installDir)..createSync(recursive: true);
    for (final f in source.listSync().whereType<File>()) {
      f.copySync('${dest.path}/${f.uri.pathSegments.last}');
    }
    final r = await Process.run('gnome-extensions', ['enable', uuid]);
    if (r.exitCode == 0) return;
    final cur = await Process.run('gsettings', ['get', 'org.gnome.shell', 'enabled-extensions']);
    final text = (cur.stdout as String).trim();
    if (text.contains("'$uuid'")) return;
    final list = text.replaceFirst(RegExp(r'^@as '), '');
    final next = list == '[]' ? "['$uuid']" : list.replaceFirst(RegExp(r'\]$'), ", '$uuid']");
    await Process.run('gsettings', ['set', 'org.gnome.shell', 'enabled-extensions', next]);
  }
}
