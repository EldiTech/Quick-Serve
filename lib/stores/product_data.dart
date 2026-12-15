import 'dart:typed_data';

/// One size of a product, such as Medium at 50 pesos.
class ProductSize {
  const ProductSize(this.name, this.price);

  final String name;

  /// Whole pesos.
  final int price;
}

/// One choice in a [ChoiceGroup], such as "50%" in Sugar. [price] is the
/// extra on top of the product's price.
class ChoiceOption {
  const ChoiceOption(this.name, this.price, {this.isDefault = false});

  final String name;

  /// Whole pesos.
  final int price;

  /// Picked when the product sheet opens.
  final bool isDefault;
}

/// A set of choices other than Size, such as Sugar or Ice.
class ChoiceGroup {
  const ChoiceGroup({
    required this.name,
    this.min = 0,
    this.max = 1,
    this.options = const [],
  });

  final String name;

  /// At least this many must be picked.
  final int min;

  /// At most this many may be picked.
  final int max;
  final List<ChoiceOption> options;

  bool get required => min >= 1;

  /// Pick one (radio buttons) rather than several (tick boxes).
  bool get single => max == 1;
}

/// A product on a store's menu.
class Product {
  const Product({
    required this.id,
    required this.name,
    required this.price,
    this.section = '',
    this.tags = const [],
    this.description = '',
    this.sizes = const [],
    this.available = true,
    this.order = 0,
    this.image,
    this.imageId,
    this.choiceGroups = const [],
  });

  /// Reads a document from `stores/{id}/menu`. Missing fields fall back to
  /// safe values so one half-filled product can't break the menu.
  ///
  /// Document shape:
  ///   name:         string
  ///   price:        number   whole pesos; the lowest price
  ///   section:      string   "Premium"
  ///   tags:         list     ["Premium Coffee"]
  ///   description:  string
  ///   available:    bool     false shows "Sold out"
  ///   order:        number   position, lowest first
  ///   optionGroups: list     a group named "Size" lists {name, price} choices
  ///                          (the full price); any other group is a choice
  ///                          group {name, min, max, options: [{name, price,
  ///                          default?}]} whose prices are extras
  ///   image:        map      {id, w, h, alt}; the picture is in `images/{id}`
  factory Product.fromMap(
    String id,
    Map<String, dynamic> data, {
    Uint8List? image,
  }) {
    final name = (data['name'] as String?)?.trim() ?? '';
    final groups = data['optionGroups'];
    final sizeGroup = groups is List
        ? groups.whereType<Map>().where((g) => g['name'] == 'Size').firstOrNull
        : null;
    final options = sizeGroup?['options'];
    return Product(
      id: id,
      name: name.isEmpty ? 'Unnamed product' : name,
      price: _int(data['price']),
      section: (data['section'] as String?)?.trim() ?? '',
      tags: [
        for (final t
            in (data['tags'] is List ? data['tags'] as List : const []))
          if (t is String && t.trim().isNotEmpty) t.trim(),
      ],
      description: (data['description'] as String?)?.trim() ?? '',
      sizes: [
        for (final o in (options is List ? options : const []))
          if (o is Map && o['name'] is String)
            ProductSize(o['name'] as String, _int(o['price'])),
      ],
      available: data['available'] != false,
      order: _int(data['order']),
      image: image,
      imageId: _pictureId(data['image']),
      choiceGroups: [
        for (final g in (groups is List ? groups : const []))
          if (g is Map && g['name'] != 'Size') ?_choiceGroup(g),
      ],
    );
  }

  /// The id of the picture in `images/{id}`, if the product has one.
  static String? _pictureId(Object? image) {
    if (image is! Map) return null;
    final id = image['id'];
    return id is String && id.isNotEmpty ? id : null;
  }

  static ChoiceGroup? _choiceGroup(Map g) {
    final name = g['name'];
    if (name is! String || name.trim().isEmpty) return null;
    final raw = g['options'];
    final options = [
      for (final o in (raw is List ? raw : const []))
        if (o is Map && o['name'] is String && (o['name'] as String).isNotEmpty)
          ChoiceOption(
            o['name'] as String,
            _int(o['price']),
            isDefault: o['default'] == true,
          ),
    ];
    if (options.isEmpty) return null;
    final min = _int(g['min']).clamp(0, options.length);
    final max = (g['max'] is num ? _int(g['max']) : 1).clamp(1, options.length);
    return ChoiceGroup(
      name: name.trim(),
      min: min,
      max: max < min ? min : max,
      options: options,
    );
  }

  final String id;
  final String name;
  final int price;
  final String section;
  final List<String> tags;
  final String description;

  /// Empty when the product has one price.
  final List<ProductSize> sizes;
  final bool available;
  final int order;

  /// The picture, when it is already in hand (tests, previews). The live
  /// menu leaves it empty and names it by [imageId] instead, so a picture is
  /// downloaded only when its product is on screen.
  final Uint8List? image;

  /// The picture in `stores/{storeId}/images/{imageId}`, or null for none.
  final String? imageId;

  /// Choices other than Size (Sugar, Ice…), in the order the store set.
  final List<ChoiceGroup> choiceGroups;

  static int _int(Object? v) => v is num ? v.toInt() : 0;
}

/// A whole-peso amount as shown to people: ₱1,250.
String pesos(int amount) {
  final digits = amount.abs().toString();
  final grouped = digits.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return '${amount < 0 ? '-' : ''}₱$grouped';
}
