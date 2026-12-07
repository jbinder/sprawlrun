import 'dart:math';

import 'package:flutter/material.dart';

import '../theme/cyber_palette.dart';
import '../theme/season.dart';
import '../util/clock.dart';

/// The city under everything: a slow perspective grid, a horizon glow, and a
/// scanline wash.
///
/// One animation drives all three layers and runs at a deliberately low
/// frequency — this sits behind every screen, including a 40-minute run HUD, so
/// it is built to be cheap and to never demand a repaint of its children.
///
/// A season dresses the street: under SAMHAIN PROTOCOL a moon hangs over the
/// vanishing point, a graveyard skyline sits on the horizon, fog drifts across
/// the grid, and every couple of minutes someone who is no longer running
/// runs past. Under RAUHNACHT it snows on a skyline of towers whose windows
/// light one by one as the season goes on, the Concession's hologram star
/// stutters on the tallest of them, and now and then the Hunt walks the
/// horizon. All of it is gradients and paths — no blur filters, which would
/// cost a full-screen pass every frame of a long run.
class GridBackdrop extends StatefulWidget {
  const GridBackdrop({super.key, required this.child, this.accent, this.intensity = 1.0});

  final Widget child;
  final Color? accent;

  /// Scales every layer's opacity. The run HUD dims it so telemetry stays
  /// readable in daylight.
  final double intensity;

  @override
  State<GridBackdrop> createState() => _GridBackdropState();
}

class _GridBackdropState extends State<GridBackdrop> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  )..repeat();

  /// Completed sweeps of [_controller], so something can happen every few of
  /// them rather than every 24 seconds.
  int _cycle = 0;
  double _lastPhase = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      if (_controller.value < _lastPhase) _cycle++;
      _lastPhase = _controller.value;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => CustomPaint(
                painter: _GridPainter(
                  phase: _controller.value,
                  accent: widget.accent ?? Cy.cyan,
                  intensity: widget.intensity,
                  season: Season.active,
                  cycle: _cycle,
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(painter: _ScanlinePainter(intensity: widget.intensity)),
          ),
        ),
        widget.child,
        // The one layer drawn over the content: things that lurk at the edges.
        // Faint, never in the way of a tap, and kept off the dimmed screens —
        // the run HUD and the unlock reveal — where reading comes first.
        if (Season.active != null && widget.intensity >= 0.9)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) => CustomPaint(
                    painter: _LurkerPainter(phase: _controller.value, cycle: _cycle, season: Season.active!),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A sheet-ghost, [size] tall, centred on [at]: round head, a hem that
/// ripples with [wave], two hollow eyes and a small round mouth. [look] shifts
/// the eyes sideways, -1 to 1.
void _ghost(Canvas canvas, Offset at, double size, double alpha, {double wave = 0, double look = 0}) {
  final w = size * 0.72;
  final top = at.dy - size / 2;
  final left = at.dx - w / 2;
  final hem = at.dy + size / 2;
  final body = Path()
    ..moveTo(left, top + w / 2)
    ..arcToPoint(Offset(left + w, top + w / 2), radius: Radius.circular(w / 2))
    ..lineTo(left + w, hem);
  // Three scallops along the hem, rippling.
  for (var i = 3; i > 0; i--) {
    final x0 = left + w * i / 3;
    final x1 = left + w * (i - 1) / 3;
    final dip = size * 0.1 * (1 + 0.5 * sin(2 * pi * wave + i * 2.1));
    body.quadraticBezierTo((x0 + x1) / 2, hem - dip * (i.isEven ? 1 : -0.4), x1, hem);
  }
  body.close();
  // A pale glow first, so it reads as lit from within rather than as a shadow.
  final halo = Rect.fromCircle(center: at, radius: size);
  canvas
    ..drawCircle(
      at,
      size,
      Paint()
        ..shader = RadialGradient(
          colors: [Cy.green.withValues(alpha: 0.12 * alpha), Cy.green.withValues(alpha: 0)],
        ).createShader(halo),
    )
    ..drawPath(body, Paint()..color = Cy.ink.withValues(alpha: 0.42 * alpha))
    ..drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Cy.green.withValues(alpha: 0.35 * alpha),
    );
  final eye = Paint()..color = Cy.v0id.withValues(alpha: 0.85 * alpha);
  final eyeY = top + w * 0.5;
  final dx = look * w * 0.08;
  canvas
    ..drawOval(Rect.fromCenter(center: Offset(at.dx - w * 0.17 + dx, eyeY), width: w * 0.14, height: w * 0.2), eye)
    ..drawOval(Rect.fromCenter(center: Offset(at.dx + w * 0.17 + dx, eyeY), width: w * 0.14, height: w * 0.2), eye)
    ..drawOval(Rect.fromCenter(center: Offset(at.dx + dx, eyeY + w * 0.26), width: w * 0.1, height: w * 0.14), eye);
}

/// A jack-o'-lantern, [size] wide, sitting on [base]: lobed, stalked, with a
/// carved face lit from inside. [flicker] 0..1 is the candle.
void paintPumpkin(Canvas canvas, Offset base, double size, double alpha, double flicker) {
  final h = size * 0.78;
  final centre = base - Offset(0, h / 2);
  final skin = Paint()..color = Color.lerp(Cy.cyan, Cy.v0id, 0.35)!.withValues(alpha: alpha);
  final rib = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1
    ..color = Cy.v0id.withValues(alpha: 0.6 * alpha);
  for (final (dx, w) in [(-0.22, 0.6), (0.22, 0.6), (0.0, 0.62)]) {
    final lobe = Rect.fromCenter(center: centre + Offset(dx * size, 0), width: w * size, height: h);
    canvas
      ..drawOval(lobe, skin)
      ..drawOval(lobe, rib);
  }
  canvas.drawRect(
    Rect.fromLTWH(centre.dx - size * 0.04, centre.dy - h / 2 - size * 0.12, size * 0.08, size * 0.14),
    Paint()..color = Cy.green.withValues(alpha: 0.8 * alpha),
  );
  // The face, lit: two triangle eyes and a jagged grin.
  final light = Paint()..color = Cy.amber.withValues(alpha: (0.65 + 0.35 * flicker) * alpha);
  final s = size;
  Path tri(double cx, double cy) => Path()
    ..moveTo(cx, cy - s * 0.09)
    ..lineTo(cx + s * 0.08, cy + s * 0.05)
    ..lineTo(cx - s * 0.08, cy + s * 0.05)
    ..close();
  final grin = Path()..moveTo(centre.dx - s * 0.24, centre.dy + h * 0.08);
  for (var i = 0; i <= 6; i++) {
    grin.lineTo(centre.dx - s * 0.24 + s * 0.08 * i, centre.dy + h * (i.isEven ? 0.2 : 0.12));
  }
  grin
    ..lineTo(centre.dx + s * 0.24, centre.dy + h * 0.08)
    ..quadraticBezierTo(centre.dx, centre.dy + h * 0.3, centre.dx - s * 0.24, centre.dy + h * 0.08)
    ..close();
  canvas
    ..drawCircle(centre, size * 0.7, Paint()..color = Cy.amber.withValues(alpha: 0.06 * flicker * alpha))
    ..drawPath(tri(centre.dx - s * 0.14, centre.dy - h * 0.08), light)
    ..drawPath(tri(centre.dx + s * 0.14, centre.dy - h * 0.08), light)
    ..drawPath(grin, light);
}

