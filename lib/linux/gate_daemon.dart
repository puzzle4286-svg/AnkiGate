import 'dart:async';
import 'dart:io';

import '../app_version.dart';
import '../gate_model.dart';
import 'anki_connect.dart';
import 'desktop_apps.dart';
import 'gate_files.dart';
import 'processes.dart';
import 'release_check.dart';
import 'window_tracker.dart';

/// The Linux gate.
///
/// **On GNOME** (with AnkiGate's Shell extension, see [WindowTracker]) it works like on
/// Android: a blocked app is gated each time you open it, that is when one of its
/// windows gets focus (started, switched to, or brought back after minimizing). Its
/// windows are minimized and Anki comes up maximized on the chosen deck. Once enough
/// answers count, the app's windows come back. An app that
/// merely runs in the background is left alone.
///
/// The unlock period counts from the unlock. Within it the app can be left and reopened
/// freely; after it, leaving the app (focusing something else for over 30 seconds,
/// minimizing it or closing all its windows) locks it (0: as soon as it is left). Leaving Anki before you're done abandons the attempt, and
/// each opening of a blocked app is a fresh attempt.
///
/// On GNOME without the extension loaded (it loads at the next login after installing)
/// nothing is gated: apps are never paused there.
///
/// **On other desktops** there is no way to see windows, so it falls back to pausing
/// (SIGSTOP) a blocked app's processes while it is locked; then starting and closing
/// the app count as opening and leaving it.
///
/// Answers are read from Anki through AnkiConnect. If the deck has nothing to study,
/// the app is let through. Outside the blocking hours (if set) nothing is gated.
class GateDaemon {
  GateDaemon({AnkiConnect? anki}) : anki = anki ?? AnkiConnect();

  final AnkiConnect anki;
  final _scanner = ProcessScanner();
  final _notifier = Notifier();
  WindowTracker? _tracker;
  StreamSubscription<void>? _changes;

  static const tick = Duration(milliseconds: 500);
  static const _countEvery = Duration(milliseconds: 1500);
  static const _confirmGone = Duration(seconds: 1);
  static const _gateCooldown = Duration(milliseconds: 700);

  /// After unlocking, the app's windows take a moment to come back; until they have (or
  /// this passes) not seeing them doesn't count as leaving.
  static const _unlockLaunch = Duration(seconds: 4);

  /// Window mode: how long an app still counts as in use after it lost focus.
  static const _focusGrace = Duration(seconds: 30);

  GateSettings _settings = GateFiles.readSettings();
  DateTime? _settingsModified;
  Map<String, DesktopApp> _apps = {};
  Set<String> _appsFor = {};

  // State, saved to state.json.
  String? _gateApp;
  int _attemptStart = 0;
  int _answered = 0;
  int _answers = 0;
  final _unlocks = <String, _Unlock>{};
  final _frozen = <int, String>{};

  // Window mode only.
  bool _windowMode = false;
  bool _ankiSeen = false;
  DateTime? _leftAnki;
  DateTime _lastGate = DateTime.fromMillisecondsSinceEpoch(0);
  final _minimized = <String, Set<int>>{};
  final _lastFocused = <String, int>{};
  final _procInfo = <int, ProcInfo?>{};

  bool _busy = false;
  bool _again = false;
  DateTime _lastCount = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _timer;

  void start() {
    _loadState();
    _watchForUpdates();
    // Apps left paused by a daemon that was killed: resume them; whatever is still
    // locked is paused again on the first tick.
    for (final pid in _frozen.keys) {
      thaw(pid);
    }
    _frozen.clear();
    if (WindowTracker.isGnome) {
      try {
        final t = WindowTracker();
        _tracker = t;
        // React to focus changes at once, so a blocked app is barely seen.
        _changes = t.changes.listen((_) => _tick(), onError: (_) {});
      } catch (e) {
        stderr.writeln('anki_gate: no session bus: $e');
      }
    }
    _timer = Timer.periodic(tick, (_) => _tick());
  }

  /// Resumes everything paused, so nothing is left frozen without the gate running.
  Future<void> stop() async {
    _timer?.cancel();
    _updateTimer?.cancel();
    await _changes?.cancel();
    _thawAll();
    _saveState();
    await _tracker?.close();
  }

