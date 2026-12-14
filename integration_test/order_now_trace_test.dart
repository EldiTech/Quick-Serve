import 'package:flutter/rendering.dart' show debugProfileLayoutsEnabled;
import 'package:flutter/widgets.dart' show debugProfileBuildsEnabled;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:quickserve/main.dart' as app;

/// Records a timeline of tapping "Order now", with every widget build and
/// layout named, to see where the first frame of the new page goes.
///
///   flutter drive --profile --driver=test_driver/perf_driver.dart \
///     --target=integration_test/order_now_trace_test.dart
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('Order now: where the first frame goes', (tester) async {
    app.main();
    final orderNow = find.text('Order now');
    for (var i = 0; i < 300 && orderNow.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(orderNow, findsOneWidget);
    await tester.pumpAndSettle();
    await Future<void>.delayed(const Duration(seconds: 1));

    debugProfileBuildsEnabled = true;
    debugProfileLayoutsEnabled = true;
    await binding.traceAction(
      () async {
        await tester.tap(orderNow);
        for (var i = 0; i < 45; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      },
      streams: const ['Dart', 'Embedder', 'GC'],
      reportKey: 'timeline',
    );
    debugProfileBuildsEnabled = false;
    debugProfileLayoutsEnabled = false;
  });
}