/// An Advent candle on a sprig of fir, [size] wide, standing on [base].
/// [flicker] 0..1 is the flame.
void paintCandle(Canvas canvas, Offset base, double size, double alpha, double flicker) {
  final fir = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2
    ..strokeCap = StrokeCap.round
    ..color = Color.lerp(Cy.green, Cy.v0id, 0.45)!.withValues(alpha: alpha);
  // Two sprigs lying either side of the candle's foot, needles along them.
  for (final dir in [-1.0, 1.0]) {
    final from = base + Offset(dir * size * 0.05, -size * 0.04);
    final to = base + Offset(dir * size * 0.52, -size * 0.12);
    canvas.drawLine(from, to, fir);
    for (var i = 1; i <= 4; i++) {
      final p = Offset.lerp(from, to, i / 5)!;
      canvas
        ..drawLine(p, p + Offset(dir * size * 0.07, -size * 0.1), fir)
        ..drawLine(p, p + Offset(dir * size * 0.08, size * 0.03), fir);
    }
  }
  // A red berry or two, in the season's warm colour.
  final berry = Paint()..color = Cy.magenta.withValues(alpha: 0.85 * alpha);
  canvas
    ..drawCircle(base + Offset(-size * 0.2, -size * 0.13), size * 0.05, berry)
    ..drawCircle(base + Offset(-size * 0.13, -size * 0.08), size * 0.05, berry);
  final w = size * 0.2;
  final h = size * 0.5;
  final body = Rect.fromLTWH(base.dx - w / 2, base.dy - size * 0.06 - h, w, h);
  canvas
    ..drawRect(body, Paint()..color = Color.lerp(Cy.ink, Cy.v0id, 0.12)!.withValues(alpha: alpha))
    ..drawRect(
      Rect.fromLTWH(body.left, body.top, w * 0.35, h),
      Paint()..color = Cy.v0id.withValues(alpha: 0.18 * alpha),
    );
  // The flame leans as it flickers, and its glow breathes with it.
  final tip = Offset(body.center.dx + (flicker - 0.5) * size * 0.06, body.top - size * (0.26 + 0.05 * flicker));
  final root = Offset(body.center.dx, body.top - size * 0.02);
  final flame = Path()
    ..moveTo(tip.dx, tip.dy)
    ..quadraticBezierTo(root.dx + size * 0.11, root.dy - size * 0.06, root.dx, root.dy)
    ..quadraticBezierTo(root.dx - size * 0.11, root.dy - size * 0.06, tip.dx, tip.dy)
    ..close();
  final glow = Rect.fromCircle(center: root, radius: size * 0.75);
  canvas
    ..drawCircle(
      root,
      size * 0.75,
      Paint()
        ..shader = RadialGradient(
          colors: [Cy.cyan.withValues(alpha: (0.14 + 0.08 * flicker) * alpha), Cy.cyan.withValues(alpha: 0)],
        ).createShader(glow),
    )
    ..drawPath(flame, Paint()..color = Cy.cyan.withValues(alpha: (0.75 + 0.25 * flicker) * alpha))
    ..drawCircle(root + Offset(0, -size * 0.06), size * 0.035, Paint()..color = Cy.ink.withValues(alpha: alpha))
    ..drawLine(
      root,
      root + Offset(0, size * 0.03),
      Paint()
        ..color = Cy.v0id.withValues(alpha: alpha)
        ..strokeWidth = 1,
    );
}

/// The Advent calendar as 24 candles in a row: each is lit on its day of
/// December and stays lit, burning a little lower every day after, so by the
/// twelve nights the first ones are stubs. Christmas Eve's is the tallest and
/// carries a star. Read from [appNow], so the store shots stay repeatable.
class AdventCandles extends StatefulWidget {
  const AdventCandles({super.key, this.height = 46});

  final double height;

  /// How many candles burn at [now]: the day of December, all 24 from
  /// Christmas Eve on, and none before December.
  static int litAt(DateTime now) => switch (now.month) {
    12 => now.day.clamp(0, 24),
    1 => 24,
    _ => 0,
  };

  @override
  State<AdventCandles> createState() => _AdventCandlesState();
}

class _AdventCandlesState extends State<AdventCandles> with SingleTickerProviderStateMixin {
  late final AnimationController _flame = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  )..repeat();

  @override
  void dispose() {
    _flame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = appNow();
    // Days each candle has burned, counted from its own day.
    final dayOfSeason = now.month == 1 ? 31 + now.day : now.day;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _flame,
          builder: (context, _) => CustomPaint(
            size: Size(double.infinity, widget.height),
            painter: _AdventPainter(
              lit: AdventCandles.litAt(now),
              today: dayOfSeason,
              phase: _flame.value,
            ),
          ),
        ),
      ),
    );
  }
}

class _AdventPainter extends CustomPainter {
  _AdventPainter({required this.lit, required this.today, required this.phase});

