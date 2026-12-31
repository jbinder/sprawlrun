import 'dart:math';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/run_record.dart';
import '../models/share_facts.dart';
import '../models/share_style.dart';
import '../theme/cyber_palette.dart';
import '../theme/cyber_theme.dart';
import 'panels.dart';
import 'route_trace.dart';

/// The image a run or an achievement is shared as, in the colours in force.
///
/// Always laid out at [size], whatever the phone, and captured at
/// [pixelRatio]: 1080 × 1350, the portrait shape social apps show uncropped.
/// The runner's font scale is ignored for the same reason. Everything whose
/// length depends on the language or the story shrinks to fit, since an image
/// cannot scroll.
class ShareCard extends StatelessWidget {
  const ShareCard({super.key, required this.facts, required this.style, this.callsign, this.route});

  static const Size size = Size(360, 450);
  static const double pixelRatio = 3;

  final ShareFacts facts;
  final ShareStyle style;

  /// Null leaves the runner unnamed.
  final String? callsign;

  /// Null, or too short to draw, leaves the route out.
  final List<TracePoint>? route;

  @override
  Widget build(BuildContext context) {
    final route = (this.route?.length ?? 0) > 1 ? this.route : null;
    return MediaQuery.withNoTextScaling(
      child: SizedBox.fromSize(
        size: size,
        child: Material(
          color: Cy.v0id,
          child: switch (style) {
            ShareStyle.terminal => _Terminal(facts, callsign, route),
            ShareStyle.poster => _Poster(facts, callsign, route),
            ShareStyle.caseFile => _CaseFile(facts, callsign, route),
          },
        ),
      ),
    );
  }
}

/// One line that shrinks rather than wraps or cuts.
class _Fit extends StatelessWidget {
  const _Fit(this.text, this.style, {this.alignment = Alignment.centerLeft});

  final String text;
  final TextStyle style;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: alignment,
    child: Text(text, maxLines: 1, style: style),
  );
}

/// [children] as a column that keeps its width and shrinks as a whole when it
/// is taller than the room it gets.
class _FitColumn extends StatelessWidget {
  const _FitColumn({required this.children, this.cross = CrossAxisAlignment.center, this.alignment = Alignment.center});

  final List<Widget> children;
  final CrossAxisAlignment cross;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: SizedBox(
        width: box.maxWidth,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: cross, children: children),
      ),
    ),
  );
}

class _MainFigure extends StatelessWidget {
  const _MainFigure(this.figure, {required this.size, required this.color, this.unitColor, this.alignment = Alignment.center});

  final ShareFigure figure;
  final double size;
  final Color color;
  final Color? unitColor;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: alignment,
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(text: figure.value, style: CyType.readout(size, color)),
          if (figure.unit.isNotEmpty)
            TextSpan(text: ' ${figure.unit}', style: CyType.mono(size: size * 0.32, color: unitColor ?? Cy.inkDim)),
        ],
      ),
    ),
  );
}

/// The motto, the app's name and where to get it.
class _Footer extends StatelessWidget {
  const _Footer(this.motto);

  final String motto;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        width: double.infinity,
        child: _Fit(motto, CyType.label(size: 11, color: Cy.amber), alignment: Alignment.center),
      ),
      const SizedBox(height: 9),
      Row(
        children: [
          Text('SPRAWL//RUN', style: CyType.display(size: 13, weight: 800)),
          const SizedBox(width: 12),
          Expanded(
            child: _Fit(L.of(context).shareFreeOnFdroid, CyType.label(size: 9), alignment: Alignment.centerRight),
          ),
        ],
      ),
    ],
  );
}

// ---------------------------------------------------------------------------

/// The app's own look: a lit, notched frame on the grid.
class _Terminal extends StatelessWidget {
  const _Terminal(this.facts, this.callsign, this.route);

  final ShareFacts facts;
  final String? callsign;
  final List<TracePoint>? route;

