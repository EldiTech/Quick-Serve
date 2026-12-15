import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import '../theme/transitions.dart';
import 'brand_shapes.dart';

/// The brand's loader: the "Q" mark on a round paper plate. The Q leans
/// forward and back as if dashing off, a dashed royal rim turns slowly and
/// three sparkles twinkle around it. [size] scales all of it (188 is the
/// full-screen size).
///
/// It shows nothing for [delay], so a quick answer never flashes it. It loops
/// for at most [BrandMotion.loadingCap] (ending on a whole loop) and then
/// rests in its still pose; with reduce motion it shows the still pose.
/// Screen readers hear nothing from it.
class PlateLoader extends StatefulWidget {
  const PlateLoader({super.key, this.size = 188, this.delay = Duration.zero});

  final double size;
  final Duration delay;

  @override
  State<PlateLoader> createState() => PlateLoaderState();
}

class PlateLoaderState extends State<PlateLoader>
    with SingleTickerProviderStateMixin {
  /// One dash of the Q, forward and back; the rim turns once every four.
  static const _loop = Duration(milliseconds: 2400);

  /// As many whole loops as fit in the loading cap, so it comes to rest in
  /// the same pose it starts from.
  static final _turning =
      _loop * (BrandMotion.loadingCap.inMicroseconds ~/ _loop.inMicroseconds);

  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: widget.delay + _turning,
  );

  /// Where the clock is when the delay is over.
  late final double _shownAt =
      widget.delay.inMicroseconds / _clock.duration!.inMicroseconds;

  bool _still = false;
  bool _ready = false;

  /// Whether the plate is showing: false during [PlateLoader.delay].
  bool get showing => _clock.value >= _shownAt;

  /// How far into its motion it is, in loops (0 is the still pose).
  double get _loops {
    if (_still || _clock.isCompleted || !showing) return 0;
    final moving = _clock.duration! * _clock.value - widget.delay;
    return moving.inMicroseconds / _loop.inMicroseconds;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (_ready && still == _still) return;
    _ready = true;
    _still = still;
    if (!still) {
      _clock.forward();
    } else if (_clock.value < _shownAt) {
      final left = widget.delay * (1 - _clock.value / _shownAt);
      _clock.animateTo(_shownAt, duration: left);
    } else {
      _clock.stop();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final k = size / 188;
    return RepaintBoundary(
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: size,
          child: AnimatedBuilder(
            animation: _clock,
            builder: (context, _) {
              if (!showing) return const SizedBox.shrink();
              final loops = _loops;
              final a = 2 * math.pi * (loops % 1);
              final dash = math.sin(a);
              return CustomPaint(
                painter: _PlatePainter(loops: loops),
                child: Center(
                  child: Transform.translate(
                    offset: Offset(dash * 6 * k, math.cos(2 * a) * 2 * k),
                    child: Transform.rotate(
                      angle: -0.04 * dash,
                      child: Image.asset(Brand.markAsset, width: 116 * k),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The plate, its rim and sparkles, [loops] into the motion. Every measure
/// is today's 188 px plate scaled to the size it is given.
class _PlatePainter extends CustomPainter {
  _PlatePainter({required this.loops});

  final double loops;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final k = size.shortestSide / 188;
    final loop = loops % 1;

    canvas.drawCircle(
      c.translate(0, 6 * k),
      r - 4 * k,
      Paint()..color = Brand.navyDark.withValues(alpha: 0.10),
    );
    canvas.drawCircle(c, r - 4 * k, Paint()..color = Brand.paperLight);
    canvas.drawCircle(
      c,
      r - 5.5 * k,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * k
        ..color = Brand.mist,
    );

    // A dashed royal-blue rim that turns once every four loops.
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5 * k
      ..strokeCap = StrokeCap.round
      ..color = Brand.royal.withValues(alpha: 0.7);
    const dashes = 14;
    final turn = (loops / 4) % 1;
    final rimRect = Rect.fromCircle(center: c, radius: r - 16 * k);
    for (var i = 0; i < dashes; i++) {
      final start = 2 * math.pi * (i / dashes + turn);
      canvas.drawArc(rimRect, start, 2 * math.pi / dashes * 0.45, false, rim);
    }

    paintSparkle(
      canvas,
      c + Offset(r * 0.92, -r * 0.78),
      14 * k,
      Brand.royal,
      loop: loop * 2,
    );
    paintSparkle(
      canvas,
      c + Offset(-r * 0.98, r * 0.62),
      10 * k,
      Brand.sky,
      loop: loop * 2,
      phase: 0.5,
    );
    paintSparkle(
      canvas,
      c + Offset(r * 0.78, r * 0.95),
      8 * k,
      Brand.bun,
      loop: loop * 2,
      phase: 0.25,
    );
  }

  @override
  bool shouldRepaint(_PlatePainter old) => old.loops != loops;
}

/// A whole-screen wait: the plate, with [text] (today's words for the wait)
/// under it. The words show at once; the plate after
/// [BrandMotion.placeholderDelay]. Centred, and it scrolls when space is
/// short.
class WaitingState extends StatelessWidget {
  const WaitingState({super.key, required this.text, this.plate = 120});

  final String text;

  /// The plate's size.
  final double plate;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: constraints.hasBoundedWidth ? constraints.maxWidth : 0,
          minHeight: constraints.hasBoundedHeight ? constraints.maxHeight : 0,
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PlateLoader(size: plate, delay: BrandMotion.placeholderDelay),
                const SizedBox(height: 16),
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: Brand.text(16, weight: 700, color: Brand.slate),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
