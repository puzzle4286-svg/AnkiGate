import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Linux only: when AnkiGate was installed with `install.sh`, checks GitHub for a newer
/// release and installs it by running the installed `install.sh` again, which
/// downloads the latest release (see linux/packaging/install.sh).
class Updater {
  Updater._(this._dir, this.current);

  static const repo = 'puzzle4286-svg/AnkiGate';

  /// The release file an update installs; tool/build_linux.sh makes it.
  static const asset = 'anki_gate-linux-x64.tar.gz';

  /// The install folder (holds `anki_gate` and `install.sh`).
  final String _dir;

  /// The running version, e.g. `0.6.0`.
  final String current;

  /// Null unless this is a release build installed by `install.sh` on an x64 machine.
  static Updater? find(String currentVersion) {
    if (kIsWeb || !Platform.isLinux || !kReleaseMode || Abi.current() != Abi.linuxX64) {
      return null;
    }
    final dir = File(Platform.resolvedExecutable).parent.path;
    if (!File('$dir/install.sh').existsSync()) return null;
    return Updater._(dir, currentVersion);
  }

  /// The newest release's version when it is newer than [current] and has the Linux
  /// build; otherwise null (also when offline or GitHub doesn't answer).
  Future<String?> newerVersion() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.getUrl(
        Uri.https('api.github.com', '/repos/$repo/releases/latest'),
      );
      request.headers.set(HttpHeaders.userAgentHeader, 'AnkiGate');
      request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final response = await request.close().timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;
      final json = jsonDecode(await response.transform(utf8.decoder).join()) as Map;
      return latestIfNewer(json, current);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// From GitHub's "latest release" [json]: its version if it is newer than [current]
  /// and has the Linux build attached, else null.
  @visibleForTesting
  static String? latestIfNewer(Map<dynamic, dynamic> json, String current) {
    final tag = json['tag_name'];
    if (tag is! String) return null;
    final latest = tag.startsWith('v') ? tag.substring(1) : tag;
    final assets = json['assets'] as List? ?? const [];
    final hasLinux = assets.any((a) => a is Map && a['name'] == asset);
    return hasLinux && isNewer(latest, current) ? latest : null;
  }

  /// Downloads and installs the newest release. Returns the error output when it fails.
  Future<String?> install() async {
    final result = await Process.run('bash', ['$_dir/install.sh']);
    if (result.exitCode == 0) return null;
    final error = '${result.stderr}'.trim();
    return error.isEmpty ? 'the installer stopped (exit code ${result.exitCode}).' : error;
  }

  /// Starts the (new) app and closes this one.
  Future<void> restart() async {
    await Process.start('$_dir/anki_gate', const [], mode: ProcessStartMode.detached);
    exit(0);
  }

  /// Whether version [a] (e.g. `0.10.1`) is newer than [b].
  @visibleForTesting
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
