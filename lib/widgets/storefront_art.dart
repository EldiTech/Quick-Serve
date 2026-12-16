import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';

/// A chef's hat in a 100 x 100 box, as one closed outline: three puffs over a
/// straight band. Shared by the storefront's roof hat and the watermark.
Path chefHatPath(Rect box) {
  final puffs = [
    Path()..addOval(Rect.fromCircle(center: const Offset(24, 38), radius: 24)),
    Path()..addOval(Rect.fromCircle(center: const Offset(50, 26), radius: 26)),
    Path()..addOval(Rect.fromCircle(center: const Offset(76, 38), radius: 24)),
    Path()..addRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(24, 42, 76, 100),
        const Radius.circular(4),
      ),
    ),
  ];
  var hat = puffs.first;
  for (final p in puffs.skip(1)) {
    hat = Path.combine(PathOperation.union, hat, p);
  }
  return hat.transform(_unitTo(box));
}

/// A table fork in a 60 x 200 box: three tines, a rounded shoulder, a handle.
Path forkPath(Rect box) {
  final parts = [
    for (final x in [3.0, 25.5, 48.0])
      Path()..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 0, 9, 90),
          const Radius.circular(4.5),
        ),
      ),
    Path()..addRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(3, 52, 54, 46),
        const Radius.circular(23),
      ),
    ),
    Path()..addRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(23, 88, 14, 112),
        const Radius.circular(7),
      ),
    ),
  ];
  var fork = parts.first;
  for (final p in parts.skip(1)) {
    fork = Path.combine(PathOperation.union, fork, p);
  }
  return fork.transform(_unitTo(box, unitW: 60, unitH: 200));
}

Float64List _unitTo(Rect box, {double unitW = 100, double unitH = 100}) {
  final sx = box.width / unitW, sy = box.height / unitH;
  return (Matrix4.identity()
        ..translateByDouble(box.left, box.top, 0, 1)
        ..scaleByDouble(sx, sy, 1, 1))
      .storage;
}

/// Paints [path] built for the painter's box, in a single [color] (a faint
/// watermark when [stroke] is 0 it is filled, otherwise outlined).
class ShapeWatermarkPainter extends CustomPainter {
  const ShapeWatermarkPainter({
    required this.build,
    required this.color,
    this.stroke = 0,
  });

  final Path Function(Rect box) build;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final path = build(Offset.zero & size);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = stroke > 0 ? PaintingStyle.stroke : PaintingStyle.fill
        ..strokeWidth = stroke
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(ShapeWatermarkPainter old) =>
      old.color != color || old.stroke != stroke;
}

/// The shop-front drawing on the empty Stores screen: a striped awning with a
/// chef's hat on top, a window, a door, a bench, bushes and a hanging sign,
/// in navy outlines with royal and sky fills, like the logo.
///
/// Drawn on a [designSize] grid and scaled to whatever box it is given.
///
/// With [simple] it is the smaller Home-page version: no hat on the roof, no
/// bench or sign, big bushes either side and a few spark ticks, on a shorter
/// grid ([simpleSize]).
class StorefrontPainter extends CustomPainter {
  const StorefrontPainter({this.simple = false});

  final bool simple;

  static const designSize = Size(610, 455);
  static const simpleSize = Size(610, 355);

