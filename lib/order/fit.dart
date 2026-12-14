import '../stores/product_data.dart';
import '../stores/store_data.dart';

/// The category names stores use for their main filter.
const food = 'Food';
const beverages = 'Beverages';

/// Whether [product] is Food or Beverages (or another category the store
/// uses): the category its section is filed under, else the store's only
/// category. Null when that can't be told.
String? itemKind(Store store, Product product) {
  final filed = store.sectionCategories[product.section];
  if (filed != null) return filed;
  if (store.categories.length == 1) return store.categories.single;
  if (store.categories.isEmpty &&
      (store.category == food || store.category == beverages)) {
    return store.category;
  }
  return null;
}

/// The store's add-ons that fit [product], in the store's order.
///
/// [store] must be the whole store, not [Store.forCategory], whose add-on
/// list is already cut down. [menuSections] are the section names on the
/// menu. A group shows on an item when, checked in order:
/// 1. it has the same name as a menu section: only on that section;
/// 2. it is filed under a category: on items of that kind;
/// 3. it is unfiled: on items that aren't Food.
List<Addon> addonsFor(Store store, Product product, Set<String> menuSections) {
  final kind = itemKind(store, product);
  bool fits(String group) {
    if (group.isNotEmpty && menuSections.contains(group)) {
      return group == product.section;
    }
    final filed = group.isEmpty ? null : store.sectionCategories[group];
    if (filed != null) return filed == kind;
    return kind != food;
  }

  return [
    for (final a in store.addons)
      if (fits(a.group)) a,
  ];
}
