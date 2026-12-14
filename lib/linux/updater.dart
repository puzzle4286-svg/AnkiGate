import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'release_check.dart';

/// Linux only: when AnkiGate was installed with `install.sh`, checks GitHub for a newer
/// release and installs it by running the installed `install.sh` again, which
/// downloads the latest release (see linux/packaging/install.sh).
class Updater {
  Updater._(this._dir, this.current);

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
  /// build; otherwise null (also when offline).
  Future<String?> newerVersion() => ReleaseCheck.newerThan(current);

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
}
