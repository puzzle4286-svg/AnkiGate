import 'package:anki_gate/gate_model.dart';
import 'package:anki_gate/linux/desktop_apps.dart';
import 'package:anki_gate/linux/window_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('blocking hours', () {
    DateTime at(int h, int m) => DateTime(2026, 1, 1, h, m);

    test('off or equal times block all day', () {
      expect(isInSchedule(false, 9 * 60, 17 * 60, at(3, 0)), isTrue);
      expect(isInSchedule(true, 8 * 60, 8 * 60, at(3, 0)), isTrue);
    });

    test('daytime range: start inclusive, end exclusive', () {
      expect(isInSchedule(true, 9 * 60, 17 * 60, at(8, 59)), isFalse);
      expect(isInSchedule(true, 9 * 60, 17 * 60, at(9, 0)), isTrue);
      expect(isInSchedule(true, 9 * 60, 17 * 60, at(16, 59)), isTrue);
      expect(isInSchedule(true, 9 * 60, 17 * 60, at(17, 0)), isFalse);
    });

    test('range past midnight', () {
      expect(isInSchedule(true, 22 * 60, 7 * 60, at(23, 30)), isTrue);
      expect(isInSchedule(true, 22 * 60, 7 * 60, at(6, 59)), isTrue);
      expect(isInSchedule(true, 22 * 60, 7 * 60, at(12, 0)), isFalse);
    });
  });

  test('settings survive JSON, with defaults for older files', () {
    final s = GateSettings(
      deckId: 7,
      deckName: 'A::B',
      blocked: {'firefox'},
      required: 3,
      minEase: 3,
      unlockSeconds: 60,
      scheduleOn: true,
      scheduleStart: 60,
      scheduleEnd: 120,
      showPopup: false,
    );
    expect(GateSettings.fromJson(s.toJson()).toJson(), s.toJson());
    final old = GateSettings.fromJson({'deckId': 1, 'deckName': 'x', 'blocked': []});
    expect(old.showPopup, isTrue);
    expect(old.scheduleOn, isFalse);
    expect(old.required, 5);
  });

  test('progress text', () {
    expect(
      progressText(required: 5, answered: 0, minEase: 3, app: 'Discord'),
      '5 Good+ ratings left to unlock Discord.',
    );
    expect(
      progressText(required: 5, answered: 4, minEase: 4, app: 'Discord'),
      '1 Easy rating left to unlock Discord.',
    );
  });

  group('recognising app processes', () {
    AppMatcher m(String id, String exec, {String? wm}) =>
        DesktopApp(id: id, name: id, exec: exec, wmClass: wm).matcher;

    test('by the launcher scope', () {
      final f = m('firefox', 'firefox %u');
      expect(f.matches(scope: 'app-gnome-firefox-1234.scope', exe: 'x', argv0: 'x'), isTrue);
      expect(f.matches(scope: 'app-firefox@abc.service', exe: 'x', argv0: 'x'), isTrue);
      expect(f.matches(scope: 'app-firefox-99.scope', exe: 'x', argv0: 'x'), isTrue);
      expect(f.matches(scope: 'app-gnome-notfirefox-1.scope', exe: 'x', argv0: 'x'), isFalse);
    });

    test('by executable, skipping env', () {
      final d = m('discord', 'env BAMF=1 /usr/bin/Discord --flag', wm: 'discord');
      expect(d.matches(scope: 'session-2.scope', exe: 'Discord', argv0: ''), isTrue);
      expect(d.matches(scope: 'session-2.scope', exe: 'bash', argv0: 'bash'), isFalse);
    });

    test('Flatpak apps by their id only', () {
      final d = m(
        'com.discordapp.Discord',
        '/usr/bin/flatpak run --branch=stable --command=discord com.discordapp.Discord',
      );
      expect(d.flatpakId, 'com.discordapp.Discord');
      expect(
        d.matches(scope: 'app-flatpak-com.discordapp.Discord-555.scope', exe: 'x', argv0: 'x'),
        isTrue,
      );
      expect(d.matches(scope: 'session-2.scope', exe: 'flatpak', argv0: 'flatpak'), isFalse);
    });

    test('never by a generic interpreter', () {
      final p = m('tool', 'python3 /opt/tool.py');
      expect(p.matches(scope: 'session-2.scope', exe: 'python3', argv0: 'python3'), isFalse);
    });
  });

  test('Shell windows: app ids and Anki', () {
    ShellWindow w(String app, String wm) => ShellWindow.fromJson({
      'id': '5',
      'pid': 1,
      'app': app,
      'wmClass': wm,
      'minimized': false,
      'focused': true,
    });
    expect(w('firefox_firefox.desktop', 'firefox').appId, 'firefox_firefox');
    expect(w('anki.desktop', 'anki').isAnki, isTrue);
    expect(w('net.ankiweb.Anki.desktop', 'x').isAnki, isTrue);
    expect(w('window:3', 'anki').isAnki, isTrue);
    expect(w('io.github.puzzle4286svg.anki_gate.desktop', 'anki_gate').isAnki, isFalse);
  });

  test('system tools and utilities are hidden; real apps are not', () {
    bool sys(String name, String cats, {bool terminal = false}) => DesktopApp(
      id: name,
      name: name,
      exec: name,
      categories: cats.split(';'),
      terminal: terminal,
    ).essential;
    expect(sys('Settings', 'GNOME;GTK;Settings'), isTrue);
    expect(sys('Calculator', 'GNOME;GTK;Utility;Calculator'), isTrue);
    expect(sys('Document Viewer', 'GNOME;GTK;Office;Viewer'), isTrue);
    expect(sys('Vim', 'Utility;TextEditor', terminal: true), isTrue);
    expect(sys('Tor Browser Launcher Settings', 'Network;WebBrowser'), isTrue);
    expect(sys('Signal', 'Network;InstantMessaging;Chat'), isFalse);
    expect(sys('Steam', 'Network;FileTransfer;Game'), isFalse);
    expect(sys('Claude', 'Utility;Development'), isFalse);
  });
}