  Future<void> _tick() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        await _step(DateTime.now());
      } while (_again);
    } catch (e, st) {
      stderr.writeln('anki_gate: $e\n$st');
    } finally {
      _busy = false;
    }
  }

  Future<void> _step(DateTime now) async {
    _reloadSettings();
    _loadApps();
    final windows = await _tracker?.windows();
    if (windows != null) {
      if (!_windowMode) stdout.writeln('Window tracking on: gating apps when opened.');
      _windowMode = true;
      _thawAll();
      await _stepWindows(now, windows);
    } else if (WindowTracker.isGnome) {
      // GNOME without the extension loaded yet (it loads at the next login): an app
      // must be able to start and be used, so nothing is gated until then.
      if (_windowMode) stdout.writeln('Window tracking off: not gating until it is back.');
      _windowMode = false;
      _thawAll();
      _endAttempt();
    } else {
      _windowMode = false;
      await _stepPause(now);
    }
    _saveState();
  }

  bool _blockingAt(DateTime now) =>
      _settings.blocked.isNotEmpty && _settings.deckName.isNotEmpty && _settings.blockingAt(now);

  // ---- Window mode ------------------------------------------------------------------

  Future<void> _stepWindows(DateTime now, List<ShellWindow> windows) async {
    final nowMs = now.millisecondsSinceEpoch;
    final byApp = <String, List<ShellWindow>>{};
    for (final w in windows) {
      final app = _appOf(w);
      if (app != null) (byApp[app] ??= []).add(w);
    }
    _procInfo.removeWhere((pid, _) => !windows.any((w) => w.pid == pid));
    // An app is in use while one of its windows has focus, and for a grace period after
    // (so a quick glance at another window doesn't count as leaving). A window left open
    // in the background is not in use.
    final shown = <String>{};
    for (final e in byApp.entries) {
      if (e.value.any((w) => w.focused && !w.minimized)) _lastFocused[e.key] = nowMs;
      final seen = _lastFocused[e.key];
      if (seen != null &&
          nowMs - seen < _focusGrace.inMilliseconds &&
          e.value.any((w) => !w.minimized)) {
        shown.add(e.key);
      }
    }
    _lastFocused.removeWhere((app, _) => !byApp.containsKey(app));
    _trackUnlocks(shown, nowMs);

    if (!_blockingAt(now)) {
      _endAttempt();
      return;
    }

    final focused = windows.where((w) => w.focused).firstOrNull;

    // Leaving Anki (for another window, for over a moment) abandons the attempt.
    if (_gateApp != null && focused != null) {
      if (focused.isAnki) {
        _ankiSeen = true;
        _leftAnki = null;
      } else if (_ankiSeen) {
        _leftAnki ??= now;
        if (now.difference(_leftAnki!) > _confirmGone) _endAttempt();
      }
    }

    final app = focused == null || focused.isAnki ? null : _appOf(focused);
    if (app != null && !_unlocks.containsKey(app)) {
      final open = [
        for (final w in byApp[app] ?? const <ShellWindow>[])
          if (!w.minimized) w.id,
      ];
      await _tracker!.minimize(open);
      (_minimized[app] ??= {}).addAll(open);
      // One opening can show up as several focus changes: gate it once.
      if (_gateApp != app || now.difference(_lastGate) > _gateCooldown) {
        _lastGate = now;
        _startAttempt(app, nowMs);
      }
    } else if (_gateApp != null && now.difference(_lastCount) >= _countEvery) {
      _lastCount = now;
      await _count();
    }
  }

  /// The blocked app a window belongs to, or null: by GNOME's own app id, else by its
  /// process (as in pause mode).
  String? _appOf(ShellWindow w) {
    if (w.isAnki) return null;
    if (_settings.blocked.contains(w.appId) && _apps.containsKey(w.appId)) return w.appId;
    if (w.pid <= 0) return null;
    final p = _procInfo.putIfAbsent(w.pid, () => ProcessScanner.read(w.pid));
    if (p == null || '${p.exe} ${p.argv0}'.toLowerCase().contains('anki')) return null;
    for (final a in _apps.values) {
      if (a.matcher.matches(scope: p.scope, exe: p.exe, argv0: p.argv0)) return a.id;
    }
    return null;
  }

  Future<List<int>> _ankiWindows() async {
    final ws = (await _tracker?.windows() ?? const <ShellWindow>[]).where((w) => w.isAnki).toList()
      // The main window ("<profile> - Anki") first, not the browser or an editor.
      ..sort((a, b) => (b.title.endsWith('Anki') ? 1 : 0) - (a.title.endsWith('Anki') ? 1 : 0));
    return [for (final w in ws) w.id];
  }

  // ---- Pause mode (no window tracking) ------------------------------------------------

  Future<void> _stepPause(DateTime now) async {
    final nowMs = now.millisecondsSinceEpoch;
    final running = _settings.blocked.isEmpty ? <String, Set<int>>{} : _runningBlocked();
    _trackUnlocks(running.keys.toSet(), nowMs);

    if (!_blockingAt(now)) {
      _thawAll();
      _endAttempt();
      return;
    }

    final locked = {
      for (final e in running.entries)
        if (!_unlocks.containsKey(e.key)) e.key: e.value,
    };
    // Resume what is no longer locked; pause what is.
    for (final e in [..._frozen.entries]) {
      if (!(locked[e.value]?.contains(e.key) ?? false)) {
        thaw(e.key);
        _frozen.remove(e.key);
      }
    }
    for (final e in locked.entries) {
      for (final pid in e.value) {
        if (!_frozen.containsKey(pid) && freeze(pid)) _frozen[pid] = e.key;
      }
    }

    // Closing the app (or it being unlocked) ends the attempt.
    if (_gateApp != null && !locked.containsKey(_gateApp)) _endAttempt();
    if (_gateApp == null && locked.isNotEmpty) {
      _startAttempt(locked.keys.first, nowMs);
    } else if (_gateApp != null && now.difference(_lastCount) >= _countEvery) {
      _lastCount = now;
      await _count();
    }
  }

  /// Blocked app id -> its running PIDs.
  Map<String, Set<int>> _runningBlocked() {
    final matchers = [for (final a in _apps.values) a.matcher];
    final out = <String, Set<int>>{};
    for (final p in _scanner.scan()) {
      // Never pause Anki or AnkiGate, even when started from inside a blocked app.
      final name = '${p.exe} ${p.argv0}'.toLowerCase();
      if (name.contains('anki')) continue;
      for (final m in matchers) {
        if (m.matches(scope: p.scope, exe: p.exe, argv0: p.argv0)) {
          (out[m.id] ??= {}).add(p.pid);
          break;
        }
      }
    }
    return out;
  }

  // ---- Both modes ---------------------------------------------------------------------

  void _loadApps() {
    final blocked = _settings.blocked;
    if (_sameSet(_appsFor, blocked)) return;
    final all = {for (final a in installedApps()) a.id: a};
    _apps = {
      for (final id in blocked)
        if (all[id] != null) id: all[id]!,
    };
    _appsFor = {...blocked};
    _procInfo.clear();
  }

  /// Keeps unlocked apps unlocked while [present] (shown, or running in pause mode);
  /// locks one once it has left and its period, counted from unlocking, is over.
  void _trackUnlocks(Set<String> present, int nowMs) {
    final period = _settings.unlockSeconds * 1000;
    _unlocks.removeWhere((app, u) {
      if (!_settings.blocked.contains(app)) return true;
      if (present.contains(app)) {
        u
          ..leftAt = 0
          ..appeared = true;
        return false;
      }
      if (!u.appeared && nowMs - u.at < _unlockLaunch.inMilliseconds) return false;
      if (u.leftAt == 0) u.leftAt = nowMs;
      final lockAt = [
        u.leftAt + _confirmGone.inMilliseconds,
        u.at + period,
      ].reduce((a, b) => a > b ? a : b);
      return nowMs >= lockAt;
    });
  }

  void _startAttempt(String app, int nowMs) {
    _gateApp = app;
    _attemptStart = nowMs;
    _answered = 0;
    _answers = 0;
    _ankiSeen = false;
    _leftAnki = null;
    _say(_progress(app));
    unawaited(_openAnki(_settings.deckName, app));
  }

  void _endAttempt() {
    _gateApp = null;
    _answered = 0;
    _answers = 0;
    _ankiSeen = false;
    _leftAnki = null;
  }

  /// Opens the deck in Anki, starting Anki first if it isn't running. If the deck has
  /// nothing due, unlocks [app] instead.
  Future<void> _openAnki(String deck, String app) async {
    if (!await anki.reachable()) {
      if (!await AnkiLauncher.launch()) {
        _say('Could not start Anki. Is it installed?', always: true);
        return;
      }
      final until = DateTime.now().add(const Duration(seconds: 45));
      while (!await anki.reachable()) {
        if (DateTime.now().isAfter(until)) {
          _say('Anki is not answering. Is the AnkiConnect add-on installed?', always: true);
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 700));
      }
    }
    if (_gateApp != app) return;
    if (!await anki.hasCardDue(deck)) {
      if (_gateApp == app) {
        await _unlock(app, 'No cards due. ${_label(app)} unlocked.');
        _saveState();
      }
      return;
    }
    try {
      await anki.review(deck);
    } catch (e) {
      _say('Could not open the deck in Anki: $e', always: true);
      return;
    }
    if (!_windowMode) {
      // A second start of Anki brings the open one to the front.
      await AnkiLauncher.launch();
      return;
    }
    // Anki's main window, maximized; it may still be coming up.
    for (var i = 0; i < 30; i++) {
      if (await _tracker!.show(await _ankiWindows(), maximize: true)) return;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }

  Future<void> _count() async {
    final app = _gateApp;
    if (app == null) return;
    final List<int> eases;
    try {
      eases = await anki.answersSince(_settings.deckName, _attemptStart);
    } catch (_) {
      return; // Anki closed or busy; try again next time.
    }
    if (_gateApp != app || eases.length == _answers) return;
    _answers = eases.length;
    _answered = eases.where((e) => e >= _settings.minEase).length;
    if (_answered >= _settings.required) {
      await _unlock(app, '${_label(app)} unlocked.');
    } else {
      _say(_progress(app));
    }
  }

  /// Unlocks [app]: resumes it (pause mode), or brings the app's windows back (window
  /// mode).
  Future<void> _unlock(String app, String message) async {
    _unlocks[app] = _Unlock(DateTime.now().millisecondsSinceEpoch)..appeared = false;
    _lastFocused[app] = DateTime.now().millisecondsSinceEpoch;
    for (final e in [..._frozen.entries]) {
      if (e.value == app) {
        thaw(e.key);
        _frozen.remove(e.key);
      }
    }
    _endAttempt();
    _say(message);
    // Leave the reviewer, so Anki isn't left on a card the next time it's opened.
    try {
      await anki.deckBrowser();
    } catch (_) {} // Anki closed or busy; nothing to leave.
    final tracker = _tracker;
    if (_windowMode && tracker != null) {
      // Anki goes away, so the app is what's left on screen.
      await tracker.minimize(await _ankiWindows());
      final ids = _minimized.remove(app) ?? {};
      if (ids.isNotEmpty) await tracker.show(ids);
    }
  }

  void _thawAll() {
    for (final pid in _frozen.keys) {
      thaw(pid);
    }
    _frozen.clear();
  }

  String _progress(String app) => progressText(
    required: _settings.required,
    answered: _answered,
    minEase: _settings.minEase,
    app: _label(app),
  );

  String _label(String app) => _apps[app]?.name ?? app;

  /// Shows [text] if the popup is on (errors, [always], regardless): in the on-screen
  /// banner on GNOME, like on Android, else as a desktop notification.
  void _say(String text, {bool always = false}) {
    if (!always && !_settings.showPopup) return;
    unawaited(() async {
      final tracker = _tracker;
      if (tracker != null &&
          await tracker.banner(
            text,
            colors: GateFiles.readBannerColors(),
            position: (_settings.popupX, _settings.popupY),
          )) {
        return;
      }
      await _notifier.show(text);
    }());
  }

  void _reloadSettings() {
    DateTime? modified;
    try {
      modified = GateFiles.settingsFile.lastModifiedSync();
    } catch (_) {}
    if (modified == _settingsModified) return;
    _settingsModified = modified;
    _settings = GateFiles.readSettings();
  }

  void _loadState() {
    final m = GateFiles.readState();
    _gateApp = m['gateApp'] as String?;
    _attemptStart = (m['attemptStart'] as num?)?.toInt() ?? 0;
    _answered = (m['answered'] as num?)?.toInt() ?? 0;
    _answers = (m['answers'] as num?)?.toInt() ?? 0;
    final unlocks = m['unlocks'] as Map? ?? const {};
    for (final e in unlocks.entries) {
      final u = e.value as Map;
      _unlocks[e.key as String] = _Unlock(
        (u['at'] as num).toInt(),
        (u['leftAt'] as num?)?.toInt() ?? 0,
      );
    }
    _updateNotified = m['updateNotified'] as String?;
    final frozen = m['frozen'] as Map? ?? const {};
    for (final e in frozen.entries) {
      final pid = int.tryParse(e.key as String);
      if (pid != null) _frozen[pid] = e.value as String;
    }
  }

  String? _lastSaved;

  void _saveState() {
    final state = {
      'gateApp': _gateApp,
      'attemptStart': _attemptStart,
      'answered': _answered,
      'answers': _answers,
      'unlocks': {
        for (final e in _unlocks.entries) e.key: {'at': e.value.at, 'leftAt': e.value.leftAt},
      },
      'frozen': {for (final e in _frozen.entries) '${e.key}': e.value},
      'updateNotified': _updateNotified,
    };
    final key = state.toString();
    if (key == _lastSaved) return;
    _lastSaved = key;
    try {
      GateFiles.writeState(state);
    } catch (e) {
      stderr.writeln('anki_gate: could not save state: $e');
    }
  }

  // ---- Updates ------------------------------------------------------------------------

  Timer? _updateTimer;

  /// The newest version a notification was shown for, so each one is announced once.
  String? _updateNotified;

  static const _firstUpdateCheck = Duration(minutes: 2);
  static const _updateCheckEvery = Duration(hours: 12);

  /// When AnkiGate was installed with install.sh (which updates it), checks GitHub for
  /// a newer release shortly after starting and then twice a day, and announces each
  /// new version once in a desktop notification. Opening AnkiGate offers to install it.
  void _watchForUpdates() {
    final dir = File(Platform.resolvedExecutable).parent.path;
    if (!File('$dir/install.sh').existsSync()) return; // A build run from the source tree.
    Future<void> check() async {
      final latest = await ReleaseCheck.newerThan(appVersion);
      if (latest == null || latest == _updateNotified) return;
      _updateNotified = latest;
      _saveState();
      await _notifier.show('AnkiGate $latest is available. Open AnkiGate to update.', keep: true);
    }

    _updateTimer = Timer(_firstUpdateCheck, () {
      unawaited(check());
      _updateTimer = Timer.periodic(_updateCheckEvery, (_) => unawaited(check()));
    });
  }

  static bool _sameSet(Set<String> a, Set<String> b) => a.length == b.length && a.containsAll(b);
}

