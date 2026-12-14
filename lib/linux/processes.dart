import 'dart:io';

/// What the gate needs to know about a running process.
class ProcInfo {
  ProcInfo(this.pid, this.scope, this.exe, this.argv0, this.firstSeen);

  final int pid;

  /// Last part of its cgroup path, `\x2d` unescaped, e.g. `app-gnome-firefox-1234.scope`.
  final String scope;

  /// Basenames of /proc/PID/exe and of argv[0].
  final String exe;
  final String argv0;
  final DateTime firstSeen;
}

/// Lists the user's processes from /proc. Details are read once per process; a process
/// is read again during its first seconds, since a launcher or wrapper script may still
/// be turning into the real app (same PID, new program).
class ProcessScanner {
  final _cache = <int, ProcInfo>{};

  static const _settle = Duration(seconds: 3);

  List<ProcInfo> scan() {
    final now = DateTime.now();
    final seen = <int>{};
    for (final e in Directory('/proc').listSync(followLinks: false)) {
      final pid = int.tryParse(e.path.substring(6));
      if (pid == null || pid == pid0) continue;
      seen.add(pid);
      final old = _cache[pid];
      if (old != null && now.difference(old.firstSeen) > _settle) continue;
      final info = _read(pid, old?.firstSeen ?? now);
      if (info != null) _cache[pid] = info;
    }
    _cache.removeWhere((pid, _) => !seen.contains(pid));
    return _cache.values.toList();
  }

  /// Our own PID: never matched.
  static final pid0 = pid;

  /// Reads one process now, or null if it is gone or unreadable.
  static ProcInfo? read(int pid) => _read(pid, DateTime.now());

  static ProcInfo? _read(int pid, DateTime firstSeen) {
    try {
      final cgroup = File('/proc/$pid/cgroup').readAsStringSync().trim();
      final path = cgroup.split('\n').last.split(':').last;
      final scope = path.split('/').last.replaceAll(r'\x2d', '-');
      var exe = '';
      try {
        exe = Link('/proc/$pid/exe').targetSync().replaceAll(' (deleted)', '').split('/').last;
      } catch (_) {
        // Kernel threads and other users' processes: no exe to read.
      }
      final cmd = File('/proc/$pid/cmdline').readAsStringSync();
      final argv0 = cmd.split('\u0000').first.split('/').last;
      if (exe.isEmpty && argv0.isEmpty) return null;
      return ProcInfo(pid, scope, exe, argv0, firstSeen);
    } catch (_) {
      return null; // Gone meanwhile.
    }
  }
}

/// Pauses (SIGSTOP) and resumes (SIGCONT) processes.
bool freeze(int pid) => Process.killPid(pid, ProcessSignal.sigstop);
bool thaw(int pid) => Process.killPid(pid, ProcessSignal.sigcont);
