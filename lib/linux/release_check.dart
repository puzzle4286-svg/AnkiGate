import 'dart:convert';
import 'dart:io';

/// Asks GitHub whether a newer AnkiGate release with the Linux build is out. Plain Dart,
/// so both the app and the gate daemon can use it.
class ReleaseCheck {
  static const repo = 'puzzle4286-svg/AnkiGate';

  /// The release file an update installs; tool/build_linux.sh makes it.
  static const asset = 'anki_gate-linux-x64.tar.gz';

  /// The newest release's version when it is newer than [current] and has the Linux
  /// build; otherwise null (also when offline or GitHub doesn't answer).
  static Future<String?> newerThan(String current) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.getUrl(
        Uri.https('api.github.com', '/repos/$repo/releases/latest'),
      );
      request.headers.set(HttpHeaders.userAgentHeader, 'AnkiGate');
      request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final response = await request.close().timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final json = jsonDecode(await response.transform(utf8.decoder).join());
      return json is Map ? latestIfNewer(json, current) : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// From GitHub's "latest release" [json]: its version if it is newer than [current]
  /// and has the Linux build attached, else null.
  static String? latestIfNewer(Map<dynamic, dynamic> json, String current) {
    final tag = json['tag_name'];
    if (tag is! String) return null;
    final latest = tag.startsWith('v') ? tag.substring(1) : tag;
    final assets = json['assets'] as List? ?? const [];
    final hasLinux = assets.any((a) => a is Map && a['name'] == asset);
    return hasLinux && isNewer(latest, current) ? latest : null;
  }

  /// Whether version [a] (e.g. `0.10.1`) is newer than [b].
  static bool isNewer(String a, String b) {
    List<int> parts(String v) => v.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final x = parts(a), y = parts(b);
    for (var i = 0; i < 3; i++) {
      final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
      if (d != 0) return d > 0;
    }
    return false;
  }
}
