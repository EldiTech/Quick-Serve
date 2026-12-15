import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickserve/about/about_screen.dart';

void main() {
  test("About shows the app's version from pubspec.yaml", () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*([0-9.]+)',
      multiLine: true,
    ).firstMatch(pubspec)?[1];
    expect(version, isNotNull);
    expect(AboutScreen.version, version);
  });
}
