import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

/// Something a customer can add to a drink: "Toppings: Salty cream +₱15".
class Addon {
  const Addon(this.group, this.name, this.price);

  final String group;
  final String name;

  /// Whole pesos.
  final int price;
}

/// One day's opening hours, in minutes after midnight (Philippine time).
@immutable
class OpenHours {
  const OpenHours(this.open, this.close);

  final int open;
  final int close;

  @override
  bool operator ==(Object other) =>
      other is OpenHours && other.open == open && other.close == close;

  @override
  int get hashCode => Object.hash(open, close);
}

const _dayKeys = {
  'mon': DateTime.monday,
  'tue': DateTime.tuesday,
  'wed': DateTime.wednesday,
  'thu': DateTime.thursday,
  'fri': DateTime.friday,
  'sat': DateTime.saturday,
  'sun': DateTime.sunday,
};

/// "08:30" as minutes after midnight, or null if it isn't a time.
int? _minutes(Object? value) {
  if (value is! String) return null;
  final m = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(value);
  if (m == null) return null;
  return int.parse(m[1]!) * 60 + int.parse(m[2]!);
}

/// Reads `hours: {mon: {open, close}, …}`; null when missing or no day is
/// valid. A day with a bad time, or closing before opening, is left out.
Map<int, OpenHours>? _hours(Object? value) {
  if (value is! Map) return null;
  final hours = <int, OpenHours>{};
  for (final MapEntry(:key, value: day) in _dayKeys.entries) {
    final entry = value[key];
    if (entry is! Map) continue;
    final open = _minutes(entry['open']);
    final close = _minutes(entry['close']);
    if (open == null || close == null || close <= open) continue;
    hours[day] = OpenHours(open, close);
  }
  return hours.isEmpty ? null : hours;
}

/// Where a customer pays the store in GCash: its QR picture (in
/// `stores/{id}/images`), the number and the account name as GCash shows it.
@immutable
class GcashInfo {
  const GcashInfo({
    required this.qrImageId,
    required this.number,
    required this.name,
  });

  final String qrImageId;

  /// 11 digits starting with 09.
  final String number;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is GcashInfo &&
      other.qrImageId == qrImageId &&
      other.number == number &&
      other.name == name;

  @override
  int get hashCode => Object.hash(qrImageId, number, name);
}

/// Reads `gcash: {qr: {id, …}, number, name}`; null unless all three are
/// usable.
GcashInfo? _gcash(Object? value) {
  if (value is! Map) return null;
  final qr = value['qr'];
  final id = qr is Map ? qr['id'] : null;
  final number = value['number'];
  final name = value['name'];
  if (id is! String || id.isEmpty) return null;
  if (number is! String || !RegExp(r'^09\d{9}$').hasMatch(number)) return null;
  if (name is! String) return null;
  final trimmed = name.trim();
  if (trimmed.isEmpty || trimmed.length > 60) return null;
  return GcashInfo(qrImageId: id, number: number, name: trimmed);
}

/// Reads `geo: {lat, lng}`; null unless both are numbers inside the
/// Philippines (latitude 4–22, longitude 116–127).
({double lat, double lng})? _geo(Object? value) {
  if (value is! Map) return null;
  final lat = value['lat'];
  final lng = value['lng'];
  if (lat is! num || lng is! num) return null;
  if (lat < 4 || lat > 22 || lng < 116 || lng > 127) return null;
  return (lat: lat.toDouble(), lng: lng.toDouble());
}

String _trimmed(Object? value) => value is String ? value.trim() : '';

/// A store as listed in the app.
class Store {
  const Store(
    this.name,
    this.category,
    this.colors, {
    this.id = '',
    this.order = 0,
    this.image,
    this.addons = const [],
    this.categories = const [],
    this.sectionCategories = const {},
    this.focus,
    this.note = '',
    this.hours,
    this.prepMinutes = 15,
    this.leadDays = 0,
    this.address = '',
    this.phone = '',
    this.geo,
    this.paused = false,
    this.gcash,
  });