  @override
  Widget build(BuildContext context) {
    final accent = facts.accent;
    final compact = route != null;
    return CustomPaint(
      painter: _GridPainter(accent: accent, rule: Cy.rule, background: Cy.v0id),
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
        decoration: ShapeDecoration(
          shape: NotchedBorder(side: BorderSide(color: accent.withValues(alpha: 0.7), width: 1.4)),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: _Fit(facts.heading, CyType.label(color: accent))),
                const SizedBox(width: 10),
                Text(facts.date, style: CyType.label()),
              ],
            ),
            const SizedBox(height: 8),
            Container(height: 1, color: accent.withValues(alpha: 0.35)),
            const SizedBox(height: 10),
            Expanded(
              child: _FitColumn(
                children: [
                  if (facts.icon != null) ...[
                    SizedBox(
                      width: 118,
                      height: 104,
                      child: CustomPaint(
                        painter: _HexPainter(accent),
                        child: Icon(facts.icon, size: 46, color: accent, shadows: textGlow(accent, blur: 20)),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (facts.grade != null) ...[
                    CyberTag(facts.grade!, color: accent, filled: true),
                    const SizedBox(height: 10),
                  ],
                  if (facts.title != null)
                    _Fit(
                      facts.title!,
                      CyType.display(size: compact ? 20 : 26, shadows: textGlow(accent, blur: 18)),
                      alignment: Alignment.center,
                    ),
                  if (callsign != null) ...[
                    const SizedBox(height: 6),
                    _Fit(callsign!, CyType.label(size: 12, color: Cy.ink), alignment: Alignment.center),
                  ],
                  SizedBox(height: compact ? 10 : (facts.icon != null ? 10 : 26)),
                  if (route != null) ...[RouteTrace(trace: route!, height: 124), const SizedBox(height: 12)],
                  if (facts.main != null)
                    _MainFigure(facts.main!, size: facts.icon != null ? 36 : (compact ? 46 : 82), color: accent),
                  if (facts.description != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      facts.description!,
                      textAlign: TextAlign.center,
                      style: CyType.body(size: 15, color: Cy.inkDim, height: 1.3),
                    ),
                  ],
                  if (facts.figures.isNotEmpty) ...[
                    SizedBox(height: compact ? 12 : 28),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (i, figure) in facts.figures.indexed) ...[
                          if (i > 0) const SizedBox(width: 10),
                          Expanded(child: _figure(figure)),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            Container(height: 1, color: Cy.rule),
            const SizedBox(height: 10),
            _Footer(facts.motto),
          ],
        ),
      ),
    );
  }

  Widget _figure(ShareFigure figure) => Column(
    children: [
      _Fit(figure.label, CyType.label(size: 10), alignment: Alignment.center),
      const SizedBox(height: 5),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(text: figure.value, style: CyType.mono(size: 23, letterSpacing: 0.6)),
              if (figure.unit.isNotEmpty)
                TextSpan(text: ' ${figure.unit}', style: CyType.mono(size: 12, color: Cy.inkDim)),
            ],
          ),
        ),
      ),
    ],
  );
}

class _GridPainter extends CustomPainter {
  const _GridPainter({required this.accent, required this.rule, required this.background});

  final Color accent;
  final Color rule;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    canvas.drawRect(area, Paint()..color = background);
    final line = Paint()..color = rule.withValues(alpha: 0.35);
    for (var x = 0.0; x <= size.width; x += 24) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    for (var y = 0.0; y <= size.height; y += 24) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
    canvas.drawRect(
      area,
      Paint()
        ..shader = RadialGradient(
          colors: [accent.withValues(alpha: 0.2), accent.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: Offset(size.width / 2, size.height * 0.34), radius: 230)),
    );
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.accent != accent || old.rule != rule || old.background != background;
}

class _HexPainter extends CustomPainter {
  const _HexPainter(this.accent);

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    Path hexagon(double radius) => Path()
      ..addPolygon([
        for (var i = 0; i < 6; i++) centre + Offset(cos(pi / 3 * i), sin(pi / 3 * i)) * radius,
      ], true);
    Paint stroke(double width, double alpha) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = accent.withValues(alpha: alpha);

    final outer = hexagon(size.width / 2);
    canvas
      ..drawPath(outer, Paint()..color = accent.withValues(alpha: 0.07))
      ..drawPath(outer, stroke(6, 0.4)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7))
      ..drawPath(outer, stroke(2, 1))
      ..drawPath(hexagon(size.width * 0.35), stroke(1, 0.4));
  }

  @override
  bool shouldRepaint(_HexPainter old) => old.accent != accent;
}

// ---------------------------------------------------------------------------

/// The city at dusk, with the route where the sun would be.
class _Poster extends StatelessWidget {
  const _Poster(this.facts, this.callsign, this.route);

  final ShareFacts facts;
  final String? callsign;
  final List<TracePoint>? route;

  /// The middle of the sun, as fractions of the card, and its radius.
  static const Alignment _sun = Alignment(0.4, -0.2);
  static const double _radius = 104;

