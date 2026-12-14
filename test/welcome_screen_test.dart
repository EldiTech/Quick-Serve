import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/account/account.dart';
import 'package:quickserve/account/member_ticket.dart';
import 'package:quickserve/auth/welcome_screen.dart';
import 'package:quickserve/theme/app_theme.dart';

const _juan = AppUser(
  uid: 'u1abcdef',
  name: 'Juan dela Cruz',
  email: 'juan@example.com',
);

Widget _app(AppUser user, {bool reduceMotion = false}) => MaterialApp(
  theme: buildQuickServeTheme(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
    child: child!,
  ),
  home: WelcomeScreen(user: user),
);

/// How visible the Start ordering button is: the product of every opacity
/// above it.
double _buttonOpacity(WidgetTester tester) {
  var opacity = 1.0;
  for (final o in tester.widgetList<Opacity>(
    find.ancestor(
      of: find.text('Start ordering'),
      matching: find.byType(Opacity),
    ),
  )) {
    opacity *= o.opacity;
  }
  for (final f in tester.widgetList<FadeTransition>(
    find.ancestor(
      of: find.text('Start ordering'),
      matching: find.byType(FadeTransition),
    ),
  )) {
    opacity *= f.opacity.value;
  }
  return opacity;
}

void main() {
  testWidgets('greets the new member by first name', (tester) async {
    await tester.pumpWidget(_app(_juan));
    await tester.pump(const Duration(milliseconds: 1600));

    expect(find.text('Welcome to QuickServe,'), findsOneWidget);
    expect(find.text('Juan!'), findsOneWidget);
    expect(find.byType(MemberTicket), findsOneWidget);
    expect(_buttonOpacity(tester), 1.0);
  });

  testWidgets('points a new member to the confirmation link', (tester) async {
    await tester.pumpWidget(_app(_juan));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Your account is ready. Open the link we sent to juan@example.com '
        'to confirm your email.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a member already confirmed is not asked again', (tester) async {
    await tester.pumpWidget(_app(_juan.copyWith(emailVerified: true)));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Your account is ready. Order from any store with one account.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('link'), findsNothing);
  });

  testWidgets('the button is not there at the start, and cannot be tapped', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_juan));
    await tester.pump();

    expect(_buttonOpacity(tester), 0.0);
    final ignoring = tester
        .widgetList<IgnorePointer>(
          find.ancestor(
            of: find.text('Start ordering'),
            matching: find.byType(IgnorePointer),
          ),
        )
        .any((w) => w.ignoring);
    expect(ignoring, isTrue);
  });

  testWidgets('the entrance comes to rest', (tester) async {
    await tester.pumpWidget(_app(_juan));
    // Settles: nothing keeps moving for ever.
    await tester.pumpAndSettle();
    expect(_buttonOpacity(tester), 1.0);
  });

  testWidgets('with animations off it shows at once', (tester) async {
    await tester.pumpWidget(_app(_juan, reduceMotion: true));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Juan!'), findsOneWidget);
    expect(_buttonOpacity(tester), 1.0);
    // And nothing moves after that.
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a name-less member gets a one-line welcome', (tester) async {
    await tester.pumpWidget(
      _app(const AppUser(uid: 'u2abcdef', name: '', email: 'x@example.com')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Welcome to QuickServe!'), findsOneWidget);
    expect(find.text('Welcome to QuickServe,'), findsNothing);
  });
}
