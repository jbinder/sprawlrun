import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/cyber_palette.dart';
import '../theme/season.dart';

/// Text that occasionally tears into RGB-split copies of itself.
///
/// Glitches are rare and short by default — the effect is a punctuation mark,
/// not a texture. [alwaysOn] shortens the interval for moments that should feel
/// genuinely unstable (a chase opening, a containment failure).
///
/// Under SAMHAIN PROTOCOL the tear becomes a haunting: instead of splitting
/// sideways into colour, the text sheds pale copies of itself that rise off it
/// and fade, as if something were leaving it. Under RAUHNACHT the letters are
/// frosted along their tops, and the tear is a glint of light across them.
class GlitchText extends StatefulWidget {
  const GlitchText(
    this.text, {
    super.key,
    this.style,
    this.alwaysOn = false,
    this.textAlign,
    this.maxLines,
  });

  final String text;
  final TextStyle? style;
  final bool alwaysOn;
  final TextAlign? textAlign;
  final int? maxLines;

  @override
  State<GlitchText> createState() => _GlitchTextState();

  /// Every mounted instance, so the screenshot tool can reach them.
  static final Set<_GlitchTextState> _live = {};

  /// Starts a glitch on a fraction of the mounted [GlitchText] widgets.
  ///
  /// The RGB split is the signature of how this product looks, but it fires on
  /// a random timer for 320ms at a time — a few percent of the wall clock — so
  /// a capture that does not force it is a coin toss, and the published store
  /// screenshots lost the effect that way. Only a fraction, because every title
  /// tearing at once never happens in the app and reads as a rendering fault
  /// rather than a style.
  ///
  /// Seeded, so regenerating the screenshots picks the same titles each time —
  /// and tears them the same way, since each one's offset is drawn from its
  /// own random too.
  /// Named `debug` in the Flutter sense: it exists for
  /// `tool/screenshots/capture_test.dart` and nothing in the app calls it.
  static void debugGlitchSome({double fraction = 0.35, int seed = 4}) {
    final states = _live.toList();
    if (states.isEmpty) return;
    final picked = (states.length * fraction).round().clamp(1, states.length);
    final order = List.generate(states.length, (i) => i)..shuffle(Random(seed));
    for (final i in order.take(picked)) {
      states[i]
        .._random = Random(seed + i)
        .._controller.forward(from: 0);
    }
  }
}

