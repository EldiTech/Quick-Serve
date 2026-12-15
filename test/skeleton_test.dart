import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/theme/transitions.dart';
import 'package:quickserve/widgets/skeleton.dart';

import 'support/test_app.dart';

ShimmerState shimmer(WidgetTester t) =>
    t.state<ShimmerState>(find.byType(Shimmer));

Widget bones({bool reduce = false}) => testApp(
  reduceMotion: reduce,
  home: const Shimmer(
    child: Column(
      children: [
        Bone(width: 120, height: 16),
        Bone(height: 12),
      ],
    ),
  ),
);

/// Counts how often it is painted.
class _CountingPainter extends CustomPainter {
  int paints = 0;

  @override
  void paint(Canvas canvas, Size size) => paints++;

  @override
  bool shouldRepaint(_CountingPainter old) => false;
}

void main() {
  testWidgets(
    'nothing in a placeholder is painted before the delay, not even its card',
    (tester) async {
      final card = _CountingPainter();
      await tester.pumpWidget(
        testApp(
          home: Shimmer(
            child: CustomPaint(painter: card, size: const Size(120, 40)),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(card.paints, 0);
      await tester.pump(const Duration(milliseconds: 100));
      expect(card.paints, greaterThan(0));
    },
  );

  testWidgets(
    'bones stay hidden for the first 150 ms, then show with a moving light',
    (tester) async {
      await tester.pumpWidget(bones());
      await tester.pump(const Duration(milliseconds: 100));
      expect(shimmer(tester).showing, isFalse);
      await tester.pump(const Duration(milliseconds: 100));
      expect(shimmer(tester).showing, isTrue);
      final before = shimmer(tester).band;
      expect(before, isNotNull);
      await tester.pump(const Duration(milliseconds: 300));
      expect(shimmer(tester).band, isNot(before));
    },
  );

  testWidgets('the light stops after the loading cap and the bones stay', (
    tester,
  ) async {
    await tester.pumpWidget(bones());
    await tester.pump(BrandMotion.loadingCap + const Duration(milliseconds: 100));
    expect(tester.hasRunningAnimations, isFalse);
    expect(shimmer(tester).showing, isTrue);
    expect(shimmer(tester).band, isNull);
  });

  testWidgets('taking the placeholder away stops its animation', (
    tester,
  ) async {
    // Swapped inside one app: rebuilding the whole test app would run the
    // app's own theme animation.
    final loading = ValueNotifier(true);
    addTearDown(loading.dispose);
    await tester.pumpWidget(
      testApp(
        home: ValueListenableBuilder<bool>(
          valueListenable: loading,
          builder: (_, on, _) => on
              ? const Shimmer(child: Bone(width: 120, height: 16))
              : const SizedBox(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.hasRunningAnimations, isTrue);
    loading.value = false;
    await tester.pump();
    expect(find.byType(Shimmer), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('reduce motion: still bones, nothing running after the delay', (
    tester,
  ) async {
    await tester.pumpWidget(bones(reduce: true));
    await tester.pump(const Duration(milliseconds: 200));
    expect(shimmer(tester).showing, isTrue);
    expect(shimmer(tester).band, isNull);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('screen readers hear nothing from a placeholder', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      testApp(home: const Shimmer(child: Text('hidden words'))),
    );
    expect(find.bySemanticsLabel('hidden words'), findsNothing);
    semantics.dispose();
  });
}