class _Unlock {
  _Unlock(this.at, [this.leftAt = 0]);

  /// Epoch millis of the unlock, and of when the app was left (0 while present).
  final int at;
  int leftAt;

  /// Whether the app has been seen since unlocking (true for unlocks loaded from disk).
  bool appeared = true;
}

/// Desktop notifications through org.freedesktop.Notifications. Each one replaces the
/// last, so they don't pile up.
class Notifier {
  int _id = 0;

  /// Shows [text]. Normally it replaces the last notification and goes away after a
  /// few seconds; with [keep] it stands on its own and stays until dismissed.
  Future<void> show(String text, {bool keep = false}) async {
    try {
      final r = await Process.run('gdbus', [
        'call',
        '--session',
        '--dest',
        'org.freedesktop.Notifications',
        '--object-path',
        '/org/freedesktop/Notifications',
        '--method',
        'org.freedesktop.Notifications.Notify',
        'AnkiGate',
        keep ? '0' : '$_id',
        keep ? 'io.github.puzzle4286svg.anki_gate' : 'anki',
        'AnkiGate',
        text,
        '[]',
        '{}',
        keep ? '0' : '3000',
      ]);
      final id = RegExp(r'uint32 (\d+)').firstMatch(r.stdout as String)?.group(1);
      if (r.exitCode == 0 && id != null) {
        if (!keep) _id = int.parse(id);
        return;
      }
    } catch (_) {}
    try {
      final r = await Process.run('notify-send', [
        '-a',
        'AnkiGate',
        '-t',
        keep ? '0' : '3000',
        'AnkiGate',
        text,
      ]);
      if (r.exitCode == 0) return;
    } catch (_) {}
    stdout.writeln(text);
  }
}
