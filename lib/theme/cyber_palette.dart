import 'package:flutter/material.dart';

/// One full set of the app's colours. [Cy] reads whichever is in force.
///
/// Every set keeps the roles apart — "you", hostile, the story voice,
/// success and failure must never share a hue — and success stays a green
/// in all of them, so a met goal looks met whatever the runner picked.
class CyPalette {
  const CyPalette({
    required this.v0id,
    required this.panel,
    required this.panelHi,
    required this.rule,
    required this.cyan,
    required this.cyanDim,
    required this.magenta,
    required this.magentaDim,
    required this.amber,
    required this.green,
    required this.red,
    required this.ghost,
    required this.ink,
    required this.inkDim,
  });

  final Color v0id;
  final Color panel;
  final Color panelHi;
  final Color rule;
  final Color cyan;
  final Color cyanDim;
  final Color magenta;
  final Color magentaDim;
  final Color amber;
  final Color green;
  final Color red;
  final Color ghost;
  final Color ink;
  final Color inkDim;

  /// The year-round look, and the NEON colour theme (`theme/colour_theme.dart`).
  /// The others are files in `assets/themes/`.
  static const standard = CyPalette(
    v0id: Color(0xFF04070B),
    panel: Color(0xFF0A1119),
    panelHi: Color(0xFF101B26),
    rule: Color(0xFF1E2E3D),
    cyan: Color(0xFF00F0FF),
    cyanDim: Color(0xFF0A8A96),
    magenta: Color(0xFFFF2D9B),
    magentaDim: Color(0xFF8C1856),
    amber: Color(0xFFFFB000),
    green: Color(0xFF39FF88),
    red: Color(0xFFFF3B4E),
    ghost: Color(0xFF3E525F),
    ink: Color(0xFFD6E8F2),
    inkDim: Color(0xFF7C93A3),
  );

  /// SAMHAIN PROTOCOL: the same roles in sodium orange, spectral violet,
  /// candlelight and ectoplasm, on a black with a bruise of purple in it.
  ///
  /// Failure moves to crimson so it never reads as the orange that now means
  /// "you"; success stays a green, so a met goal looks met in any season.
  static const samhain = CyPalette(
    v0id: Color(0xFF07050A),
    panel: Color(0xFF110C16),
    panelHi: Color(0xFF1A1220),
    rule: Color(0xFF2E2238),
    cyan: Color(0xFFFF7A1A),
    cyanDim: Color(0xFF9A4A12),
    magenta: Color(0xFFB45CFF),
    magentaDim: Color(0xFF5E2C8C),
    amber: Color(0xFFF2D58A),
    green: Color(0xFFB6FF3B),
    red: Color(0xFFE0234A),
    ghost: Color(0xFF4E4256),
    ink: Color(0xFFEFE3D6),
    inkDim: Color(0xFF9C8C9E),
  );

  /// RAUHNACHT: gold and holly on a midnight indigo, the hairlines gilded.
  /// Candle gold is "you", frost is the story voice, crimson is kept for the
  /// Hunt and anything hostile, and success is a holly green — red and green
  /// stay apart by role, never side by side as a pair to tell apart. Failure
  /// moves to a rose so it never reads as the Hunt's crimson.
  static const rauhnacht = CyPalette(
    v0id: Color(0xFF05070F),
    panel: Color(0xFF0C1022),
    panelHi: Color(0xFF151A33),
    rule: Color(0xFF3D3424),
    cyan: Color(0xFFFFC547),
    cyanDim: Color(0xFFA0711E),
    magenta: Color(0xFFFF2E4C),
    magentaDim: Color(0xFF7E1426),
    amber: Color(0xFFD2ECFF),
    green: Color(0xFF45E88A),
    red: Color(0xFFFF6CB9),
    ghost: Color(0xFF474D6A),
    ink: Color(0xFFF4F1EA),
    inkDim: Color(0xFF9A9FB8),
  );
}

/// The whole app draws from this palette. Nothing else defines raw colours.
///
/// The look is "cheap terminal glass in a rainy megacity": near-black
/// backgrounds, one dominant cyan, magenta for anything hostile or urgent,
/// amber for the story voice, and a toxic green reserved for success.
///
/// The names are roles, not hues: the runner's colour theme or a season swaps the
/// whole set through [use] (see `theme/season.dart`), which is why these are getters rather than
/// constants — and why nothing may capture one in a `const`.
abstract final class Cy {
  static CyPalette _p = CyPalette.standard;

  /// The palette in force.
  static CyPalette get palette => _p;

  /// Switches every colour at once. Whoever calls this rebuilds the widget
  /// tree, since nothing listens for it.
  static void use(CyPalette palette) => _p = palette;

  /// Deepest background — the space between panels.
  static Color get v0id => _p.v0id;

  /// Panel fill.
  static Color get panel => _p.panel;

  /// Panel fill, one step lighter (nested surfaces, list rows).
  static Color get panelHi => _p.panelHi;

  /// Hairlines, dividers, inactive borders.
  static Color get rule => _p.rule;

  /// Primary neon. Interactive, alive, "you".
  static Color get cyan => _p.cyan;
  static Color get cyanDim => _p.cyanDim;

  /// Hostile / urgent / chase.
  static Color get magenta => _p.magenta;
  static Color get magentaDim => _p.magentaDim;

  /// The story voice, handlers, transmissions.
  static Color get amber => _p.amber;

  /// Success, completion, "the goal is met".
  static Color get green => _p.green;

  /// Failure, damage, hard stop.
  static Color get red => _p.red;

  /// Locked, disabled, redacted.
  static Color get ghost => _p.ghost;

  /// Primary body text.
  static Color get ink => _p.ink;

  /// Secondary body text.
  static Color get inkDim => _p.inkDim;

  /// A speaker's colour, so a voice is recognisable before you parse the
  /// name: the palette [role] a pack's `voices` block names for them
  /// (`VoiceProfile.colour`), and ink for none.
  static Color role(String? role) => switch (role) {
    'amber' => amber,
    'cyan' => cyan,
    'magenta' => magenta,
    'green' => green,
    'red' => red,
    'dim' => inkDim,
    _ => ink,
  };
}

/// Standard neon glow. Used behind text and around active borders.
List<BoxShadow> glow(Color color, {double blur = 18, double spread = 0, double opacity = 0.45}) => [
  BoxShadow(color: color.withValues(alpha: opacity), blurRadius: blur, spreadRadius: spread),
];

/// Text glow, which needs to be much tighter than box glow to stay legible.
List<Shadow> textGlow(Color color, {double blur = 12, double opacity = 0.55}) => [
  Shadow(color: color.withValues(alpha: opacity), blurRadius: blur),
];