  /// Reads a document from the `stores` collection. Missing fields fall back
  /// to safe defaults so one half-filled document can't break the list.
  ///
  /// Document shape:
  ///   name:     string  "Store 1"
  ///   category: string  "Drinks"
  ///   tile:     string  one of [storeTiles]' keys, e.g. "royal"
  ///   order:    number  position in lists, lowest first
  ///   image:    string  optional logo, a "data:image/…;base64,…" address
  ///   addons:   list    optional, [{group, name, price}]
  ///   categories:         list  optional, e.g. ["Food", "Beverages"]; two or
  ///                       more give the store page one main filter per category
  ///   sectionCategories:  map   optional, menu section or add-on group name ->
  ///                       the category it belongs to; names left out belong
  ///                       to every category
  ///   pickupNote:         string optional, terms to read before ordering,
  ///                       e.g. "Reserve at least 1–3 days ahead."
  ///   hours:              map   optional, {mon: {open: "08:00", close:
  ///                       "21:00"}, …}; a missing day is closed
  ///   prepMinutes:        number optional, usual prep time (default 15)
  ///   leadDays:           number optional, order at least this many days
  ///                       ahead (default 0)
  ///   address:            string optional, where to pick up
  ///   phone:              string optional, as typed
  ///   geo:                map    optional, the map pin {lat, lng}
  ///   paused:             bool   optional, true: not taking orders
  ///   gcash:              map    optional, {qr: {id, w, h, alt}, number,
  ///                       name}: how customers pay
  factory Store.fromMap(String id, Map<String, dynamic> data) {
    final order = data['order'];
    final prep = data['prepMinutes'];
    final lead = data['leadDays'];
    return Store(
      (data['name'] as String?)?.trim().isNotEmpty == true
          ? (data['name'] as String).trim()
          : 'Unnamed store',
      (data['category'] as String?) ?? '',
      storeTiles[data['tile']] ?? storeTiles['royal']!,
      id: id,
      order: order is num ? order.toInt() : 0,
      image: decodeImageAddress(data['image']),
      categories: {
        for (final c
            in (data['categories'] is List
                ? data['categories'] as List
                : const []))
          if (c is String && c.trim().isNotEmpty) c.trim(),
      }.toList(),
      sectionCategories: {
        if (data['sectionCategories'] is Map)
          for (final e in (data['sectionCategories'] as Map).entries)
            if (e.key is String && e.value is String)
              e.key as String: e.value as String,
      },
      note: data['pickupNote'] is String
          ? (data['pickupNote'] as String).trim()
          : '',
      hours: _hours(data['hours']),
      prepMinutes: prep is num && prep >= 1 ? prep.toInt() : 15,
      leadDays: lead is num && lead >= 0 ? lead.toInt() : 0,
      address: _trimmed(data['address']),
      phone: _trimmed(data['phone']),
      geo: _geo(data['geo']),
      paused: data['paused'] == true,
      gcash: _gcash(data['gcash']),
      addons: [
        for (final a
            in (data['addons'] is List ? data['addons'] as List : const []))
          if (a is Map && a['name'] is String)
            Addon(
              (a['group'] as String?) ?? '',
              a['name'] as String,
              a['price'] is num ? (a['price'] as num).toInt() : 0,
            ),
      ],
    );
  }

  /// Firestore document id; empty for placeholders.
  final String id;
  final String name;
  final String category;

  /// Top-left to bottom-right fill of the store's tile.
  final List<Color> colors;

  /// Position in lists, lowest first.
  final int order;

  /// The store's logo, if it has one.
  final Uint8List? image;

  /// Extras offered with its drinks.
  final List<Addon> addons;

  /// Every category the store is listed under (empty if it only has the
  /// free-text [category]). Two or more give the store page one filter each.
  final List<String> categories;

  /// Menu section or add-on group name -> its category. A name that is not
  /// here belongs to every category.
  final Map<String, String> sectionCategories;

  /// The category filter this copy stands for, when the store has several;
  /// null for the store as a whole.
  final String? focus;

  /// Terms a customer should read before ordering (reservations,
  /// downpayment, refunds); empty when the store has none.
  final String note;

