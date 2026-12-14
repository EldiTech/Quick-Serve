import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import 'brand_shapes.dart';

/// Full-bleed paper background with hand-painted brush sweeps in the
/// top-left and bottom-right corners: a navy band, a royal-blue stroke and a
/// thin sky-blue stroke, echoing the logo's speed lines and swooshes.
///
/// [scale] converts the 852-wide design grid to screen pixels. [intro]
/// (0..1) slides the corners in; [loop] (0..1, repeating) gives them a slow
/// sway and makes the sparkles twinkle. [outro] (0..1) sweeps the corners
/// back out and fades them, for leaving the screen. [compact] draws smaller
/// corners for content-heavy screens.
class BrushBackdropPainter extends CustomPainter {
  BrushBackdropPainter({
    required this.scale,
    this.intro = 1,
    this.loop = 0,
    this.outro = 0,
    this.compact = false,
  });

  final double scale;
  final double intro;
  final double loop;
  final double outro;
  final bool compact;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0, 0.55, 1],
          colors: [Brand.paperLight, Brand.paper, Color(0xFFE6EEFC)],
        ).createShader(r),
    );

    final slideIn = 1 - Curves.easeOutCubic.transform(seg(intro, 0.0, 0.45));
    final slide = math.max(slideIn, Curves.easeInCubic.transform(outro) * 1.6);
    final fade = 1 - Curves.easeIn.transform(outro);
    if (fade <= 0) return;
    if (fade < 1) {
      canvas.saveLayer(r, Paint()..color = Color.fromRGBO(0, 0, 0, fade));
    }
    final a = 2 * math.pi * loop;
    final sway = Offset(math.sin(a), math.cos(a)) * (6 * scale);
    final k = compact ? 0.68 : 1.0;
    _corner(
      canvas,
      size,
      topLeft: true,
      s: scale * k,
      slide: slide,
      sway: sway,
    );
    _corner(
      canvas,
      size,
      topLeft: false,
      s: scale * k * 1.05,
      slide: slide,
      sway: -sway,
    );
    if (fade < 1) canvas.restore();
  }

  void _corner(
    Canvas canvas,
    Size size, {
    required bool topLeft,
    required double s,
    required double slide,
    required Offset sway,
  }) {
    canvas.save();
    if (!topLeft) {
      canvas.translate(size.width, size.height);
      canvas.rotate(math.pi);
    }
    canvas.translate(-slide * 340 * s + sway.dx, -slide * 220 * s + sway.dy);
    canvas.scale(s);

    // Sky wash that melts into the paper.
    final wash = Path()
      ..moveTo(-100, -100)
      ..lineTo(780, -100)
      ..lineTo(780, -10)
      ..cubicTo(570, 120, 250, 240, -10, 540)
      ..lineTo(-100, 620)
      ..close();
    canvas.drawPath(
      wash,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Brand.sky.withValues(alpha: 0.45),
            Brand.sky.withValues(alpha: 0),
          ],
        ).createShader(const Rect.fromLTWH(0, 0, 780, 540)),
    );

    // Navy band.
    final band = Path()
      ..moveTo(-100, -100)
      ..lineTo(560, -100)
      ..lineTo(560, -10)
      ..cubicTo(400, 70, 160, 140, -10, 330)
      ..lineTo(-100, 420)
      ..close();
    canvas.drawPath(
      band,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Brand.navyDark, Brand.navy, Color(0xFF16438F)],
        ).createShader(const Rect.fromLTWH(0, 0, 560, 330)),
    );

    // Dry-brush streaks inside the band.
    final streak = Paint()..color = Brand.paperLight.withValues(alpha: 0.14);
    canvas.drawPath(
      brushStroke(
        const Offset(-10, 230),
        const Offset(150, 80),
        const Offset(380, -10),
        7,
      ),
      streak,
    );
    canvas.drawPath(
      brushStroke(
        const Offset(-10, 120),
        const Offset(80, 40),
        const Offset(230, -10),
        5,
      ),
      streak,
    );
    canvas.drawPath(
      brushStroke(
        const Offset(40, 270),
        const Offset(260, 120),
        const Offset(480, 0),
        3.5,
      ),
      Paint()..color = Brand.paperLight.withValues(alpha: 0.10),
    );

    // Royal-blue brush stroke, then a thin sky one, following the edge.
    canvas.drawPath(
      brushStroke(
        const Offset(612, 6),
        const Offset(292, 105),
        const Offset(6, 392),
        30,
      ),
      Paint()..color = Brand.royal,
    );
    canvas.drawPath(
      brushStroke(
        const Offset(706, 18),
        const Offset(363, 172),
        const Offset(18, 480),
        12,
      ),
      Paint()..color = Brand.sky,
    );

    // A couple of sparkles riding along with the corner.
    paintSparkle(
      canvas,
      const Offset(560, 170),
      20,
      Brand.royal,
      loop: loop * 3,
      phase: topLeft ? 0 : 0.5,
    );
    paintSparkle(
      canvas,
      const Offset(190, 420),
      12,
      Brand.sky,
      loop: loop * 3,
      phase: topLeft ? 0.3 : 0.8,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(BrushBackdropPainter old) =>
      old.scale != scale ||
      old.intro != intro ||
      old.loop != loop ||
      old.outro != outro ||
      old.compact != compact;
}

/// Fills its parent with the [BrushBackdropPainter] background, sized for
/// the screen it is on.
class BrushBackdrop extends StatelessWidget {
  const BrushBackdrop({
    super.key,
    this.intro = 1,
    this.loop = 0,
    this.compact = true,
  });

  final double intro;
  final double loop;
  final bool compact;

  /// Width of the design grid the corner artwork is drawn on.
  static const designWidth = 852.0;

  /// Height of the design grid the corner artwork is drawn on.
  static const designHeight = 1846.0;

  /// Design-px to screen-px factor for a screen of [size].
  static double scaleFor(Size size) => math
      .min(size.width / designWidth, size.height / designHeight)
      .clamp(0.32, 1.4);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => CustomPaint(
        size: constraints.biggest,
        painter: BrushBackdropPainter(
          scale: scaleFor(constraints.biggest),
          intro: intro,
          loop: loop,
          compact: compact,
        ),
      ),
    );
  }
}