  final int lit;
  final int today;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    const count = 24;
    final step = size.width / count;
    final w = (step * 0.42).clamp(2.0, 6.0);
    final floor = size.height - 1;
    // A gilded sill the candles stand on, a fir garland along it.
    canvas.drawLine(
      Offset(0, floor),
      Offset(size.width, floor),
      Paint()
        ..color = Cy.cyanDim.withValues(alpha: 0.7)
        ..strokeWidth = 1,
    );
    final needles = Paint()
      ..strokeWidth = 1
      ..color = Color.lerp(Cy.green, Cy.v0id, 0.5)!;
    for (var x = 1.0; x < size.width; x += 3.5) {
      final up = sin(x * 1.7) * 1.2;
      canvas.drawLine(Offset(x, floor), Offset(x + 2, floor - 2.5 + up), needles);
    }
    for (var i = 0; i < count; i++) {
      final day = i + 1;
      final eve = day == count;
      final cx = step * (i + 0.5);
      final on = day <= lit;
      // Full height until lit, then a little shorter each day it has burned.
      final burned = on ? (today - day).clamp(0, 40) : 0;
      final full = (size.height - 24) * (eve ? 1.0 : 0.7);
      final h = max(full * (1 - burned * 0.022), full * 0.18);
      final body = Rect.fromLTWH(cx - w / 2, floor - h, w, h);
      final wax = Color.lerp(Cy.ink, Cy.v0id, on ? 0.1 : 0.62)!;
      canvas
        ..drawRect(body, Paint()..color = wax)
        ..drawRect(
          Rect.fromLTWH(body.left, body.top, w * 0.35, h),
          Paint()..color = Cy.v0id.withValues(alpha: 0.2),
        );
      // Every sixth wears a crimson ribbon: four in all, one per Advent Sunday.
      if (day % 6 == 0) {
        canvas.drawLine(
          Offset(body.left, body.top + h * 0.3),
          Offset(body.right, body.top + h * 0.3),
          Paint()
            ..color = Cy.magenta.withValues(alpha: on ? 0.85 : 0.35)
            ..strokeWidth = 1.2,
        );
      }
      final wick = Offset(cx, body.top);
      canvas.drawLine(
        wick,
        wick + const Offset(0, -2),
        Paint()
          ..color = Cy.inkDim.withValues(alpha: on ? 0.9 : 0.5)
          ..strokeWidth = 0.8,
      );
      if (!on) continue;
      // Each flame on its own beat, so the row never flickers in step.
      final f = 0.5 + 0.5 * sin(2 * pi * (phase * 3 + i * 0.37)) * sin(2 * pi * (phase * 5 + i * 0.61) + 1.3);
      final newest = day == lit;
      final flameSize = w * (newest ? 1.3 : 1.1);
      final root = wick + const Offset(0, -1.5);
      final tip = Offset(root.dx + (f - 0.5) * 1.6, root.dy - flameSize * (1.5 + 0.35 * f));
      final glow = Rect.fromCircle(center: root, radius: flameSize * 2.6);
      canvas.drawCircle(
        root,
        flameSize * 2.6,
        Paint()
          ..shader = RadialGradient(
            colors: [Cy.cyan.withValues(alpha: (newest ? 0.3 : 0.16) + 0.08 * f), Cy.cyan.withValues(alpha: 0)],
          ).createShader(glow),
      );
      final flame = Path()
        ..moveTo(tip.dx, tip.dy)
        ..quadraticBezierTo(root.dx + flameSize * 0.55, root.dy - flameSize * 0.4, root.dx, root.dy)
        ..quadraticBezierTo(root.dx - flameSize * 0.55, root.dy - flameSize * 0.4, tip.dx, tip.dy)
        ..close();
      canvas
        ..drawPath(flame, Paint()..color = Cy.cyan.withValues(alpha: 0.8 + 0.2 * f))
        ..drawCircle(root + Offset(0, -flameSize * 0.35), flameSize * 0.18, Paint()..color = Cy.ink);
      if (eve) {
        // Christmas Eve's star, above its flame.
        final c = Offset(cx, tip.dy - 4);
        final star = Path();
        for (var k = 0; k < 10; k++) {
          final a = -pi / 2 + k * pi / 5;
          final r = k.isEven ? 3.6 : 1.5;
          final p = c + Offset(cos(a) * r, sin(a) * r);
          k == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(star..close(), Paint()..color = Cy.cyan.withValues(alpha: 0.7 + 0.3 * f));
      }
    }
  }

  @override
  bool shouldRepaint(_AdventPainter old) => old.phase != phase || old.lit != lit || old.today != today;
}

/// The season's ornament sitting on whatever [child]'s top edge is — a card's
/// border, the nav bar's rule: a jack-o'-lantern under SAMHAIN PROTOCOL, an
/// Advent candle under RAUHNACHT, and nothing at all otherwise.
///
/// It sits above the edge, in the gap, so it never covers what the card says.
/// Placed by hand on a few things rather than on every panel: a decoration,
/// not wallpaper.
class SeasonPerch extends StatelessWidget {
  const SeasonPerch({super.key, required this.child, this.left, this.right, this.size = 22});

  final Widget child;
  final double? left;
  final double? right;
  final double size;

  @override
  Widget build(BuildContext context) {
    final season = Season.active;
    if (season == null) return child;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          left: left,
          right: right,
          // The ornament's base on the edge, a pixel into the border.
          top: -_Perched.heightFor(season, size) + 1,
          child: IgnorePointer(child: _Perched(season: season, size: size)),
        ),
      ],
    );
  }
}

class _Perched extends StatefulWidget {
  const _Perched({required this.season, required this.size});

  final Season season;
  final double size;

  /// A pumpkin's body plus stalk; a candle with its flame.
  static double heightFor(Season season, double size) => switch (season) {
    Season.samhain => size * 0.78 + size * 0.12,
    Season.rauhnacht => size * 0.95,
  };

  @override
  State<_Perched> createState() => _PerchedState();
}

