import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image/image.dart' as img;
import 'package:quickserve/stores/store_data.dart';

/// An order document as the app sends it: Ana's Iced Latte ×1 (₱98) and
/// Chicken Rice ×1 (₱88) from Drip & Co, ₱186, for Tue 15 Dec 2026 2:30 PM
/// in Manila. `payment: null` leaves the payment out (a part-1 order); a
/// null [updatedAt] leaves that out too, and a null [chat] (no messages
/// yet) the chat counts.
Map<String, dynamic> sampleOrder({
  String uid = 'user1abc',
  String storeId = 'drip-and-co',
  String storeName = 'Drip & Co',
  String status = 'sent',
  Map<String, Object?>? payment = const {'state': 'due'},
  DateTime? pickupAt,
  DateTime? createdAt,
  DateTime? updatedAt,
  String? reason,
  Map<String, Object?>? chat,
}) => {
  'uid': uid,
  'storeId': storeId,
  'storeName': storeName,
  'customer': {'name': 'Ana Santos', 'phone': '09171234567'},
  'items': [
    {
      'productId': 'latte',
      'name': 'Iced Latte',
      'qty': 1,
      'unitPrice': 98,
      'lineTotal': 98,
      'note': '',
      'size': null,
      'choices': <Object?>[],
      'addons': <Object?>[],
    },
    {
      'productId': 'rice',
      'name': 'Chicken Rice',
      'qty': 1,
      'unitPrice': 88,
      'lineTotal': 88,
      'note': '',
      'size': null,
      'choices': <Object?>[],
      'addons': <Object?>[],
    },
  ],
  'total': 186,
  'pickup': {
    'asap': false,
    'at': Timestamp.fromDate(pickupAt ?? DateTime.utc(2026, 12, 15, 6, 30)),
  },
  'termsAccepted': false,
  'status': status,
  'payment': ?payment,
  'reason': ?reason,
  'chat': ?chat,
  'createdAt': Timestamp.fromDate(
    createdAt ?? DateTime.utc(2026, 12, 15, 1, 30),
  ),
  if (updatedAt != null) 'updatedAt': Timestamp.fromDate(updatedAt),
};

/// Drip & Co with everything filled in: hours 7:00 AM to 9:00 PM every day,
/// the address, phone and pin, 15 minutes' prep, and GCash.
Store sampleStore({
  bool gcash = true,
  bool paused = false,
  bool hours = true,
}) => Store(
  'Drip & Co',
  'Drinks',
  storeTiles['royal']!,
  id: 'drip-and-co',
  hours: hours
      ? {for (var d = 1; d <= 7; d++) d: const OpenHours(420, 1260)}
      : null,
  prepMinutes: 15,
  address: '12 Rizal St, Manila',
  phone: '09171234567',
  geo: (lat: 14.5995, lng: 120.9842),
  paused: paused,
  gcash: gcash
      ? const GcashInfo(
          qrImageId: 'qr1',
          number: '09171234567',
          name: 'Juan D.',
        )
      : null,
);

/// A 4×4 white JPEG.
Uint8List tinyJpeg() {
  final picture = img.Image(width: 4, height: 4);
  img.fill(picture, color: img.ColorRgb8(255, 255, 255));
  return img.encodeJpg(picture);
}
