import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'native.dart';

/// Where the progress popup appears: a scaled-down picture of the screen with the
/// popup on it, which can be dragged (or tapped into place). Each change is reported
/// through [onChanged] as fractions of the screen (see [GateSettings.popupX]).
class PopupPositionScreen extends StatefulWidget {
  const PopupPositionScreen({super.key, required this.initial, required this.onChanged});

  final Offset initial;
  final ValueChanged<Offset> onChanged;

  @override
  State<PopupPositionScreen> createState() => _PopupPositionScreenState();
}

/// The popup as the platform draws it (Banner.kt on Android, the GNOME extension on
/// desktop), in logical pixels at full size. Keep in step with those.
class _PopupLook {
  const _PopupLook({
    required this.fontSize,
    required this.bold,
    required this.padH,
    required this.padV,
    required this.radius,
  });

  final double fontSize;
  final bool bold;
  final double padH;
  final double padV;
  final double radius;

  /// Space kept between the popup and the screen's edges.
  static const margin = 16.0;

  static const android = _PopupLook(fontSize: 13, bold: false, padH: 12, padV: 5, radius: 14);

  // 20pt at 96 dpi.
  static const desktop = _PopupLook(fontSize: 26.7, bold: true, padH: 40, padV: 18, radius: 28);
}

class _PopupPositionScreenState extends State<PopupPositionScreen> {
  late Offset _pos = widget.initial;

  /// GNOME still runs the extension from before the update, which can't place it.
  bool _pending = false;

  @override
  void initState() {
    super.initState();
    Native.popupPlacementPending().then((v) {
      if (mounted && v) setState(() => _pending = true);
    });
  }

  static const _default = Offset(defaultPopupX, defaultPopupY);

  static final _sample = progressText(required: 5, answered: 2, minEase: 3, app: 'Discord');

  _PopupLook get _look => Native.isDesktop ? _PopupLook.desktop : _PopupLook.android;

  /// The screen the popup shows on, in logical pixels.
  Size _screen(BuildContext context) {
    if (!Native.isDesktop) return MediaQuery.sizeOf(context);
    final display = View.of(context).display;
    final size = display.size / display.devicePixelRatio;
    return size.isEmpty ? const Size(1920, 1080) : size;
  }

  void _set(Offset pos, {bool done = false}) {
    setState(() => _pos = pos);
    if (done) widget.onChanged(pos);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final screen = _screen(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Popup position'),
        actions: [
          TextButton(
            onPressed: _pos == _default
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    _set(_default, done: true);
                  },
            child: const Text('Reset'),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                Native.isDesktop
                    ? 'Drag the popup to where it should appear on your main screen, '
                          'or tap the spot.'
                    : 'Drag the popup to where it should appear over AnkiDroid, '
                          'or tap the spot.',
                style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (_pending) ...[
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 18, color: scheme.error),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Log out and back in to use this. GNOME keeps running the '
                        'previous version of AnkiGate\'s window tracking until then, so '
                        'the popup stays at the top of the screen.',
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: screen.aspectRatio,
                    child: LayoutBuilder(
                      builder: (context, c) => _preview(context, c.biggest, screen),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _pos.dx == 0.5 ? null : () => _center(x: true),
                    icon: const Icon(Icons.align_horizontal_center),
                    label: const Text('Center horizontally'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _pos.dy == 0.5 ? null : () => _center(y: true),
                    icon: const Icon(Icons.align_vertical_center),
                    label: const Text('Center vertically'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _center({bool x = false, bool y = false}) {
    HapticFeedback.selectionClick();
    _set(Offset(x ? 0.5 : _pos.dx, y ? 0.5 : _pos.dy), done: true);
  }

  Widget _preview(BuildContext context, Size frame, Size screen) {
    final scheme = Theme.of(context).colorScheme;
    final look = _look;
    final scale = frame.width / screen.width;
    final margin = _PopupLook.margin * scale;
    final padH = look.padH * scale;
    final padV = look.padV * scale;
    final style = TextStyle(
      fontSize: math.max(look.fontSize * scale, 6),
      fontWeight: look.bold ? FontWeight.bold : FontWeight.normal,
      color: scheme.onPrimaryContainer,
      height: 1.2,
    );
    final text = TextPainter(
      text: TextSpan(text: _sample, style: style),
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: math.max(frame.width - 2 * margin - 2 * padH, 0));
    final pill = Size(text.width + 2 * padH, text.height + 2 * padV);

    // The popup's centre, kept so the whole popup stays inside the screen.
    double clampTo(double v, double half, double size) => half + margin > size - half - margin
        ? size / 2
        : v.clamp(half + margin, size - half - margin);
    Offset centreFor(Offset fraction) => Offset(
      clampTo(fraction.dx * frame.width, pill.width / 2, frame.width),
      clampTo(fraction.dy * frame.height, pill.height / 2, frame.height),
    );
    Offset fractionAt(Offset local) {
      final c = centreFor(Offset(local.dx / frame.width, local.dy / frame.height));
      return Offset(c.dx / frame.width, c.dy / frame.height);
    }

    final centre = centreFor(_pos);
    return Semantics(
      label: 'Screen preview. Drag the popup to move it.',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => _set(fractionAt(d.localPosition), done: true),
        onPanStart: (d) => _set(fractionAt(d.localPosition)),
        onPanUpdate: (d) => _set(fractionAt(d.localPosition)),
        onPanEnd: (_) => _set(_pos, done: true),
        child: Container(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(Native.isDesktop ? 8 : 20),
          ),
          // Drawn on top, so it doesn't shift the popup by its width.
          foregroundDecoration: BoxDecoration(
            border: Border.all(color: scheme.outline),
            borderRadius: BorderRadius.circular(Native.isDesktop ? 8 : 20),
          ),
          child: Stack(
            children: [
              Positioned(
                left: centre.dx - pill.width / 2,
                top: centre.dy - pill.height / 2,
                width: pill.width,
                height: pill.height,
                child: DecoratedBox(
                  key: const ValueKey('popup-preview'),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer.withValues(alpha: 0.96),
                    borderRadius: BorderRadius.circular(look.radius * scale),
                    boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 8)],
                  ),
                  child: Center(
                    child: Text(
                      _sample,
                      style: style,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
