import 'dart:math' as math;
import 'dart:ui' show PathMetric;

import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import '../theme/transitions.dart';
import 'brand_shapes.dart';
import 'micro_motion.dart';
import 'storefront_art.dart';

/// A little street of three shops, in the style of the "No stores yet"
/// storefront ([StorefrontPainter]). From left to right: a café with a sky
/// and white awning and a cup on its roof, the QuickServe shop (the tallest,
/// in the middle, a royal and white awning and a chef's hat on top) and a
/// burger stand with a bun awning and a bun on its roof. Also a ground line
/// with two bushes, two clouds and three logo sparkles.
///
/// [progress] runs once from 0 to 1: the awnings unroll from their rails one
/// after another (0–0.45), two curls of steam rise from the cup (0.3–0.8)
/// and the sparkles twinkle in (0.5–1). At 1 everything is at rest.
///
/// Drawn on a [designSize] grid and scaled to the width it is given.
class StreetScenePainter extends CustomPainter {
  const StreetScenePainter({this.progress = 1});

  /// How far the one play has got; 1 is the resting picture.
  final double progress;

  static const designSize = Size(640, 300);

  static const _ground = 288.0;

  // The three shop fronts.
  static const _cafe = Rect.fromLTRB(60, 170, 214, _ground);
  static const _shop = Rect.fromLTRB(236, 134, 404, _ground);
  static const _stand = Rect.fromLTRB(432, 178, 580, _ground);

  /// When each awning (café, shop, stand) starts to unroll; each takes
  /// [_unroll], so the last one is down at 0.45.
  static const _awningStarts = [0.0, 0.08, 0.16];
  static const _unroll = 0.29;

  /// When each curl of steam starts to rise; each takes 0.35.
  static const _steamStarts = [0.3, 0.45];

  static final List<Path> _clouds = [_cloud(24, 70, 104), _cloud(512, 52, 86)];

  static final Path _hat = chefHatPath(const Rect.fromLTWH(292, 54, 56, 51));

  static final List<PathMetric> _steam = [
    for (final curl in [
      Path()
        ..moveTo(131, 110)
        ..cubicTo(125, 101, 137, 93, 131, 84),
      Path()
        ..moveTo(143, 111)
        ..cubicTo(149, 104, 137, 97, 143, 90),
    ])
      curl.computeMetrics().first,
  ];

