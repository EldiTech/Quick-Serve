import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import '../theme/transitions.dart';
import 'brand_shapes.dart';
import 'micro_motion.dart';
import 'storefront_art.dart';

/// A shop counter with a service bell and a takeaway cup on it, in the
/// style of the "No stores yet" storefront ([StorefrontPainter]): a white
/// counter top over a paperDeep front with a royal stripe, a royal bell on a
/// white base, and a white cup with a royal sleeve and the chef's-hat mark.
///
/// [progress] runs once from 0 to 1: two curls of steam rise from the cup
/// and fade in (0.2–0.9) and two sparkles twinkle in (0.5–1). At 1
/// everything is at rest. The bell is drawn from fixed coordinates and never
/// reads [progress]: on the store's screen, a bell that moved could pass
/// for a new order.
///
/// Drawn on a [designSize] grid and scaled to the width it is given.
class CounterBellPainter extends CustomPainter {
  const CounterBellPainter({this.progress = 1});

  /// How far the one play has got; 1 is the resting picture.
  final double progress;

  static const designSize = Size(340, 240);

  /// The counter top's surface, where the bell and the cup stand.
  static const _top = 146.0;

  /// When each curl of steam starts; each takes 0.5.
  static const _steamStarts = [0.2, 0.4];

  static final List<Path> _steam = [
    Path()
      ..moveTo(228, 52)
      ..cubicTo(222, 42, 234, 34, 228, 22),
    Path()
      ..moveTo(244, 50)
      ..cubicTo(250, 42, 238, 36, 244, 26),
  ];

  static final Path _hat = chefHatPath(const Rect.fromLTWH(226, 102, 20, 20));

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
      const Offset(170, 118),
      104,
      _fill(Brand.skyLight.withValues(alpha: 0.7)),
    );
    _counter(canvas);
    _bell(canvas);
    _cup(canvas);
    _paintSteam(canvas);
    const sparkles = [
      (Offset(302, 48), 11.0, Brand.royal),
      (Offset(40, 76), 8.0, Brand.bun),
    ];
    for (var i = 0; i < sparkles.length; i++) {
      final (at, r, color) = sparkles[i];
      final from = 0.5 + 0.2 * i;
      paintSparkle(
        canvas,
        at,
        r,
        color,
        visible: BrandMotion.window(progress, from, from + 0.3),
      );
    }
    canvas.restore();
  }

  void _counter(Canvas canvas) {
    const front = Rect.fromLTRB(26, _top + 14, 314, 234);
    canvas.drawRect(front, _fill(Brand.paperDeep));
    canvas.drawRect(
      const Rect.fromLTRB(26, _top + 30, 314, _top + 44),
      _fill(Brand.royal),
    );
    canvas.drawRect(front, _line(3.5));
    final top = RRect.fromRectAndRadius(
      const Rect.fromLTRB(16, _top, 324, _top + 14),
      const Radius.circular(5),
    );
    canvas.drawRRect(top, _fill(Brand.paperLight));
    canvas.drawRRect(top, _line(3.5));
  }

  /// The service bell. Fixed: it reads nothing that changes.
  void _bell(Canvas canvas) {
    final base = RRect.fromRectAndRadius(
      const Rect.fromLTRB(70, _top - 12, 146, _top),
      const Radius.circular(4),
    );
    canvas.drawRRect(base, _fill(Brand.paperLight));
    canvas.drawRRect(base, _line(3.5));
    final dome = Path()
      ..moveTo(78, _top - 12)
      ..arcTo(
        const Rect.fromLTRB(78, _top - 52, 138, _top + 28),
        math.pi,
        math.pi,
        false,
      )
      ..close();
    canvas.drawPath(dome, _fill(Brand.royal));
    canvas.drawPath(
      Path()..addArc(
        const Rect.fromLTRB(87, _top - 44, 129, _top + 20),
        math.pi * 1.15,
        math.pi * 0.25,
      ),
      _line(4)..color = Brand.paperLight.withValues(alpha: 0.55),
    );
    canvas.drawPath(dome, _line(3.5));
    canvas.drawRect(
      const Rect.fromLTRB(105, _top - 60, 111, _top - 51),
      _fill(Brand.navy),
    );
    canvas.drawCircle(const Offset(108, _top - 62), 6, _fill(Brand.navy));
  }

  /// The takeaway cup: body, royal sleeve with the hat mark, then the lid.
  void _cup(Canvas canvas) {
    final body = Path()
      ..moveTo(210, 76)
      ..lineTo(262, 76)
      ..lineTo(255, _top)
      ..lineTo(217, _top)
      ..close();
    canvas.drawPath(body, _fill(Brand.paperLight));
    canvas.drawPath(body, _line(3.5));
    // The cup's sides narrow by 7 over its 70 height.
    double left(double y) => 210 + 7 * (y - 76) / 70;
    double right(double y) => 262 - 7 * (y - 76) / 70;
    final sleeve = Path()
      ..moveTo(left(98), 98)
      ..lineTo(right(98), 98)
      ..lineTo(right(126), 126)
      ..lineTo(left(126), 126)
      ..close();
    canvas.drawPath(sleeve, _fill(Brand.royal));
    canvas.drawPath(sleeve, _line(3));
    canvas.drawPath(_hat, _fill(Brand.paperLight));
    for (final lid in [
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(214, 58, 258, 67),
        const Radius.circular(4),
      ),
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(204, 66, 268, 78),
        const Radius.circular(4),
      ),
    ]) {
      canvas.drawRRect(lid, _fill(Brand.paperLight));
      canvas.drawRRect(lid, _line(3.5));
    }
  }

  /// Two curls of steam that rise into place over the lid as they fade in.
  void _paintSteam(Canvas canvas) {
    for (var i = 0; i < _steam.length; i++) {
      final s = Curves.easeOut.transform(
        BrandMotion.window(progress, _steamStarts[i], _steamStarts[i] + 0.5),
      );
      if (s <= 0) continue;
      canvas.drawPath(
        _steam[i].shift(Offset(0, (1 - s) * 10)),
        _line(3)..color = Brand.sky.withValues(alpha: s),
      );
    }
  }

  @override
  bool shouldRepaint(CounterBellPainter old) => old.progress != progress;
}

/// The counter drawing [width] wide, for the store's board when there are
/// no orders. It plays once when it first shows, then rests. Only a
/// picture: it takes no taps and screen readers skip it.
class CounterBellArt extends StatelessWidget {
  const CounterBellArt({super.key, this.width = 220});

  final double width;

  @override
  Widget build(BuildContext context) {
    const design = CounterBellPainter.designSize;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SizedBox(
          width: width,
          height: width * design.height / design.width,
          child: PlayOnce(
            duration: BrandMotion.scene,
            builder: (context, t) => RepaintBoundary(
              child: CustomPaint(painter: CounterBellPainter(progress: t)),
            ),
          ),
        ),
      ),
    );
  }
}
