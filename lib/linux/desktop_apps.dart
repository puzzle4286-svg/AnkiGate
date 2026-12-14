import 'dart:io';
import 'dart:typed_data';

/// An installed app, read from its .desktop file.
class DesktopApp {
  DesktopApp({
    required this.id,
    required this.name,
    required this.exec,
    this.icon,
    this.wmClass,
    this.categories = const [],
    this.path,
    this.terminal = false,
  });

  /// The .desktop file id without ".desktop", e.g. "firefox" or "com.discordapp.Discord".
  final String id;
  final String name;
  final String exec;
  final String? icon;
  final String? wmClass;
  final List<String> categories;
  final String? path;

  /// Runs in a terminal (Terminal=true), like vim.
  final bool terminal;

  /// Settings, system tools, terminals, file managers, viewers and small utilities:
  /// not apps one would block, so the list hides them and "Select all" leaves them alone.
  bool get essential {
    if (terminal || name.endsWith(' Settings') || name.endsWith(' Preferences')) return true;
    if (categories.any(_systemCategories.contains)) return true;
    // Calculator, Characters, Fonts, a plain text editor: a utility and nothing more.
    return categories.contains('Utility') && !categories.any(_appCategories.contains);
  }

  static const _systemCategories = {
    'Settings',
    'System',
    'TerminalEmulator',
    'FileManager',
    'Filesystem',
    'FileTools',
    'Monitor',
    'Core',
    'Documentation',
    'PackageManager',
    'HardwareSettings',
    'DesktopSettings',
    'Security',
    'Accessibility',
    'Archiving',
    'Compression',
    'Viewer',
  };

  /// Categories of apps one might want to block, even when also tagged Utility.
  static const _appCategories = {
    'Network',
    'WebBrowser',
    'Email',
    'Chat',
    'InstantMessaging',
    'Office',
    'Development',
    'Game',
    'AudioVideo',
    'Audio',
    'Video',
    'Graphics',
    'Education',
    'Science',
  };

  bool get isAnki =>
      id == 'anki' || id.toLowerCase() == 'net.ankiweb.anki' || _binary(exec) == 'anki';

  /// How running processes of this app are recognised.
  AppMatcher get matcher => AppMatcher.of(this);
}

/// Recognises an app's processes: by the systemd scope desktop launchers put each app
/// in (GNOME, KDE: `app-gnome-firefox-1234.scope`), by Flatpak id, or by executable name.
class AppMatcher {
  AppMatcher({required this.id, this.flatpakId, required this.names});

  final String id;
  final String? flatpakId;

  /// Lower-case executable names (basename of /proc/PID/exe or argv[0]).
  final Set<String> names;

  factory AppMatcher.of(DesktopApp app) {
    final flatpak = _flatpakId(app.exec);
    final names = <String>{};
    if (flatpak == null) {
      final bin = _binary(app.exec);
      if (bin != null && !_genericBinaries.contains(bin)) names.add(bin.toLowerCase());
      final wm = app.wmClass?.toLowerCase();
      if (wm != null && wm.isNotEmpty) names.add(wm);
    }
    return AppMatcher(id: app.id, flatpakId: flatpak, names: names);
  }

  /// [scope] is the last part of the process's cgroup path, with `\x2d` unescaped.
  bool matches({required String scope, required String exe, required String argv0}) {
    if (_scopeHas(scope, id)) return true;
    final f = flatpakId;
    if (f != null) return scope.contains('app-flatpak-$f-') || _scopeHas(scope, f);
    return names.contains(exe.toLowerCase()) || names.contains(argv0.toLowerCase());
  }

  static bool _scopeHas(String scope, String id) {
    if (!scope.startsWith('app-')) return false;
    final rest = scope.substring(4);
    // app-<id>-<n>.scope, app-<id>@<uuid>.service, app-<launcher>-<id>-<n>.scope
    return rest.startsWith('$id-') ||
        rest.startsWith('$id@') ||
        rest.startsWith('$id.') ||
        rest.contains('-$id-') ||
        rest.contains('-$id@') ||
        rest.contains('-$id.');
  }

  /// Interpreters and wrappers: matching on these would catch unrelated processes.
  static const _genericBinaries = {
    'sh',
    'bash',
    'env',
    'python',
    'python3',
    'java',
    'node',
    'electron',
    'wine',
    'gtk-launch',
    'gio',
    'xdg-open',
    'snap',
    'flatpak',
    'exo-open',
    'kioclient5',
  };
}

/// The program an Exec line runs, as a basename: skips `env` and VAR=value.
String? _binary(String exec) {
  final words = _splitExec(exec);
  var i = 0;
  if (i < words.length && (words[i] == 'env' || words[i].endsWith('/env'))) {
    i++;
    while (i < words.length && (words[i].contains('=') || words[i].startsWith('-'))) {
      i++;
    }
  }
  if (i >= words.length) return null;
  final bin = words[i].split('/').last;
  return bin.isEmpty ? null : bin;
}

/// The app id of `flatpak run [options] APP_ID ...`, or null.
String? _flatpakId(String exec) {
  final words = _splitExec(exec);
  final run = words.indexOf('run');
  if (run < 1 || !words[run - 1].endsWith('flatpak')) return null;
  for (final w in words.skip(run + 1)) {
    if (w.startsWith('-')) continue;
    return w;
  }
  return null;
}

