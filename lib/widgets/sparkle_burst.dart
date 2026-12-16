import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import 'brand_shapes.dart';

/// Six logo sparkles (royal, sky and bun in turn) that fly out 28 px from the
/// middle of [child] while they fade, over 900 ms, as [child] swells a little
/// and settles (1 → 1.04 → 1 over the first 400 ms). It plays once when
/// [active] is on at the first build or turns on, and doesn't repeat while
/// [active] stays on. The sparkles are painted in front of [child]. Nothing
/// with reduce motion.
class SparkleBurst extends StatefulWidget {
  const SparkleBurst({super.key, required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<SparkleBurst> createState() => SparkleBurstState();
}

class SparkleBurstState extends State<SparkleBurst>
    with SingleTickerProviderStateMixin {
  static const _length = Duration(milliseconds: 900);

  late final AnimationController _burst = AnimationController(
    vsync: this,
    duration: _length,
  );
  late final Animation<double> _swell = _burst.drive(
    TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(
          begin: 1.0,
          end: 1.04,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 40,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: 1.04,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeIn)),
        weight: 60,
      ),
    ]).chain(CurveTween(curve: const Interval(0, 400 / 900))),
  );
  bool _started = false;
  bool _still = false;

  /// Whether the burst is playing now.
  bool get playing => _burst.isAnimating;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) {
      _burst.reset();
    } else if (!_started && widget.active) {
      _burst.forward();
    }
    _started = true;
  }

  @override
  void didUpdateWidget(SparkleBurst oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active && !_still) _burst.forward(from: 0);
  }

  @override
  void dispose() {
    _burst.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: _still ? null : _BurstPainter(_burst),
    child: ScaleTransition(scale: _swell, child: widget.child),
  );
}

class _BurstPainter extends CustomPainter {
  _BurstPainter(this.burst) : super(repaint: burst);

  final Animation<double> burst;

  static const _colors = [Brand.royal, Brand.sky, Brand.bun];

  @override
  void paint(Canvas canvas, Size size) {
    if (!burst.isAnimating) return;
    final t = burst.value;
    final centre = size.center(Offset.zero);
    final out = 8 + 20 * Curves.easeOutCubic.transform(t);
    final fade = 1 - Curves.easeIn.transform(t);
    for (var i = 0; i < 6; i++) {
      // From the top, round in sixths.
      final angle = -math.pi / 2 + i * math.pi / 3;
      final at = centre + Offset(math.cos(angle), math.sin(angle)) * out;
      canvas.drawPath(
        sparklePath(at, 5 * (1 - 0.3 * t)),
        Paint()..color = _colors[i % 3].withValues(alpha: fade),
      );
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.burst != burst;
}