  static final List<_Bush> _bushes = [
    _Bush(const Offset(44, _ground), 0.5),
    _Bush(const Offset(598, _ground), 0.55),
  ];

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
    _glow(canvas);
    for (final cloud in _clouds) {
      canvas.drawPath(cloud, _fill(Brand.skyLight));
    }
    _paintCafe(canvas);
    _paintShop(canvas);
    _paintStand(canvas);
    for (final bush in _bushes) {
      bush.paint(canvas);
    }
    canvas.drawLine(
      const Offset(0, _ground),
      const Offset(640, _ground),
      _line(3),
    );
    const sparkles = [
      (Offset(214, 86), 10.0, Brand.royal),
      (Offset(432, 74), 8.0, Brand.sky),
      (Offset(606, 104), 6.0, Brand.royal),
    ];
    for (var i = 0; i < sparkles.length; i++) {
      final (at, r, color) = sparkles[i];
      final from = 0.5 + 0.1 * i;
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

  /// How far awning [i] has unrolled: 0 rolled up, 1 down (a little over 1
  /// while it bounces into place).
  double _drop(int i) => Curves.easeOutBack.transform(
    BrandMotion.window(progress, _awningStarts[i], _awningStarts[i] + _unroll),
  );

  void _paintCafe(Canvas canvas) {
    _front(canvas, _cafe);
    _glass(canvas, const Rect.fromLTWH(76, 206, 64, 52));
    _glass(canvas, const Rect.fromLTRB(160, 208, 198, _ground));
    canvas.drawLine(const Offset(167, 244), const Offset(167, 254), _line(3));
    _awning(canvas, _cafe, 146, 176, 5, Brand.sky, _drop(0));
    // The cup on the roof: handle, cup, saucer.
    canvas.drawArc(
      Rect.fromCenter(center: const Offset(151, 124), width: 13, height: 12),
      -math.pi / 2,
      math.pi,
      false,
      _line(3),
    );
    final cup = Path()
      ..moveTo(123, 116)
      ..lineTo(151, 116)
      ..lineTo(148, 132)
      ..quadraticBezierTo(147, 138, 141, 138)
      ..lineTo(133, 138)
      ..quadraticBezierTo(127, 138, 126, 132)
      ..close();
    canvas.drawPath(cup, _fill(Brand.paperLight));
    canvas.drawPath(cup, _line(3));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(117, 138, 40, 5),
        const Radius.circular(2.5),
      ),
      _fill(Brand.navy),
    );
    _paintSteam(canvas);
  }

  /// Two curls of steam that draw themselves upwards from the cup, rising a
  /// little as they go.
  void _paintSteam(Canvas canvas) {
    final steam = _line(3)..color = Brand.sky;
    for (var i = 0; i < _steam.length; i++) {
      final s = Curves.easeOut.transform(
        BrandMotion.window(progress, _steamStarts[i], _steamStarts[i] + 0.35),
      );
      if (s <= 0) continue;
      final curl = _steam[i];
      canvas.drawPath(
        curl.extractPath(0, curl.length * s).shift(Offset(0, (1 - s) * 8)),
        steam,
      );
    }
  }

  void _paintShop(Canvas canvas) {
    _front(canvas, _shop);
    _glass(canvas, const Rect.fromLTWH(254, 182, 74, 64), mullion: true);
    _glass(canvas, const Rect.fromLTRB(346, 188, 388, _ground));
    canvas.drawLine(const Offset(353, 232), const Offset(353, 244), _line(3));
    _awning(canvas, _shop, 108, 146, 6, Brand.royal, _drop(1));
    canvas.drawPath(_hat, _fill(Brand.paperLight));
    canvas.drawPath(_hat, _line(3));
    canvas.drawLine(const Offset(306, 91), const Offset(334, 91), _line(3));
  }

  void _paintStand(Canvas canvas) {
    _front(canvas, _stand);
    // The serving hatch over the counter, and planks under it.
    const hatch = Rect.fromLTRB(448, 206, 564, 238);
    canvas.drawRect(hatch, _fill(Brand.skyLight));
    canvas.drawRect(hatch, _line(3.5));
    canvas.drawRect(const Rect.fromLTRB(440, 238, 572, 246), _fill(Brand.navy));
    for (final x in [474.0, 506.0, 538.0]) {
      canvas.drawLine(Offset(x, 256), Offset(x, 278), _line(3));
    }
    _awning(canvas, _stand, 154, 184, 5, Brand.bun, _drop(2));
    // The bun on the roof: bottom bun, patty, a domed top with three seeds.
    final bottom = RRect.fromRectAndRadius(
      const Rect.fromLTWH(486, 142, 40, 9),
      const Radius.circular(4.5),
    );
    canvas.drawRRect(bottom, _fill(Brand.bun));
    canvas.drawRRect(bottom, _line(3));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(483, 135, 46, 7),
        const Radius.circular(3.5),
      ),
      _fill(Brand.navy),
    );
    final top = Path()
      ..moveTo(486, 134)
      ..arcTo(const Rect.fromLTWH(486, 115, 40, 38), math.pi, math.pi, false)
      ..close();
    canvas.drawPath(top, _fill(Brand.bun));
    canvas.drawPath(top, _line(3));
    for (final seed in const [
      Offset(498, 125),
      Offset(506, 121),
      Offset(514, 125),
    ]) {
      canvas.drawOval(
        Rect.fromCenter(center: seed, width: 4.5, height: 2.6),
        _fill(Brand.paperLight),
      );
    }
  }

  /// A white shop front with a navy outline.
  void _front(Canvas canvas, Rect body) {
    canvas.drawRect(body, _fill(Brand.paperLight));
    canvas.drawRect(body, _line(3.5));
  }

  /// A pane of glass with a glint, like the storefront's.
  void _glass(Canvas canvas, Rect r, {bool mullion = false}) {
    canvas.drawRect(r, _fill(Brand.skyLight));
    canvas.save();
    canvas.clipRect(r);
    canvas.drawPath(
      Path()
        ..moveTo(r.left + r.width * 0.30, r.bottom)
        ..lineTo(r.left + r.width * 0.55, r.bottom)
        ..lineTo(r.left + r.width * 0.95, r.top)
        ..lineTo(r.left + r.width * 0.70, r.top)
        ..close(),
      _fill(Brand.paperLight.withValues(alpha: 0.65)),
    );
    canvas.restore();
    if (mullion) {
      canvas.drawLine(
        Offset(r.center.dx, r.top),
        Offset(r.center.dx, r.bottom),
        _line(3.5),
      );
    }
    canvas.drawRect(r, _line(3.5));
  }

  /// A striped awning over [body] hung from a navy rail at [top], wider at
  /// its scalloped hem ([bottom]) than at the rail. [drop] is how far it has
  /// unrolled from the rail.
  void _awning(
    Canvas canvas,
    Rect body,
    double top,
    double bottom,
    int stripes,
    Color stripe,
    double drop,
  ) {
    final topL = body.left + 6, topR = body.right - 6;
    final hemL = body.left - 14, hemR = body.right + 14;
    if (drop > 0.01) {
      final hem = top + (bottom - top) * drop;
      final depth = (bottom - top) * 0.45 * drop;
      final topW = (topR - topL) / stripes, hemW = (hemR - hemL) / stripes;
      for (var i = 0; i < stripes; i++) {
        final bl = hemL + hemW * i, br = bl + hemW;
        final path = Path()
          ..moveTo(topL + topW * i, top)
          ..lineTo(topL + topW * (i + 1), top)
          ..lineTo(br, hem)
          ..arcTo(
            Rect.fromLTRB(bl, hem - depth, br, hem + depth),
            0,
            math.pi,
            false,
          )
          ..close();
        canvas.drawPath(path, _fill(i.isEven ? stripe : Brand.paperLight));
        canvas.drawPath(path, _line(3.5));
      }
    }
    canvas.drawRect(
      Rect.fromLTRB(topL, top - 3, topR, top + 6),
      _fill(Brand.navy),
    );
  }

  /// The soft round of light behind the middle shop.
  void _glow(Canvas canvas) {
    canvas.save();
    canvas.clipRect(const Rect.fromLTWH(0, 0, 640, _ground));
    canvas.drawCircle(
      const Offset(320, 200),
      128,
      _fill(Brand.skyLight.withValues(alpha: 0.7)),
    );
    canvas.restore();
  }

  /// A flat-bottomed cloud [w] wide, its base at [y].
  static Path _cloud(double x, double y, double w) {
    final h = w * 0.42;
    var cloud = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y - h * 0.5, w, h * 0.5),
          Radius.circular(h * 0.25),
        ),
      );
    for (final (cx, cy, r) in [(0.35, 0.55, 0.45), (0.66, 0.42, 0.34)]) {
      cloud = Path.combine(
        PathOperation.union,
        cloud,
        Path()..addOval(
          Rect.fromCircle(
            center: Offset(x + w * cx, y - h * cy),
            radius: h * r,
          ),
        ),
      );
    }
    return cloud;
  }

  @override
  bool shouldRepaint(StreetScenePainter old) => old.progress != progress;
}