  @override
  Widget build(BuildContext context) {
    final accent = facts.accent;
    final by = [?callsign, if (facts.date.isNotEmpty) facts.date].join('  /  ');
    return CustomPaint(
      painter: _SkylinePainter(palette: Cy.palette, accent: accent, sun: route == null),
      child: Stack(
        children: [
          if (route != null)
            Positioned(
              left: 14,
              right: 14,
              top: 104,
              child: RouteTrace(trace: route!, accent: accent, height: 178, bare: true),
            ),
          if (facts.icon != null)
            Positioned.fromRect(
              rect: Rect.fromCenter(center: _sun.alongSize(ShareCard.size), width: 100, height: 100),
              child: Icon(facts.icon, size: 92, color: Cy.v0id),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Without a title the heading is the headline.
                if (facts.title != null) ...[
                  _Fit(facts.heading, CyType.label(color: accent)),
                  const SizedBox(height: 6),
                ],
                _Fit(
                  facts.title ?? facts.heading,
                  CyType.display(size: 30, weight: 900, letterSpacing: 1, shadows: _outline),
                ),
                const SizedBox(height: 6),
                _Fit(by, CyType.label(color: Cy.ink).copyWith(shadows: _outline)),
                if (facts.grade != null) ...[
                  const SizedBox(height: 10),
                  CyberTag(facts.grade!, color: accent, filled: true),
                ],
                const Spacer(),
                if (facts.main != null)
                  _MainFigure(
                    facts.main!,
                    size: 74,
                    color: accent,
                    unitColor: Cy.ink,
                    alignment: Alignment.centerLeft,
                  ),
                if (facts.figures.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _Fit(
                    [
                      for (final f in facts.figures)
                        f.selfEvident ? '${f.value} ${f.unit}'.trim() : '${f.label} ${f.value}',
                    ].join('   '),
                    CyType.mono(size: 14),
                  ),
                ],
                if (facts.description != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    facts.description!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: CyType.body(size: 15, height: 1.25),
                  ),
                ],
                const SizedBox(height: 14),
                _Footer(facts.motto),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Keeps a title readable where it runs across the sun.
  List<Shadow> get _outline => [
    Shadow(color: Cy.v0id, blurRadius: 4),
    Shadow(color: Cy.v0id, blurRadius: 12),
  ];
}

class _SkylinePainter extends CustomPainter {
  const _SkylinePainter({required this.palette, required this.accent, required this.sun});

  final CyPalette palette;
  final Color accent;
  final bool sun;

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    canvas.drawRect(area, Paint()..color = palette.v0id);
    if (sun) _paintSun(canvas, size);

    // Seeded, so the city is the same in the preview, the image and every
    // image after it.
    final random = Random(7);
    _paintBlocks(canvas, size, random, base: 0.60, fill: palette.panelHi, windows: false);
    _paintBlocks(canvas, size, random, base: 0.70, fill: palette.panel, windows: true);

    // Down into the dark, where the numbers go.
    final clear = palette.v0id.withValues(alpha: 0);
    canvas.drawRect(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [clear, clear, palette.v0id],
          stops: const [0, 0.54, 0.74],
        ).createShader(area),
    );
  }

  void _paintSun(Canvas canvas, Size size) {
    const radius = _Poster._radius;
    final centre = _Poster._sun.alongSize(size);
    canvas.drawCircle(
      centre,
      radius + 14,
      Paint()
        ..color = accent.withValues(alpha: 0.25)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 30),
    );
    // Cut into bands that thin out towards the horizon.
    const bands = 16;
    const step = radius * 2 / bands;
    final cut = Path();
    for (var i = 0; i < bands; i++) {
      cut.addRect(Rect.fromLTWH(0, centre.dy - radius + i * step, size.width, step - i * 0.55));
    }
    canvas
      ..save()
      ..clipPath(cut)
      ..drawCircle(
        centre,
        radius,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [accent.withValues(alpha: 0.75), palette.magenta.withValues(alpha: 0.55)],
          ).createShader(Rect.fromCircle(center: centre, radius: radius)),
      )
      ..restore();
  }

  void _paintBlocks(
    Canvas canvas,
    Size size,
    Random random, {
    required double base,
    required Color fill,
    required bool windows,
  }) {
    final roof = Paint()..color = accent.withValues(alpha: 0.5);
    for (var x = -6.0; x < size.width;) {
      final width = 18.0 + random.nextInt(26);
      final top = size.height * base - random.nextInt(74);
      canvas
        ..drawRect(Rect.fromLTRB(x, top, x + width, size.height), Paint()..color = fill)
        ..drawLine(Offset(x, top), Offset(x + width, top), roof);
      if (windows) {
        for (var y = top + 7; y < size.height * 0.74; y += 8) {
          for (var wx = x + 4; wx < x + width - 4; wx += 6) {
            if (random.nextDouble() >= 0.22) continue;
            final light = random.nextBool() ? palette.amber : accent;
            canvas.drawRect(Rect.fromLTWH(wx, y, 2.4, 3), Paint()..color = light.withValues(alpha: 0.7));
          }
        }
      }
      x += width + 1;
    }
  }

