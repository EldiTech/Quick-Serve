import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import '../theme/transitions.dart';

/// Presses [child] in a touch ([BrandMotion.pressScale]) while a finger is
/// down on it, and lets it spring back when the finger lifts, slides away to
/// scroll, or the touch is cancelled. It only listens, so the tap itself
/// still belongs to [child]. Still with reduce motion.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child});

  final Widget child;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  /// The finger holding it down, and where it went down.
  int? _pointer;
  Offset _down = Offset.zero;
  bool _pressed = false;

  void _press(bool pressed) {
    if (_pressed != pressed) setState(() => _pressed = pressed);
  }

  void _onDown(PointerDownEvent e) {
    if (_pointer != null) return;
    _pointer = e.pointer;
    _down = e.position;
    _press(true);
  }

  void _onMove(PointerMoveEvent e) {
    if (e.pointer == _pointer && (e.position - _down).distance > kTouchSlop) {
      _letGo(e.pointer);
    }
  }

  void _letGo(int pointer) {
    if (pointer != _pointer) return;
    _pointer = null;
    _press(false);
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: (e) => _letGo(e.pointer),
      onPointerCancel: (e) => _letGo(e.pointer),
      child: AnimatedScale(
        scale: _pressed && !still ? BrandMotion.pressScale : 1,
        duration: brandDuration(
          context,
          _pressed ? BrandMotion.press : BrandMotion.release,
        ),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Gives [child] one small hop (up to 118 % and back over [BrandMotion.bump])
/// each time [value] changes; nothing when it is first built or rebuilt with
/// the same value. Still with reduce motion.
class BumpOnChange extends StatefulWidget {
  const BumpOnChange({super.key, required this.value, required this.child});

  final Object? value;
  final Widget child;

  @override
  State<BumpOnChange> createState() => _BumpOnChangeState();
}

class _BumpOnChangeState extends State<BumpOnChange>
    with SingleTickerProviderStateMixin {
  late final AnimationController _hop = AnimationController(
    vsync: this,
    duration: BrandMotion.bump,
  );
  late final Animation<double> _scale = _hop.drive(
    TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(
          begin: 1.0,
          end: 1.18,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 40,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: 1.18,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeIn)),
        weight: 60,
      ),
    ]),
  );
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) _hop.reset();
  }

  @override
  void didUpdateWidget(BumpOnChange old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value && !_still) _hop.forward(from: 0);
  }

  @override
  void dispose() {
    _hop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _scale, child: widget.child);
}

/// A royal ring that grows out from behind [child], 22 to 40 px across while
/// it fades away, [BrandMotion.pulses] times over [BrandMotion.pulse] each,
/// and is then gone. It plays once, from when it is first built; a rebuild
/// doesn't start it again. Painted behind [child], with no layer of its own.
/// Nothing with reduce motion.
class PulseRing extends StatefulWidget {
  const PulseRing({super.key, required this.child});

  final Widget child;

  @override
  State<PulseRing> createState() => _PulseRingState();
}

class _PulseRingState extends State<PulseRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ring = AnimationController(
    vsync: this,
    duration: BrandMotion.pulse * BrandMotion.pulses,
  );
  bool _started = false;
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) {
      _ring.stop();
    } else if (!_started) {
      _ring.forward();
    }
    _started = true;
  }

  @override
  void dispose() {
    _ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _still ? null : _RingPainter(_ring),
    child: widget.child,
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.ring) : super(repaint: ring);

  final Animation<double> ring;

  static const _stroke = 3.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (ring.isDismissed || ring.isCompleted) return;
    final t = ring.value * BrandMotion.pulses % 1;
    final across = 22 + 18 * Curves.easeOut.transform(t);
    canvas.drawCircle(
      size.center(Offset.zero),
      (across - _stroke) / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _stroke
        ..color = Brand.royal.withValues(alpha: 0.35 * (1 - t)),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.ring != ring;
}

/// A wash of [Brand.bun] behind [child] that fades from alpha 0.28 to
/// nothing (easing out) over [BrandMotion.glow]: a new order arriving on the
/// store's board. [play] is read only when it is first built, so a rebuild
/// never lights it again. Painted, with no layer of its own. Nothing with
/// reduce motion.
class ArrivalGlow extends StatefulWidget {
  const ArrivalGlow({super.key, required this.play, required this.child});

  final bool play;
  final Widget child;

  @override
  State<ArrivalGlow> createState() => _ArrivalGlowState();
}

class _ArrivalGlowState extends State<ArrivalGlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glow = AnimationController(
    vsync: this,
    duration: BrandMotion.glow,
  );

  /// [ArrivalGlow.play] as it was when this was first built.
  late final bool _play;
  bool _started = false;
  bool _still = false;

  @override
  void initState() {
    super.initState();
    _play = widget.play;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) {
      _glow.stop();
    } else if (!_started && _play) {
      _glow.forward();
    }
    _started = true;
  }

  @override
  void dispose() {
    _glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _still ? null : _WashPainter(_glow),
    child: widget.child,
  );
}

class _WashPainter extends CustomPainter {
  _WashPainter(this.glow) : super(repaint: glow);

  final Animation<double> glow;

  @override
  void paint(Canvas canvas, Size size) {
    if (!glow.isAnimating) return;
    final fade = 1 - Curves.easeOut.transform(glow.value);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Brand.bun.withValues(alpha: 0.28 * fade),
    );
  }

  @override
  bool shouldRepaint(_WashPainter old) => old.glow != glow;
}

/// Builds a drawing at `t`, which runs once from 0 to 1 in a straight line
/// over [duration]. It starts when the page it is on has finished arriving,
/// so it isn't spent behind the page transition, and never plays again while
/// it lives: a rebuild shows it resting at 1. With reduce motion, `t` is 1
/// from the first build.
class PlayOnce extends StatefulWidget {
  const PlayOnce({super.key, required this.duration, required this.builder});

  final Duration duration;
  final Widget Function(BuildContext context, double t) builder;

  @override
  State<PlayOnce> createState() => _PlayOnceState();
}

class _PlayOnceState extends State<PlayOnce>
    with SingleTickerProviderStateMixin {
  late final AnimationController _play = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  /// Whether it has been told when to start.
  bool _started = false;

  /// The arriving page's animation, while waiting for it to finish.
  Animation<double>? _page;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _started = true;
      _stopWaiting();
      _play.value = 1;
      return;
    }
    if (_started) return;
    _started = true;
    final route = ModalRoute.of(context);
    final page = route?.animation;
    // A pushed page's first frame is built offstage, with its animation
    // standing in as complete so heroes can measure; the real one takes over
    // after that frame. So offstage counts as still arriving.
    if (page == null ||
        (!route!.offstage && page.status == AnimationStatus.completed)) {
      _play.forward();
      return;
    }
    _page = page..addStatusListener(_onPage);
    if (route.offstage) {
      // In case the real animation had already finished when it took over,
      // which would leave no status change to hear.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_page != null && !route.offstage) _onPage(page.status);
      });
    }
  }

  void _onPage(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    _stopWaiting();
    _play.forward();
  }

  void _stopWaiting() {
    _page?.removeStatusListener(_onPage);
    _page = null;
  }

  @override
  void dispose() {
    _stopWaiting();
    _play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _play,
    builder: (context, _) => widget.builder(context, _play.value),
  );
}
