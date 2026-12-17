import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import 'storefront_art.dart';

/// Three short navy ticks fanning up and to the right: the "sparkle" beside
/// a big page heading.
class SparkTicks extends StatelessWidget {
  const SparkTicks({super.key});

  @override
  Widget build(BuildContext context) => const ExcludeSemantics(
    child: SizedBox(
      width: 32,
      height: 36,
      child: CustomPaint(painter: _SparkTicksPainter()),
    ),
  );
}

class _SparkTicksPainter extends CustomPainter {
  const _SparkTicksPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = Brand.navy
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(4, 10), const Offset(11, 1.5), line);
    canvas.drawLine(const Offset(14, 14), const Offset(26, 8), line);
    canvas.drawLine(const Offset(12, 28), const Offset(28, 24), line);
  }

  @override
  bool shouldRepaint(_SparkTicksPainter old) => false;
}

/// The swoosh under "Serve" in the logo, small, under a page's heading: a
/// royal-blue brush stroke that starts with a round nib and thins to a hair
/// as it rises to the right, with a thin sky-blue echo beneath it.
class BrandSwoosh extends StatelessWidget {
  const BrandSwoosh({super.key});

  @override
  Widget build(BuildContext context) => const ExcludeSemantics(
    child: SizedBox(
      width: 150,
      height: 18,
      child: CustomPaint(painter: _SwooshPainter()),
    ),
  );
}

class _SwooshPainter extends CustomPainter {
  const _SwooshPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      _nibStroke(
        const Offset(2, 10),
        const Offset(66, 15),
        const Offset(148, 2),
        3.2,
      ),
      Paint()..color = Brand.royal,
    );
    canvas.drawPath(
      _nibStroke(
        const Offset(34, 16.5),
        const Offset(92, 18),
        const Offset(134, 10),
        1.3,
      ),
      Paint()..color = Brand.sky,
    );
  }

  @override
  bool shouldRepaint(_SwooshPainter old) => false;
}

/// A pen stroke along a quadratic curve from [a] through [c] to [b]: it swells
/// quickly to [half] (half its width) like a pressed nib, then thins steadily
/// to a point, the way the logo's swooshes are drawn.
Path _nibStroke(Offset a, Offset c, Offset b, double half) {
  const steps = 32;
  final left = <Offset>[], right = <Offset>[];
  for (var i = 0; i <= steps; i++) {
    final t = i / steps;
    final u = 1 - t;
    final p = a * (u * u) + c * (2 * u * t) + b * (t * t);
    final d = (c - a) * (2 * u) + (b - c) * (2 * t);
    final n = Offset(-d.dy, d.dx) / d.distance;
    final w = t < 0.12
        ? half * math.sin(t / 0.12 * math.pi / 2)
        : half * math.pow(1 - (t - 0.12) / 0.88, 1.3);
    left.add(p + n * w);
    right.add(p - n * w);
  }
  return Path()..addPolygon([...left, ...right.reversed], true);
}

/// The tint behind a [PageHeader], echoing the sky-blue ring around the
/// logo's lettering: a pale sky wash from the top of the page down to a
/// sweeping edge, which dips lowest under the heading, traced by a thin
/// sky line. It belongs to the header, so it scrolls away with it and the
/// content below sits on plain paper.
class _HeaderWashPainter extends CustomPainter {
  const _HeaderWashPainter();

  /// The wash's colour at its top edge; [PageFrame] tints the status bar
  /// with it so the two meet without a seam.
  static final top = Brand.sky.withValues(alpha: 0.30);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // The edge sits in the gap under the header's last line, so it never
    // crosses words: lowest at the left, rising gently to the right like the
    // bottom of the logo's ring. Measured from the bottom, so it follows a
    // one- or two-line subtitle.
    final wash = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w, h - 30)
      ..quadraticBezierTo(w * 0.45, h - 4, 0, h - 10)
      ..close();
    canvas.drawPath(
      wash,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, Brand.sky.withValues(alpha: 0.12)],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );
  }

  @override
  bool shouldRepaint(_HeaderWashPainter old) => false;
}

/// Wraps a main tab: keeps it clear of the status bar, and tints the status
/// bar to match the top of the tab's [PageHeader]. With [watermark], a faint
/// fork sits at the bottom left, behind the scrolling content.
class PageFrame extends StatelessWidget {
  const PageFrame({super.key, required this.child, this.watermark = false});

  final Widget child;

  /// Whether a [ForkWatermark] sits behind the content, for a short list.
  final bool watermark;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        height: MediaQuery.paddingOf(context).top,
        child: ColoredBox(color: _HeaderWashPainter.top),
      ),
      if (watermark) ForkWatermark.corner,
      SafeArea(bottom: false, child: child),
    ],
  );
}

