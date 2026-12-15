import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/theme/transitions.dart';
import 'package:quickserve/widgets/plate_loader.dart';

import 'support/test_app.dart';

PlateLoaderState plate(WidgetTester t) =>
    t.state<PlateLoaderState>(find.byType(PlateLoader));

void main() {
  testWidgets('the plate turns while loading, then rests after the cap', (
    tester,
  ) async {
    await tester.pumpWidget(testApp(home: const Center(child: PlateLoader())));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pump(BrandMotion.loadingCap);
    expect(tester.hasRunningAnimations, isFalse);
    expect(plate(tester).showing, isTrue);
  });

  testWidgets('WaitingState: the words at once, the plate after 150 ms', (
    tester,
  ) async {
    await tester.pumpWidget(
      testApp(home: const WaitingState(text: 'Loading your order…')),
    );
    expect(find.text('Loading your order…'), findsOneWidget);
    expect(plate(tester).showing, isFalse);
    await tester.pump(const Duration(milliseconds: 200));
    expect(plate(tester).showing, isTrue);
  });

  testWidgets('reduce motion: a still plate', (tester) async {
    await tester.pumpWidget(
      testApp(
        reduceMotion: true,
        home: const WaitingState(text: 'Loading your order…'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(plate(tester).showing, isTrue);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('WaitingState fits a 100 px tall space', (tester) async {
    await tester.pumpWidget(
      testApp(
        home: const Center(
          child: SizedBox(
            height: 100,
            child: WaitingState(text: 'Loading your order…'),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
  });
}
