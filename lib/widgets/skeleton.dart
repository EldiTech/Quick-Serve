import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import '../theme/transitions.dart';

/// A loading placeholder: [Bone]s shaped like what is about to appear, with
/// a soft light sweeping across them. One clock serves every bone below it.
///
/// Nothing shows for the first [BrandMotion.placeholderDelay], so an answer
/// that comes quickly never flashes a placeholder. The light stops after
/// [BrandMotion.loadingCap] and the bones stay, still. With reduce motion the
/// bones show still after the delay. Screen readers hear nothing from it.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});

  final Widget child;

  @override
  State<Shimmer> createState() => ShimmerState();
}

class ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  /// Runs from 0 to 1 over [BrandMotion.loadingCap]; with reduce motion it
  /// only goes as far as the delay.
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: BrandMotion.loadingCap,
  );

  /// Where the clock is when the delay is over.
  static final _shownAt =
      BrandMotion.placeholderDelay.inMicroseconds /
      BrandMotion.loadingCap.inMicroseconds;

  bool _still = false;
  bool _ready = false;

  /// Whether anything is painted yet: the whole placeholder (its cards and
  /// dividers too) waits for the delay, not just the bones.
  bool _painted = false;

  /// Whether the bones are showing: false during the first
  /// [BrandMotion.placeholderDelay].
  bool get showing => _clock.value >= _shownAt;

  @override
  void initState() {
    super.initState();
    _clock.addListener(_showOnce);
  }

  void _showOnce() {
    if (!_painted && showing) setState(() => _painted = true);
  }

  /// Where the light is across each bone, from 0 (just left of it) to 1
  /// (just past its right edge); null while hidden, once the loading cap
  /// has passed, and with reduce motion.
  double? get band {
    if (_still || !showing || _clock.isCompleted) return null;
    final elapsed = BrandMotion.loadingCap * _clock.value;
    final sweep = BrandMotion.shimmer.inMicroseconds;
    return ((elapsed - BrandMotion.placeholderDelay).inMicroseconds % sweep) /
        sweep;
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
      final left = BrandMotion.placeholderDelay * (1 - _clock.value / _shownAt);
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
  Widget build(BuildContext context) => _ShimmerScope(
    state: this,
    child: Visibility.maintain(
      visible: _painted,
      child: RepaintBoundary(
        child: IgnorePointer(child: ExcludeSemantics(child: widget.child)),
      ),
    ),
  );
}

class _ShimmerScope extends InheritedWidget {
  const _ShimmerScope({required this.state, required super.child});

  final ShimmerState state;

  @override
  bool updateShouldNotify(_ShimmerScope old) => old.state != state;
}

/// One grey block of a placeholder, a [Brand.paperDeep] rounded rectangle
/// [height] tall and [width] wide (as wide as allowed when null). Under a
/// [Shimmer] it waits for the delay and carries the sweeping light; outside
/// one it is simply there, still. It repaints with the light and never
/// rebuilds.
class Bone extends StatelessWidget {
  const Bone({super.key, this.width, required this.height, this.radius = 8});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final shimmer = context.getInheritedWidgetOfExactType<_ShimmerScope>();
    return SizedBox(
      width: width ?? double.infinity,
      height: height,
      child: CustomPaint(painter: _BonePainter(shimmer?.state, radius)),
    );
  }
}

class _BonePainter extends CustomPainter {
  _BonePainter(this.shimmer, this.radius) : super(repaint: shimmer?._clock);

  final ShimmerState? shimmer;
  final double radius;

  static final _light = Brand.paperLight.withValues(alpha: 0.7);
  static final _clear = Brand.paperLight.withValues(alpha: 0);

  @override
  void paint(Canvas canvas, Size size) {
    final shimmer = this.shimmer;
    if (shimmer != null && !shimmer.showing) return;
    final bone = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    canvas.drawRRect(bone, Paint()..color = Brand.paperDeep);

    final band = shimmer?.band;
    if (band == null) return;
    // A soft band 40 % of the bone's width, sweeping from just off its left
    // edge to just past its right edge.
    final w = size.width * 0.4;
    final light = Rect.fromLTWH(-w + band * (size.width + w), 0, w, size.height);
    canvas.save();
    canvas.clipRRect(bone);
    canvas.drawRect(
      light,
      Paint()
        ..shader = LinearGradient(
          colors: [_clear, _light, _clear],
        ).createShader(light),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BonePainter old) =>
      old.shimmer != shimmer || old.radius != radius;
}
