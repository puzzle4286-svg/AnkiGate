import 'package:flutter/material.dart';


/// The blocking hours as chosen in [ScheduleDialog].
typedef Schedule = ({bool on, int start, int end});

/// e.g. "All day", "9:00 AM – 5:00 PM" (in the device's time format).
String scheduleLabel(BuildContext context, Schedule s) {
  if (!s.on || s.start == s.end) return 'All day';
  return '${formatMinute(context, s.start)} – ${formatMinute(context, s.end)}';
}

String formatMinute(BuildContext context, int minute) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

/// Picks when apps are blocked: all day, or between two times. Pops the new
/// [Schedule], or null when cancelled.
class ScheduleDialog extends StatefulWidget {
  const ScheduleDialog({super.key, required this.initial});

  final Schedule initial;

  @override
  State<ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<ScheduleDialog> {
  late bool _on = widget.initial.on;
  late int _start = widget.initial.start;
  late int _end = widget.initial.end;

  Future<void> _pick(bool start) async {
    final current = start ? _start : _end;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
      helpText: start ? 'Block from' : 'Block until',
    );
    if (t == null) return;
    setState(() => start ? _start = t.hour * 60 + t.minute : _end = t.hour * 60 + t.minute);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final note = !_on
        ? 'Blocked apps need cards at any time of day.'
        : _start == _end
        ? 'Same start and end: blocked all day.'
        : _end < _start
        ? 'Runs past midnight. Outside these hours, blocked apps open freely.'
        : 'Outside these hours, blocked apps open freely.';
    return AlertDialog(
      title: const Text('Blocking hours'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Only at set hours'),
            value: _on,
            onChanged: (v) => setState(() => _on = v),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _timeButton('From', _start, () => _pick(true))),
              const SizedBox(width: 12),
              Expanded(child: _timeButton('Until', _end, () => _pick(false))),
            ],
          ),
          const SizedBox(height: 12),
          Text(note, style: muted),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.pop<Schedule>(context, (on: _on, start: _start, end: _end)),
          child: const Text('Save'),
        ),
      ],
    );
  }

  Widget _timeButton(String label, int minute, VoidCallback onTap) => OutlinedButton(
    onPressed: _on ? onTap : null,
    style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
    child: Column(
      children: [
        Text(label, style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 2),
        Text(
          formatMinute(context, minute),
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
        ),
      ],
    ),
  );
}
