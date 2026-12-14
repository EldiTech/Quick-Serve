import 'dart:developer' show Timeline;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:material_ui/material_ui.dart' show CircularProgressIndicator;
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:quickserve/main.dart' as app;
import 'package:quickserve/shell/app_shell.dart';
import 'package:quickserve/widgets/store_card.dart';

/// Measures, on a real device, what tapping "Order now" costs: every frame's
/// build and raster time from the tap until Home has its stores, and how
/// long until the shell and the stores first appear.
///
///   flutter drive --driver=test_driver/perf_driver.dart \
///     --target=integration_test/order_now_perf_test.dart [--profile]
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('Order now: frame timings on device', (tester) async {
    app.main();

    // Wait out the splash until the welcome screen offers the button.
    final orderNow = find.text('Order now');
    for (var i = 0; i < 300 && orderNow.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(orderNow, findsOneWidget);
    await tester.pumpAndSettle();
    await Future<void>.delayed(const Duration(seconds: 1));

    final frames = <FrameTiming>[];
    void collect(List<FrameTiming> t) => frames.addAll(t);
    SchedulerBinding.instance.addTimingsCallback(collect);

    final tapAt = Timeline.now;
    final clock = Stopwatch()..start();
    await tester.tap(orderNow);
    int? shellMs, storesMs;
    while (clock.elapsedMilliseconds < 20000) {
      await tester.pump(const Duration(milliseconds: 8));
      if (shellMs == null && find.byType(AppShell).evaluate().isNotEmpty) {
        shellMs = clock.elapsedMilliseconds;
      }
      if (find.byType(StoreCard).evaluate().isNotEmpty) {
        storesMs = clock.elapsedMilliseconds;
        break;
      }
    }
    await tester.pumpAndSettle();
    // Frame timings are reported in batches; let the last batch arrive.
    await Future<void>.delayed(const Duration(seconds: 2));
    SchedulerBinding.instance.removeTimingsCallback(collect);

    double ms(Duration d) => d.inMicroseconds / 1000;
    binding.reportData = {
      'shell_in_tree_ms': shellMs,
      'stores_visible_ms': storesMs,
      'home_at_end': find.byType(StoreCard).evaluate().isNotEmpty
          ? 'stores'
          : find.text('No stores yet.').evaluate().isNotEmpty
              ? 'empty'
              : find.textContaining("Couldn't load stores").evaluate().isNotEmpty
                  ? 'error'
                  : find.byType(CircularProgressIndicator).evaluate().isNotEmpty
                      ? 'loading'
                      : 'unknown',
      'frames': [
        for (final f in frames)
          {
            'starts_ms_after_tap':
                (f.timestampInMicroseconds(FramePhase.vsyncStart) - tapAt) / 1000,
            'build_ms': ms(f.buildDuration),
            'raster_ms': ms(f.rasterDuration),
            'total_ms': ms(f.totalSpan),
          },
      ],
    };
  });
}
