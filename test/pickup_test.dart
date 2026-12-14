import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/order/pickup.dart';
import 'package:quickserve/stores/store_data.dart';

const _colors = [Color(0xFF3F74CC), Color(0xFF1D4FA3)];

Store _store({
  Map<int, OpenHours>? hours,
  int leadDays = 0,
  int prep = 15,
  bool everyDay = true,
}) => Store(
  'Shop',
  'Food',
  _colors,
  id: 'shop',
  hours:
      hours ??
      (everyDay
          ? {for (var d = 1; d <= 7; d++) d: const OpenHours(480, 1260)}
          : null),
  leadDays: leadDays,
  prepMinutes: prep,
);

/// Manila wall time as the instant it is: Manila is UTC+8.
DateTime _manila(int y, int m, int d, int h, int min) =>
    DateTime.utc(y, m, d, h, min).subtract(const Duration(hours: 8));

void main() {
  // Tuesday 15 Dec 2026, 1:07 PM in Manila.
  final lunch = _manila(2026, 12, 15, 13, 7);

  test('open now: ASAP is offered and today runs 1:30 PM to 8:30 PM', () {
    final store = _store();
    expect(asapAvailable(store, lunch), isTrue);
    expect(asapTime(store, lunch), lunch.add(const Duration(minutes: 15)));
    final days = pickupDays(store, lunch);
    expect(dayLabel(days.first.day, lunch), 'Today');
    expect(timeLabel(days.first.slots.first), '1:30 PM');
    expect(timeLabel(days.first.slots.last), '8:30 PM');
    expect(days.length, 8);
  });

  test('near closing: no ASAP, and tomorrow starts at 8:15 AM', () {
    final late = _manila(2026, 12, 15, 20, 50);
    final store = _store();
    expect(asapAvailable(store, late), isFalse);
    final days = pickupDays(store, late);
    expect(dayLabel(days.first.day, late), 'Tomorrow');
    expect(timeLabel(days.first.slots.first), '8:15 AM');
  });

  test('a store that needs a day of notice', () {
    final store = _store(leadDays: 1);
    expect(asapAvailable(store, lunch), isFalse);
    final days = pickupDays(store, lunch);
    expect(dayLabel(days.first.day, lunch), 'Tomorrow');
    expect(days.length, 8);
    expect(dayLabel(days.last.day, lunch), 'Wed 23 Dec');
  });

  test('closed days are left out', () {
    final store = _store(
      hours: {
        for (var d = 1; d <= 7; d++)
          if (d != DateTime.wednesday) d: const OpenHours(480, 1260),
      },
    );
    final days = pickupDays(store, lunch);
    expect(days.any((d) => d.day.weekday == DateTime.wednesday), isFalse);
    expect(days.length, 7);
  });

  test('no hours set: nothing to offer', () {
    final store = _store(everyDay: false);
    expect(pickupDays(store, lunch), isEmpty);
    expect(asapAvailable(store, lunch), isFalse);
  });

  test('before opening: ASAP is off, today starts at opening + prep', () {
    final early = _manila(2026, 12, 15, 6, 0);
    final store = _store();
    expect(asapAvailable(store, early), isFalse);
    expect(timeLabel(pickupDays(store, early).first.slots.first), '8:15 AM');
  });

  test(
    "a phone in another time zone at 00:30 Manila: today is Manila's day",
    () {
      final now = DateTime.utc(2026, 12, 15, 16, 30); // 00:30 Wed 16 Dec Manila
      final days = pickupDays(_store(), now);
      expect(dayLabel(days.first.day, now), 'Today');
      expect(days.first.day.day, 16);
      expect(days.first.day.weekday, DateTime.wednesday);
      expect(timeLabel(days.first.slots.first), '8:15 AM');
      // 8:15 AM Manila on the 16th is 00:15 UTC on the 16th.
      expect(days.first.slots.first, DateTime.utc(2026, 12, 16, 0, 15));
    },
  );

  test('labels', () {
    expect(timeLabel(DateTime.utc(2026, 12, 15, 4, 0)), '12:00 PM');
    expect(timeLabel(DateTime.utc(2026, 12, 15, 16, 5)), '12:05 AM');
  });
}