/// Splits an Exec value into words, honouring double quotes, dropping %f-style codes.
List<String> _splitExec(String exec) {
  final out = <String>[];
  final cur = StringBuffer();
  var quoted = false;
  var any = false;
  for (var i = 0; i < exec.length; i++) {
    final c = exec[i];
    if (c == '\\' && quoted && i + 1 < exec.length) {
      cur.write(exec[++i]);
    } else if (c == '"') {
      quoted = !quoted;
      any = true;
    } else if (c == ' ' && !quoted) {
      if (cur.isNotEmpty || any) out.add(cur.toString());
      cur.clear();
      any = false;
    } else {
      cur.write(c);
    }
  }
  if (cur.isNotEmpty || any) out.add(cur.toString());
  return out.where((w) => !RegExp(r'^%[a-zA-Z]$').hasMatch(w)).toList();
}

String get _home => Platform.environment['HOME'] ?? '';

List<String> get _dataDirs {
  final home = Platform.environment['XDG_DATA_HOME'] ?? '$_home/.local/share';
  final dirs = (Platform.environment['XDG_DATA_DIRS'] ?? '/usr/local/share:/usr/share')
      .split(':')
      .where((d) => d.isNotEmpty);
  return {
    home,
    ...dirs,
    '$home/.local/share/flatpak/exports/share',
    '/var/lib/flatpak/exports/share',
    '/var/lib/snapd/desktop',
  }.toList();
}

/// Apps shown in the launcher, minus Anki and AnkiGate. The first .desktop file for an
/// id wins, the user's own first, as XDG says.
List<DesktopApp> installedApps() {
  final byId = <String, DesktopApp>{};
  final hidden = <String>{};
  for (final dir in _dataDirs) {
    final apps = Directory('$dir/applications');
    if (!apps.existsSync()) continue;
    for (final f in apps.listSync(recursive: true, followLinks: true)) {
      if (f is! File || !f.path.endsWith('.desktop')) continue;
      final id = f.path
          .substring(apps.path.length + 1, f.path.length - '.desktop'.length)
          .replaceAll('/', '-');
      if (byId.containsKey(id) || hidden.contains(id)) continue;
      final app = _parse(f, id);
      if (app == null) {
        hidden.add(id);
      } else {
        byId[id] = app;
      }
    }
  }
  return byId.values
      .where(
        (a) =>
            !a.isAnki &&
            !a.id.startsWith('io.github.puzzle4286svg.anki_gate') &&
            a.id != 'anki_gate',
      )
      .toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

DesktopApp? _parse(File f, String id) {
  final List<String> lines;
  try {
    lines = f.readAsLinesSync();
  } catch (_) {
    return null;
  }
  final v = <String, String>{};
  var inEntry = false;
  for (final raw in lines) {
    final line = raw.trim();
    if (line.startsWith('[')) {
      inEntry = line == '[Desktop Entry]';
      continue;
    }
    if (!inEntry || line.startsWith('#')) continue;
    final eq = line.indexOf('=');
    if (eq < 0) continue;
    v.putIfAbsent(line.substring(0, eq).trim(), () => line.substring(eq + 1).trim());
  }
  final desktops = (Platform.environment['XDG_CURRENT_DESKTOP'] ?? '').split(':');
  final only = v['OnlyShowIn']?.split(';').where((s) => s.isNotEmpty);
  final not = v['NotShowIn']?.split(';').where((s) => s.isNotEmpty);
  if (v['Type'] != 'Application' ||
      v['NoDisplay'] == 'true' ||
      v['Hidden'] == 'true' ||
      v['Exec'] == null ||
      v['Name'] == null ||
      (only != null && !only.any(desktops.contains)) ||
      (not != null && not.any(desktops.contains))) {
    return null;
  }
  return DesktopApp(
    id: id,
    name: v['Name']!,
    exec: v['Exec']!,
    icon: v['Icon'],
    wmClass: v['StartupWMClass'],
    categories: (v['Categories'] ?? '').split(';').where((s) => s.isNotEmpty).toList(),
    path: f.path,
    terminal: v['Terminal'] == 'true',
  );
}

/// The app's icon as PNG bytes, or null (SVG-only icons can't be shown without a
/// renderer, so they fall back to a generic icon).
Uint8List? iconPng(String? icon) {
  if (icon == null || icon.isEmpty) return null;
  if (icon.startsWith('/')) {
    final f = File(icon);
    return icon.endsWith('.png') && f.existsSync() ? f.readAsBytesSync() : null;
  }
  final themes = _iconThemes();
  for (final dir in [..._dataDirs.map((d) => '$d/icons'), '$_home/.icons']) {
    for (final theme in themes) {
      for (final size in const [64, 96, 128, 48, 256, 32, 512]) {
        for (final sub in const ['apps', 'applications']) {
          final f = File('$dir/$theme/${size}x$size/$sub/$icon.png');
          if (f.existsSync()) return f.readAsBytesSync();
        }
      }
    }
  }
  for (final dir in _dataDirs) {
    final f = File('$dir/pixmaps/$icon.png');
    if (f.existsSync()) return f.readAsBytesSync();
  }
  return null;
}

List<String>? _themesCache;

List<String> _iconThemes() => _themesCache ??= () {
  final out = <String>[];
  // GNOME's chosen theme, if gsettings is there.
  try {
    final r = Process.runSync('gsettings', ['get', 'org.gnome.desktop.interface', 'icon-theme']);
    final t = (r.stdout as String).trim().replaceAll("'", '');
    if (r.exitCode == 0 && t.isNotEmpty) out.add(t);
  } catch (_) {}
  return [...out, 'hicolor', 'Adwaita', 'breeze', 'Papirus'];
}();
