import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../home/home_screen.dart';
import '../stores/store_data.dart';
import '../stores/store_repository.dart';
import '../theme/brand.dart';
import '../theme/transitions.dart';
import '../widgets/brand_progress_bar.dart';
import '../widgets/brand_shapes.dart';
import '../widgets/loading_label.dart';
import '../widgets/store_tile.dart';
import '../widgets/brush_backdrop.dart';
import 'splash_painter.dart';

/// Animated launch screen. Plays the intro once, holds briefly, clears its
/// decoration away, then hands over to the screen built by [nextBuilder]:
/// the logo glides into that screen's [Brand.logoHeroTag] hero while the
/// new screen fades in around it.
class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    required this.nextBuilder,
    this.hold = const Duration(milliseconds: 350),
  });

  final WidgetBuilder nextBuilder;

  /// How long to linger on the finished splash before moving on.
  final Duration hold;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  );
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );
  late final AnimationController _outro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );

  bool _started = false;

  /// Whether the next screen is being drawn, hidden, behind the splash.
  bool _prepaint = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!reduceMotion) _loop.repeat();
    _run(reduceMotion);
  }

  Future<void> _run(bool reduceMotion) async {
    final repository = StoreScope.of(context);
    // Start listening to the stores while the screen is still blank:
    // Firestore's start-up work briefly holds up the phone's frames, which
    // is invisible here but made the hand-off to Home stutter. Not waited
    // on for long, in case the network is slow; the list then arrives
    // during the intro.
    final storesWoken = repository is FirestoreStoreRepository
        ? repository.warmUp().timeout(
            const Duration(milliseconds: 600),
            onTimeout: () {},
          )
        : Future<void>.value();
    try {
      // Decode the logo up front so nothing pops in mid-animation.
      await precacheImage(const AssetImage(Brand.logoAsset), context);
    } catch (e) {
      debugPrint('Splash: could not preload artwork: $e');
    }
    await storesWoken;
    if (!mounted) return;

    if (reduceMotion) {
      _intro.value = 1;
    } else {
      await _intro.forward().orCancel.catchError((_) {});
    }
    if (!mounted) return;
    // Draw the next screen out of sight behind this one from now on, so
    // its first, costliest frames (text, pictures, a GPU that coasted
    // through the splash) are spent while little moves, not mid hand-off.
    if (!reduceMotion) setState(() => _prepaint = true);
    // While holding, decode the logos of the stores Home opens with, so its
    // cards arrive complete instead of filling in as it fades up.
    final firstStores = (storesInHand(repository) ?? const <Store>[]).take(
      HomeScreen.popular,
    );
    await Future.wait([
      Future<void>.delayed(widget.hold),
      StoreTile.precacheLogos(
        context,
        firstStores,
      ).timeout(const Duration(milliseconds: 800), onTimeout: () {}),
    ]);
    if (!mounted) return;

    // Clear the stage: tagline, bar and sparkles fade, the corners sweep out.
    if (!reduceMotion) await _outro.forward().orCancel.catchError((_) {});
    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: Duration(milliseconds: reduceMotion ? 250 : 900),
        pageBuilder: (context, _, _) => widget.nextBuilder(context),
        // The app's page transition, slowed down so the logo hero has time
        // to glide across at full strength above it.
        transitionsBuilder: (context, animation, secondary, child) =>
            BrandPageTransition(
              animation: animation,
              secondaryAnimation: secondary,
              child: child,
            ),
      ),
    );
  }

  @override
  void dispose() {
    _intro.dispose();
    _loop.dispose();
    _outro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Hidden under the splash's opaque paper: drawn, never seen. No
        // hero (the real one is on the splash), no animations, taps or
        // screen-reader output.
        if (_prepaint)
          Positioned.fill(
            child: HeroMode(
              enabled: false,
              child: TickerMode(
                enabled: false,
                child: ExcludeSemantics(
                  child: IgnorePointer(child: widget.nextBuilder(context)),
                ),
              ),
            ),
          ),
        _splash(),
      ],
    );
  }

  Widget _splash() {
    return Scaffold(
      backgroundColor: Brand.paper,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final scale = BrushBackdrop.scaleFor(constraints.biggest);
          return AnimatedBuilder(
            animation: Listenable.merge([_intro, _loop, _outro]),
            builder: (context, _) {
              final t = _intro.value;
              final l = _loop.value;
              final o = _outro.value;
              return Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: BrushBackdropPainter(
                        scale: scale,
                        intro: t,
                        loop: l,
                        outro: o,
                      ),
                    ),
                  ),
                  Center(
                    child: FittedBox(
                      fit: BoxFit.contain,
                      child: SizedBox(
                        width: kDesignW,
                        height: kDesignH,
                        child: _DesignCanvas(intro: t, loop: l, outro: o),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

/// Fades/slides/scales [child] in over the window [from]..[to] of the intro.
class _Reveal extends StatelessWidget {
  const _Reveal({
    required this.intro,
    required this.from,
    required this.to,
    required this.child,
    this.offset = Offset.zero,
    this.scaleFrom = 1,
    this.scaleCurve = Curves.easeOutCubic,
  });

  final double intro;
  final double from;
  final double to;
  final Offset offset;
  final double scaleFrom;
  final Curve scaleCurve;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = seg(intro, from, to);
    final e = Curves.easeOutCubic.transform(p);
    return Opacity(
      opacity: Curves.easeOut.transform(seg(p, 0, 0.6)),
      child: Transform.translate(
        offset: offset * (1 - e),
        child: Transform.scale(
          scale: ui.lerpDouble(scaleFrom, 1, scaleCurve.transform(p))!,
          child: child,
        ),
      ),
    );
  }
}

/// Fades [child] out and lets it drift down as the splash clears ([outro]).
class _Leave extends StatelessWidget {
  const _Leave({required this.outro, required this.child, this.delay = 0});

  final double outro;

  /// 0..0.5: how far into the outro this item starts to leave.
  final double delay;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = Curves.easeInCubic.transform(seg(outro, delay, delay + 0.5));
    if (p >= 1) return const SizedBox.shrink();
    return Opacity(
      opacity: 1 - p,
      child: Transform.translate(offset: Offset(0, 22 * p), child: child),
    );
  }
}

class _DesignCanvas extends StatelessWidget {
  const _DesignCanvas({
    required this.intro,
    required this.loop,
    this.outro = 0,
  });

  final double intro;
  final double loop;
  final double outro;

  @override
  Widget build(BuildContext context) {
    final fill = Curves.easeInOutCubic.transform(seg(intro, 0.70, 1.0));
    const noScale = TextScaler.noScaling;
    // The float settles as the splash clears, so the hand-off starts still.
    final float = bob(loop, 0, 4) * seg(intro, 0.6, 1) * (1 - outro);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: SplashScenePainter(intro: intro, loop: loop, outro: outro),
          ),
        ),

        // The logo pops in, then floats very gently. It is a hero, so on
        // the way out it glides into place on the next screen.
        Positioned.fromRect(
          rect: kLogoRect.translate(0, float),
          child: _Reveal(
            intro: intro,
            from: 0.04,
            to: 0.38,
            offset: const Offset(0, -24),
            scaleFrom: 0.82,
            scaleCurve: Curves.easeOutBack,
            child: Hero(
              tag: Brand.logoHeroTag,
              child: Image.asset(
                Brand.logoAsset,
                fit: BoxFit.contain,
                semanticLabel: 'QuickServe',
              ),
            ),
          ),
        ),

        // Tagline, one line after the other.
        Positioned(
          left: 0,
          right: 0,
          top: 1010,
          child: Column(
            children: [
              _Leave(
                outro: outro,
                child: _Reveal(
                  intro: intro,
                  from: 0.28,
                  to: 0.48,
                  offset: const Offset(0, 18),
                  child: Text(
                    'One System. Multiple Stores.',
                    style: Brand.text(
                      36,
                      weight: 900,
                      color: Brand.navy,
                      height: 1.25,
                    ),
                    textScaler: noScale,
                  ),
                ),
              ),
              _Leave(
                outro: outro,
                delay: 0.1,
                child: _Reveal(
                  intro: intro,
                  from: 0.35,
                  to: 0.55,
                  offset: const Offset(0, 18),
                  child: Text(
                    'Faster Service.',
                    style: Brand.text(
                      36,
                      weight: 900,
                      color: Brand.royal,
                      height: 1.25,
                    ),
                    textScaler: noScale,
                  ),
                ),
              ),
            ],
          ),
        ),

        // Progress bar.
        Positioned(
          left: 176,
          top: 1200,
          width: 500,
          height: 34,
          child: _Leave(
            outro: outro,
            delay: 0.2,
            child: _Reveal(
              intro: intro,
              from: 0.62,
              to: 0.74,
              offset: const Offset(0, 14),
              child: BrandProgressBar(value: fill, height: 34),
            ),
          ),
        ),

        // "Loading..." with dots that tick.
        Positioned(
          left: 0,
          right: 0,
          top: 1250,
          child: _Leave(
            outro: outro,
            delay: 0.25,
            child: _Reveal(
              intro: intro,
              from: 0.66,
              to: 0.78,
              child: Center(
                child: LoadingLabel(
                  style: Brand.text(32, weight: 800, color: Brand.navy),
                  textScaler: noScale,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
