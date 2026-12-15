import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:quickserve/main.dart' as app;
import 'package:quickserve/shell/app_shell.dart';

/// Records a timeline from launch until the splash hands over to Home, to
/// see what startup work lands during the splash.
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
        // The splash first draws a hidden Home behind itself; the pushed
        // Home is the second one.
        final shells = find.byType(AppShell);
        for (var i = 0; i < 300 && shells.evaluate().length < 2; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(shells.evaluate().length, greaterThanOrEqualTo(2));
      },
      streams: const ['Dart', 'Embedder', 'GC'],
      reportKey: 'timeline',
    );
  });
}