  static const _stripe = Color(0xFF2F63B8);
  static const _ground = 445.0;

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
    if (simple) {
      canvas.scale(size.width / simpleSize.width);
      canvas.translate(0, -100);
      _paintSimple(canvas);
    } else {
      canvas.scale(size.width / designSize.width);
      _paintFull(canvas);
    }
    canvas.restore();
  }

  void _paintFull(Canvas canvas) {
    _glow(canvas, const Offset(290, 255), 190);
    _cloud(canvas, 10, 75, 135);
    _cloud(canvas, 505, 150, 100);
    _building(canvas);
    _window(canvas);
    _door(canvas);
    _bench(canvas);
    _bush(canvas, const Offset(72, _ground), 1);
    _bush(canvas, const Offset(496, _ground), 0.55);
    _awning(canvas);
    _hat(canvas);
    _sign(canvas);
    canvas.drawLine(
      const Offset(0, _ground),
      const Offset(580, _ground),
      _line(3),
    );
  }

  void _paintSimple(Canvas canvas) {
    _glow(canvas, const Offset(290, 285), 165);
    _cloud(canvas, 25, 190, 125);
    // Pale bushes behind the shop, then the shop, then darker mounds in front.
    _blob(canvas, const Offset(92, 392), 58, Brand.sky.withValues(alpha: 0.45));
    _blob(canvas, const Offset(488, 388), 62, Brand.sky.withValues(alpha: 0.5));
    _building(canvas);
    _window(canvas);
    _door(canvas);
    _awning(canvas);
    _blob(canvas, const Offset(112, 424), 30, _stripe.withValues(alpha: 0.9));
    _blob(canvas, const Offset(492, 420), 34, _stripe.withValues(alpha: 0.9));
    _bush(canvas, const Offset(60, _ground), 1.25);
    _bush(canvas, const Offset(520, _ground), 1.1);
    final spark = _line(3);
    canvas.drawLine(const Offset(500, 128), const Offset(506, 106), spark);
    canvas.drawLine(const Offset(512, 142), const Offset(534, 126), spark);
    canvas.drawLine(const Offset(516, 162), const Offset(550, 158), spark);
    // Gently curved ground.
    canvas.drawPath(
      Path()
        ..moveTo(0, _ground + 4)
        ..quadraticBezierTo(305, _ground - 14, 610, _ground + 4),
      _line(3),
    );
  }

  /// A rounded bush shape: three overlapping circles around [c].
  void _blob(Canvas canvas, Offset c, double r, Color color) {
    final blob = Path()
      ..addOval(
        Rect.fromCircle(
          center: c + Offset(-r * 0.55, r * 0.15),
          radius: r * 0.8,
        ),
      )
      ..addOval(
        Rect.fromCircle(center: c + Offset(r * 0.1, -r * 0.2), radius: r),
      )
      ..addOval(
        Rect.fromCircle(center: c + Offset(r * 0.8, r * 0.2), radius: r * 0.75),
      );
    canvas.save();
    canvas.clipRect(const Rect.fromLTWH(0, 0, 610, _ground));
    canvas.drawPath(blob, _fill(color));
    canvas.restore();
  }

  void _glow(Canvas canvas, Offset center, double radius) {
    canvas.save();
    canvas.clipRect(const Rect.fromLTWH(0, 0, 610, _ground));
    canvas.drawCircle(
      center,
      radius,
      _fill(Brand.skyLight.withValues(alpha: 0.7)),
    );
    canvas.restore();
  }

  void _cloud(Canvas canvas, double x, double y, double w) {
    final h = w * 0.42;
    var cloud = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y - h * 0.5, w, h * 0.5),
          Radius.circular(h * 0.25),
        ),
      );
    cloud = Path.combine(
      PathOperation.union,
      cloud,
      Path()..addOval(
        Rect.fromCircle(
          center: Offset(x + w * 0.35, y - h * 0.55),
          radius: h * 0.45,
        ),
      ),
    );
    cloud = Path.combine(
      PathOperation.union,
      cloud,
      Path()..addOval(
        Rect.fromCircle(
          center: Offset(x + w * 0.66, y - h * 0.42),
          radius: h * 0.34,
        ),
      ),
    );
    canvas.drawPath(cloud, _fill(Brand.skyLight));
  }

  void _building(Canvas canvas) {
    const body = Rect.fromLTRB(120, 235, 460, _ground);
    canvas.drawRect(body, _fill(Brand.paperLight));
    canvas.drawRect(body, _line(4));
  }

  void _glass(Canvas canvas, Rect r) {
    canvas.drawRect(r, _fill(Brand.skyLight));
    canvas.save();
    canvas.clipRect(r);
    final glare = _fill(Brand.paperLight.withValues(alpha: 0.65));
    canvas.drawPath(
      Path()
        ..moveTo(r.left + r.width * 0.30, r.bottom)
        ..lineTo(r.left + r.width * 0.55, r.bottom)
        ..lineTo(r.left + r.width * 0.95, r.top)
        ..lineTo(r.left + r.width * 0.70, r.top)
        ..close(),
      glare,
    );
    canvas.drawPath(
      Path()
        ..moveTo(r.left + r.width * 0.60, r.bottom)
        ..lineTo(r.left + r.width * 0.68, r.bottom)
        ..lineTo(r.left + r.width * 1.08, r.top)
        ..lineTo(r.left + r.width * 1.00, r.top)
        ..close(),
      glare,
    );
    canvas.restore();
    canvas.drawRect(r, _line(4));
  }

  void _window(Canvas canvas) {
    const r = Rect.fromLTWH(161, 305, 146, 105);
    _glass(canvas, r);
    if (simple) {
      canvas.drawLine(
        Offset(r.center.dx, r.top),
        Offset(r.center.dx, r.bottom),
        _line(4),
      );
    }
  }

  void _door(Canvas canvas) {
    _glass(canvas, const Rect.fromLTWH(341, 305, 82, _ground - 305));
    canvas.drawLine(const Offset(357, 372), const Offset(357, 386), _line(3));
  }

  void _bench(Canvas canvas) {
    const top = Rect.fromLTWH(110, 408, 207, 14);
    const base = Rect.fromLTWH(118, 422, 191, 23);
    canvas.drawRect(base, _fill(_stripe));
    canvas.drawRect(base, _line(4));
    canvas.drawRect(top, _fill(Brand.navy));
  }

  void _bush(Canvas canvas, Offset base, double k) {
    final leaf = _fill(Brand.sky.withValues(alpha: 0.8));
    void blade(double angle, double length, double width, {bool stem = false}) {
      final dir = Offset(math.cos(angle), math.sin(angle));
      final side = Offset(-dir.dy, dir.dx);
      final tip = base + dir * (length * k);
      final mid = base + dir * (length * k * 0.55);
      canvas.drawPath(
        Path()
          ..moveTo(base.dx, base.dy)
          ..quadraticBezierTo(
            mid.dx + side.dx * width * k,
            mid.dy + side.dy * width * k,
            tip.dx,
            tip.dy,
          )
          ..quadraticBezierTo(
            mid.dx - side.dx * width * k,
            mid.dy - side.dy * width * k,
            base.dx,
            base.dy,
          )
          ..close(),
        leaf,
      );
      if (stem) canvas.drawLine(base, tip, _line(3));
    }

    const deg = math.pi / 180;
    blade(-165 * deg, 85, 24);
    blade(-125 * deg, 105, 26);
    blade(-80 * deg, 115, 22, stem: true);
    blade(-45 * deg, 90, 24);
    blade(-15 * deg, 65, 20);
  }

  void _awning(Canvas canvas) {
    const topY = 165.0, bottomY = 245.0, depth = 36.0;
    const topL = 132.0, topW = 316.0, botL = 92.0, botW = 395.0;
    const n = 7;
    for (var i = 0; i < n; i++) {
      final tl = topL + topW / n * i, tr = topL + topW / n * (i + 1);
      final bl = botL + botW / n * i, br = botL + botW / n * (i + 1);
      final stripe = Path()
        ..moveTo(tl, topY)
        ..lineTo(tr, topY)
        ..lineTo(br, bottomY)
        ..arcTo(
          Rect.fromLTRB(bl, bottomY - depth, br, bottomY + depth),
          0,
          math.pi,
          false,
        )
        ..close();
      canvas.drawPath(stripe, _fill(i.isEven ? _stripe : Brand.paperLight));
      canvas.drawPath(stripe, _line(4));
    }
    canvas.drawRect(
      const Rect.fromLTWH(topL, topY - 3, topW, 11),
      _fill(Brand.navy),
    );
  }

  void _hat(Canvas canvas) {
    const box = Rect.fromLTWH(225, 73, 135, 100);
    final hat = chefHatPath(box);
    canvas.drawPath(hat, _fill(Brand.paperLight));
    canvas.drawPath(hat, _line(4));
    // Band line and two soft folds.
    final y = box.top + box.height * 0.72;
    canvas.drawLine(
      Offset(box.left + box.width * 0.24, y),
      Offset(box.left + box.width * 0.76, y),
      _line(3),
    );
    canvas.drawPath(
      Path()
        ..moveTo(box.left + box.width * 0.42, box.top + 8)
        ..quadraticBezierTo(
          box.left + box.width * 0.36,
          box.top + 24,
          box.left + box.width * 0.42,
          box.top + 42,
        ),
      _line(3),
    );
    canvas.drawPath(
      Path()
        ..moveTo(box.left + box.width * 0.60, box.top + 10)
        ..quadraticBezierTo(
          box.left + box.width * 0.66,
          box.top + 26,
          box.left + box.width * 0.60,
          box.top + 44,
        ),
      _line(3),
    );
  }

  void _sign(Canvas canvas) {
    // Arm from the wall, a handle, the hanging sign and its sparks.
    canvas.drawLine(const Offset(460, 280), const Offset(552, 316), _line(5));
    canvas.drawArc(
      const Rect.fromLTWH(503, 310, 32, 36),
      math.pi,
      math.pi,
      false,
      _line(3),
    );
    final sign = RRect.fromRectAndRadius(
      const Rect.fromLTWH(482, 332, 66, 45),
      const Radius.circular(6),
    );
    canvas.drawRRect(sign, _fill(_stripe));
    canvas.drawRRect(sign, _line(4));
    final spark = _line(3);
    canvas.drawLine(const Offset(560, 270), const Offset(582, 250), spark);
    canvas.drawLine(const Offset(568, 288), const Offset(607, 280), spark);
    canvas.drawLine(const Offset(570, 315), const Offset(608, 320), spark);
  }

  @override
  bool shouldRepaint(StorefrontPainter old) => false;
}

/// The small storefront ([StorefrontPainter] with `simple`) [width] wide,
/// for a menu with nothing on it yet. Still: it never moves. Only a
/// picture: it takes no taps and screen readers skip it.
class SimpleStorefrontArt extends StatelessWidget {
  const SimpleStorefrontArt({super.key, this.width = 200});

  final double width;

  @override
  Widget build(BuildContext context) {
    const design = StorefrontPainter.simpleSize;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SizedBox(
          width: width,
          height: width * design.height / design.width,
          child: const CustomPaint(painter: StorefrontPainter(simple: true)),
        ),
      ),
    );
  }
}