class _PerchedState extends State<_Perched> with SingleTickerProviderStateMixin {
  // Its own candle, so two ornaments never flicker in step.
  late final AnimationController _candle = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 2600 + widget.size.round() * 37),
  )..repeat();

  @override
  void dispose() {
    _candle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _candle,
        builder: (context, _) {
          final t = _candle.value;
          final flicker = 0.5 + 0.5 * sin(2 * pi * t * 3) * sin(2 * pi * t * 7 + 1.3);
          return CustomPaint(
            size: Size(size * 1.1, _Perched.heightFor(widget.season, size)),
            painter: _PerchPainter(season: widget.season, size: size, flicker: flicker),
          );
        },
      ),
    );
  }
}

class _PerchPainter extends CustomPainter {
  _PerchPainter({required this.season, required this.size, required this.flicker});

  final Season season;
  final double size;
  final double flicker;

  @override
  void paint(Canvas canvas, Size box) {
    final base = Offset(box.width / 2, box.height);
    switch (season) {
      case Season.samhain:
        paintPumpkin(canvas, base, size, 1, flicker);
      case Season.rauhnacht:
        paintCandle(canvas, base, size, 1, flicker);
    }
  }

  @override
  bool shouldRepaint(_PerchPainter old) => old.flicker != flicker || old.size != size || old.season != season;
}

/// A delivery drone, [size] across, centred on [at]: rotors on two arms, a
/// lens that looks about, a red light blinking under a Christmas hat that
/// somebody in Concession marketing thought was festive, a bell, and a
/// wrapped parcel swinging below on two cords. [look] turns the lens, -1 to 1;
/// [blink] 0..1 is the red light; [spin] turns the rotors.
void _parcelDrone(Canvas canvas, Offset at, double size, double alpha, {double look = 0, double blink = 1, double spin = 0}) {
  final w = size * 0.5;
  final h = size * 0.2;
  final body = RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: w, height: h), Radius.circular(h * 0.45));
  final rim = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2
    ..color = Cy.cyanDim.withValues(alpha: 0.9 * alpha);
  // Arms and rotors: a blur of blade, its width beating with the spin.
  for (final dir in [-1.0, 1.0]) {
    final hub = at + Offset(dir * size * 0.42, -h * 0.55);
    canvas
      ..drawLine(at + Offset(dir * w * 0.4, -h * 0.1), hub, rim)
      ..drawLine(hub, hub + Offset(0, -size * 0.05), rim);
    final blade = size * (0.2 + 0.06 * sin(spin * 2 * pi + dir));
    canvas
      ..drawOval(
        Rect.fromCenter(center: hub + Offset(0, -size * 0.06), width: blade * 2, height: size * 0.035),
        Paint()..color = Cy.inkDim.withValues(alpha: 0.35 * alpha),
      )
      ..drawLine(
        hub + Offset(-blade * cos(spin * 2 * pi), -size * 0.06),
        hub + Offset(blade * cos(spin * 2 * pi), -size * 0.06),
        Paint()
          ..strokeWidth = 1.4
          ..color = Cy.ink.withValues(alpha: 0.6 * alpha),
      );
  }
  // The parcel, hanging on two cords: crimson paper, a gold ribbon and bow.
  final parcel = Rect.fromCenter(center: at + Offset(0, h * 0.5 + size * 0.3), width: size * 0.34, height: size * 0.26);
  final cord = Paint()
    ..strokeWidth = 0.8
    ..color = Cy.inkDim.withValues(alpha: 0.8 * alpha);
  canvas
    ..drawLine(at + Offset(-w * 0.25, h * 0.4), parcel.topLeft + Offset(parcel.width * 0.15, 0), cord)
    ..drawLine(at + Offset(w * 0.25, h * 0.4), parcel.topRight - Offset(parcel.width * 0.15, 0), cord)
    ..drawRect(parcel, Paint()..color = Cy.magenta.withValues(alpha: 0.9 * alpha))
    ..drawRect(
      parcel,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Cy.magentaDim.withValues(alpha: alpha),
    );
  final ribbon = Paint()..color = Cy.cyan.withValues(alpha: 0.95 * alpha);
  canvas
    ..drawRect(Rect.fromCenter(center: parcel.center, width: parcel.width * 0.14, height: parcel.height), ribbon)
    ..drawRect(Rect.fromCenter(center: parcel.center, width: parcel.width, height: parcel.height * 0.16), ribbon);
  for (final dir in [-1.0, 1.0]) {
    canvas.drawOval(
      Rect.fromCenter(
        center: parcel.topCenter + Offset(dir * size * 0.045, -size * 0.025),
        width: size * 0.09,
        height: size * 0.05,
      ),
      ribbon,
    );
  }
  // The body, its lens, and the bell under its chin.
  canvas
    ..drawRRect(body, Paint()..color = Cy.panelHi.withValues(alpha: 0.95 * alpha))
    ..drawRRect(body, rim);
  final lens = at + Offset(look * w * 0.22, h * 0.02);
  canvas
    ..drawCircle(lens, h * 0.3, Paint()..color = Cy.v0id.withValues(alpha: alpha))
    ..drawCircle(lens, h * 0.3, rim)
    ..drawCircle(lens + Offset(look * h * 0.06, 0), h * 0.13, Paint()..color = Cy.amber.withValues(alpha: 0.9 * alpha))
    ..drawCircle(lens + Offset(look * h * 0.06 - h * 0.05, -h * 0.06), h * 0.04, Paint()..color = Cy.ink.withValues(alpha: alpha));
  final bell = at + Offset(w * 0.32, h * 0.62);
  canvas.drawPath(
    Path()
      ..moveTo(bell.dx - h * 0.22, bell.dy + h * 0.2)
      ..quadraticBezierTo(bell.dx - h * 0.2, bell.dy - h * 0.25, bell.dx, bell.dy - h * 0.25)
      ..quadraticBezierTo(bell.dx + h * 0.2, bell.dy - h * 0.25, bell.dx + h * 0.22, bell.dy + h * 0.2)
      ..close(),
    Paint()..color = Cy.cyan.withValues(alpha: 0.9 * alpha),
  );
  // The hat: crimson, white-trimmed, its pompom flopped over to one side,
  // with the red light blinking at its brim.
  final brim = Rect.fromCenter(center: at + Offset(-w * 0.05, -h * 0.5), width: w * 0.62, height: h * 0.28);
  final hat = Path()
    ..moveTo(brim.left + 2, brim.top + 1)
    ..quadraticBezierTo(brim.center.dx - w * 0.05, brim.top - size * 0.22, brim.right + w * 0.18, brim.top - size * 0.08)
    ..lineTo(brim.right - 2, brim.top + 1)
    ..close();
  canvas
    ..drawPath(hat, Paint()..color = Cy.magenta.withValues(alpha: 0.95 * alpha))
    ..drawRRect(RRect.fromRectAndRadius(brim, Radius.circular(brim.height / 2)), Paint()..color = Cy.ink.withValues(alpha: 0.95 * alpha))
    ..drawCircle(Offset(brim.right + w * 0.18, brim.top - size * 0.08), h * 0.2, Paint()..color = Cy.ink.withValues(alpha: alpha));
  final light = at + Offset(-w * 0.36, -h * 0.05);
  canvas
    ..drawCircle(
      light,
      h * 0.8,
      Paint()
        ..shader = RadialGradient(
          colors: [Cy.magenta.withValues(alpha: 0.45 * blink * alpha), Cy.magenta.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: light, radius: h * 0.8)),
    )
    ..drawCircle(light, h * 0.11, Paint()..color = Cy.magenta.withValues(alpha: (0.4 + 0.6 * blink) * alpha));
}