class _GlitchTextState extends State<GlitchText> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  Random _random = Random();
  double _offset = 0;
  Timer? _next;

  @override
  void initState() {
    super.initState();
    GlitchText._live.add(this);
    _controller.addListener(() {
      if (!mounted) return;
      setState(() => _offset = (1 - _controller.value) * (_random.nextDouble() * 3.5 + 1.2));
    });
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) _schedule();
    });
    _schedule();
  }

  void _schedule() {
    _next?.cancel();
    final gap = widget.alwaysOn
        ? Duration(milliseconds: 500 + _random.nextInt(1200))
        : Duration(milliseconds: 3500 + _random.nextInt(7000));
    // Held so it can be cancelled on dispose — an orphaned timer would keep
    // firing into a dead State.
    _next = Timer(gap, () {
      if (!mounted) return;
      _controller.forward(from: 0);
    });
  }

  @override
  void dispose() {
    GlitchText._live.remove(this);
    _next?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style ?? DefaultTextStyle.of(context).style;
    // Both edges pinned, so a layer is exactly as wide as the text beneath it
    // (shifted by dx) and wraps on the same lines. With only `left` set it
    // would get unbounded width and stay on one line while the title breaks.
    Widget layer(Color color, double dx, {double dy = 0, double alpha = 0.75}) => Positioned(
      left: dx,
      right: -dx,
      top: dy,
      child: Text(
        widget.text,
        style: style.copyWith(color: color.withValues(alpha: alpha), shadows: const []),
        textAlign: widget.textAlign,
        maxLines: widget.maxLines,
        overflow: widget.maxLines != null ? TextOverflow.ellipsis : null,
      ),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (_offset > 0.05)
          if (Season.active == Season.samhain) ...[
            // Rising, not splitting: the further a copy has risen the fainter
            // it is. _offset falls as the glitch plays out, so they sink back.
            layer(Cy.green, 0.3 * _offset, dy: -2.4 * _offset, alpha: 0.05 * _offset),
            layer(Cy.magenta, -0.2 * _offset, dy: -1.2 * _offset, alpha: 0.08 * _offset),
          ] else if (Season.active == Season.rauhnacht) ...[
            // Nothing beside the text: the glint plays inside the ice.
          ] else ...[
            layer(Cy.magenta, -_offset),
            layer(Cy.cyan, _offset),
          ],
        if (Season.active == Season.rauhnacht)
          _frosted(context, style)
        else
          Text(
            widget.text,
            style: style,
            textAlign: widget.textAlign,
            maxLines: widget.maxLines,
            overflow: widget.maxLines != null ? TextOverflow.ellipsis : null,
          ),
      ],
    );
  }

  /// Under RAUHNACHT the letters are frozen: rime crusted over their upper
  /// half, snow lying along their tops and icicles hanging from a few, the
  /// rest warming to candle gold at their foot. A glitch becomes a glint of
  /// light running across them that sets the ice sparkling.
  Widget _frosted(BuildContext context, TextStyle style) {
    final resolved = DefaultTextStyle.of(context).style.merge(style);
    final ink = resolved.color ?? Cy.ink;
    final scaler = MediaQuery.textScalerOf(context);
    final probe = TextPainter(
      text: TextSpan(text: 'X', style: resolved),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    final line = probe.preferredLineHeight;
    probe.dispose();
    // The copies layered on top carry no glow, or the ice would form in the
    // halo around the letters rather than on them.
    Widget text({bool bare = false}) => Text(
      widget.text,
      style: bare ? style.copyWith(shadows: const []) : style,
      textAlign: widget.textAlign,
      maxLines: widget.maxLines,
      overflow: widget.maxLines != null ? TextOverflow.ellipsis : null,
    );
    final fontSize = scaler.scale(resolved.fontSize ?? 14);
    // Every per-line shader repeats down the text, so a title that wraps is
    // frozen on each of its lines.
    Shader perLine(List<Color> colors, List<double> stops, Rect bounds) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      tileMode: TileMode.repeated,
      colors: colors,
      stops: stops,
    ).createShader(Rect.fromLTWH(0, 0, bounds.width, line));
    // Steely ice at the top of the letters, deep enough for the rime to show
    // on it, warming to candle gold at their foot.
    final steel = Color.lerp(Cy.amber, Cy.rule, 0.5)!;
    final body = ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => perLine(
        [steel, Color.lerp(steel, Cy.amber, 0.5)!, ink, Color.lerp(ink, Cy.cyan, 0.55)!],
        const [0.2, 0.42, 0.66, 0.9],
        bounds,
      ),
      child: text(),
    );
    // Rime: a crust of specks and tiny crystals inside the letters, thick at
    // their tops and thinning out by the middle.
    final tile = _Rime.tile(Cy.ink);
    final rime = ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => perLine(
        [Cy.ink, Cy.ink, Cy.ink.withValues(alpha: 0), Cy.ink.withValues(alpha: 0)],
        const [0.0, 0.36, 0.72, 1.0],
        bounds,
      ),
      child: ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (bounds) => ImageShader(tile, TileMode.repeated, TileMode.repeated, _Rime.scale),
        child: text(bare: true),
      ),
    );
    // Snow lying on the letters: a white copy lifted a hair, kept only at the
    // top of each line, so it shows as a rim along every upper edge.
    final snow = Positioned(
      left: 0,
      right: 0,
      top: -fontSize * 0.11,
      child: ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (bounds) => perLine(
          [Cy.ink, Cy.ink, Cy.ink.withValues(alpha: 0), Cy.ink.withValues(alpha: 0)],
          const [0.0, 0.3, 0.36, 1.0],
          bounds,
        ),
        child: text(bare: true),
      ),
    );
    // The glint: 0..1 across the text while a glitch plays out, else none.
    final at = _offset > 0.05 ? _controller.value * 1.4 - 0.2 : null;
    final ice = Positioned.fill(
      child: IgnorePointer(
        child: CustomPaint(
          painter: _IcePainter(
            text: widget.text,
            style: resolved,
            textAlign: widget.textAlign ?? TextAlign.start,
            textDirection: Directionality.of(context),
            maxLines: widget.maxLines,
            scaler: scaler,
            glint: at,
          ),
        ),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        body,
        Positioned.fill(child: rime),
        snow,
        if (at != null)
          Positioned.fill(
            child: ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) => LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [Cy.cyan.withValues(alpha: 0), Cy.ink, Cy.cyan.withValues(alpha: 0)],
                stops: [(at - 0.15).clamp(0.0, 1.0), at.clamp(0.0, 1.0), (at + 0.15).clamp(0.0, 1.0)],
              ).createShader(Offset.zero & bounds.size),
              child: text(bare: true),
            ),
          ),
        ice,
      ],
    );
  }
}