/// A bush of five leaf blades fanning up from [base], [k] times the
/// storefront's size, with a stem up the middle blade.
class _Bush {
  _Bush(this.base, this.k);

  final Offset base;
  final double k;

  static const _deg = math.pi / 180;

  late final List<Path> _blades = [
    _blade(-165 * _deg, 85, 24),
    _blade(-125 * _deg, 105, 26),
    _blade(-80 * _deg, 115, 22),
    _blade(-45 * _deg, 90, 24),
    _blade(-15 * _deg, 65, 20),
  ];

  late final Offset _stemTip =
      base + Offset(math.cos(-80 * _deg), math.sin(-80 * _deg)) * (115 * k);

  Path _blade(double angle, double length, double width) {
    final dir = Offset(math.cos(angle), math.sin(angle));
    final side = Offset(-dir.dy, dir.dx);
    final tip = base + dir * (length * k);
    final mid = base + dir * (length * k * 0.55);
    return Path()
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
      ..close();
  }

  void paint(Canvas canvas) {
    final leaf = Paint()..color = Brand.sky.withValues(alpha: 0.8);
    for (final blade in _blades) {
      canvas.drawPath(blade, leaf);
    }
    canvas.drawLine(base, _stemTip, StreetScenePainter._line(3));
  }
}

/// The street at the bottom of Home. It plays once when Home first shows,
/// then rests; coming back to Home shows it resting. At most [maxWidth]
/// wide, in the middle of the width it is given, at the drawing's
/// proportions. Only a picture: it takes no taps and screen readers skip it.
class HomeStreetScene extends StatelessWidget {
  const HomeStreetScene({super.key});

  /// The widest it gets, so on a tablet it stays a picture, not a banner.
  static const maxWidth = 560.0;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ExcludeSemantics(
        child: CustomSingleChildLayout(
          delegate: const _StreetLayout(),
          child: PlayOnce(
            duration: BrandMotion.scene,
            builder: (context, t) => RepaintBoundary(
              child: CustomPaint(painter: StreetScenePainter(progress: t)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sizes [HomeStreetScene]: the width it may have, up to
/// [HomeStreetScene.maxWidth], at 640 : 300. Unlike a [LayoutBuilder], it can
/// also answer how tall it would be at a width, which
/// [SliverFillRemaining] asks.
class _StreetLayout extends SingleChildLayoutDelegate {
  const _StreetLayout();

  static Size _drawing(BoxConstraints constraints) {
    final width = math.min(constraints.maxWidth, HomeStreetScene.maxWidth);
    const design = StreetScenePainter.designSize;
    return Size(width, width * design.height / design.width);
  }

  @override
  Size getSize(BoxConstraints constraints) => _drawing(constraints);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tight(_drawing(constraints));

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    (size.width - childSize.width) / 2,
    (size.height - childSize.height) / 2,
  );

  @override
  bool shouldRelayout(_StreetLayout old) => false;
}