/// A six-armed snowflake, [size] across, each arm with two pairs of branches.
void _snowflake(Canvas canvas, Offset at, double size, double alpha, double turn) {
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.4
    ..strokeCap = StrokeCap.round
    ..color = Cy.amber.withValues(alpha: 0.5 * alpha);
  final r = size / 2;
  canvas
    ..save()
    ..translate(at.dx, at.dy)
    ..rotate(turn);
  for (var i = 0; i < 6; i++) {
    canvas.drawLine(Offset.zero, Offset(0, -r), paint);
    for (final (along, len) in [(0.45, 0.28), (0.72, 0.18)]) {
      final p = Offset(0, -r * along);
      canvas
        ..drawLine(p, p + Offset(-r * len, -r * len), paint)
        ..drawLine(p, p + Offset(r * len, -r * len), paint);
    }
    canvas.rotate(pi / 3);
  }
  canvas.restore();
}

/// What lurks over the content: on one sweep in three something peeks in from
/// a screen edge and thinks better of it — a ghost, or under RAUHNACHT a
/// delivery drone in a Christmas hat with a parcel; on another, a ghost drifts up the whole screen, swaying, or
/// one great snowflake drifts down it. Long stretches of nothing in between, so
/// it stays a surprise rather than a screensaver.
class _LurkerPainter extends CustomPainter {
  _LurkerPainter({required this.phase, required this.cycle, required this.season});

  final double phase;
  final int cycle;
  final Season season;

  @override
  void paint(Canvas canvas, Size size) {
    switch (cycle % 3) {
      case 0:
        _peek(canvas, size);
      case 1:
        if (season == Season.rauhnacht) {
          _fall(canvas, size);
        } else {
          _drift(canvas, size);
        }
    }
  }

  void _peek(Canvas canvas, Size size) {
    const start = 0.25, end = 0.6;
    if (phase < start || phase > end) return;
    final t = (phase - start) / (end - start);
    // In, a long look, and away: out faster than in.
    final reveal = t < 0.3 ? Curves.easeOut.transform(t / 0.3) : (t < 0.75 ? 1.0 : 1 - Curves.easeIn.transform((t - 0.75) / 0.25));
    final fromRight = cycle % 6 == 0;
    const ghost = 64.0;
    final x = fromRight ? size.width + ghost * 0.4 - ghost * 0.75 * reveal : -ghost * 0.4 + ghost * 0.75 * reveal;
    final y = size.height * (fromRight ? 0.58 : 0.4);
    canvas.save();
    canvas.translate(x, y);
    canvas.rotate((fromRight ? -1 : 1) * 0.25 * reveal);
    switch (season) {
      case Season.samhain:
        _ghost(canvas, Offset.zero, ghost, reveal, wave: phase * 6, look: fromRight ? -1 : 1);
      case Season.rauhnacht:
        // A delivery drone hovers in to have a look, bobbing, light blinking.
        _parcelDrone(
          canvas,
          Offset(0, sin(2 * pi * t * 3) * 3),
          ghost * 1.15,
          reveal,
          look: (fromRight ? -1 : 1) * cos(pi * t * 2),
          blink: (t * 8) % 1.0 < 0.5 ? 1 : 0,
          spin: phase * 120,
        );
    }
    canvas.restore();
  }

  void _fall(Canvas canvas, Size size) {
    final fade = sin(pi * phase);
    final y = size.height * (-0.05 + 1.1 * phase);
    final x = size.width * (cycle % 2 == 0 ? 0.72 : 0.28) + sin(2 * pi * phase * 1.5) * 34;
    _snowflake(canvas, Offset(x, y), 30, 0.8 * fade, phase * 2 * pi * 0.6);
  }

  void _drift(Canvas canvas, Size size) {
    final fade = sin(pi * phase);
    final y = size.height * (1.05 - 1.2 * phase);
    final x = size.width * (cycle % 2 == 0 ? 0.25 : 0.7) + sin(2 * pi * phase * 2) * 30;
    _ghost(canvas, Offset(x, y), 46, 0.75 * fade, wave: phase * 10, look: sin(2 * pi * phase * 3));
  }

  @override
  bool shouldRepaint(_LurkerPainter old) => old.phase != phase || old.cycle != cycle || old.season != season;
}

class _GridPainter extends CustomPainter {
  _GridPainter({
    required this.phase,
    required this.accent,
    required this.intensity,
    this.season,
    this.cycle = 0,
  });

