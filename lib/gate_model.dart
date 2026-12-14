/// Settings shared by the app and the gate, on every platform. Plain Dart (no
/// Flutter), so the Linux gate daemon can use it too.
library;

/// Anki's answer ratings (the "ease"), lowest first.
enum Rating {
  again(1, 'Again'),
  hard(2, 'Hard'),
  good(3, 'Good'),
  easy(4, 'Easy');

  const Rating(this.ease, this.label);
  final int ease;
  final String label;

  static Rating fromEase(int ease) => values.firstWhere((r) => r.ease == ease, orElse: () => easy);
}

class GateSettings {
  GateSettings({
    required this.deckId,
    required this.deckName,
    required this.blocked,
    required this.required,
    required this.minEase,
    this.unlockSeconds = 300,
    this.scheduleOn = false,
    this.scheduleStart = defaultScheduleStart,
    this.scheduleEnd = defaultScheduleEnd,
    this.showPopup = true,
    this.popupX = defaultPopupX,
    this.popupY = defaultPopupY,
  });

  int deckId;
  String deckName;
  Set<String> blocked;
  int required;

  /// Lowest rating that counts, as an Anki ease (1 Again … 4 Easy).
  int minEase;

  /// How long after unlocking an app can be left and reopened without cards, counted
  /// from the unlock. 0 locks it again as soon as it leaves the screen.
  int unlockSeconds;

  /// Whether apps are blocked only between [scheduleStart] and [scheduleEnd]; off,
  /// they are blocked all day.
  bool scheduleOn;

  /// Start and end of the blocking hours, in minutes after midnight. An end before the
  /// start runs past midnight (22:00 – 7:00); equal times block all day.
  int scheduleStart;
  int scheduleEnd;

  /// Whether the "N ratings left" / "unlocked" popup is shown. It is the only sign that
  /// answers are being counted.
  bool showPopup;

  /// Where the popup's centre sits, as a fraction of the screen's width and height
  /// (0, 0 top left). The popup is kept fully on screen.
  double popupX;
  double popupY;

  bool blockingAt(DateTime t) => isInSchedule(scheduleOn, scheduleStart, scheduleEnd, t);

  Map<String, Object> toJson() => {
    'deckId': deckId,
    'deckName': deckName,
    'blocked': blocked.toList()..sort(),
    'required': required,
    'minEase': minEase,
    'unlockSeconds': unlockSeconds,
    'scheduleOn': scheduleOn,
    'scheduleStart': scheduleStart,
    'scheduleEnd': scheduleEnd,
    'showPopup': showPopup,
    'popupX': popupX,
    'popupY': popupY,
  };

  factory GateSettings.fromJson(Map<dynamic, dynamic> m) => GateSettings(
    deckId: (m['deckId'] as num?)?.toInt() ?? 0,
    deckName: m['deckName'] as String? ?? '',
    blocked: Set<String>.from(m['blocked'] as List? ?? const []),
    required: ((m['required'] as num?)?.toInt() ?? 5).clamp(1, 50),
    minEase: ((m['minEase'] as num?)?.toInt() ?? 4).clamp(1, 4),
    unlockSeconds: ((m['unlockSeconds'] as num?)?.toInt() ?? 300).clamp(0, maxUnlockSeconds),
    scheduleOn: m['scheduleOn'] as bool? ?? false,
    scheduleStart: _minute(m['scheduleStart'], defaultScheduleStart),
    scheduleEnd: _minute(m['scheduleEnd'], defaultScheduleEnd),
    showPopup: m['showPopup'] as bool? ?? true,
    popupX: _fraction(m['popupX'], defaultPopupX),
    popupY: _fraction(m['popupY'], defaultPopupY),
  );

  static double _fraction(Object? v, double fallback) {
    final d = (v as num?)?.toDouble() ?? fallback;
    return d.isFinite ? d.clamp(0.0, 1.0) : fallback;
  }

  static int _minute(Object? v, int fallback) =>
      ((v as num?)?.toInt() ?? fallback).clamp(0, minutesPerDay - 1);
}

/// The popup's default place: centred, near the top.
const defaultPopupX = 0.5;
const defaultPopupY = 0.12;

const minutesPerDay = 24 * 60;
const defaultScheduleStart = 9 * 60;
const defaultScheduleEnd = 17 * 60;

/// Whether blocking is on at [t]: always when the schedule is off or start == end,
/// otherwise from [start] (inclusive) to [end] (exclusive), wrapping past midnight.
bool isInSchedule(bool on, int start, int end, DateTime t) {
  if (!on || start == end) return true;
  final m = t.hour * 60 + t.minute;
  return start < end ? m >= start && m < end : m >= start || m < end;
}

/// The most the unlock period can be: 99h 59m 59s.
const maxUnlockSeconds = 99 * 3600 + 59 * 60 + 59;

/// e.g. "1h 5m", "30s", "0s".
String formatDuration(int seconds) {
  final h = seconds ~/ 3600, m = seconds % 3600 ~/ 60, s = seconds % 60;
  final parts = [if (h > 0) '${h}h', if (m > 0) '${m}m', if (s > 0) '${s}s'];
  return parts.isEmpty ? '0s' : parts.join(' ');
}

/// e.g. `5 Good+ ratings left to unlock Discord.`
String progressText({
  required int required,
  required int answered,
  required int minEase,
  required String app,
}) {
  final left = (required - answered).clamp(1, required);
  final ratings = left == 1 ? 'rating' : 'ratings';
  final name = Rating.fromEase(minEase).label;
  // Easy is the top rating, so "or higher" would be meaningless there.
  final rating = minEase >= 4 ? name : '$name+';
  return '$left $rating $ratings left to unlock $app.';
}
