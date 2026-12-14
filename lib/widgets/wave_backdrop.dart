import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';

/// The Home tab's background washes: a pale sky wave over the top-left and
/// three layered waves (sky, blue, deep blue) rolling across the bottom.
/// Drawn over the shell's paper, under the content.
class WaveBackdrop extends StatelessWidget {
  const WaveBackdrop({super.key});

  @override
  Widget build(BuildContext context) =>
      const SizedBox.expand(child: CustomPaint(painter: _WavePainter()));
}

class _WavePainter extends CustomPainter {
  const _WavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    Offset p(double u, double v) => Offset(u * w, v * h);

    Path wave(List<List<double>> pts, {required double bottom}) {
      // pts: start, then (c1, c2, end) triples as u,v pairs.
      final path = Path()
        ..moveTo(p(pts[0][0], pts[0][1]).dx, p(pts[0][0], pts[0][1]).dy);
      for (var i = 1; i + 2 < pts.length; i += 3) {
        final a = p(pts[i][0], pts[i][1]);
        final b = p(pts[i + 1][0], pts[i + 1][1]);
        final c = p(pts[i + 2][0], pts[i + 2][1]);
        path.cubicTo(a.dx, a.dy, b.dx, b.dy, c.dx, c.dy);
      }
      return path
        ..lineTo(w, bottom * h)
        ..lineTo(0, bottom * h)
        ..close();
    }

    // Top-left: two pale sky layers that melt into the paper.
    final topBack = Path()
      ..moveTo(0, 0)
      ..lineTo(w * 0.62, 0)
      ..cubicTo(w * 0.40, h * 0.012, w * 0.12, h * 0.03, 0, h * 0.085)
      ..close();
    canvas.drawPath(
      topBack,
      Paint()..color = Brand.sky.withValues(alpha: 0.22),
    );
    final topFront = Path()
      ..moveTo(0, 0)
      ..lineTo(w * 0.34, 0)
      ..cubicTo(w * 0.20, h * 0.01, w * 0.07, h * 0.025, 0, h * 0.055)
      ..close();
    canvas.drawPath(
      topFront,
      Paint()..color = Brand.sky.withValues(alpha: 0.32),
    );

    // Bottom waves, back to front.
    final back = wave([
      [0, 0.835],
      [0.25, 0.80],
      [0.5, 0.77],
      [0.72, 0.785],
      [0.86, 0.795],
      [0.95, 0.775],
      [1, 0.76],
    ], bottom: 1);
    canvas.drawPath(back, Paint()..color = Brand.sky.withValues(alpha: 0.38));

    final mid = wave([
      [0, 0.885],
      [0.18, 0.84],
      [0.36, 0.865],
      [0.55, 0.875],
      [0.75, 0.885],
      [0.9, 0.83],
      [1, 0.805],
    ], bottom: 1);
    canvas.drawPath(
      mid,
      Paint()
        ..shader = LinearGradient(
          colors: [
            Brand.sky.withValues(alpha: 0.75),
            const Color(0xFF3E78CC).withValues(alpha: 0.9),
          ],
        ).createShader(Rect.fromLTWH(0, h * 0.8, w, h * 0.2)),
    );

    final front = wave([
      [0.42, 1],
      [0.5, 0.93],
      [0.62, 0.935],
      [0.74, 0.905],
      [0.86, 0.875],
      [0.94, 0.855],
      [1, 0.84],
    ], bottom: 1);
    canvas.drawPath(
      front,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Brand.royal, Color(0xFF123D86)],
        ).createShader(Rect.fromLTWH(w * 0.4, h * 0.82, w * 0.6, h * 0.18)),
    );
  }

  @override
  bool shouldRepaint(_WavePainter old) => false;
}
