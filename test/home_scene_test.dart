import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/home/home_screen.dart';
import 'package:quickserve/shell/app_shell.dart';
import 'package:quickserve/widgets/street_scene_art.dart';

import 'support/fake_accounts.dart';
import 'support/fake_stores.dart';
import 'support/sample_orders.dart';
import 'support/test_app.dart';

double progressOf(WidgetTester t) =>
    (t
                .widget<CustomPaint>(
                  find.descendant(
                    of: find.byType(HomeStreetScene),
                    matching: find.byType(CustomPaint),
                  ),
                )
                .painter!
            as StreetScenePainter)
        .progress;

/// A phone [size] wide and tall, at 3x.
void _phone(WidgetTester tester, [Size size = const Size(390, 844)]) {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

FakeStoreRepository _oneStore() => FakeStoreRepository(stores: [sampleStore()]);

Finder _tab(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

Future<void> _scrollToStreet(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byType(HomeStreetScene),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the street plays once after Home arrives, then rests', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(
      testApp(home: const HomeScreen(), stores: _oneStore()),
    );
    await tester.pump();
    expect(progressOf(tester), lessThan(1));

    await tester.pumpAndSettle();
    expect(progressOf(tester), 1);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('switching tabs and coming back does not replay it', (
    tester,
  ) async {
    _phone(tester);
    // Signed in, so no nudge card pushes the street below the bar.
    await tester.pumpWidget(
      testApp(
        home: const AppShell(),
        accounts: FakeAccountRepository.signedIn(verified: true),
        stores: _oneStore(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(_tab('Stores'));
    await tester.pumpAndSettle();
    await tester.tap(_tab('Home'));
    await tester.pump();
    expect(progressOf(tester), 1);
  });

  testWidgets('reduce motion: the finished street at once', (tester) async {
    _phone(tester);
    await tester.pumpWidget(
      testApp(
        home: const HomeScreen(),
        stores: _oneStore(),
        reduceMotion: true,
      ),
    );
    await tester.pump();
    expect(progressOf(tester), 1);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('on a 390×844 phone it ends just above the bottom bar', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(
      testApp(
        home: const AppShell(),
        accounts: FakeAccountRepository.signedIn(verified: true),
        stores: _oneStore(),
      ),
    );
    await tester.pumpAndSettle();

    final scene = tester.getRect(find.byType(HomeStreetScene));
    final nav = tester.getRect(find.byType(NavigationBar));
    expect(scene.bottom, lessThanOrEqualTo(nav.top));
    expect(nav.top - scene.bottom, lessThanOrEqualTo(16));
  });

  testWidgets(
    'small phone 360×640 as a guest: the street comes after the nudge card',
    (tester) async {
      _phone(tester, const Size(360, 640));
      await tester.pumpWidget(
        testApp(home: const AppShell(), stores: _oneStore()),
      );
      await tester.pumpAndSettle();
      await _scrollToStreet(tester);

      final scene = tester.getRect(find.byType(HomeStreetScene));
      final nudge = tester.getRect(find.text('Log in for faster checkout'));
      expect(scene.top, greaterThan(nudge.bottom));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('large text (2.0): nothing overflows on Home', (tester) async {
    _phone(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      testApp(home: const AppShell(), stores: _oneStore()),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await _scrollToStreet(tester);
    expect(tester.takeException(), isNull);
  });
}
