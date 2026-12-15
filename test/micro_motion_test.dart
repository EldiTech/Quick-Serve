import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/theme/transitions.dart';
import 'package:quickserve/widgets/micro_motion.dart';

import 'support/test_app.dart';

double scaleOf(WidgetTester t) => t
    .widget<AnimatedScale>(
      find.descendant(
        of: find.byType(PressScale),
        matching: find.byType(AnimatedScale),
      ),
    )
    .scale;

Widget pressable({VoidCallback? onPressed}) => Center(
  child: PressScale(
    child: FilledButton(onPressed: onPressed ?? () {}, child: const Text('Go')),
  ),
);

/// A value the test changes, shown through a [BumpOnChange].
class _Bumper extends StatefulWidget {
  const _Bumper();

  @override
  State<_Bumper> createState() => _BumperState();
}

class _BumperState extends State<_Bumper> {
  int value = 1;

  void change(int to) => setState(() => value = to);

  @override
  Widget build(BuildContext context) =>
      Center(child: BumpOnChange(value: value, child: const Text('bag')));
}

/// A button that pushes a page holding a [PlayOnce] which records every `t`
/// it is built with; [notifier] rebuilds the page without replacing it.
Widget launcher(ValueNotifier<int> notifier, List<double> seen) => Builder(
  builder: (context) => Center(
    child: FilledButton(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ValueListenableBuilder<int>(
            valueListenable: notifier,
            builder: (_, _, _) => PlayOnce(
              duration: BrandMotion.scene,
              builder: (_, t) {
                seen.add(t);
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
      child: const Text('Open'),
    ),
  ),
);

void main() {
  testWidgets('PressScale shrinks while held and the tap still works', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(testApp(home: pressable(onPressed: () => taps++)));
    final finger = await tester.startGesture(tester.getCenter(find.text('Go')));
    await tester.pump(BrandMotion.press);
    expect(scaleOf(tester), BrandMotion.pressScale);
    await finger.up();
    await tester.pumpAndSettle();
    expect(scaleOf(tester), 1.0);
    expect(taps, 1);
  });

  testWidgets('PressScale lets go when the finger moves to scroll', (
    tester,
  ) async {
    await tester.pumpWidget(testApp(home: pressable()));
    final finger = await tester.startGesture(tester.getCenter(find.text('Go')));
    await tester.pump();
    expect(scaleOf(tester), BrandMotion.pressScale);
    await finger.moveBy(const Offset(0, 30));
    await tester.pump();
    expect(scaleOf(tester), 1.0);
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('PressScale stays still with reduce motion', (tester) async {
    await tester.pumpWidget(testApp(reduceMotion: true, home: pressable()));
    final finger = await tester.startGesture(tester.getCenter(find.text('Go')));
    await tester.pump();
    expect(scaleOf(tester), 1.0);
    await finger.up();
    await tester.pumpAndSettle();
  });

  testWidgets('BumpOnChange hops only when the value changes', (tester) async {
    await tester.pumpWidget(testApp(home: const _Bumper()));
    final bumper = tester.state<_BumperState>(find.byType(_Bumper));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);

    bumper.change(2);
    await tester.pump();
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);

    bumper.change(2);
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('BumpOnChange does nothing with reduce motion', (tester) async {
    await tester.pumpWidget(testApp(reduceMotion: true, home: const _Bumper()));
    tester.state<_BumperState>(find.byType(_Bumper)).change(2);
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('PlayOnce waits for its page, plays once, then rests', (
    tester,
  ) async {
    final notifier = ValueNotifier(0);
    addTearDown(notifier.dispose);
    final seen = <double>[];
    await tester.pumpWidget(testApp(home: launcher(notifier, seen)));

    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(BrandMotion.page ~/ 2);
    expect(seen.last, 0);

    await tester.pumpAndSettle();
    expect(seen.last, 1.0);

    seen.clear();
    notifier.value++;
    await tester.pump(BrandMotion.scene);
    expect(seen, isNotEmpty);
    expect(seen.every((t) => t == 1.0), isTrue);
  });

  testWidgets('PlayOnce shows the end at once with reduce motion', (
    tester,
  ) async {
    final notifier = ValueNotifier(0);
    addTearDown(notifier.dispose);
    final seen = <double>[];
    await tester.pumpWidget(
      testApp(reduceMotion: true, home: launcher(notifier, seen)),
    );

    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(seen.first, 1.0);

    await tester.pumpAndSettle();
    expect(seen.every((t) => t == 1.0), isTrue);
  });
}
