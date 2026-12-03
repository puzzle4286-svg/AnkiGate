import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/app_settings.dart';
import 'app/theme.dart';

/// App version shown in About. Keep in step with pubspec.yaml.
const appVersion = '0.2.1';

/// Theme choices and About.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: settings,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            children: [
              const SettingsHeading('Theme'),
              const SizedBox(height: 12),
              const SettingsSubheading('Appearance'),
              const SizedBox(height: 8),
              SegmentedButton<AppearanceMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: AppearanceMode.light,
                    icon: Icon(Icons.light_mode_outlined),
                    label: Text('Light'),
                  ),
                  ButtonSegment(
                    value: AppearanceMode.dark,
                    icon: Icon(Icons.dark_mode_outlined),
                    label: Text('Dark'),
                  ),
                  ButtonSegment(
                    value: AppearanceMode.black,
                    icon: Icon(Icons.contrast),
                    label: Text('Black'),
                  ),
                ],
                selected: {settings.appearance},
                onSelectionChanged: (sel) {
                  HapticFeedback.selectionClick();
                  settings.appearance = sel.first;
                },
              ),
              const SizedBox(height: 16),
              const SettingsSubheading('Style'),
              const SizedBox(height: 8),
              SegmentedButton<AppStyle>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: AppStyle.flat, label: Text('Flat')),
                  ButtonSegment(value: AppStyle.neon, label: Text('Neon')),
                  ButtonSegment(value: AppStyle.grayscale, label: Text('Grayscale')),
                ],
                selected: {settings.style},
                onSelectionChanged: (sel) {
                  HapticFeedback.selectionClick();
                  settings.style = sel.first;
                },
              ),
              const SizedBox(height: 16),
              _AccentPicker(
                selected: settings.accent,
                onSelected: (a) {
                  HapticFeedback.selectionClick();
                  settings.accent = a;
                },
              ),
              if (settings.style.colourless) ...[
                const SizedBox(height: 8),
                Text(
                  'Accent colors have no effect with Grayscale. '
                  'Your choice is kept for Flat and Neon.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 32),
              const Divider(),
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.info_outline),
                title: Text('AnkiGate'),
                subtitle: Text('Version $appVersion\nAll data is stored only on this device.'),
                isThreeLine: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Collapsible chooser of accent swatches (48 px circle with its name below).
/// Closed, it shows one row that always includes the selected accent; tapping
/// "Accent" shows them all.
class _AccentPicker extends StatefulWidget {
  const _AccentPicker({required this.selected, required this.onSelected});

  final AccentPalette selected;
  final ValueChanged<AccentPalette> onSelected;

  @override
  State<_AccentPicker> createState() => _AccentPickerState();
}

class _AccentPickerState extends State<_AccentPicker> {
  bool _open = false;

  static const _itemWidth = 56.0;
  static const _spacing = 8.0;
  static const _motion = Duration(milliseconds: 200);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          label: 'Accent, ${widget.selected.label}',
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  const SettingsSubheading('Accent'),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: _open ? 0.25 : 0,
                    duration: _motion,
                    curve: Curves.easeOut,
                    child: Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final perRow = ((constraints.maxWidth + _spacing) / (_itemWidth + _spacing))
                .floor()
                .clamp(1, AccentPalette.values.length);
            return AnimatedSize(
              duration: _motion,
              curve: Curves.easeOut,
              alignment: Alignment.topLeft,
              child: Wrap(
                spacing: _spacing,
                runSpacing: _spacing,
                children: [for (final a in _shown(perRow)) _swatch(context, a)],
              ),
            );
          },
        ),
      ],
    );
  }

  /// All accents when open; otherwise the first row, with the selected accent
  /// taking the row's last place if it isn't already in it.
  List<AccentPalette> _shown(int perRow) {
    const all = AccentPalette.values;
    if (_open) return all;
    final row = all.take(perRow).toList();
    if (!row.contains(widget.selected)) row[row.length - 1] = widget.selected;
    return row;
  }

  Widget _swatch(BuildContext context, AccentPalette a) {
    final theme = Theme.of(context);
    final isSelected = a == widget.selected;
    final color = Color(a.seed);
    return Semantics(
      button: true,
      selected: isSelected,
      label: '${a.label} accent',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => widget.onSelected(a),
        child: SizedBox(
          width: _itemWidth,
          child: Column(
            children: [
              AnimatedContainer(
                duration: _motion,
                curve: Curves.easeOut,
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: isSelected
                      ? Border.all(color: theme.colorScheme.onSurface, width: 3)
                      : null,
                ),
                child: isSelected
                    ? Icon(
                        Icons.check,
                        color: ThemeData.estimateBrightnessForColor(color) == Brightness.dark
                            ? Colors.white
                            : Colors.black,
                      )
                    : null,
              ),
              const SizedBox(height: 4),
              Text(a.label, style: theme.textTheme.labelSmall, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }
}
