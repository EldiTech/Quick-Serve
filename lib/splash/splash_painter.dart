import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import '../widgets/brand_shapes.dart';
import '../widgets/brush_backdrop.dart';

/// The splash is laid out on this fixed design grid, then scaled to fit.
const kDesignW = BrushBackdrop.designWidth;
const kDesignH = BrushBackdrop.designHeight;

/// Where the logo sits on the design grid.
const kLogoRect = Rect.fromLTWH(46, 508, 760, 477);

/// Paints the splash artwork that sits behind the widgets, in design
/// coordinates: a soft glow behind the logo and twinkling sparkles around it.
class SplashScenePainter extends CustomPainter {
  SplashScenePainter({required this.intro, required this.loop, this.outro = 0});

  final double intro;
  final double loop;

  /// 0..1 as the splash clears away before the home screen.
  final double outro;

  @override
  void paint(Canvas canvas, Size size) {
    _glow(canvas);
    _sparkles(canvas);
  }

  void _glow(Canvas canvas) {
    final a = Curves.easeOut.transform(seg(intro, 0.04, 0.4)) * (1 - outro);
    if (a <= 0) return;
    final c = kLogoRect.center;
    final r = 430.0 * (0.85 + 0.15 * a);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Brand.paperLight.withValues(alpha: 0.95 * a),
            Brand.sky.withValues(alpha: 0.22 * a),
            Brand.sky.withValues(alpha: 0),
          ],
          stops: const [0, 0.6, 1],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
  }

  void _sparkles(Canvas canvas) {
    const spots = [
      (Offset(96, 550), 22.0, Brand.royal, 0.0),
      (Offset(770, 1010), 18.0, Brand.royal, 0.35),
      (Offset(60, 910), 13.0, Brand.sky, 0.6),
      (Offset(800, 470), 12.0, Brand.sky, 0.15),
      (Offset(640, 1080), 10.0, Brand.bun, 0.8),
    ];
    for (var i = 0; i < spots.length; i++) {
      final (c, r, color, phase) = spots[i];
      final from = 0.24 + i * 0.04;
      paintSparkle(
        canvas,
        c,
        r,
        color,
        loop: loop * 4,
        phase: phase,
        visible: seg(intro, from, from + 0.14) * (1 - outro),
      );
    }
  }

  @override
  bool shouldRepaint(SplashScenePainter old) =>
      old.intro != intro || old.loop != loop || old.outro != outro;
}

/// Gentle vertical bob for floating elements, faded in by [amount].
double bob(double loop, double phase, double amount) =>
    math.sin(2 * math.pi * (loop + phase)) * amount;
