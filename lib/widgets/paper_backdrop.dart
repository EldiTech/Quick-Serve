import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import 'brand_shapes.dart';

/// Quiet, full-bleed paper background for content screens: near-white with
/// a soft white glow at the top and a faint sky-blue cast in the corners,
/// so the logo and the "Q" mark (both transparent) sit on it
/// without a visible edge. Nothing dark or saturated sits behind content.
class PaperBackdrop extends StatelessWidget {
  const PaperBackdrop({super.key});

  @override
  Widget build(BuildContext context) =>
      const SizedBox.expand(child: CustomPaint(painter: _PaperPainter()));
}

class _PaperPainter extends CustomPainter {
  const _PaperPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(r, Paint()..color = Brand.paper);

    // Each glow is clear beyond its radius, so only the square around its
    // circle is filled: the same picture for far fewer pixels, which keeps
    // the page cheap to fade in on slower phones.
    void glow(Alignment center, double radius, Color color) {
      final reach = Rect.fromCircle(
        center: center.withinRect(r),
        radius: radius * size.shortestSide,
      ).intersect(r);
      if (reach.isEmpty) return;
      canvas.drawRect(
        reach,
        Paint()
          ..shader = RadialGradient(
            center: center,
            radius: radius,
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(r),
      );
    }

    glow(const Alignment(0, -1.1), 1.2, Brand.paperLight);
    glow(const Alignment(-1.2, -1.1), 0.9, Brand.sky.withValues(alpha: 0.14));
    glow(const Alignment(1.2, 1.1), 1.1, Brand.sky.withValues(alpha: 0.20));

    // A few faint sparkles, kept to the edges.
    final w = size.width, h = size.height;
    paintSparkle(
      canvas,
      Offset(w - 18, h * 0.34),
      8,
      Brand.royal.withValues(alpha: 0.22),
    );
    paintSparkle(
      canvas,
      Offset(18, h * 0.58),
      6,
      Brand.sky.withValues(alpha: 0.45),
    );
    paintSparkle(
      canvas,
      Offset(w * 0.86, h - 28),
      10,
      Brand.royal.withValues(alpha: 0.18),
    );
  }

  @override
  bool shouldRepaint(_PaperPainter old) => false;
}
