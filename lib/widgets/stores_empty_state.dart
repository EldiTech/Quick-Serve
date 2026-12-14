import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/brand.dart';
import 'brush_backdrop.dart';
import 'storefront_art.dart';

/// Full-screen state for the Stores tab when there is nothing to list (or the
/// list couldn't load): brush corners, faint chef-hat and fork watermarks, the
/// storefront drawing, a headline, a line of help and one button.
class StoresEmptyState extends StatelessWidget {
  const StoresEmptyState({
    super.key,
    this.title = 'No stores yet.',
    this.message = 'Check back later for available stores near you!',
    this.actionLabel = 'Refresh',
    this.onAction,
  });

  final String title;
  final String message;
  final String actionLabel;

  /// Runs when the button is pressed; without it the button is left out.
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const Positioned.fill(child: _Backdrop()),
        SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 24, 32, 56),
                    child: _Content(
                      artWidth: math.min(box.maxWidth * 0.74, 340),
                      title: title,
                      message: message,
                      actionLabel: actionLabel,
                      onAction: onAction,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Content extends StatelessWidget {
  const _Content({
    required this.artWidth,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final double artWidth;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: SizedBox(
            width: artWidth,
            child: AspectRatio(
              aspectRatio: StorefrontPainter.designSize.aspectRatio,
              child: const CustomPaint(painter: StorefrontPainter()),
            ),
          ),
        ),
        const SizedBox(height: 28),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Brand.text(32, weight: 900, color: Brand.navy, height: 1.1),
        ),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: Brand.text(
              18,
              weight: 500,
              color: Brand.slate,
              height: 1.35,
            ),
          ),
        ),
        if (onAction != null) ...[
          const SizedBox(height: 28),
          FilledButton.icon(
            onPressed: onAction,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(actionLabel),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 18),
            ),
          ),
        ],
      ],
    );
  }
}

/// Brush corners plus a big pale chef's hat (top right) and fork (bottom
/// left), cropped by the screen edge like the reference design.
class _Backdrop extends StatelessWidget {
  const _Backdrop();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth, h = box.maxHeight;
        final watermark = Brand.skyLight.withValues(alpha: 0.85);
        return Stack(
          children: [
            const Positioned.fill(child: BrushBackdrop()),
            Positioned(
              top: h * 0.02,
              right: -w * 0.09,
              width: w * 0.42,
              height: w * 0.42,
              child: Transform.rotate(
                angle: 0.14,
                child: CustomPaint(
                  painter: ShapeWatermarkPainter(
                    build: chefHatPath,
                    color: watermark,
                    stroke: 7,
                  ),
                ),
              ),
            ),
            Positioned(
              left: -w * 0.03,
              bottom: h * 0.07,
              width: w * 0.17,
              height: w * 0.17 * 3.3,
              child: Transform.rotate(
                angle: 0.22,
                child: CustomPaint(
                  painter: ShapeWatermarkPainter(
                    build: forkPath,
                    color: watermark,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The small version of the empty state, for a stretch of a longer page (the
/// Home tab's "Popular stores"): a little shop drawing and two lines of text.
class StoresInlineState extends StatelessWidget {
  const StoresInlineState({
    super.key,
    this.title = 'No stores yet.',
    this.message = 'Explore and order from your favourite stores!',
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 4, 32, 0),
      child: Column(
        children: [
          ExcludeSemantics(
            child: AspectRatio(
              aspectRatio: StorefrontPainter.simpleSize.aspectRatio,
              child: const CustomPaint(
                painter: StorefrontPainter(simple: true),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Brand.text(24, weight: 900, color: Brand.navy),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: Brand.text(17, weight: 500, color: Brand.slate, height: 1.3),
          ),
        ],
      ),
    );
  }
}
