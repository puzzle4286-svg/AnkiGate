import 'dart:async';
import 'dart:io';

import 'package:anki_gate/linux/gate_daemon.dart';
import 'package:anki_gate/linux/gate_files.dart';

/// The Linux gate, run in the background (started by the app and at login).
/// Build with: dart compile exe bin/anki_gate_daemon.dart
Future<void> main() async {
  final other = GateFiles.runningDaemon();
  if (other != null && other != pid) {
    stdout.writeln('AnkiGate is already running (PID $other).');
    return;
  }
  GateFiles.pidFile.parent.createSync(recursive: true);
  GateFiles.pidFile.writeAsStringSync('$pid');

  final daemon = GateDaemon()..start();
  stdout.writeln('AnkiGate gate running (PID $pid).');

  // Resume any paused app before going away.
  final done = Completer<void>();
  for (final signal in [ProcessSignal.sigterm, ProcessSignal.sigint, ProcessSignal.sighup]) {
    signal.watch().listen((_) {
      if (!done.isCompleted) done.complete();
    });
  }
  await done.future;
  await daemon.stop();
  try {
    if (GateFiles.pidFile.readAsStringSync().trim() == '$pid') GateFiles.pidFile.deleteSync();
  } catch (_) {}
  exit(0);
}
