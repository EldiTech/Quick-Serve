import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import '../widgets/brand_progress_bar.dart';
import '../widgets/brand_shapes.dart';
import '../widgets/loading_label.dart';
import '../widgets/brush_backdrop.dart';

/// Full-screen, on-brand loading state for use between screens: the "Q"
/// mark on a paper plate, twinkling sparkles, a progress bar and a
/// ticking label. Leave [progress] null when the wait has no known length.
class LoadingScreen extends StatefulWidget {
  const LoadingScreen({super.key, this.message = 'Loading', this.progress});

  final String message;

  /// 0..1, or null for an indeterminate bar.
  final double? progress;

  @override
  State<LoadingScreen> createState() => _LoadingScreenState();
}

class _LoadingScreenState extends State<LoadingScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _loop.stop();
    } else if (!_loop.isAnimating) {
      _loop.repeat();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Brand.paper,
      body: Stack(
        children: [
          const Positioned.fill(child: BrushBackdrop()),
          SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedBuilder(
                      animation: _loop,
                      builder: (context, _) => _Plate(loop: _loop.value),
                    ),
                    const SizedBox(height: 32),
                    LoadingLabel(
                      text: widget.message,
                      style: Brand.text(20, weight: 800, color: Brand.navy),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: 220,
                      child: BrandProgressBar(
                        value: widget.progress,
                        height: 18,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The "Q" mark on a round paper plate. It leans forward and back as if
/// dashing off, while sparkles twinkle around the rim.
class _Plate extends StatelessWidget {
  const _Plate({required this.loop});

  final double loop;

  static const _size = 188.0;

  @override
  Widget build(BuildContext context) {
    final a = 2 * math.pi * loop;
    final dash = math.sin(a);
    return SizedBox.square(
      dimension: _size,
      child: CustomPaint(
        painter: _PlatePainter(loop: loop),
        child: Center(
          child: Transform.translate(
            offset: Offset(dash * 6, math.cos(2 * a) * 2),
            child: Transform.rotate(
              angle: -0.04 * dash,
              child: Image.asset(
                Brand.markAsset,
                width: 116,
                semanticLabel: 'QuickServe',
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlatePainter extends CustomPainter {
  _PlatePainter({required this.loop});

  final double loop;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;

    canvas.drawCircle(
      c.translate(0, 6),
      r - 4,
      Paint()..color = Brand.navyDark.withValues(alpha: 0.10),
    );
    canvas.drawCircle(c, r - 4, Paint()..color = Brand.paperLight);
    canvas.drawCircle(
      c,
      r - 5.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Brand.mist,
    );

    // A dashed royal-blue rim that turns slowly.
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..color = Brand.royal.withValues(alpha: 0.7);
    const dashes = 14;
    final rimRect = Rect.fromCircle(center: c, radius: r - 16);
    for (var i = 0; i < dashes; i++) {
      final start = 2 * math.pi * (i / dashes + loop / 4);
      canvas.drawArc(rimRect, start, 2 * math.pi / dashes * 0.45, false, rim);
    }

    paintSparkle(
      canvas,
      c + Offset(r * 0.92, -r * 0.78),
      14,
      Brand.royal,
      loop: loop * 2,
    );
    paintSparkle(
      canvas,
      c + Offset(-r * 0.98, r * 0.62),
      10,
      Brand.sky,
      loop: loop * 2,
      phase: 0.5,
    );
    paintSparkle(
      canvas,
      c + Offset(r * 0.78, r * 0.95),
      8,
      Brand.bun,
      loop: loop * 2,
      phase: 0.25,
    );
  }

  @override
  bool shouldRepaint(_PlatePainter old) => old.loop != loop;
}
