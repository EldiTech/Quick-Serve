import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import '../theme/transitions.dart';
import 'brand_shapes.dart';
import 'micro_motion.dart';
import 'storefront_art.dart';

/// A white paper bag with a royal fold band, a bun seal and the chef's-hat
/// mark, and a receipt standing up out of it, in the style of the "No
/// stores yet" storefront ([StorefrontPainter]).
///
/// [progress] runs once from 0 to 1: the receipt rises out of the bag
/// (0–0.6, with a little bounce) and two sparkles twinkle in (0.4–1). At 1
/// everything is at rest.
///
/// Drawn on a [designSize] grid and scaled to the width it is given.
class BagReceiptPainter extends CustomPainter {
  const BagReceiptPainter({this.progress = 1});

  /// How far the one play has got; 1 is the resting picture.
  final double progress;

  static const designSize = Size(320, 260);

  /// The receipt's top edge: hidden in the bag, then standing out of it.
  static const _receiptLow = 112.0;
  static const _receiptHigh = 34.0;

  /// The bag's front, with its fold band along the top.
  static const _front = Rect.fromLTRB(86, 104, 234, 248);
  static const _band = Rect.fromLTRB(86, 104, 234, 126);

  static final Path _hat = chefHatPath(const Rect.fromLTWH(136, 158, 48, 46));

  static Paint _line(double w) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round
    ..color = Brand.navy;

  static Paint _fill(Color c) => Paint()..color = c;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / designSize.width);
    canvas.drawCircle(
      const Offset(160, 140),
      112,
      _fill(Brand.skyLight.withValues(alpha: 0.7)),
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(160, 250), width: 176, height: 12),
      _fill(Brand.paperDeep),
    );
    // The back of the bag's mouth, then the receipt, then the front over it.
    const back = Rect.fromLTRB(92, 96, 228, 112);
    canvas.drawRect(back, _fill(Brand.paperDeep));
    canvas.drawRect(back, _line(3.5));
    _receipt(canvas);
    _bag(canvas);
    const sparkles = [
      (Offset(250, 58), 12.0, Brand.royal),
      (Offset(74, 84), 9.0, Brand.sky),
    ];
    for (var i = 0; i < sparkles.length; i++) {
      final (at, r, color) = sparkles[i];
      final from = 0.4 + 0.2 * i;
      paintSparkle(
        canvas,
        at,
        r,
        color,
        visible: BrandMotion.window(progress, from, from + 0.4),
      );
    }
    canvas.restore();
  }

  /// The receipt: a zig-zag top, three faint lines, its foot in the bag.
  void _receipt(Canvas canvas) {
    final rise = Curves.easeOutBack.transform(
      BrandMotion.window(progress, 0, 0.6),
    );
    final top = _receiptLow + (_receiptHigh - _receiptLow) * rise;
    const left = 126.0, right = 194.0, teeth = 6, depth = 6.0;
    const tooth = (right - left) / teeth;
    final paper = Path()..moveTo(left, top + depth);
    for (var i = 0; i < teeth; i++) {
      paper
        ..lineTo(left + tooth * (i + 0.5), top)
        ..lineTo(left + tooth * (i + 1), top + depth);
    }
    paper
      ..lineTo(right, 200)
      ..lineTo(left, 200)
      ..close();
    canvas.drawPath(paper, _fill(Brand.paperLight));
    canvas.drawPath(paper, _line(3.5));
    final bone = _fill(Brand.mist);
    for (final (dy, w) in const [(22.0, 44.0), (36.0, 36.0), (50.0, 28.0)]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left + 12, top + dy, w, 6),
          const Radius.circular(3),
        ),
        bone,
      );
    }
  }

  /// The bag's front: creases, the fold band, a seal and the hat mark.
  void _bag(Canvas canvas) {
    final front = RRect.fromRectAndCorners(
      _front,
      bottomLeft: const Radius.circular(8),
      bottomRight: const Radius.circular(8),
    );
    canvas.drawRRect(front, _fill(Brand.paperLight));
    final crease = _line(3)..color = Brand.mist;
    canvas.drawLine(const Offset(100, 134), const Offset(100, 240), crease);
    canvas.drawLine(const Offset(220, 134), const Offset(220, 240), crease);
    canvas.drawRect(_band, _fill(Brand.royal));
    canvas.drawRect(_band, _line(3.5));
    canvas.drawRRect(front, _line(3.5));
    canvas.drawCircle(const Offset(160, 126), 8, _fill(Brand.bun));
    canvas.drawCircle(const Offset(160, 126), 8, _line(3));
    canvas.drawPath(_hat, _fill(Brand.skyLight));
    canvas.drawPath(_hat, _line(3));
    canvas.drawLine(const Offset(148, 191), const Offset(172, 191), _line(3));
  }

  @override
  bool shouldRepaint(BagReceiptPainter old) => old.progress != progress;
}

/// The bag-and-receipt drawing [width] wide, for the Orders tab when it has
/// nothing to list. It plays once when it first shows, then rests. Only a
/// picture: it takes no taps and screen readers skip it.
class BagReceiptArt extends StatelessWidget {
  const BagReceiptArt({super.key, this.width = 200});

  final double width;

  @override
  Widget build(BuildContext context) {
    const design = BagReceiptPainter.designSize;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SizedBox(
          width: width,
          height: width * design.height / design.width,
          child: PlayOnce(
            duration: BrandMotion.scene,
            builder: (context, t) => RepaintBoundary(
              child: CustomPaint(painter: BagReceiptPainter(progress: t)),
            ),
          ),
        ),
      ),
    );
  }
}