/// The texture of rime: specks of ice and six-armed crystals on a faint
/// milky ground, drawn once into a tile that repeats seamlessly.
abstract final class _Rime {
  static const double _size = 64;
  static ui.Image? _tile;
  static Color? _tileInk;

  /// Drawn at twice the size and shown at half, so the specks stay fine.
  static final scale = (Matrix4.identity()..scaleByDouble(0.5, 0.5, 1, 1)).storage;

  /// The tile in [ink]; redrawn only when the palette's ink changes.
  static ui.Image tile(Color ink) {
    if (_tile != null && _tileInk == ink) return _tile!;
    const px = _size * 2;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(const Rect.fromLTWH(0, 0, px, px), Paint()..color = ink.withValues(alpha: 0.3));
    final rnd = Random(1712);
    final paint = Paint();
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    // Each mark is drawn at every wrap of the tile, so its edges meet.
    void wrapped(void Function(Offset p) draw, Offset p) {
      for (final dx in const [-px, 0.0, px]) {
        for (final dy in const [-px, 0.0, px]) {
          draw(p + Offset(dx, dy));
        }
      }
    }

    for (var i = 0; i < 380; i++) {
      final p = Offset(rnd.nextDouble() * px, rnd.nextDouble() * px);
      final r = 0.8 + rnd.nextDouble() * 1.6;
      paint.color = ink.withValues(alpha: 0.35 + rnd.nextDouble() * 0.65);
      wrapped((q) => canvas.drawCircle(q, r, paint), p);
    }
    for (var i = 0; i < 22; i++) {
      final p = Offset(rnd.nextDouble() * px, rnd.nextDouble() * px);
      final arm = 4 + rnd.nextDouble() * 6;
      final turn = rnd.nextDouble() * pi / 3;
      stroke
        ..strokeWidth = 1.1
        ..color = ink.withValues(alpha: 0.75 + rnd.nextDouble() * 0.25);
      wrapped((q) {
        for (var k = 0; k < 6; k++) {
          final a = turn + k * pi / 3;
          final dir = Offset(cos(a), sin(a));
          final tip = q + dir * arm;
          canvas.drawLine(q, tip, stroke);
          // A pair of barbs half-way out, as a crystal grows them.
          final mid = q + dir * arm * 0.55;
          for (final side in const [-1.0, 1.0]) {
            final b = a + side * pi / 4;
            canvas.drawLine(mid, mid + Offset(cos(b), sin(b)) * arm * 0.32, stroke);
          }
        }
      }, p);
    }
    final picture = recorder.endRecording();
    _tile?.dispose();
    _tile = picture.toImageSync(px.toInt(), px.toInt());
    _tileInk = ink;
    picture.dispose();
    return _tile!;
  }
}

/// Icicles hanging from the foot of a few letters, and, while the glint
/// passes, a sparkle on each one it touches.
///
/// Lays the text out again the way [Text] does, to find where each letter
/// stands. Only on letters whose foot reaches both corners, so an icicle never
/// hangs from thin air under a V.
class _IcePainter extends CustomPainter {
  _IcePainter({
    required this.text,
    required this.style,
    required this.textAlign,
    required this.textDirection,
    required this.maxLines,
    required this.scaler,
    required this.glint,
  });

  final String text;
  final TextStyle style;
  final TextAlign textAlign;
  final TextDirection textDirection;
  final int? maxLines;
  final TextScaler scaler;
  final double? glint;

  static const _footed = 'ABDEHKLMNRSUXZ023568';