  @override
  bool shouldRepaint(_SkylinePainter old) => old.palette != palette || old.accent != accent || old.sun != sun;
}

// ---------------------------------------------------------------------------

/// A printed form: dark ink on a sheet of the accent colour.
class _CaseFile extends StatelessWidget {
  const _CaseFile(this.facts, this.callsign, this.route);

  final ShareFacts facts;
  final String? callsign;
  final List<TracePoint>? route;

  @override
  Widget build(BuildContext context) {
    final paper = facts.accent;
    final ink = Cy.v0id;
    TextStyle mono(double size, {double spacing = 0.6}) => CyType.mono(size: size, color: ink, letterSpacing: spacing);
    final main = facts.main;
    final rows = [
      if (callsign != null) ShareFigure(L.of(context).settingCallsign.toUpperCase(), callsign!),
      // An achievement's number has no name of its own, so it stands alone.
      if (main != null && main.label.isNotEmpty) main,
      ...facts.figures,
    ];

    return ColoredBox(
      color: paper,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('SPRAWL//RUN', style: CyType.display(size: 14, weight: 900, color: ink))),
                Text(facts.date, style: mono(12)),
              ],
            ),
            const SizedBox(height: 10),
            Container(height: 3, color: ink),
            const SizedBox(height: 12),
            Expanded(
              child: _FitColumn(
                cross: CrossAxisAlignment.start,
                alignment: Alignment.topLeft,
                children: [
                  if (facts.title != null) ...[_Fit(facts.heading, mono(12)), const SizedBox(height: 4)],
                  _Fit(
                    facts.title ?? facts.heading,
                    CyType.display(size: route == null ? 34 : 26, weight: 900, color: ink, letterSpacing: 0.5),
                  ),
                  if (facts.grade != null) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(facts.icon, size: 26, color: ink),
                        const SizedBox(width: 10),
                        CyberTag(facts.grade!, color: ink),
                      ],
                    ),
                  ],
                  if (main != null && main.label.isEmpty) ...[
                    const SizedBox(height: 12),
                    _Fit(main.value, mono(46)),
                  ],
                  if (facts.description != null) ...[
                    const SizedBox(height: 6),
                    Text(facts.description!, style: CyType.body(size: 16, color: ink, height: 1.3)),
                  ],
                  SizedBox(height: route == null ? 10 : 6),
                  if (route != null) ...[
                    RouteTrace(trace: route!, accent: paper, height: 100),
                    const SizedBox(height: 6),
                  ],
                  for (final row in rows) _row(row, ink, compact: route != null),
                  if (facts.stamp != null && route == null) ...[
                    const SizedBox(height: 14),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Transform.rotate(
                        angle: -0.12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          color: ink,
                          child: Text(
                            facts.stamp!,
                            style: CyType.display(size: 20, weight: 900, color: paper, letterSpacing: 3),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 28,
              width: double.infinity,
              child: CustomPaint(painter: _BarcodePainter(ink)),
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                Expanded(flex: 3, child: _Fit(facts.motto, mono(10.5, spacing: 0.4))),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: _Fit(
                    L.of(context).shareFreeOnFdroid,
                    mono(10.5, spacing: 0.4),
                    alignment: Alignment.centerRight,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(ShareFigure row, Color ink, {required bool compact}) => Padding(
    padding: EdgeInsets.symmetric(vertical: compact ? 2 : 5),
    child: Row(
      children: [
        Text(row.label, style: CyType.mono(size: 13, color: ink.withValues(alpha: 0.7))),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '.' * 60,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.clip,
            style: CyType.mono(size: 13, color: ink.withValues(alpha: 0.4)),
          ),
        ),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 170),
          child: _Fit('${row.value} ${row.unit}'.trim(), CyType.mono(size: 17, color: ink)),
        ),
      ],
    ),
  );
}

/// Bars for the look of it: they encode nothing.
class _BarcodePainter extends CustomPainter {
  const _BarcodePainter(this.ink);

  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final random = Random(3);
    final paint = Paint()..color = ink;
    for (var x = 0.0; x < size.width;) {
      final width = 1.0 + random.nextInt(3);
      canvas.drawRect(Rect.fromLTWH(x, 0, min(width, size.width - x), size.height), paint);
      x += width + 1 + random.nextInt(3);
    }
  }

  @override
  bool shouldRepaint(_BarcodePainter old) => old.ink != ink;
}
