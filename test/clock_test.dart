import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/common/clock.dart';

Widget _showNow() => Builder(
  builder: (context) => Text(
    ClockScope.nowOf(context).toIso8601String(),
    textDirection: TextDirection.ltr,
  ),
);

void main() {
  testWidgets('a ticking clock shows the new time after a tick', (
    tester,
  ) async {
    var t = DateTime.utc(2026, 12, 15, 2, 0);
    await tester.pumpWidget(
      ClockScope(
        now: () => t,
        tick: const Duration(seconds: 30),
        child: _showNow(),
      ),
    );
    expect(find.text('2026-12-15T02:00:00.000Z'), findsOneWidget);

    t = DateTime.utc(2026, 12, 15, 2, 1);
    await tester.pump(const Duration(seconds: 29));
    expect(find.text('2026-12-15T02:00:00.000Z'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('2026-12-15T02:01:00.000Z'), findsOneWidget);
  });

  testWidgets('a clock with no tick never rebuilds by itself', (tester) async {
    var t = DateTime.utc(2026, 12, 15, 2, 0);
    await tester.pumpWidget(
      ClockScope(now: () => t, tick: null, child: _showNow()),
    );
    t = DateTime.utc(2026, 12, 15, 3, 0);
    await tester.pump(const Duration(minutes: 5));
    expect(find.text('2026-12-15T02:00:00.000Z'), findsOneWidget);
  });

  testWidgets('without a scope, it is the real time', (tester) async {
    late DateTime shown;
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          shown = ClockScope.nowOf(context);
          return const SizedBox();
        },
      ),
    );
    expect(DateTime.now().difference(shown).inSeconds.abs(), lessThan(5));
  });
}