  @override
  void paint(Canvas canvas, Size size) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textAlign: textAlign,
      textDirection: textDirection,
      maxLines: maxLines,
      ellipsis: maxLines != null ? '\u2026' : null,
      textScaler: scaler,
    )..layout(maxWidth: size.width);
    final lines = painter.computeLineMetrics();
    final fontSize = scaler.scale(style.fontSize ?? 14);
    final spacing = scaler.scale(style.letterSpacing ?? 0);
    final ice = Paint();
    final shine = Paint()
      ..strokeWidth = max(0.6, fontSize * 0.02)
      ..strokeCap = StrokeCap.round;
    // A stable hash of the text, so the same title always grows the same ice.
    var seed = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      seed = ((seed ^ unit) * 0x01000193) & 0xffffffff;
    }
    for (var i = 0; i < text.length; i++) {
      if (!_footed.contains(text[i].toUpperCase())) continue;
      final roll = ((seed ^ (i * 2654435761)) * 0x01000193 & 0xffffffff) / 0xffffffff;
      if (roll > 0.7) continue;
      final boxes = painter.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1));
      if (boxes.isEmpty) continue;
      final box = boxes.first;
      final baseline = lines
          .where((l) => box.top < l.baseline && l.baseline <= box.bottom + 0.5)
          .map((l) => l.baseline)
          .firstOrNull;
      if (baseline == null) continue;
      final glyphRight = box.right - spacing;
      final glyphWidth = glyphRight - box.left;
      if (glyphWidth <= 0) continue;
      // At the left or the right stem, and sometimes both.
      final stems = [
        if (roll < 0.36) box.left + glyphWidth * 0.12,
        if (roll >= 0.18) glyphRight - glyphWidth * 0.12,
      ];
      for (final (k, x) in stems.indexed) {
        final r = ((roll * 9973 + k * 0.37) % 1.0);
        final length = fontSize * (0.24 + 0.4 * r);
        final width = fontSize * (0.08 + 0.05 * r);
        final top = baseline - fontSize * 0.02;
        final tip = Offset(x + width * 0.1, top + length);
        final icicle = Path()
          ..moveTo(x - width / 2, top)
          ..quadraticBezierTo(x - width * 0.3, top + length * 0.5, tip.dx, tip.dy)
          ..quadraticBezierTo(x + width * 0.25, top + length * 0.45, x + width / 2, top)
          ..close();
        ice.shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Cy.amber.withValues(alpha: 0.95), Cy.amber.withValues(alpha: 0.25)],
        ).createShader(Rect.fromLTWH(x - width, top, width * 2, length));
        canvas.drawPath(icicle, ice);
        shine.color = Cy.ink.withValues(alpha: 0.7);
        canvas.drawLine(Offset(x - width * 0.15, top + length * 0.1), Offset(x - width * 0.05, top + length * 0.5), shine);
        final at = glint;
        if (at == null) continue;
        // Lit as the glint passes over it.
        final near = 1 - ((tip.dx / size.width - at).abs() * 7).clamp(0.0, 1.0);
        if (near <= 0) continue;
        _sparkle(canvas, tip, fontSize * 0.34 * near, Cy.ink.withValues(alpha: near));
      }
    }
    painter.dispose();
  }

  /// A four-pointed glint of light.
  static void _sparkle(Canvas canvas, Offset c, double r, Color color) {
    final star = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r)
      ..close();
    canvas
      ..drawCircle(c, r * 0.5, Paint()..color = color.withValues(alpha: color.a * 0.25))
      ..drawPath(star, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_IcePainter old) =>
      old.text != text ||
      old.style != style ||
      old.glint != glint ||
      old.maxLines != maxLines ||
      old.textAlign != textAlign ||
      old.scaler != scaler;
}

/// Reveals text character by character, like a terminal printing it.
///
/// Used for mission briefs and story lines. The speed is tuned to be faster
/// than reading pace so it never becomes an obstacle between the runner and
/// the words.
class TypewriterText extends StatefulWidget {
  const TypewriterText(
    this.text, {
    super.key,
    this.style,
    this.charactersPerSecond = 90,
    this.onComplete,
  });

  final String text;
  final TextStyle? style;
  final double charactersPerSecond;
  final VoidCallback? onComplete;

  @override
  State<TypewriterText> createState() => _TypewriterTextState();
}

class _TypewriterTextState extends State<TypewriterText> with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _durationFor(widget.text))
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onComplete?.call();
      })
      ..forward();
  }

  Duration _durationFor(String text) =>
      Duration(milliseconds: (text.length / widget.charactersPerSecond * 1000).round().clamp(200, 20000));

  @override
  void didUpdateWidget(TypewriterText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _controller
        ..duration = _durationFor(widget.text)
        ..forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final shown = (widget.text.length * _controller.value).round();
        return RichText(
          text: TextSpan(
            style: widget.style ?? DefaultTextStyle.of(context).style,
            children: [
              TextSpan(text: widget.text.substring(0, shown)),
              // The untyped remainder is laid out transparently so the block
              // does not reflow as it fills in.
              TextSpan(
                text: widget.text.substring(shown),
                style: const TextStyle(color: Colors.transparent),
              ),
            ],
          ),
        );
      },
    );
  }
}
