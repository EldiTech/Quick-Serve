import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../account/account.dart';
import '../account/member_ticket.dart';
import '../shell/app_shell.dart';
import '../theme/brand.dart';
import '../widgets/brand_shapes.dart';
import '../widgets/paper_backdrop.dart';

/// Shown once, right after a new account is made: the member ticket rises
/// into place, the logo's sparkles burst around it, then the greeting and
/// the way in. One orchestrated entrance of 1.5 s, a gentle twinkle that
/// comes to rest, and a plain fade when the phone asks for less motion.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.user});

  final AppUser user;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen>
    with TickerProviderStateMixin {
  late final _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  /// Two slow twinkles of the sparkles after the entrance, then stillness.
  late final _glow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4800),
  );

  var _started = false;
  var _reduced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced) {
      _entrance.duration = const Duration(milliseconds: 200);
      _entrance.forward();
    } else {
      _entrance.forward().then((_) {
        if (mounted) _glow.forward();
      });
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    _glow.dispose();
    super.dispose();
  }

  void _leave() {
    AppShell.showTab(AppTab.home);
    Navigator.of(context).pop();
  }

  /// Progress of one part of the entrance, 0..1. With less motion every
  /// part simply fades in together.
  double _part(double from, double to) =>
      _reduced ? _entrance.value : seg(_entrance.value, from, to);

  /// Fade-and-rise for a line of text.
  Widget _rise(double from, double to, Widget child, {double by = 12}) {
    final v = Curves.easeOutCubic.transform(_part(from, to));
    return Opacity(
      opacity: v,
      child: Transform.translate(
        offset: Offset(0, _reduced ? 0 : by * (1 - v)),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final first = widget.user.firstName;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) AppShell.showTab(AppTab.home);
      },
      child: Scaffold(
        body: Stack(
          children: [
            const Positioned.fill(child: PaperBackdrop()),
            SafeArea(
              // Fills the screen, spaced out, when it fits; scrolls on a
              // short screen or with very large text.
              child: LayoutBuilder(
                builder: (context, viewport) => SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(28, 48, 28, 24),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: 440,
                        minHeight: math.max(0, viewport.maxHeight - 72),
                      ),
                      child: AnimatedBuilder(
                        animation: Listenable.merge([_entrance, _glow]),
                        // At least screen-tall: the greeting sits in the
                        // middle of the room above the button.
                        builder: (context, _) => Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SizedBox.shrink(),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _ticket(),
                                const SizedBox(height: 40),
                                if (first.isEmpty)
                                  _rise(
                                    0.35,
                                    0.65,
                                    _bigLine('Welcome to QuickServe!'),
                                  )
                                else ...[
                                  _rise(
                                    0.35,
                                    0.6,
                                    Text(
                                      'Welcome to QuickServe,',
                                      style: Brand.text(
                                        22,
                                        weight: 800,
                                        color: Brand.slate,
                                        height: 1.2,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  _rise(0.45, 0.7, _bigLine('$first!'), by: 16),
                                ],
                                const SizedBox(height: 12),
                                _rise(
                                  0.55,
                                  0.8,
                                  Text(
                                    widget.user.emailVerified
                                        ? 'Your account is ready. Order from any store with one account.'
                                        : 'Your account is ready. Open the link we sent to '
                                              '${widget.user.email} to confirm your email.',
                                    style: Brand.text(
                                      16.5,
                                      weight: 600,
                                      color: Brand.slate,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.only(top: 32),
                              child: _button(),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bigLine(String text) => Semantics(
    header: true,
    child: Text(
      text,
      style: Brand.text(
        44,
        weight: 900,
        color: Brand.navy,
        height: 1.05,
        letterSpacing: -0.8,
      ),
    ),
  );

  /// The ticket rises 60 px with a soft overshoot while it fades in; the
  /// sparkles burst out from behind it.
  Widget _ticket() {
    final rise = _reduced
        ? 1.0
        : Curves.easeOutBack.transform(seg(_entrance.value, 0, 0.45));
    final fade = Curves.easeOut.transform(_part(0, 0.25));
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -26,
          right: -26,
          top: -34,
          bottom: -34,
          child: IgnorePointer(
            child: CustomPaint(
              painter: _SparkleBurst(
                entrance: _reduced ? 1 : _entrance.value,
                glow: _glow.value,
              ),
            ),
          ),
        ),
        Opacity(
          opacity: fade,
          child: Transform.translate(
            offset: Offset(0, 60 * (1 - rise)),
            child: MemberTicket.of(widget.user),
          ),
        ),
      ],
    );
  }

  Widget _button() {
    final v = Curves.easeOut.transform(_part(0.8, 1));
    return IgnorePointer(
      ignoring: v < 0.5,
      child: Opacity(
        opacity: v,
        child: FilledButton(
          onPressed: _leave,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          child: const Text('Start ordering'),
        ),
      ),
    );
  }
}

/// The logo's four-point sparkles around the ticket. Each grows in at its
/// own moment, travelling the last stretch outwards, then twinkles with
/// [glow] (0..1, two slow pulses) and rests.
class _SparkleBurst extends CustomPainter {
  const _SparkleBurst({required this.entrance, required this.glow});

  final double entrance;
  final double glow;

  // Where each sparkle settles (fractions of the area), its size, colour.
  static const _spots = <(double, double, double, Color)>[
    (0.03, 0.30, 13, Brand.royal),
    (0.24, 0.03, 7, Brand.bun),
    (0.62, 0.02, 9, Brand.sky),
    (0.96, 0.18, 11, Brand.royal),
    (0.97, 0.70, 8, Brand.bun),
    (0.80, 0.97, 10, Brand.sky),
    (0.30, 0.98, 7, Brand.royal),
    (0.07, 0.86, 9, Brand.sky),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    for (var i = 0; i < _spots.length; i++) {
      final (fx, fy, r, colour) = _spots[i];
      final start = 0.25 + i * 0.055;
      final visible = seg(entrance, start, start + 0.2);
      if (visible <= 0) continue;
      final spot = Offset(fx * size.width, fy * size.height);
      // Travel from 82 % of the way out to the spot itself.
      final out = 0.82 + 0.18 * Curves.easeOutCubic.transform(visible);
      final at = centre + (spot - centre) * out;
      // Twinkle fades out as glow ends, so the sparkles come to rest.
      final twinkle = math.sin(math.pi * glow);
      paintSparkle(
        canvas,
        at,
        r *
            (1 +
                0.12 *
                    twinkle *
                    math.sin(2 * math.pi * (glow * 2 + i / _spots.length))),
        colour,
        visible: visible,
      );
    }
  }

  @override
  bool shouldRepaint(_SparkleBurst old) =>
      old.entrance != entrance || old.glow != glow;
}
