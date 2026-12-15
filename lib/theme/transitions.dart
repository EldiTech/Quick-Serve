import 'package:material_ui/material_ui.dart';

import 'brand.dart';

/// QuickServe's one motion language, shared by every screen change: the
/// new content fades in while rising gently into place, and what it covers
/// eases back a touch. Page routes, bottom-nav tabs and page changes all use these numbers, so every change feels the same.
abstract final class BrandMotion {
  /// Pushing a page.
  static const page = Duration(milliseconds: 450);

  /// Popping a page.
  static const pageReverse = Duration(milliseconds: 350);

  /// Switching bottom-nav tabs.
  static const tab = Duration(milliseconds: 320);

  /// How far (logical px) incoming content rises.
  static const rise = 24.0;

  // Small motion, gated by how often it is seen: things tapped all the time
  // move for 110–180 ms with no bounce, occasional changes take 220–320 ms,
  // and rare moments up to 1.6 s, then everything rests.

  /// A finger going down on a card or a row: it presses in.
  static const press = Duration(milliseconds: 110);

  /// The finger lifting: it springs back.
  static const release = Duration(milliseconds: 180);

  /// One hop of a small icon, such as the order bar's bag.
  static const bump = Duration(milliseconds: 260);

  /// An occasional change settling into place: the order bar arriving, a
  /// tracking step changing.
  static const settle = Duration(milliseconds: 320);

  /// A drawing playing once, the first time it shows.
  static const scene = Duration(milliseconds: 1600);

  /// How long a wait stays blank before its placeholder or plate shows, so
  /// an answer that comes quickly never flashes one.
  static const placeholderDelay = Duration(milliseconds: 150);

  /// One sweep of the light across a placeholder.
  static const shimmer = Duration(milliseconds: 1300);

  /// The longest a loading animation runs. After it, it rests on a still
  /// frame while its words stay, which spares the battery and lets a test
  /// that never answers settle.
  static const loadingCap = Duration(seconds: 20);

  /// One pulse of the ring around the current tracking step.
  static const pulse = Duration(milliseconds: 1200);

  /// How many times that ring pulses before it rests.
  static const pulses = 3;

  /// The orange glow of a new order on the store's board, fading out.
  static const glow = Duration(milliseconds: 1200);

  /// How small a pressed card gets.
  static const pressScale = 0.97;

  /// Maps [t] from the window [a]..[b] onto 0..1 (clamped).
  static double window(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0);

  /// Opacity of arriving content at progress [t]: it waits for what it
  /// replaces to clear, then fades in.
  static double fadeIn(double t) => Curves.easeOut.transform(window(t, 0.3, 1));

  /// Opacity of departing content at progress [t]: it clears quickly.
  static double fadeOut(double t) =>
      1 - Curves.easeIn.transform(window(t, 0, 0.35));
}

/// Applies [BrandPageTransition] to every [MaterialPageRoute], on every
/// platform. Installed through the app theme's `pageTransitionsTheme`.
class BrandPageTransitionsBuilder extends PageTransitionsBuilder {
  const BrandPageTransitionsBuilder();

  @override
  Duration get transitionDuration => BrandMotion.page;

  @override
  Duration get reverseTransitionDuration => BrandMotion.pageReverse;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => BrandPageTransition(
    animation: animation,
    secondaryAnimation: secondaryAnimation,
    child: child,
  );
}

/// The page transition, a fade-through: the page being covered
/// ([secondaryAnimation]) eases back and fades out, then [child] fades in
/// while rising [BrandMotion.rise] px into place. The app paints paper
/// behind all routes, so the moment between them is plain paper. Popping
/// plays the same motion in reverse, quicker.
class BrandPageTransition extends StatelessWidget {
  const BrandPageTransition({
    super.key,
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondaryAnimation]),
      child: child,
      builder: (context, child) {
        final t = animation.value;
        final s = secondaryAnimation.value;
        // Ease out when arriving; ease in (accelerate away) when leaving.
        final leaving = animation.status == AnimationStatus.reverse;
        final move = (leaving ? Curves.easeInCubic : Curves.easeOutCubic)
            .transform(t);
        // Fade through the paper: the covered page is gone by 35%, the new
        // one appears from 30%, so the two never show through each other.
        final fadeIn = BrandMotion.fadeIn(t);
        final fadeOut = BrandMotion.fadeOut(s);
        final back = Curves.easeInOutCubic.transform(s);
        final shown = fadeIn * fadeOut;

        // Pages are opaque and sit on paper, so fading one in over paper
        // looks exactly like drawing it whole under a paper veil that
        // thins away. The veil is one see-through rectangle; an Opacity
        // would draw the whole page into a separate layer every frame,
        // which made the hand-off from the splash stutter on slower phones.
        // Fully hidden, the page isn't painted at all (but keeps its state).
        return Opacity(
          opacity: shown > 0 ? 1 : 0,
          child: Transform.translate(
            offset: Offset(0, BrandMotion.rise * (1 - move) - 10 * back),
            child: Transform.scale(
              scale: 1 - 0.025 * back,
              child: CustomPaint(
                foregroundPainter: _PaperVeil(1 - shown),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Paper laid over a page at [amount] (0 clear .. 1 solid); paints nothing
/// when clear.
class _PaperVeil extends CustomPainter {
  const _PaperVeil(this.amount);

  final double amount;

  @override
  void paint(Canvas canvas, Size size) {
    if (amount <= 0) return;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Brand.paper.withValues(alpha: amount.clamp(0.0, 1.0)),
    );
  }

  @override
  bool shouldRepaint(_PaperVeil old) => old.amount != amount;
}

/// [duration], or none at all when the person has asked their device for
/// less motion.
Duration brandDuration(BuildContext context, Duration duration) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
