import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';

/// A rounded paper track with a sky-to-navy fill. Pass [value] (0..1)
/// for a determinate bar; leave it null for a segment that sweeps across.
class BrandProgressBar extends StatefulWidget {
  const BrandProgressBar({super.key, this.value, this.height = 20});

  final double? value;
  final double height;

  @override
  State<BrandProgressBar> createState() => _BrandProgressBarState();
}

class _BrandProgressBarState extends State<BrandProgressBar>
    with SingleTickerProviderStateMixin {
  AnimationController? _sweep;
  bool _reduceMotion = false;

  void _sync() {
    final wanted = widget.value == null && !_reduceMotion;
    if (wanted && _sweep == null) {
      _sweep = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1500),
      )..repeat();
    } else if (!wanted && _sweep != null) {
      _sweep!.dispose();
      _sweep = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(BrandProgressBar old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _sweep?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.value;
    Widget bar(double phase) => CustomPaint(
      size: Size(double.infinity, widget.height),
      painter: _BarPainter(value: value, phase: phase),
    );

    return Semantics(
      label: 'Loading',
      value: value == null ? null : '${(value * 100).round()}%',
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: _sweep == null
            ? bar(0.35)
            : AnimatedBuilder(
                animation: _sweep!,
                builder: (context, _) => bar(_sweep!.value),
              ),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter({required this.value, required this.phase});

  final double? value;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final outer = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(h / 2),
    );
    final border = (h * 0.13).clamp(2.0, 3.0);

    canvas.drawRRect(outer, Paint()..color = Brand.paperLight);
    canvas.drawRRect(
      outer.deflate(border / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = border
        ..color = Brand.mist,
    );

    final inner = (Offset.zero & size).deflate(border + 2.5);
    if (inner.width <= 0 || inner.height <= 0) return;
    final ih = inner.height;
    final innerR = RRect.fromRectAndRadius(inner, Radius.circular(ih / 2));

    Rect fill;
    final v = value;
    if (v != null) {
      if (v <= 0) return;
      final w = ih + (inner.width - ih) * v.clamp(0.0, 1.0);
      fill = Rect.fromLTWH(inner.left, inner.top, w, ih);
    } else {
      final segW = inner.width * 0.36;
      final x =
          inner.left -
          segW +
          (inner.width + segW) * Curves.easeInOutCubic.transform(phase);
      fill = Rect.fromLTWH(x, inner.top, segW, ih);
    }

    canvas.save();
    canvas.clipRRect(innerR);
    final fillR = RRect.fromRectAndRadius(fill, Radius.circular(ih / 2));
    canvas.drawRRect(
      fillR,
      Paint()
        ..shader = const LinearGradient(
          colors: [Brand.sky, Brand.royal, Brand.navy],
          stops: [0, 0.45, 1],
        ).createShader(inner),
    );
    // Wet-paint shine along the top of the fill.
    final shine = Rect.fromLTWH(
      fill.left + ih * 0.45,
      fill.top + ih * 0.16,
      (fill.width - ih * 0.9).clamp(0.0, double.infinity),
      ih * 0.24,
    );
    if (shine.width > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(shine, Radius.circular(ih)),
        Paint()..color = Colors.white.withValues(alpha: 0.32),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.value != value || old.phase != phase;
}
