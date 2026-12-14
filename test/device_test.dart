import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:quickserve/device/device_services.dart';

/// A PNG of [width]×[height], every pixel [r], [g], [b], [a].
Uint8List _png(
  int width,
  int height, {
  int r = 0,
  int g = 0,
  int b = 0,
  int a = 255,
}) {
  final picture = img.Image(width: width, height: height, numChannels: 4);
  img.fill(picture, color: img.ColorRgba8(r, g, b, a));
  return img.encodePng(picture);
}

void main() {
  group('shrinkToJpeg', () {
    test('a wide picture is cut to 1600 pixels across, as a JPEG', () {
      final out = shrinkToJpeg(_png(3000, 1000, r: 255))!;
      expect(out.width, 1600);
      expect(out.height, 533);
      expect(out.jpeg.sublist(0, 2), [0xFF, 0xD8]);
      expect(out.jpeg.length, lessThanOrEqualTo(614400));
      final back = img.decodeJpg(out.jpeg)!;
      expect(back.width, 1600);
      expect(back.height, 533);
      expect(back.getPixel(800, 266).r, greaterThan(200)); // still red
    });

    test('a tall picture is cut to 1600 pixels high', () {
      final out = shrinkToJpeg(_png(1000, 3000))!;
      expect(out.width, 533);
      expect(out.height, 1600);
    });

    test('see-through parts turn white, not black', () {
      final picture = img.Image(width: 200, height: 200, numChannels: 4);
      img.fill(picture, color: img.ColorRgba8(0, 0, 0, 0));
      img.fillRect(
        picture,
        x1: 50,
        y1: 50,
        x2: 149,
        y2: 149,
        color: img.ColorRgba8(0, 0, 0, 255),
      );
      final out = shrinkToJpeg(img.encodePng(picture))!;
      final back = img.decodeJpg(out.jpeg)!;
      final corner = back.getPixel(5, 5);
      expect([
        corner.r,
        corner.g,
        corner.b,
      ], everyElement(greaterThanOrEqualTo(245)));
      final middle = back.getPixel(100, 100);
      expect([
        middle.r,
        middle.g,
        middle.b,
      ], everyElement(lessThanOrEqualTo(30)));
    });

    test('a small picture keeps its size', () {
      final out = shrinkToJpeg(_png(400, 300, g: 128))!;
      expect(out.width, 400);
      expect(out.height, 300);
    });

    test('something that is not a picture gives null', () {
      expect(shrinkToJpeg(Uint8List.fromList([1, 2, 3])), isNull);
    });

    test('a picture still too big at the lowest quality gives null', () {
      final random = Random(1);
      final noise = img.Image(width: 400, height: 400, numChannels: 4);
      for (final p in noise) {
        p
          ..r = random.nextInt(256)
          ..g = random.nextInt(256)
          ..b = random.nextInt(256)
          ..a = 255;
      }
      expect(shrinkToJpeg(img.encodePng(noise), maxBytes: 1000), isNull);
      // The same picture fits with the usual limit.
      expect(shrinkToJpeg(img.encodePng(noise)), isNotNull);
    });
  });

  group('links', () {
    test('mapsUri: the pin when there is one, else the address', () {
      expect(
        mapsUri(
          geo: (lat: 14.5995, lng: 120.9842),
          address: '12 Rizal St, Manila',
        ),
        Uri.https('www.google.com', '/maps/search/', {
          'api': '1',
          'query': '14.5995,120.9842',
        }),
      );
      expect(
        mapsUri(address: '12 Rizal St, Manila'),
        Uri.https('www.google.com', '/maps/search/', {
          'api': '1',
          'query': '12 Rizal St, Manila',
        }),
      );
    });

    test('telUri keeps only digits and +', () {
      expect(telUri('0917 123 4567'), Uri(scheme: 'tel', path: '09171234567'));
      expect(telUri('+63 917 123 4567').path, '+639171234567');
    });
  });

  test('formatPhone spaces out an 11-digit mobile number only', () {
    expect(formatPhone('09171234567'), '0917 123 4567');
    expect(formatPhone('8123-4567'), '8123-4567');
    expect(formatPhone('0917123456'), '0917123456');
  });
}
