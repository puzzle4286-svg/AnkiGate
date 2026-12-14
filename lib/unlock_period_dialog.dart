import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'native.dart';

/// Picks the unlock period as hours, minutes and seconds. Pops the total in seconds,
/// or null when cancelled.
class UnlockPeriodDialog extends StatefulWidget {
  const UnlockPeriodDialog({super.key, required this.initialSeconds});

  final int initialSeconds;

  @override
  State<UnlockPeriodDialog> createState() => _UnlockPeriodDialogState();
}

class _UnlockPeriodDialogState extends State<UnlockPeriodDialog> {
  late final _h = TextEditingController(text: '${widget.initialSeconds ~/ 3600}');
  late final _m = TextEditingController(text: '${widget.initialSeconds % 3600 ~/ 60}');
  late final _s = TextEditingController(text: '${widget.initialSeconds % 60}');

  @override
  void dispose() {
    _h.dispose();
    _m.dispose();
    _s.dispose();
    super.dispose();
  }

  int _read(TextEditingController c) => int.tryParse(c.text) ?? 0;

  int get _total => (_read(_h) * 3600 + _read(_m) * 60 + _read(_s)).clamp(0, maxUnlockSeconds);

  @override
  Widget build(BuildContext context) {
    final total = _total;
    return AlertDialog(
      title: const Text('Unlock period'),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: _field(_h, 'h', 99, autofocus: true)),
                const SizedBox(width: 12),
                Expanded(child: _field(_m, 'm', 59)),
                const SizedBox(width: 12),
                Expanded(child: _field(_s, 's', 59)),
              ],
            ),
            const SizedBox(height: 16),
            // Sized by the longest text it can show, so the dialog never changes size.
            Stack(
              children: [
                Visibility(
                  visible: false,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: _note(context, _periodText(maxUnlockSeconds)),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: _note(
                    context,
                    total == 0 ? 'Locked again as soon as you leave the app.' : _periodText(total),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, total), child: const Text('Save')),
      ],
    );
  }

  static String _periodText(int seconds) =>
      'For ${formatDuration(seconds)} after unlocking, you can leave and reopen the app '
      'without cards. After that, it locks when you leave it.';

  Widget _note(BuildContext context, String text) => Text(
    text,
    style: Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
  );

  Widget _field(TextEditingController c, String unit, int max, {bool autofocus = false}) {
    return TextField(
      controller: c,
      autofocus: autofocus,
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly, _MaxValue(max)],
      onTap: () => c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length),
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(suffixText: unit, border: const OutlineInputBorder()),
    );
  }
}

/// Rejects edits that would go above [max].
class _MaxValue extends TextInputFormatter {
  const _MaxValue(this.max);
  final int max;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final v = int.tryParse(newValue.text);
    return v != null && v > max ? oldValue : newValue;
  }
}