  final double phase;
  final Color accent;
  final double intensity;
  final Season? season;
  final int cycle;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // Horizon: a bruise of colour low in the frame, like light pollution.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Cy.v0id,
            Cy.v0id,
            Color.lerp(Cy.v0id, accent, 0.06 * intensity)!,
            Color.lerp(Cy.v0id, Cy.magenta, 0.05 * intensity)!,
          ],
          stops: const [0.0, 0.55, 0.86, 1.0],
        ).createShader(rect),
    );

    final horizon = size.height * 0.62;
    if (season == Season.samhain) _paintMoon(canvas, size, horizon);
    if (season == Season.rauhnacht) _paintTowers(canvas, size, horizon);

    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = accent.withValues(alpha: 0.07 * intensity);

    // Verticals converge on a vanishing point; the scene reads as a street.
    final vanish = Offset(size.width / 2, horizon);
    for (var i = -8; i <= 8; i++) {
      final x = size.width / 2 + i * size.width / 7;
      canvas.drawLine(Offset(x, size.height), vanish, grid);
    }

    // Horizontals scroll toward the viewer, spaced by a power curve so they
    // bunch up near the horizon the way perspective actually behaves.
    for (var i = 0; i < 14; i++) {
      final t = ((i + phase) / 14).clamp(0.0, 1.0);
      final y = horizon + pow(t, 2.4).toDouble() * (size.height - horizon);
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        grid..color = accent.withValues(alpha: 0.09 * t * intensity),
      );
    }

    canvas.drawLine(
      Offset(0, horizon),
      Offset(size.width, horizon),
      Paint()
        ..color = accent.withValues(alpha: 0.16 * intensity)
        ..strokeWidth = 1,
    );

    if (season == Season.samhain) {
      _paintSkyline(canvas, size, horizon);
      _paintFog(canvas, size, horizon);
      _paintRevenant(canvas, size, horizon);
    }
    if (season == Season.rauhnacht) {
      _paintHunt(canvas, size, horizon);
      _paintSnow(canvas, size);
    }
  }

  /// Towers on the horizon, snow on their roofs, their windows an Advent
  /// calendar: a few lit on the first of December, more each day, nearly all
  /// by the twelve nights. The tallest carries the Concession's star.
  void _paintTowers(Canvas canvas, Size size, double horizon) {
    final season = Season.rauhnacht;
    final now = appNow();
    final first = season.firstDay(now);
    final days = season.lastDay(now).difference(first).inDays + 1;
    final day = now.difference(first).inDays.clamp(0, days);
    final lit = 0.15 + 0.8 * day / days;

    final fill = Paint()..color = Color.lerp(Cy.v0id, Cy.panel, 0.6)!;
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Cy.amber.withValues(alpha: 0.12 * intensity);
    final snow = Paint()..color = Cy.ink.withValues(alpha: 0.32 * intensity);
    final window = Paint();
    final rnd = Random(1225);
    var x = -6.0;
    var tallest = Rect.zero;
    var n = 0;
    final roofs = <Offset>[];
    while (x < size.width) {
      final w = 14 + rnd.nextDouble() * 18;
      final h = 18 + pow(rnd.nextDouble(), 1.6) * size.height * 0.12;
      final tower = Rect.fromLTWH(x, horizon - h, w, h);
      if (h > tallest.height) tallest = tower;
      roofs.add(tower.topCenter);
      canvas
        ..drawRect(tower, fill)
        ..drawRect(tower, rim)
        ..drawRect(Rect.fromLTWH(tower.left - 1, tower.top - 1.5, w + 2, 2.5), snow);
      for (var wy = tower.top + 5; wy < horizon - 4; wy += 6) {
        for (var wx = tower.left + 3; wx < tower.right - 4; wx += 5) {
          n++;
          // Each window's place in the calendar is fixed by its own hash.
          final order = ((n * 2654435761) & 0xffff) / 0xffff;
          if (order > lit) continue;
          // A few, each sweep, go off and on again — somebody moving about.
          final twinkle = ((n * 40503) & 0xff) / 0xff;
          if (twinkle < 0.06 && sin(2 * pi * (phase * 3 + twinkle * 13)) > 0.6) continue;
          final warm = (n * 7) % 5 != 0;
          window.color = (warm ? Cy.cyan : Cy.amber).withValues(alpha: (warm ? 0.32 : 0.22) * intensity);
          canvas.drawRect(Rect.fromLTWH(wx, wy, 2.4, 2.4), window);
        }
      }
      x += w + 2 + rnd.nextDouble() * 12;
    }
    _paintLights(canvas, roofs);
    _paintStar(canvas, Offset(tallest.center.dx, tallest.top - 16), 11);
    // Snow along the horizon itself, in soft drifts.
    final drift = Path()..moveTo(0, horizon + 1);
    for (var dx = 0.0; dx <= size.width; dx += 12) {
      drift.lineTo(dx, horizon - 1.2 - 1.2 * sin(dx * 0.05) - 0.8 * sin(dx * 0.13 + 1));
    }
    drift
      ..lineTo(size.width, horizon + 1)
      ..close();
    canvas.drawPath(drift, snow);
  }

  /// Strings of fairy lights slung from roof to roof across the street, the
  /// bulbs gold, crimson, holly and frost, each twinkling on its own beat.
  void _paintLights(Canvas canvas, List<Offset> roofs) {
    final wire = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = Cy.inkDim.withValues(alpha: 0.25 * intensity);
    final bulb = Paint();
    final colours = [Cy.cyan, Cy.magenta, Cy.green, Cy.amber];
    var k = 0;
    for (var i = 0; i + 3 < roofs.length; i += 3) {
      final a = roofs[i] + const Offset(0, 1);
      final b = roofs[i + 3] + const Offset(0, 1);
      final sag = 8 + (b.dx - a.dx) * 0.14;
      final control = Offset((a.dx + b.dx) / 2, max(a.dy, b.dy) + sag * 2);
      canvas.drawPath(
        Path()
          ..moveTo(a.dx, a.dy)
          ..quadraticBezierTo(control.dx, control.dy, b.dx, b.dy),
        wire,
      );
      final bulbs = ((b.dx - a.dx) / 7).floor();
      for (var j = 1; j < bulbs; j++) {
        final t = j / bulbs;
        final p = Offset.lerp(Offset.lerp(a, control, t)!, Offset.lerp(control, b, t)!, t)!;
        k++;
        // Whole cycles per sweep, so the twinkle loops with the backdrop.
        final glow = 0.5 + 0.5 * sin(2 * pi * (phase * (2 + k % 3) + k * 0.29));
        final colour = colours[k % colours.length];
        bulb.color = colour.withValues(alpha: (0.25 + 0.55 * glow) * intensity);
        canvas
          ..drawCircle(p + const Offset(0, 1.2), 3.2, Paint()..color = colour.withValues(alpha: 0.08 * glow * intensity))
          ..drawCircle(p + const Offset(0, 1.2), 1.3, bulb);
      }
    }
  }

  /// The Concession's star: a hologram, five points, mostly steady, that
  /// tears into offset slices and blinks out for a moment twice a sweep.
  void _paintStar(Canvas canvas, Offset centre, double r) {
    final tear = (phase * 2) % 1.0;
    final glitching = tear > 0.6 && tear < 0.66;
    if (tear > 0.62 && tear < 0.635) return;
    final star = Path();
    for (var i = 0; i < 10; i++) {
      final a = -pi / 2 + i * pi / 5;
      final rr = i.isEven ? r : r * 0.42;
      final p = centre + Offset(cos(a) * rr, sin(a) * rr);
      i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
    }
    star.close();
    final halo = Rect.fromCircle(center: centre, radius: r * 2.4);
    canvas.drawCircle(
      centre,
      r * 2.4,
      Paint()
        ..shader = RadialGradient(
          colors: [Cy.amber.withValues(alpha: 0.12 * intensity), Cy.amber.withValues(alpha: 0)],
        ).createShader(halo),
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = Cy.amber.withValues(alpha: 0.55 * intensity);
    if (!glitching) {
      canvas.drawPath(star, line);
      // The projector's beam, from the roof.
      canvas.drawLine(centre + Offset(0, r * 0.4), centre + Offset(0, 16), line..strokeWidth = 0.6);
      return;
    }
    // Torn: three horizontal slices, each knocked sideways.
    for (var i = 0; i < 3; i++) {
      final slice = Rect.fromLTWH(centre.dx - r * 2, centre.dy - r + i * r * 2 / 3, r * 4, r * 2 / 3);
      canvas
        ..save()
        ..clipRect(slice)
        ..translate((i - 1) * 3.0 * sin(phase * 400 + i), 0)
        ..drawPath(star, line..color = (i == 1 ? Cy.magenta : Cy.amber).withValues(alpha: 0.5 * intensity))
        ..restore();
    }
  }

  /// Every fifth sweep the Hunt walks the horizon: a file of horned figures,
  /// one with a lantern, crossing slowly and gone.
  void _paintHunt(Canvas canvas, Size size, double horizon) {
    if (cycle % 5 != 2) return;
    const start = 0.1, end = 0.9;
    if (phase < start || phase > end) return;
    final t = (phase - start) / (end - start);
    final fade = sin(pi * t);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..color = Cy.magenta.withValues(alpha: 0.4 * fade * intensity);
    final body = Paint()..color = Cy.v0id.withValues(alpha: 0.9 * fade);
    for (var i = 0; i < 5; i++) {
      final x = size.width * (1.05 - 1.2 * t) + i * 15;
      final stride = sin(2 * pi * (t * 14 + i * 0.3));
      const h = 15.0;
      final hip = Offset(x, horizon - h * 0.45);
      final neck = Offset(x - 1, horizon - h * 0.85);
      final head = neck + const Offset(-0.5, -2.8);
      // A shaggy coat: a wedge from the shoulders down past the hips.
      final coat = Path()
        ..moveTo(neck.dx - 2, neck.dy)
        ..lineTo(neck.dx + 2, neck.dy)
        ..lineTo(hip.dx + 4, hip.dy + 2)
        ..lineTo(hip.dx - 4, hip.dy + 2)
        ..close();
      canvas
        ..drawPath(coat, body)
        ..drawPath(coat, paint)
        ..drawLine(hip, Offset(x + 3 * stride, horizon), paint)
        ..drawLine(hip, Offset(x - 3 * stride, horizon), paint)
        ..drawCircle(head, 2.2, body)
        ..drawCircle(head, 2.2, paint)
        ..drawLine(head + const Offset(-1.5, -1.5), head + const Offset(-3.5, -5), paint)
        ..drawLine(head + const Offset(1.5, -1.5), head + const Offset(3.5, -5), paint);
      if (i == 0) {
        // The lantern, swinging at the front.
        final lamp = neck + Offset(-5, 6 + sin(2 * pi * t * 7) * 1.5);
        canvas
          ..drawLine(neck + const Offset(-1, 2), lamp, paint)
          ..drawCircle(lamp, 1.8, Paint()..color = Cy.cyan.withValues(alpha: 0.8 * fade * intensity));
      }
    }
  }

  /// Snow, falling the height of the screen at three depths: the near flakes
  /// bigger, brighter and faster. Seeded, so every screen gets the same fall.
  void _paintSnow(Canvas canvas, Size size) {
    final rnd = Random(2412);
    final flake = Paint();
    for (var i = 0; i < 72; i++) {
      final depth = i % 3;
      final x0 = rnd.nextDouble();
      final y0 = rnd.nextDouble();
      final sway = rnd.nextDouble() * 2 * pi;
      // Whole numbers of falls per sweep, so the loop of the sweep is seamless.
      final falls = 1 + depth;
      final y = ((y0 + phase * falls) % 1.0) * (size.height + 8) - 4;
      final x = x0 * size.width + sin(2 * pi * phase * falls + sway) * (6 + depth * 5);
      flake.color = Cy.ink.withValues(alpha: (0.14 + 0.12 * depth) * intensity);
      canvas.drawCircle(Offset(x, y), 0.8 + depth * 0.6, flake);
    }
  }

  /// A low moon behind the vanishing point, the grid running toward it.
  void _paintMoon(Canvas canvas, Size size, double horizon) {
    final r = size.width * 0.17;
    final centre = Offset(size.width * 0.66, horizon - r * 0.55);
    final halo = Rect.fromCircle(center: centre, radius: r * 2.6);
    canvas.drawCircle(
      centre,
      r * 2.6,
      Paint()
        ..shader = RadialGradient(
          colors: [Cy.amber.withValues(alpha: 0.09 * intensity), Cy.amber.withValues(alpha: 0)],
        ).createShader(halo),
    );
    final disc = Rect.fromCircle(center: centre, radius: r);
    canvas.drawCircle(
      centre,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.35),
          colors: [Cy.amber.withValues(alpha: 0.2 * intensity), Cy.amber.withValues(alpha: 0.08 * intensity)],
        ).createShader(disc),
    );
    // Maria: a few darker patches, fixed, so it reads as a moon not a lamp.
    final mare = Paint()..color = Cy.v0id.withValues(alpha: 0.12 * intensity);
    canvas.drawCircle(centre + Offset(-r * 0.3, -r * 0.2), r * 0.22, mare);
    canvas.drawCircle(centre + Offset(r * 0.25, r * 0.15), r * 0.3, mare);
    canvas.drawCircle(centre + Offset(-r * 0.1, r * 0.45), r * 0.14, mare);

    // Bats, crossing in front of it on looping paths, wings beating.
    final bat = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = Cy.ink.withValues(alpha: 0.35 * intensity);
    for (var i = 0; i < 3; i++) {
      final p = (phase * (2 + i) + i * 0.37) % 1.0;
      final at = centre + Offset((p - 0.5) * r * 5, sin(2 * pi * p * 2 + i) * r * 0.6 - r * 0.3 * i);
      final beat = sin(2 * pi * phase * 60 * (1 + i * 0.2));
      final span = 5.0 + i;
      final wing = span * 0.6 * beat;
      canvas.drawPath(
        Path()
          ..moveTo(at.dx - span, at.dy - wing)
          ..quadraticBezierTo(at.dx - span / 2, at.dy + 1, at.dx, at.dy)
          ..quadraticBezierTo(at.dx + span / 2, at.dy + 1, at.dx + span, at.dy - wing),
        bat,
      );
    }
  }

  /// Headstones, crosses and one dead tree along the horizon. Laid out from a
  /// fixed seed, so the graveyard is the same on every screen and every day.
  void _paintSkyline(Canvas canvas, Size size, double horizon) {
    final fill = Paint()..color = Cy.v0id;
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = accent.withValues(alpha: 0.22 * intensity);
    final rnd = Random(31);
    var x = -8.0;
    while (x < size.width) {
      final w = 8 + rnd.nextDouble() * 10;
      final h = 7 + rnd.nextDouble() * 14;
      final path = Path();
      switch (rnd.nextInt(5)) {
        case 0:
          // A cross.
          final cx = x + w / 2;
          path
            ..addRect(Rect.fromLTWH(cx - 1.5, horizon - h - 4, 3, h + 4))
            ..addRect(Rect.fromLTWH(cx - w * 0.4, horizon - h + 1, w * 0.8, 3));
        case 1 when x > size.width * 0.1 && x < size.width * 0.3:
          // The tree, once.
          path
            ..moveTo(x + 2, horizon)
            ..lineTo(x + 4, horizon - 30)
            ..lineTo(x - 6, horizon - 44)
            ..lineTo(x + 5, horizon - 33)
            ..lineTo(x + 7, horizon - 52)
            ..lineTo(x + 8, horizon - 34)
            ..lineTo(x + 20, horizon - 46)
            ..lineTo(x + 9, horizon - 28)
            ..lineTo(x + 8, horizon)
            ..close();
        default:
          // A headstone, round-topped.
          path.addRRect(
            RRect.fromRectAndCorners(
              Rect.fromLTWH(x, horizon - h, w, h),
              topLeft: Radius.circular(w / 2),
              topRight: Radius.circular(w / 2),
            ),
          );
      }
      canvas.drawPath(path, fill);
      canvas.drawPath(path, rim);
      x += w + 6 + rnd.nextDouble() * 34;
    }

  }

  /// Three soft banks of fog sliding across the street at different speeds.
  void _paintFog(Canvas canvas, Size size, double horizon) {
    for (var i = 0; i < 3; i++) {
      final drift = sin(2 * pi * (phase + i / 3)) * size.width * 0.25;
      final centre = Offset(size.width * (0.2 + 0.3 * i) + drift, horizon + (size.height - horizon) * (0.1 + 0.3 * i));
      final rect = Rect.fromCenter(center: centre, width: size.width * 1.3, height: size.height * 0.16);
      canvas.drawOval(
        rect,
        Paint()
          ..shader = RadialGradient(
            colors: [Cy.magenta.withValues(alpha: 0.07 * intensity), Cy.magenta.withValues(alpha: 0)],
          ).createShader(rect),
      );
    }
  }

  /// Every fifth sweep — about every two minutes — a pale runner crosses the
  /// horizon and is gone.
  void _paintRevenant(Canvas canvas, Size size, double horizon) {
    if (cycle % 5 != 2) return;
    const start = 0.15, end = 0.85;
    if (phase < start || phase > end) return;
    final t = (phase - start) / (end - start);
    final fade = sin(pi * t);
    final x = size.width * (-0.05 + 1.1 * t);
    final stride = sin(2 * pi * t * 22);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..color = Cy.green.withValues(alpha: 0.35 * fade * intensity);
    const h = 16.0;
    final hip = Offset(x, horizon - h * 0.5);
    final neck = Offset(x + 1.5, horizon - h * 0.88);
    canvas
      ..drawLine(hip, neck, paint)
      ..drawCircle(neck + const Offset(0.8, -2.6), 2.2, paint..style = PaintingStyle.fill)
      ..drawLine(hip, Offset(x + 5 * stride, horizon), paint..style = PaintingStyle.stroke)
      ..drawLine(hip, Offset(x - 5 * stride, horizon), paint)
      ..drawLine(neck + const Offset(0, 3), neck + Offset(-4 * stride, 8), paint)
      ..drawLine(neck + const Offset(0, 3), neck + Offset(4 * stride, 8), paint);
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.phase != phase ||
      old.accent != accent ||
      old.intensity != intensity ||
      old.season != season ||
      old.cycle != cycle;
}

class _ScanlinePainter extends CustomPainter {
  const _ScanlinePainter({required this.intensity});

  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black.withValues(alpha: 0.16 * intensity)
      ..strokeWidth = 1;
    for (var y = 0.0; y < size.height; y += 3) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
    // Vignette: the corners of a cheap CRT.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          radius: 0.95,
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.5 * intensity)],
          stops: const [0.6, 1.0],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_ScanlinePainter old) => old.intensity != intensity;
}
