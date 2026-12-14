import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:quickserve/main.dart' as app;

/// Records a timeline from launch until the welcome screen offers
/// "Order now", to see what startup work lands during the splash.
///
///   flutter drive --profile --no-dds --driver=test_driver/perf_driver.dart \
///     --target=integration_test/startup_trace_test.dart
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('startup: what lands during the splash', (tester) async {
    await binding.traceAction(
      () async {
        app.main();
        final orderNow = find.text('Order now');
        for (var i = 0; i < 300 && orderNow.evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(orderNow, findsOneWidget);
      },
      streams: const ['Dart', 'Embedder', 'GC'],
      reportKey: 'timeline',
    );
  });
}
