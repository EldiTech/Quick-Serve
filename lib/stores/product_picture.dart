import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'product_data.dart';
import 'store_repository.dart';

/// A product's picture, downloaded only when the product is on screen: the
/// menu arrives as words, and each page of it fetches just its own pictures.
/// Until the picture is in (or when there is none) [placeholder] shows; the
/// picture then fades in over it.
class ProductPicture extends StatefulWidget {
  const ProductPicture({
    super.key,
    required this.storeId,
    required this.product,
    required this.placeholder,
    required this.cacheWidth,
  });

  final String storeId;
  final Product product;

  /// The store's colours with the product's initial.
  final Widget placeholder;

  /// Decode width in pixels, so a big photo isn't held at full size.
  final int cacheWidth;

  @override
  State<ProductPicture> createState() => _ProductPictureState();
}

/// Pictures already shown, so paging back and forth (or opening a product)
/// shows them at once instead of flashing the placeholder. Pictures never
/// change once stored (a new one gets a new id).
final _shown = <String, Uint8List>{};

Uint8List? _inHand(String storeId, String imageId) {
  final bytes = _shown.remove('$storeId/$imageId');
  if (bytes != null) _shown['$storeId/$imageId'] = bytes; // most recent last
  return bytes;
}

void _keep(String storeId, String imageId, Uint8List bytes) {
  _shown['$storeId/$imageId'] = bytes;
  if (_shown.length > 120) _shown.remove(_shown.keys.first);
}

/// Starts fetching the pictures of [products] (the next page), so turning
/// the page shows them straight away. Each is fetched once.
void prefetchProductPictures(
  StoreRepository repository,
  String storeId,
  Iterable<Product> products,
) {
  for (final p in products) {
    final id = p.imageId;
    if (p.image != null || id == null || _inHand(storeId, id) != null) continue;
    unawaited(
      repository.image(storeId, id).then((bytes) {
        if (bytes != null) _keep(storeId, id, bytes);
      }),
    );
  }
}

class _ProductPictureState extends State<ProductPicture> {
  Uint8List? _bytes;
  String? _asked; // the "storeId/imageId" last asked for

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void didUpdateWidget(ProductPicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.product.image != widget.product.image ||
        oldWidget.product.imageId != widget.product.imageId ||
        oldWidget.storeId != widget.storeId) {
      _load();
    }
  }

  void _load() {
    final given = widget.product.image;
    final id = widget.product.imageId;
    if (given != null || id == null) {
      _asked = null;
      _bytes = given;
      return;
    }
    final key = '${widget.storeId}/$id';
    if (key == _asked) return;
    _asked = key;
    _bytes = _inHand(widget.storeId, id);
    if (_bytes != null) return;
    final storeId = widget.storeId;
    unawaited(
      StoreScope.of(context).image(storeId, id).then((bytes) {
        if (bytes != null) _keep(storeId, id, bytes);
        // Still showing this product?
        if (!mounted || _asked != key || bytes == null) return;
        setState(() => _bytes = bytes);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    final calm = MediaQuery.disableAnimationsOf(context);
    return AnimatedSwitcher(
      duration: calm ? Duration.zero : const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOut,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: bytes == null
          ? KeyedSubtree(
              key: const ValueKey('placeholder'),
              child: widget.placeholder,
            )
          : Image.memory(
              bytes,
              key: ValueKey(_asked ?? bytes.hashCode),
              fit: BoxFit.cover,
              cacheWidth: widget.cacheWidth,
              gaplessPlayback: true,
              semanticLabel: widget.product.name,
              errorBuilder: (_, _, _) => widget.placeholder,
            ),
    );
  }
}
