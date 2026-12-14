import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../stores/store_data.dart';
import '../theme/brand.dart';

/// A store's mark: its logo on white if it has one, otherwise a painted tile
/// with its number or initial. Fills the space it is given.
class StoreTile extends StatelessWidget {
  const StoreTile({
    super.key,
    required this.store,
    this.radius = 16,
    this.badgeSize = 40,
  });

  final Store store;
  final double radius;
  final double badgeSize;

  /// A logo picture as tiles draw it: decoded small, since a tile is never
  /// wide, which keeps memory and decoding time down.
  static ImageProvider _logo(Uint8List bytes) =>
      ResizeImage(MemoryImage(bytes), width: 360);

  /// Decodes [stores]' logos ahead of time, so they show the moment their
  /// tiles do (the splash does this for Home's first stores).
  static Future<void> precacheLogos(
    BuildContext context,
    Iterable<Store> stores,
  ) async {
    await Future.wait([
      for (final store in stores)
        if (store.image case final bytes?)
          precacheImage(_logo(bytes), context, onError: (_, _) {}),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    final badge = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: store.colors,
        ),
        borderRadius: shape,
      ),
      child: Center(
        child: Text(
          store.badge,
          style: Brand.text(badgeSize, weight: 900, color: Brand.paperLight),
        ),
      ),
    );
    final image = store.image;
    if (image == null) return badge;
    // Logos often come as a square with a solid white background. Its square
    // corners would poke over the tile's rounded border, so the picture is
    // clipped with a radius that follows the tile's curve (tile radius minus
    // the border and the gap around the picture).
    const border = 1.5;
    const gap = 6.0;
    final inner = BorderRadius.circular(
      (radius - border - gap).clamp(0.0, radius),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Brand.paperLight,
        borderRadius: shape,
        border: Border.all(color: Brand.paperDeep, width: border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(gap),
        child: ClipRRect(
          borderRadius: inner,
          child: SizedBox.expand(
            child: Image(
              image: _logo(image),
              fit: BoxFit.contain,
              gaplessPlayback: true,
              semanticLabel: '${store.name} logo',
              // A picture that can't be drawn falls back to the painted tile.
              errorBuilder: (_, _, _) => badge,
            ),
          ),
        ),
      ),
    );
  }
}