/// The top of every main tab (Home, Stores, Orders, Profile): the logo at
/// the left, a big heading with spark ticks and the logo's swoosh under it,
/// one line under that, a faint chef's hat, all on a pale sky tint. Keeping
/// it in one place is what makes the tabs look like one app. Put it first
/// in the tab's scrolling list, inside a [PageFrame], with no top padding.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.heroLogo = false,
    this.subtitleChild,
  });

  /// The big heading.
  final String title;

  /// The line under it.
  final String subtitle;

  /// Shown in place of [subtitle] when given, such as a placeholder while
  /// the line's numbers load.
  final Widget? subtitleChild;

  /// Sits opposite the logo (Home's "Guest" pill).
  final Widget? trailing;

  /// Lets the splash's logo glide into this one; only Home does.
  final bool heroLogo;

  @override
  Widget build(BuildContext context) {
    Widget logo = Image.asset(
      Brand.logoAsset,
      width: 148,
      height: 93,
      semanticLabel: 'QuickServe',
    );
    if (heroLogo) logo = Hero(tag: Brand.logoHeroTag, child: logo);
    return Stack(
      // The hat spills past the header's bottom edge; the content below
      // is drawn over it.
      clipBehavior: Clip.none,
      children: [
        const Positioned.fill(
          child: CustomPaint(painter: _HeaderWashPainter()),
        ),
        // Kept small, in the gap right of the heading and wholly inside the
        // tint, so it never crosses the tint's edge or sits under "See all".
        const Positioned(top: 104, right: -34, child: HatWatermark(size: 104)),
        Padding(padding: const EdgeInsets.only(top: 12), child: _content(logo)),
      ],
    );
  }

  Widget _content(Widget logo) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          // With the phone's text size turned right up, the button on the
          // right needs the room: the logo gives way and shrinks, rather
          // than the button being pushed off the screen.
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(child: logo),
              ?trailing,
            ],
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // One line always: shrinks a little rather than wrapping
                  // when the phone's text size is turned up.
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        title,
                        maxLines: 1,
                        style: Brand.text(
                          42,
                          weight: 900,
                          color: Brand.navy,
                          height: 1.15,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const SparkTicks(),
                ],
              ),
              const BrandSwoosh(),
              const SizedBox(height: 6),
              subtitleChild ??
                  Text(
                    subtitle,
                    style: Brand.text(
                      19,
                      weight: 500,
                      color: Brand.slate,
                      height: 1.3,
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 34),
      ],
    );
  }
}

/// A section's heading under a [PageHeader], such as "Popular stores".
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
    child: Semantics(
      header: true,
      child: Text(text, style: Brand.text(26, weight: 900, color: Brand.navy)),
    ),
  );
}

/// A page's main filter, each choice its own button across the full width,
/// the picked one filled navy: Food | Beverages | Add-ons on a store, Current
/// | Past on Orders. Each choice is (key, label); a label shrinks a little
/// rather than wrap.
class FilterSwitch<T> extends StatelessWidget {
  const FilterSwitch({
    super.key,
    required this.selected,
    required this.choices,
    required this.onChanged,
  });

  final T selected;
  final List<(T, String)> choices;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: SegmentedButton<T>(
      showSelectedIcon: false,
      segments: [
        for (final (key, label) in choices)
          ButtonSegment(
            value: key,
            label: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, maxLines: 1),
            ),
          ),
      ],
      selected: {selected},
      onSelectionChanged: (picked) => onChanged(picked.first),
      style: SegmentedButton.styleFrom(
        foregroundColor: Brand.navy,
        selectedForegroundColor: Brand.paperLight,
        selectedBackgroundColor: Brand.navy,
        backgroundColor: Brand.paperLight,
        side: const BorderSide(color: Brand.mist, width: 1.5),
        textStyle: Brand.text(16, weight: 800),
        minimumSize: const Size.fromHeight(46),
      ),
    ),
  );
}

/// A big pale chef's hat outline, tilted, for [Positioned] behind a page's
/// text; cropped by the screen edge.
class HatWatermark extends StatelessWidget {
  const HatWatermark({super.key, this.size = 158});

  final double size;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SizedBox(
      width: size,
      height: size,
      child: Transform.rotate(
        angle: 0.1,
        child: CustomPaint(
          painter: ShapeWatermarkPainter(
            build: chefHatPath,
            color: Brand.skyLight.withValues(alpha: 0.85),
            stroke: 6,
          ),
        ),
      ),
    ),
  );
}

/// A faint fork outline, [size] tall and tilted a little, for the bottom
/// left of a page behind a short list, so the space under it isn't blank.
/// Only a picture: it takes no taps and screen readers skip it.
class ForkWatermark extends StatelessWidget {
  const ForkWatermark({super.key, this.size = 150});

  final double size;

  /// The fork where pages put it: its left edge just off the screen, a
  /// little above the bottom. Goes in a [Stack], under the content.
  static const corner = Positioned(
    left: -28,
    bottom: 16,
    child: ForkWatermark(),
  );

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: SizedBox(
        // The fork's own proportions (forkPath's 60 x 200 box).
        width: size * 60 / 200,
        height: size,
        child: Transform.rotate(
          angle: -0.1,
          child: CustomPaint(
            painter: ShapeWatermarkPainter(
              build: forkPath,
              color: Brand.skyLight.withValues(alpha: 0.85),
              stroke: 6,
            ),
          ),
        ),
      ),
    ),
  );
}

/// A white rounded card with a soft blue shadow: the page's standard panel.
class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(28),
      boxShadow: [
        BoxShadow(
          color: Brand.navyDark.withValues(alpha: 0.08),
          blurRadius: 24,
          offset: const Offset(0, 8),
        ),
      ],
    ),
    child: Card(
      // So a tapped row inside (Profile's) ripples within the corners.
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// A sky-blue circle holding an icon, the leading mark of a [SoftCard] row.
class IconDisc extends StatelessWidget {
  const IconDisc(this.icon, {super.key, this.size = 50});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      color: Brand.skyLight,
    ),
    child: Icon(icon, color: Brand.navy, size: size * 0.52),
  );
}

/// The buttons of a dialog, one above the other at full width. Two pill
/// buttons side by side don't fit a phone dialog with larger text, and the
/// dialog's own fallback leaves them staggered. Put it as the dialog's only
/// action: the safe choice [keep] first, then the [confirm] choice.
class StackedDialogActions extends StatelessWidget {
  const StackedDialogActions({
    super.key,
    required this.keep,
    required this.confirm,
  });

  final Widget keep;
  final Widget confirm;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [keep, const SizedBox(height: 8), confirm],
  );
}
