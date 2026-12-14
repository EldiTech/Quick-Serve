import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/stores/open_status.dart';
import 'package:quickserve/stores/store_data.dart';

const _colors = [Color(0xFF3F74CC), Color(0xFF1D4FA3)];

/// 7:00 AM to 9:00 PM every day.
Store _drip({bool paused = false}) => Store(
  'Drip & Co',
  'Drinks',
  _colors,
  id: 'drip-and-co',
  hours: {for (var d = 1; d <= 7; d++) d: const OpenHours(420, 1260)},
  paused: paused,
);

/// 10:00 AM to 9:00 PM, Tuesday to Sunday; closed Mondays.
final _papa = Store(
  "Papa Chef's",
  'Food',
  _colors,
  id: 'papa-chefs',
  hours: {for (var d = 2; d <= 7; d++) d: const OpenHours(600, 1260)},
);

void main() {
  group('Drip & Co, 7:00 AM to 9:00 PM every day', () {
    test('Tue 10:00 in Manila: open, closes 9:00 PM', () {
      final now = DateTime.utc(2026, 12, 15, 2, 0);
      expect(openStatus(_drip(), now), 'Open · closes 9:00 PM');
      expect(isOpenNow(_drip(), now), isTrue);
    });

    test('Tue 05:00 in Manila: opens later today', () {
      final now = DateTime.utc(2026, 12, 14, 21, 0);
      expect(openStatus(_drip(), now), 'Closed · opens 7:00 AM');
      expect(isOpenNow(_drip(), now), isFalse);
    });

    test('Tue 21:00 in Manila: closing time is closed; opens Wed', () {
      final now = DateTime.utc(2026, 12, 15, 13, 0);
      expect(openStatus(_drip(), now), 'Closed · opens Wed 7:00 AM');
      expect(isOpenNow(_drip(), now), isFalse);
    });

    test('Tue 00:30 in Manila is Tuesday, whatever the phone says', () {
      // A phone on UTC sees Monday 16:30 here, when Drip & Co is open.
      final now = DateTime.utc(2026, 12, 14, 16, 30);
      expect(openStatus(_drip(), now), 'Closed · opens 7:00 AM');
      expect(isOpenNow(_drip(), now), isFalse);
    });

    test('opening time itself is open', () {
      final now = DateTime.utc(2026, 12, 14, 23, 0); // Tue 07:00
      expect(openStatus(_drip(), now), 'Open · closes 9:00 PM');
      expect(isOpenNow(_drip(), now), isTrue);
    });
  });

  test("Papa Chef's, closed Mondays: Mon 22:00 says it opens Tue", () {
    final now = DateTime.utc(2026, 12, 14, 14, 0);
    expect(openStatus(_papa, now), 'Closed · opens Tue 10:00 AM');
    expect(isOpenNow(_papa, now), isFalse);
  });

  test("Papa Chef's on a Monday morning opens the next day", () {
    final now = DateTime.utc(2026, 12, 14, 1, 0); // Mon 09:00
    expect(openStatus(_papa, now), 'Closed · opens Tue 10:00 AM');
  });

  test('a store open one day a week, after closing, opens next week', () {
    final once = Store(
      'Once',
      'Food',
      _colors,
      hours: const {DateTime.tuesday: OpenHours(600, 660)},
    );
    final now = DateTime.utc(2026, 12, 15, 4, 0); // Tue 12:00
    expect(openStatus(once, now), 'Closed · opens Tue 10:00 AM');
  });

  test('no hours: nothing to say', () {
    const store = Store('No hours', 'Food', _colors);
    final now = DateTime.utc(2026, 12, 15, 2, 0);
    expect(openStatus(store, now), isNull);
    expect(isOpenNow(store, now), isFalse);
  });

  test('paused: not taking orders right now', () {
    final now = DateTime.utc(2026, 12, 15, 2, 0);
    expect(openStatus(_drip(paused: true), now), 'Not taking orders right now');
  });
}
