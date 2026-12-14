import 'package:flutter_test/flutter_test.dart';
import 'package:quickserve/stores/product_data.dart';
import 'package:quickserve/stores/store_data.dart';

void main() {
  test('choice groups: all but Size, in order, with defaults', () {
    final p = Product.fromMap('x', {
      'name': 'Latte',
      'price': 89,
      'optionGroups': [
        {
          'name': 'Size',
          'min': 1,
          'max': 1,
          'options': [
            {'name': 'Medium', 'price': 89},
          ],
        },
        {
          'name': 'Sugar',
          'min': 1,
          'max': 1,
          'options': [
            {'name': '0%', 'price': 0},
            {'name': '50%', 'price': 0, 'default': true},
          ],
        },
        {
          'name': 'Extras',
          'min': 0,
          'max': 9,
          'options': [
            {'name': 'Shot', 'price': 20},
          ],
        },
        {'name': 'Empty', 'options': []},
      ],
    });
    expect(p.sizes.single.name, 'Medium');
    expect(p.choiceGroups.map((g) => g.name), ['Sugar', 'Extras']);
    expect(p.choiceGroups[0].required, isTrue);
    expect(p.choiceGroups[0].single, isTrue);
    expect(p.choiceGroups[0].options[1].isDefault, isTrue);
    expect(p.choiceGroups[1].max, 1); // clamped to its 1 option
    expect(p.choiceGroups[1].required, isFalse);
  });

  test(
    'store pickup settings: hours by weekday, defaults, bad days dropped',
    () {
      final s = Store.fromMap('w', {
        'name': 'West Side',
        'leadDays': 1,
        'hours': {
          'mon': {'open': '08:00', 'close': '21:00'},
          'tue': {'open': '21:00', 'close': '08:00'}, // close before open
          'wed': {'open': 'noon', 'close': '20:00'}, // bad time
        },
      });
      expect(s.hours!.keys, [DateTime.monday]);
      expect(s.hours![DateTime.monday]!.open, 480);
      expect(s.hours![DateTime.monday]!.close, 1260);
      expect(s.prepMinutes, 15);
      expect(s.leadDays, 1);
      expect(Store.fromMap('n', {'name': 'N'}).hours, isNull);
      expect(
        Store.fromMap('n', {
          'name': 'N',
          'hours': {
            'mon': {'open': 'x', 'close': 'y'},
          },
        }).hours,
        isNull,
      );
      final bad = Store.fromMap('n', {
        'name': 'N',
        'prepMinutes': 0,
        'leadDays': -2,
      });
      expect(bad.prepMinutes, 15);
      expect(bad.leadDays, 0);
      expect(
        Store.fromMap('n', {'name': 'N', 'prepMinutes': 25}).prepMinutes,
        25,
      );
      expect(s.forCategory('Food').leadDays, 1);
      expect(s.forCategory('Food').hours, s.hours);
    },
  );

  group('store details', () {
    Store read(Map<String, dynamic> extra) =>
        Store.fromMap('drip-and-co', {'name': 'Drip & Co', ...extra});

    const gcash = {
      'qr': {'id': 'qr1', 'w': 600, 'h': 600, 'alt': 'GCash QR for Drip & Co'},
      'number': '09171234567',
      'name': '  Juan D.  ',
    };

    test('the address is trimmed and the phone is kept as typed', () {
      final s = read({'address': '  12 Rizal St  ', 'phone': '0917 123 4567'});
      expect(s.address, '12 Rizal St');
      expect(s.phone, '0917 123 4567');
      expect(read({}).address, '');
      expect(read({}).phone, '');
      expect(read({'address': 12, 'phone': null}).address, '');
    });

    test('a map pin inside the Philippines is kept; one outside is not', () {
      expect(
        read({
          'geo': {'lat': 14.5995, 'lng': 120.9842},
        }).geo,
        (lat: 14.5995, lng: 120.9842),
      );
      expect(
        read({
          'geo': {'lat': 40.0, 'lng': 120.0},
        }).geo,
        isNull,
      );
      expect(
        read({
          'geo': {'lat': 14.6, 'lng': 130.0},
        }).geo,
        isNull,
      );
      expect(
        read({
          'geo': {'lat': '14.6', 'lng': 120.9},
        }).geo,
        isNull,
      );
      expect(read({}).geo, isNull);
    });

    test('paused only when it is true', () {
      expect(read({'paused': true}).paused, isTrue);
      expect(read({'paused': 'yes'}).paused, isFalse);
      expect(read({}).paused, isFalse);
    });

    test('GCash details need a QR, an 09 number and a name', () {
      expect(
        read({'gcash': gcash}).gcash,
        const GcashInfo(
          qrImageId: 'qr1',
          number: '09171234567',
          name: 'Juan D.',
        ),
      );
      expect(
        read({
          'gcash': {...gcash, 'number': '0917123'},
        }).gcash,
        isNull,
      );
      expect(
        read({
          'gcash': {...gcash}..remove('qr'),
        }).gcash,
        isNull,
      );
      expect(
        read({
          'gcash': {
            ...gcash,
            'qr': {'id': ''},
          },
        }).gcash,
        isNull,
      );
      expect(
        read({
          'gcash': {...gcash, 'name': '   '},
        }).gcash,
        isNull,
      );
      expect(
        read({
          'gcash': {...gcash, 'name': 'x' * 61},
        }).gcash,
        isNull,
      );
      expect(read({}).gcash, isNull);
    });

    test('forCategory keeps all five details', () {
      final s = read({
        'address': '12 Rizal St',
        'phone': '09171234567',
        'geo': {'lat': 14.5995, 'lng': 120.9842},
        'paused': true,
        'gcash': gcash,
      }).forCategory('Food');
      expect(s.address, '12 Rizal St');
      expect(s.phone, '09171234567');
      expect(s.geo, (lat: 14.5995, lng: 120.9842));
      expect(s.paused, isTrue);
      expect(s.gcash?.qrImageId, 'qr1');
    });
  });
}
