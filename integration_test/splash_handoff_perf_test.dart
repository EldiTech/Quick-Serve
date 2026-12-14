import 'dart:developer' show Timeline;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:quickserve/main.dart' as app;
import 'package:quickserve/shell/app_shell.dart';

/// Measures, on a real device, the splash handing over to Home: every
/// frame's build and raster time around the moment the shell is pushed.
///
///   flutter drive --profile --driver=test_driver/perf_driver.dart \
///     --target=integration_test/splash_handoff_perf_test.dart
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('splash hand-off: frame timings on device', (tester) async {
    final frames = <FrameTiming>[];
    void collect(List<FrameTiming> t) => frames.addAll(t);
    SchedulerBinding.instance.addTimingsCallback(collect);

    app.main();
    // The splash first draws a hidden Home behind itself; the pushed Home
    // is the second one.
    int? hiddenAt, shellAt;
    final clock = Stopwatch()..start();
    while (clock.elapsedMilliseconds < 30000) {
      await tester.pump(const Duration(milliseconds: 8));
      final shells = find.byType(AppShell).evaluate().length;
      if (shells >= 1) hiddenAt ??= Timeline.now;
      if (shells >= 2) {
        shellAt = Timeline.now;
        break;
      }
    }
    expect(shellAt, isNotNull);
    await tester.pumpAndSettle();
    // Frame timings are reported in batches; let the last batch arrive.
    await Future<void>.delayed(const Duration(seconds: 2));
    SchedulerBinding.instance.removeTimingsCallback(collect);

    double ms(Duration d) => d.inMicroseconds / 1000;
    binding.reportData = {
      'hidden_home_ms_from_push': (hiddenAt! - shellAt!) / 1000,
      'frames': [
        for (final f in frames)
          {
            'ms_from_push':
                (f.timestampInMicroseconds(FramePhase.vsyncStart) - shellAt) /
                1000,
            'build_ms': ms(f.buildDuration),
            'raster_ms': ms(f.rasterDuration),
            'total_ms': ms(f.totalSpan),
          },
      ],
    };
  });
}
