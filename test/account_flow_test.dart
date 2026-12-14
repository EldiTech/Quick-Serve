import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quickserve/about/about_page.dart';
import 'package:quickserve/account/account.dart';
import 'package:quickserve/account/member_ticket.dart';
import 'package:quickserve/account/profile_screen.dart';
import 'package:quickserve/auth/forgot_password_screen.dart';
import 'package:quickserve/auth/login_screen.dart';
import 'package:quickserve/auth/sign_up_screen.dart';
import 'package:quickserve/auth/welcome_screen.dart';
import 'package:quickserve/home/home_screen.dart';
import 'package:quickserve/shell/app_shell.dart';
import 'package:quickserve/theme/app_theme.dart';

import 'support/fake_accounts.dart';

Widget _app(AccountRepository repo, {Widget? home}) => AccountScope(
  repository: repo,
  child: MaterialApp(
    theme: buildQuickServeTheme(),
    home: home ?? const AppShell(initialTab: AppTab.account),
  ),
);

Finder _field(String label) => find.widgetWithText(TextFormField, label);

Finder _navLabel(String label) =>
    find.widgetWithText(NavigationDestination, label);

Future<void> _pumpTall(WidgetTester tester, Widget app) async {
  await tester.binding.setSurfaceSize(const Size(500, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

void main() {
  group('Log in', () {
    testWidgets('logging in turns the Log In tab into your profile', (
      tester,
    ) async {
      final repo = FakeAccountRepository()
        ..addAccount(
          name: 'Ana Santos',
          email: 'ana@example.com',
          password: 'secret-pass',
        );
      await _pumpTall(tester, _app(repo));

      await tester.enterText(_field('Email'), 'ana@example.com');
      await tester.enterText(_field('Password'), 'secret-pass');
      await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
      await tester.pumpAndSettle();

      expect(find.byType(LoginScreen), findsNothing);
      expect(find.byType(ProfileScreen), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(MemberTicket),
          matching: find.text('Ana Santos'),
        ),
        findsOneWidget,
      );
      expect(_navLabel('Profile'), findsOneWidget);
      expect(_navLabel('Log In'), findsNothing);
    });

    testWidgets('a failed log in says why and keeps the form', (tester) async {
      final repo = FakeAccountRepository()
        ..addAccount(
          name: 'Ana Santos',
          email: 'ana@example.com',
          password: 'secret-pass',
        );
      await _pumpTall(tester, _app(repo));

      await tester.enterText(_field('Email'), 'ana@example.com');
      await tester.enterText(_field('Password'), 'not-it');
      await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
      await tester.pumpAndSettle();

      expect(find.textContaining("don't match"), findsOneWidget);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(repo.currentUser, isNull);
    });
  });

  group('Create an account', () {
    Future<void> openSignUp(
      WidgetTester tester,
      FakeAccountRepository repo,
    ) async {
      await _pumpTall(tester, _app(repo));
      await tester.tap(find.widgetWithText(TextButton, 'Create an account'));
      await tester.pumpAndSettle();
      expect(find.byType(SignUpScreen), findsOneWidget);
    }

    Future<void> fillForm(WidgetTester tester) async {
      await tester.enterText(_field('Full name'), 'Juan dela Cruz');
      await tester.enterText(_field('Email'), 'juan@example.com');
      await tester.enterText(_field('Phone number'), '0917 123 4567');
      await tester.enterText(_field('Password'), 'long-enough-1');
    }

    Future<void> tapCreate(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
      await tester.pumpAndSettle();
    }

    testWidgets('the form sits inside the ticket', (tester) async {
      await openSignUp(tester, FakeAccountRepository());

      final ticket = find.byType(FormTicket);
      expect(ticket, findsOneWidget);
      expect(
        find.descendant(of: ticket, matching: find.byType(TextFormField)),
        findsNWidgets(4),
      );
      expect(
        find.descendant(
          of: ticket,
          matching: find.widgetWithText(FilledButton, 'Create account'),
        ),
        findsOneWidget,
      );
      expect(
        find.text("We'll email you a link to confirm your address."),
        findsOneWidget,
      );
    });

    testWidgets(
      'signing up creates the account, emails a link and welcomes you',
      (tester) async {
        final repo = FakeAccountRepository();
        await openSignUp(tester, repo);
        await fillForm(tester);
        await tapCreate(tester);

        expect(repo.hasAccount('juan@example.com'), isTrue);
        expect(repo.currentUser!.name, 'Juan dela Cruz');
        expect(repo.currentUser!.phone, '0917 123 4567');
        // Confirmed later, from the emailed link.
        expect(repo.currentUser!.emailVerified, isFalse);
        expect(repo.verificationLinksSent, 1);

        expect(find.byType(SignUpScreen), findsNothing);
        expect(find.byType(WelcomeScreen), findsOneWidget);
        expect(find.text('Juan!'), findsOneWidget);
        expect(
          find.textContaining('Open the link we sent to juan@example.com'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'a sign-up page closed mid-send leaves the page under it alone',
      (tester) async {
        // As at checkout: signing in there takes the customer back to it,
        // and the sign-up page closes before its own work is done.
        final repo = FakeAccountRepository()..signUpHold = Completer<void>();
        await openSignUp(tester, repo);
        await fillForm(tester);
        await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
        await tester.pump();
        Navigator.of(tester.element(find.byType(SignUpScreen))).pop();
        await tester.pump();
        repo.signUpHold!.complete();
        await tester.pumpAndSettle();
        expect(find.byType(WelcomeScreen), findsNothing);
        expect(find.byType(AppShell), findsOneWidget);
      },
    );

    testWidgets(
      'Start ordering lands on Home, which asks to confirm the email',
      (tester) async {
        final repo = FakeAccountRepository();
        await openSignUp(tester, repo);
        await fillForm(tester);
        await tapCreate(tester);

        await tester.tap(find.widgetWithText(FilledButton, 'Start ordering'));
        await tester.pumpAndSettle();
        expect(find.byType(WelcomeScreen), findsNothing);
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(_navLabel('Profile'), findsOneWidget);
        expect(find.text('Confirm your email'), findsOneWidget);
      },
    );

    testWidgets('Back on the welcome screen also lands on Home', (
      tester,
    ) async {
      final repo = FakeAccountRepository();
      await openSignUp(tester, repo);
      await fillForm(tester);
      await tapCreate(tester);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(WelcomeScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('a short password is turned away before anything is sent', (
      tester,
    ) async {
      final repo = FakeAccountRepository();
      await openSignUp(tester, repo);

      await tester.enterText(_field('Full name'), 'Juan dela Cruz');
      await tester.enterText(_field('Email'), 'juan@example.com');
      await tester.enterText(_field('Phone number'), '0917 123 4567');
      await tester.enterText(_field('Password'), 'short');
      await tapCreate(tester);

      expect(repo.hasAccount('juan@example.com'), isFalse);
      expect(find.byType(SignUpScreen), findsOneWidget);
      expect(find.textContaining('at least 8'), findsWidgets);
    });

    testWidgets('a phone number is required to create an account', (
      tester,
    ) async {
      final repo = FakeAccountRepository();
      await openSignUp(tester, repo);

      await tester.enterText(_field('Full name'), 'Juan dela Cruz');
      await tester.enterText(_field('Email'), 'juan@example.com');
      await tester.enterText(_field('Password'), 'long-enough-1');
      await tapCreate(tester);

      expect(repo.hasAccount('juan@example.com'), isFalse);
      expect(find.byType(SignUpScreen), findsOneWidget);
      expect(find.text('Enter your phone number'), findsOneWidget);

      // Letters are no good either.
      await tester.enterText(_field('Phone number'), 'call me');
      await tapCreate(tester);
      expect(repo.hasAccount('juan@example.com'), isFalse);
      expect(find.textContaining('Use numbers only'), findsOneWidget);
    });

    testWidgets('an email that is taken is flagged on the email field', (
      tester,
    ) async {
      final repo = FakeAccountRepository()
        ..addAccount(
          name: 'Ana Santos',
          email: 'ana@example.com',
          password: 'secret-pass',
        );
      await openSignUp(tester, repo);

      await tester.enterText(_field('Full name'), 'Another Ana');
      await tester.enterText(_field('Email'), 'ana@example.com');
      await tester.enterText(_field('Phone number'), '0917 123 4567');
      await tester.enterText(_field('Password'), 'long-enough-1');
      await tapCreate(tester);

      final emailField = tester.widget<TextField>(
        find.descendant(of: _field('Email'), matching: find.byType(TextField)),
      );
      expect(emailField.decoration?.errorText, contains('already an account'));
      expect(find.byType(SignUpScreen), findsOneWidget);
      expect(repo.verificationLinksSent, 0);
    });

    testWidgets(
      'logging in later with the email still unconfirmed asks again on Home',
      (tester) async {
        final repo = FakeAccountRepository()
          ..addAccount(
            name: 'Juan dela Cruz',
            email: 'juan@example.com',
            password: 'long-enough-1',
            verified: false,
          );
        await _pumpTall(tester, _app(repo));

        await tester.enterText(_field('Email'), 'juan@example.com');
        await tester.enterText(_field('Password'), 'long-enough-1');
        await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
        await tester.pumpAndSettle();
        await tester.tap(_navLabel('Home'));
        await tester.pumpAndSettle();

        expect(find.text('Confirm your email'), findsOneWidget);
        expect(
          find.text('Open the link we sent to juan@example.com.'),
          findsOneWidget,
        );
      },
    );
  });

  testWidgets('forgot password sends a link and says where it went', (
    tester,
  ) async {
    final repo = FakeAccountRepository();
    await _pumpTall(tester, _app(repo));

    await tester.enterText(_field('Email'), 'ana@example.com');
    await tester.tap(find.widgetWithText(TextButton, 'Forgot password?'));
    await tester.pumpAndSettle();
    expect(find.byType(ForgotPasswordScreen), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Send link'));
    await tester.pumpAndSettle();

    expect(repo.resetLinksSentTo, ['ana@example.com']);
    expect(find.text('Check your email'), findsOneWidget);
    expect(find.textContaining('ana@example.com'), findsOneWidget);
  });

  group('Profile', () {
    testWidgets('log out returns to the Log In form', (tester) async {
      final repo = FakeAccountRepository.signedIn();
      await _pumpTall(tester, _app(repo));
      expect(find.byType(ProfileScreen), findsOneWidget);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Log out'));
      await tester.pumpAndSettle();

      expect(repo.currentUser, isNull);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(_navLabel('Log In'), findsOneWidget);
    });

    testWidgets('your phone number is edited in a sheet and saved', (
      tester,
    ) async {
      final repo = FakeAccountRepository.signedIn();
      await _pumpTall(tester, _app(repo));

      await tester.tap(find.text('Add a phone number'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Phone number'), '0917 123 4567');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(repo.currentUser!.phone, '0917 123 4567');
      expect(find.text('0917 123 4567'), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('a phone number with letters in it is not saved', (
      tester,
    ) async {
      final repo = FakeAccountRepository.signedIn();
      await _pumpTall(tester, _app(repo));

      await tester.tap(find.text('Add a phone number'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Phone number'), 'call me');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(repo.currentUser!.phone, '');
      expect(find.byType(BottomSheet), findsOneWidget);
    });

    testWidgets('an unconfirmed email can send the link again', (tester) async {
      final repo = FakeAccountRepository.signedIn(verified: false);
      await _pumpTall(tester, _app(repo));

      await tester.tap(find.widgetWithText(TextButton, 'Verify'));
      await tester.pumpAndSettle();

      expect(repo.verificationLinksSent, 1);
    });

    testWidgets(
      'an email confirmed elsewhere shows as verified after Check again',
      (tester) async {
        final repo = FakeAccountRepository.signedIn(verified: false);
        await _pumpTall(tester, _app(repo));
        expect(find.text('Not confirmed yet'), findsOneWidget);

        // The link is opened in another window: the app isn't told.
        repo.confirmEmailElsewhere('ana@example.com');
        await tester.pumpAndSettle();
        expect(find.text('Not confirmed yet'), findsOneWidget);

        await tester.tap(find.widgetWithText(TextButton, 'Check again'));
        await tester.pumpAndSettle();

        // The confirmed badge is a tick with no words.
        expect(find.byIcon(Icons.verified_rounded), findsOneWidget);
        expect(find.text('Not confirmed yet'), findsNothing);
      },
    );

    testWidgets('changing your password checks the current one first', (
      tester,
    ) async {
      final repo = FakeAccountRepository.signedIn(password: 'secret-pass');
      await _pumpTall(tester, _app(repo));

      await tester.tap(find.text('Change password'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Current password'), 'wrong-one');
      await tester.enterText(_field('New password'), 'brand-new-pass');
      await tester.tap(find.widgetWithText(FilledButton, 'Update password'));
      await tester.pumpAndSettle();
      expect(repo.passwordOf('ana@example.com'), 'secret-pass');
      expect(find.textContaining("isn't right"), findsOneWidget);

      await tester.enterText(_field('Current password'), 'secret-pass');
      await tester.tap(find.widgetWithText(FilledButton, 'Update password'));
      await tester.pumpAndSettle();
      expect(repo.passwordOf('ana@example.com'), 'brand-new-pass');
      expect(find.byType(ProfileScreen), findsOneWidget);
    });

    testWidgets('deleting your account needs your password', (tester) async {
      final repo = FakeAccountRepository.signedIn(password: 'secret-pass');
      await _pumpTall(tester, _app(repo));

      // Below the "Your store" section, so it sits under the bottom bar.
      final delete = find.widgetWithText(TextButton, 'Delete account');
      await tester.scrollUntilVisible(delete, 200);
      await tester.pumpAndSettle();
      await tester.tap(delete);
      await tester.pumpAndSettle();
      final dialog = find.byType(Dialog);
      expect(dialog, findsOneWidget);

      await tester.enterText(
        find.descendant(of: dialog, matching: find.byType(TextField)),
        'wrong-one',
      );
      await tester.tap(
        find.descendant(
          of: dialog,
          matching: find.widgetWithText(FilledButton, 'Delete'),
        ),
      );
      await tester.pumpAndSettle();
      expect(repo.currentUser, isNotNull);
      expect(find.textContaining("isn't right"), findsOneWidget);

      await tester.enterText(
        find.descendant(of: dialog, matching: find.byType(TextField)),
        'secret-pass',
      );
      await tester.tap(
        find.descendant(
          of: dialog,
          matching: find.widgetWithText(FilledButton, 'Delete'),
        ),
      );
      await tester.pumpAndSettle();
      expect(repo.currentUser, isNull);
      expect(repo.hasAccount('ana@example.com'), isFalse);
      expect(find.byType(LoginScreen), findsOneWidget);
    });
  });

  group('About QuickServe', () {
    testWidgets('Profile opens About QuickServe, with the version', (
      tester,
    ) async {
      final repo = FakeAccountRepository.signedIn();
      await _pumpTall(tester, _app(repo));

      final row = find.text('About QuickServe');
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();

      expect(find.byType(AboutPage), findsOneWidget);
      expect(find.text('Version'), findsOneWidget);
    });

    testWidgets('the Log In screen opens About QuickServe too', (
      tester,
    ) async {
      final repo = FakeAccountRepository();
      await _pumpTall(tester, _app(repo));

      await tester.tap(find.widgetWithText(TextButton, 'About QuickServe'));
      await tester.pumpAndSettle();

      expect(find.byType(AboutPage), findsOneWidget);
      expect(find.text('Version'), findsOneWidget);
    });
  });

  group('Signed in elsewhere in the app', () {
    testWidgets('Home greets you by first name and drops the log-in nudge', (
      tester,
    ) async {
      final repo = FakeAccountRepository.signedIn(name: 'Ana Santos');
      await _pumpTall(tester, _app(repo, home: const AppShell()));

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('Hello, Ana!'), findsOneWidget);
      expect(find.text('Log in for faster checkout'), findsNothing);
      expect(find.text('Guest'), findsNothing);
      expect(find.text('Confirm your email'), findsNothing);
    });

    testWidgets(
      'Home asks a new member to confirm their email, and resends the link',
      (tester) async {
        final repo = FakeAccountRepository.signedIn(verified: false);
        await _pumpTall(tester, _app(repo, home: const AppShell()));

        expect(find.text('Confirm your email'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Resend'));
        await tester.pumpAndSettle();

        expect(repo.verificationLinksSent, 1);
      },
    );

    testWidgets('coming back to the app on Home picks up a confirmed email', (
      tester,
    ) async {
      final repo = FakeAccountRepository.signedIn(verified: false);
      await _pumpTall(tester, _app(repo, home: const AppShell()));
      expect(find.text('Confirm your email'), findsOneWidget);

      // Confirmed in the inbox, then back to the app, never opening Profile.
      repo.confirmEmailElsewhere('ana@example.com');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('Confirm your email'), findsNothing);
    });
  });
}
