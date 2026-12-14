import 'dart:developer' show Timeline;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:quickserve/main.dart' as app;
import 'package:quickserve/shell/app_shell.dart';

/// Records a timeline of the splash handing over to Home, to see what the
/// raster thread spends the hand-off frames on.
///
///   flutter drive --profile --no-dds --driver=test_driver/perf_driver.dart \
///     --target=integration_test/splash_handoff_trace_test.dart
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('splash hand-off: timeline', (tester) async {
    await binding.traceAction(
      () async {
        app.main();
        final shell = find.byType(AppShell);
        for (var i = 0; i < 3000 && shell.evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 8));
        }
        expect(shell, findsOneWidget);
        Timeline.instantSync('handoff: shell in tree');
        for (var i = 0; i < 90; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      },
      streams: const ['Dart', 'Embedder', 'GC'],
      reportKey: 'timeline',
    );
  });
}
