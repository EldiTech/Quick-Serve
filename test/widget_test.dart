import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/auth/login_screen.dart';
import 'package:quickserve/home/home_screen.dart';
import 'package:quickserve/loading/loading_screen.dart';
import 'package:quickserve/main.dart';
import 'package:quickserve/orders/orders_tab.dart';
import 'package:quickserve/shell/app_shell.dart';
import 'package:quickserve/splash/splash_screen.dart';
import 'package:quickserve/stores/stores_screen.dart';
import 'package:quickserve/theme/app_theme.dart';
import 'package:quickserve/theme/brand.dart';
import 'package:quickserve/widgets/brand_progress_bar.dart';
import 'package:quickserve/widgets/loading_label.dart';
import 'package:quickserve/widgets/store_card.dart';

void main() {
  testWidgets('splash plays, then goes straight to Home', (tester) async {
    await tester.pumpWidget(const QuickServeApp());
    expect(find.byType(SplashScreen), findsOneWidget);

    // Let the logo asset decode (real async work, outside the fake clock).
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();

    // Mid-intro: still on the splash, with the loading bar and label.
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.byType(SplashScreen), findsOneWidget);
    expect(find.byType(AppShell), findsNothing);
    expect(find.byType(BrandProgressBar), findsOneWidget);
    expect(find.byType(LoadingLabel), findsOneWidget);
    expect(find.text('One System. Multiple Stores.'), findsOneWidget);

    // Run out the intro, the hold, and the route transition.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    await tester.pumpAndSettle();

    expect(find.byType(SplashScreen), findsNothing);
    expect(find.byType(AppShell), findsOneWidget);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Hello, guest!'), findsOneWidget);
    for (final label in ['Home', 'Stores', 'Orders', 'Log In']) {
      expect(find.widgetWithText(NavigationDestination, label), findsOneWidget);
    }
  });

  testWidgets('splash hands its logo to Home', (tester) async {
    await tester.pumpWidget(const QuickServeApp());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();

    // Play the intro and hold, until Home starts to arrive. (Behind the
    // splash, a hidden copy of Home is drawn ahead of time: the arriving
    // Home is the second.)
    for (
      var i = 0;
      i < 200 && find.byType(HomeScreen).evaluate().length < 2;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    // By then the splash has cleared its tagline and bar.
    expect(find.text('One System. Multiple Stores.'), findsNothing);
    expect(find.byType(BrandProgressBar), findsNothing);

    // Mid hand-off: both screens are up and the logo is in flight. The
    // hidden copy's logo is no hero, so it can't take part.
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(SplashScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNWidgets(2));
    final logoHeroes = find.byWidgetPredicate(
      (w) => w is Hero && w.tag == Brand.logoHeroTag,
    );
    expect(
      logoHeroes.evaluate().where(
        (e) => e.findAncestorWidgetOfExactType<HeroMode>()?.enabled ?? true,
      ),
      hasLength(2),
    );

    await tester.pumpAndSettle();
    expect(find.byType(SplashScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('bottom nav switches tabs; Back returns to Home first', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 4000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildQuickServeTheme(), home: const AppShell()),
    );

    Future<void> openTab(String label) async {
      await tester.tap(find.widgetWithText(NavigationDestination, label));
      await tester.pumpAndSettle();
    }

    await openTab('Stores');
    expect(find.byType(StoresScreen), findsOneWidget);
    expect(find.byType(StoreCard), findsNWidgets(10));

    await openTab('Orders');
    expect(find.byType(OrdersTab), findsOneWidget);
    expect(find.text('Log in to see your orders'), findsOneWidget);

    await openTab('Log In');
    expect(find.byType(LoginScreen), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.pump();
    expect(find.text('Enter your email address'), findsOneWidget);

    // System Back from a tab goes to Home rather than leaving the app.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Hello, guest!'), findsOneWidget);

    // Home's "See all" jumps to the Stores tab.
    await tester.tap(find.text('See all'));
    await tester.pumpAndSettle();
    expect(find.text('10 stores available'), findsOneWidget);
  });

  testWidgets("a guest's Orders tab sends them to Log In", (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 4000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildQuickServeTheme(), home: const AppShell()),
    );

    await tester.tap(find.widgetWithText(NavigationDestination, 'Orders'));
    await tester.pumpAndSettle();
    expect(find.text('Log in to see your orders'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(OrdersTab), findsNothing);
  });

  testWidgets('switching tabs cross-fades and keeps each tab alive', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 4000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildQuickServeTheme(), home: const AppShell()),
    );

    // Type into the login form, then leave the tab.
    await tester.tap(find.widgetWithText(NavigationDestination, 'Log In'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'a@b.c',
    );

    await tester.tap(find.widgetWithText(NavigationDestination, 'Stores'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    // Mid-switch both tabs are painted.
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(StoresScreen), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byType(StoresScreen), findsOneWidget);

    // Back on Log In, the typed email is still there.
    await tester.tap(find.widgetWithText(NavigationDestination, 'Log In'));
    await tester.pumpAndSettle();
    expect(find.text('a@b.c'), findsOneWidget);
  });

  testWidgets('opening the shell builds only the tab it opens on', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: buildQuickServeTheme(), home: const AppShell()),
    );

    // Hidden tabs cost the opening frame nothing until they're first shown.
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(StoresScreen, skipOffstage: false), findsNothing);
    expect(find.byType(OrdersTab, skipOffstage: false), findsNothing);
    expect(find.byType(LoginScreen, skipOffstage: false), findsNothing);

    // Once shown, a tab stays built after you leave it.
    await tester.tap(find.widgetWithText(NavigationDestination, 'Orders'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Home'));
    await tester.pumpAndSettle();
    expect(find.byType(OrdersTab, skipOffstage: false), findsOneWidget);
    expect(find.byType(StoresScreen, skipOffstage: false), findsNothing);
  });

  testWidgets('loading screen shows its message and animates', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildQuickServeTheme(),
        home: const LoadingScreen(message: 'Fetching stores'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.bySemanticsLabel('Fetching stores…'), findsOneWidget);
    expect(find.byType(BrandProgressBar), findsOneWidget);

    // Still animating, without errors, a few frames later.
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('loading screen holds still when animations are disabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildQuickServeTheme(),
        home: const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: LoadingScreen(progress: 0.5),
        ),
      ),
    );
    // Nothing repeats, so the tree settles.
    await tester.pumpAndSettle();
    expect(find.byType(LoadingScreen), findsOneWidget);
  });
}
