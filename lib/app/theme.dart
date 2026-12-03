// The house UI theme (see the ui-guide skill): appearance, accent and style.

import 'package:flutter/material.dart';

// ---- Settings enums ---------------------------------------------------
enum AppearanceMode { light, dark, black }

/// How colourful the app is, in the order shown in Settings.
enum AppStyle {
  /// Colours as they are.
  flat,

  /// Glowing highlights.
  neon,

  /// Everything in shades of grey; no accent.
  grayscale;

  /// Whether the whole app is shown without colour.
  bool get colourless => this == grayscale;
}

/// Predefined accent palettes, each defined by a Material 3 seed. Stored by
/// name, so new values can be appended without affecting saved settings.
enum AccentPalette {
  teal('Teal', 0xFF00897B),
  blue('Blue', 0xFF1E88E5),
  violet('Violet', 0xFF7E57C2),
  amber('Amber', 0xFFFFA000),
  rose('Rose', 0xFFD81B60),
  indigo('Indigo', 0xFF3949AB),
  cyan('Cyan', 0xFF00ACC1),
  green('Green', 0xFF43A047),
  lime('Lime', 0xFF9E9D24),
  orange('Orange', 0xFFF4511E),
  red('Red', 0xFFE53935),
  pink('Pink', 0xFFEC407A),
  brown('Brown', 0xFF6D4C41),
  slate('Slate', 0xFF546E7A);

  const AccentPalette(this.label, this.seed);

  final String label;

  /// ARGB seed colour.
  final int seed;
}

// ---- Theme ------------------------------------------------------------

/// Colour matrix that turns any colour into its grey of equal luminance
/// (Rec. 709 weights). Applied to the whole app in Grayscale.
const List<double> grayscaleMatrix = [
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0, 0, 0, 1, 0, //
];

/// The whole-app colour filter for [style], or null for none.
ColorFilter? styleFilter(AppStyle style) => switch (style) {
  AppStyle.grayscale => const ColorFilter.matrix(grayscaleMatrix),
  AppStyle.flat || AppStyle.neon => null,
};

/// Builds the Material 3 theme for an appearance mode, accent palette and
/// style. Neon adds the [Neon] extension that widgets use for their glow;
/// Grayscale ignores the accent.
ThemeData buildTheme(AppearanceMode mode, AccentPalette accent, {AppStyle style = AppStyle.flat}) {
  final brightness = mode == AppearanceMode.light ? Brightness.light : Brightness.dark;
  final neon = style == AppStyle.neon;
  var scheme = switch (style) {
    AppStyle.grayscale => ColorScheme.fromSeed(
      seedColor: Colors.grey,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
    ),
    AppStyle.flat ||
    AppStyle.neon => ColorScheme.fromSeed(seedColor: Color(accent.seed), brightness: brightness),
  };
  if (mode == AppearanceMode.black) {
    // True black for OLED; containers stay just distinguishable from it.
    scheme = scheme.copyWith(
      surface: Colors.black,
      surfaceContainerLowest: Colors.black,
      surfaceContainerLow: const Color(0xFF0A0A0A),
      surfaceContainer: const Color(0xFF111111),
      surfaceContainerHigh: const Color(0xFF181818),
      surfaceContainerHighest: const Color(0xFF202020),
    );
  }
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    visualDensity: VisualDensity.standard,
    extensions: [Neon(enabled: neon)],
    navigationBarTheme: neon
        ? NavigationBarThemeData(
            iconTheme: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? IconThemeData(
                      color: scheme.onSecondaryContainer,
                      shadows: Neon.textGlowFor(scheme.primary),
                    )
                  : IconThemeData(color: scheme.onSurfaceVariant),
            ),
          )
        : null,
  );
}

// ---- Neon extension ---------------------------------------------------

/// The optional Neon look, carried in the theme so any widget can ask
/// for it without passing settings around.
///
/// Off: every helper returns nothing, so widgets look exactly as without
/// Neon. On: coloured elements get a soft glow in their own colour.
@immutable
class Neon extends ThemeExtension<Neon> {
  const Neon({required this.enabled});

  final bool enabled;

  static const off = Neon(enabled: false);

  /// Whether Neon is on for [context]'s theme.
  static bool of(BuildContext context) => Theme.of(context).extension<Neon>()?.enabled ?? false;

  /// Glow around a box in [color]; empty when Neon is off.
  static List<BoxShadow> boxGlow(BuildContext context, Color color, {double strength = 1}) =>
      of(context) ? boxGlowFor(color, strength: strength) : const [];

  /// Two layers: a tight bright halo and a wide soft one.
  static List<BoxShadow> boxGlowFor(Color color, {double strength = 1}) => [
    BoxShadow(
      color: color.withValues(alpha: (0.75 * strength).clamp(0.0, 1.0)),
      blurRadius: 6 * strength,
    ),
    BoxShadow(
      color: color.withValues(alpha: (0.45 * strength).clamp(0.0, 1.0)),
      blurRadius: 22 * strength,
      spreadRadius: 1 * strength,
    ),
  ];

  /// Glow for text and icons in [color]; null when Neon is off.
  static List<Shadow>? textGlow(BuildContext context, Color color) =>
      of(context) ? textGlowFor(color) : null;

  static List<Shadow> textGlowFor(Color color) => [
    Shadow(color: color.withValues(alpha: 0.8), blurRadius: 8),
    Shadow(color: color.withValues(alpha: 0.5), blurRadius: 24),
  ];

  /// Blur for painting a glow layer under a shape in a [CustomPainter].
  static const MaskFilter painterGlow = MaskFilter.blur(BlurStyle.normal, 7);

  @override
  Neon copyWith({bool? enabled}) => Neon(enabled: enabled ?? this.enabled);

  @override
  Neon lerp(Neon? other, double t) => other == null || t < 0.5 ? this : other;
}

// ---- Shared widgets ---------------------------------------------------

/// The heading of a Settings group (e.g. Theme): in the
/// accent colour and bold, so groups stand apart from their subheadings.
class SettingsHeading extends StatelessWidget {
  const SettingsHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.titleMedium?.copyWith(
        color: theme.colorScheme.primary,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

/// A subheading within a Settings group (e.g. Theme → Style): smaller,
/// italic and muted.
class SettingsSubheading extends StatelessWidget {
  const SettingsSubheading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.titleSmall?.copyWith(
        fontStyle: FontStyle.italic,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
