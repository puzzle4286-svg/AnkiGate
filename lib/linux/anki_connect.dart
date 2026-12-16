import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Client for the AnkiConnect add-on (https://ankiweb.net/shared/info/2055492159),
/// which serves Anki desktop's collection on localhost while Anki is open.
class AnkiConnect {
  /// ANKICONNECT_URL overrides the address, for a non-default port.
  AnkiConnect({String? url})
    : url = url ?? Platform.environment['ANKICONNECT_URL'] ?? 'http://127.0.0.1:8765';

  final String url;

  /// The add-on's code, for the setup instructions.
  static const addonCode = '2055492159';

  Future<Object?> call(String action, [Map<String, Object?> params = const {}]) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final req = await client.postUrl(Uri.parse(url));
      // AnkiConnect reads exactly Content-Length bytes; it can't take a chunked body.
      final body = utf8.encode(jsonEncode({'action': action, 'version': 6, 'params': params}));
      req.headers.contentType = ContentType.json;
      req.contentLength = body.length;
      req.add(body);
      final res = await req.close().timeout(const Duration(seconds: 10));
      final m = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      if (m['error'] != null) throw AnkiConnectError('$action: ${m['error']}');
      return m['result'];
    } finally {
      client.close(force: true);
    }
  }

  /// Whether Anki is open with AnkiConnect answering.
  Future<bool> reachable() async {
    try {
      await call('version');
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Every deck with its counts due today (learn + review + new, including subdecks).
  Future<List<AnkiDeck>> decks() async {
    final ids = Map<String, dynamic>.from(await call('deckNamesAndIds') as Map);
    if (ids.isEmpty) return [];
    final stats = Map<String, dynamic>.from(
      await call('getDeckStats', {'decks': ids.keys.toList()}) as Map,
    );
    final due = <int, int>{};
    for (final s in stats.values) {
      final m = Map<String, dynamic>.from(s as Map);
      due[(m['deck_id'] as num).toInt()] =
          (m['new_count'] as num? ?? 0).toInt() +
          (m['learn_count'] as num? ?? 0).toInt() +
          (m['review_count'] as num? ?? 0).toInt();
    }
    return [
      for (final e in ids.entries)
        AnkiDeck(
          id: (e.value as num).toInt(),
          name: e.key,
          due: due[(e.value as num).toInt()] ?? 0,
        ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// Whether the deck has something to study today. Unknown (Anki unreachable) counts
  /// as yes, so the gate fails closed; a deck that no longer exists as no.
  Future<bool> hasCardDue(String deckName) async {
    try {
      final all = await decks();
      final deck = all.where((d) => d.name == deckName).firstOrNull;
      return deck == null ? false : deck.due > 0;
    } catch (_) {
      return true;
    }
  }

  /// Opens the reviewer on the deck.
  Future<void> review(String deckName) => call('guiDeckReview', {'name': deckName});

  /// Leaves the reviewer for Anki's main Decks screen.
  Future<void> deckBrowser() => call('guiDeckBrowser');

  /// Answers in [deckName] (with subdecks) given at or after [sinceMs] (epoch millis),
  /// as eases (1 Again … 4 Easy), oldest first.
  Future<List<int>> answersSince(String deckName, int sinceMs) async {
    // rated:2 is today and yesterday, so an attempt across Anki's day change still counts.
    final cards = await call('findCards', {'query': 'deck:${_quote(deckName)} rated:2'}) as List;
    if (cards.isEmpty) return [];
    final reviews = Map<String, dynamic>.from(
      await call('getReviewsOfCards', {'cards': cards}) as Map,
    );
    final out = <(int, int)>[];
    for (final list in reviews.values) {
      for (final r in list as List) {
        final m = Map<String, dynamic>.from(r as Map);
        final id = (m['id'] as num).toInt();
        final ease = (m['ease'] as num? ?? 0).toInt();
        // ease 0 is a manual reschedule, not an answer.
        if (id >= sinceMs && ease >= 1) out.add((id, ease));
      }
    }
    out.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final r in out) r.$2];
  }

  /// Anki search syntax: a quoted term, with quotes, backslashes, * and _ escaped.
  static String _quote(String s) =>
      '"${s.replaceAllMapped(RegExp(r'([\\"*_])'), (m) => '\\${m[1]}')}"';
}

class AnkiConnectError implements Exception {
  AnkiConnectError(this.message);
  final String message;
  @override
  String toString() => message;
}

class AnkiDeck {
  const AnkiDeck({required this.id, required this.name, required this.due});
  final int id;
  final String name;
  final int due;
}

/// How to start Anki desktop: the `anki` command, or its Flatpak.
class AnkiLauncher {
  static const flatpakId = 'net.ankiweb.Anki';

  /// The command to run, or null if Anki doesn't seem to be installed.
  static List<String>? command() {
    final anki = which('anki');
    if (anki != null) return [anki];
    if (_flatpakInstalled()) return ['flatpak', 'run', flatpakId];
    return null;
  }

  static bool get installed => command() != null;

  /// Whether the AnkiConnect add-on is installed in Anki (or the Flatpak's Anki).
  static bool get hasAnkiConnect {
    final home = Platform.environment['HOME'] ?? '';
    final data = Platform.environment['XDG_DATA_HOME'] ?? '$home/.local/share';
    return [
      '$data/Anki2/addons21/${AnkiConnect.addonCode}',
      '$home/.var/app/$flatpakId/data/Anki2/addons21/${AnkiConnect.addonCode}',
    ].any((d) => File('$d/__init__.py').existsSync());
  }

  /// Starts Anki, or brings its window forward if it is already open (Anki passes a
  /// second start on to the running one).
  static Future<bool> launch() async {
    final cmd = command();
    if (cmd == null) return false;
    try {
      await Process.start(cmd.first, cmd.skip(1).toList(), mode: ProcessStartMode.detached);
      return true;
    } catch (_) {
      return false;
    }
  }

  static bool _flatpakInstalled() {
    final home = Platform.environment['HOME'] ?? '';
    return [
      '/var/lib/flatpak/app/$flatpakId',
      '$home/.local/share/flatpak/app/$flatpakId',
    ].any((p) => Directory(p).existsSync());
  }
}

/// Full path of [command] on PATH, or null.
String? which(String command) {
  for (final dir in (Platform.environment['PATH'] ?? '/usr/bin:/bin').split(':')) {
    if (dir.isEmpty) continue;
    final f = File('$dir/$command');
    if (f.existsSync()) return f.path;
  }
  return null;
}