  /// Opening hours by [DateTime.weekday] (1 = Monday); a missing day is
  /// closed. Null when the store hasn't set its hours.
  final Map<int, OpenHours>? hours;

  /// Usual minutes from order to ready.
  final int prepMinutes;

  /// Orders must be for at least this many days ahead (0: today is fine).
  final int leadDays;

  /// Where to pick up; empty when the store hasn't given one.
  final String address;

  /// The store's phone, as typed; empty when it has none.
  final String phone;

  /// The map pin, inside the Philippines; null without one.
  final ({double lat, double lng})? geo;

  /// The store has turned new orders away for now.
  final bool paused;

  /// How customers pay; null until the owner sets it up.
  final GcashInfo? gcash;

  /// What a card or page header says under the name.
  String get label => focus ?? category;

  /// Whether a menu section or add-on group belongs under this category.
  bool shows(String sectionOrGroup) {
    final f = focus;
    if (f == null) return true;
    final c = sectionCategories[sectionOrGroup];
    return c == null || c == f;
  }

  /// This store seen through one of its [categories]: same store, but its
  /// add-ons are cut down to that category (the menu is cut down by
  /// [shows]).
  Store forCategory(String category) => Store(
    name,
    this.category,
    colors,
    id: id,
    order: order,
    image: image,
    addons: [
      for (final a in addons)
        if (a.group.isEmpty ||
            sectionCategories[a.group] == null ||
            sectionCategories[a.group] == category)
          a,
    ],
    categories: categories,
    sectionCategories: sectionCategories,
    focus: category,
    note: note,
    hours: hours,
    prepMinutes: prepMinutes,
    leadDays: leadDays,
    address: address,
    phone: phone,
    geo: geo,
    paused: paused,
    gcash: gcash,
  );

  /// What the tile shows: the store's number if its name ends in one,
  /// otherwise its initial.
  String get badge {
    final last = name.split(' ').last;
    if (int.tryParse(last) != null) return last;
    return name.isEmpty ? '?' : name.characters.first.toUpperCase();
  }
}

/// The picture inside a "data:image/jpeg;base64,…" address, or null if the
/// value is missing or isn't one.
Uint8List? decodeImageAddress(Object? value) {
  if (value is! String || !value.startsWith('data:image/')) return null;
  final comma = value.indexOf(',');
  if (comma < 0) return null;
  try {
    final bytes = base64Decode(value.substring(comma + 1));
    return bytes.isEmpty ? null : bytes;
  } on FormatException {
    return null;
  }
}

// Tile fills from the logo: its blues, plus the burger's bun and lettuce.
const _royal = [Color(0xFF3F74CC), Color(0xFF1D4FA3)];
const _bun = [Color(0xFFEFA45A), Color(0xFFC9772C)];
const _navy = [Color(0xFF1A438C), Color(0xFF052965)];
const _sky = [Color(0xFF6A98E0), Color(0xFF3966BA)];
const _lettuce = [Color(0xFF78B04A), Color(0xFF4E8A2A)];

/// The tile fills a store document may name in its `tile` field.
const storeTiles = <String, List<Color>>{
  'royal': _royal,
  'bun': _bun,
  'navy': _navy,
  'sky': _sky,
  'lettuce': _lettuce,
};

/// Shown when Firebase isn't available (tests, unsupported platforms).
const placeholderStores = [
  Store('Store 1', 'Drinks', _royal, order: 1),
  Store('Store 2', 'Food', _bun, order: 2),
  Store('Store 3', 'Shops', _navy, order: 3),
  Store('Store 4', 'Retail', _sky, order: 4),
  Store('Store 5', 'Pharmacy', _lettuce, order: 5),
  Store('Store 6', 'Drinks', _royal, order: 6),
  Store('Store 7', 'Food', _bun, order: 7),
  Store('Store 8', 'Shops', _navy, order: 8),
  Store('Store 9', 'Retail', _sky, order: 9),
  Store('Store 10', 'Pharmacy', _lettuce, order: 10),
];
