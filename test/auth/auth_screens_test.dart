import 'package:doodhdiary/features/auth/screens/change_password_screen.dart';
import 'package:doodhdiary/features/auth/screens/forgot_password_screen.dart';
import 'package:doodhdiary/features/auth/screens/verify_email_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget app(Widget child) => MaterialApp(home: child);

void main() {
  group('ForgotPasswordScreen', () {
    testWidgets('sends the reset link and confirms without saying if the '
        'account exists', (tester) async {
      final sent = <String>[];

      await tester.pumpWidget(app(ForgotPasswordScreen(
        initialEmail: ' owner@dairy.in ',
        sendReset: (email) async => sent.add(email),
      )));

      await tester.tap(find.byKey(const Key('sendReset')));
      await tester.pumpAndSettle();

      expect(sent, ['owner@dairy.in']);
      expect(find.textContaining('If an account exists'), findsOneWidget);
    });

    testWidgets('an unknown email gets the same reply (no account check)',
        (tester) async {
      await tester.pumpWidget(app(ForgotPasswordScreen(
        sendReset: (_) async =>
            throw FirebaseAuthException(code: 'user-not-found'),
      )));

      await tester.enterText(find.byType(TextField), 'nobody@dairy.in');
      await tester.tap(find.byKey(const Key('sendReset')));
      await tester.pumpAndSettle();

      expect(find.textContaining('If an account exists'), findsOneWidget);
    });

    testWidgets('an invalid email is refused before anything is sent',
        (tester) async {
      var calls = 0;

      await tester.pumpWidget(app(ForgotPasswordScreen(
        sendReset: (_) async => calls++,
      )));

      await tester.enterText(find.byType(TextField), 'owner');
      await tester.tap(find.byKey(const Key('sendReset')));
      await tester.pumpAndSettle();

      expect(calls, 0);
      expect(find.text('Please enter a valid email address.'), findsOneWidget);
    });

    testWidgets('no internet shows a clear error', (tester) async {
      await tester.pumpWidget(app(ForgotPasswordScreen(
        initialEmail: 'owner@dairy.in',
        sendReset: (_) async =>
            throw FirebaseAuthException(code: 'network-request-failed'),
      )));

      await tester.tap(find.byKey(const Key('sendReset')));
      await tester.pumpAndSettle();

      expect(find.text('Check your internet connection.'), findsOneWidget);
      expect(find.textContaining('If an account exists'), findsNothing);
    });
  });

  group('VerifyEmailScreen', () {
    testWidgets('resends the link', (tester) async {
      var resent = 0;

      await tester.pumpWidget(app(VerifyEmailScreen(
        email: 'owner@dairy.in',
        onResend: () async => resent++,
        onCheck: () async => false,
        onLogout: () async {},
      )));

      expect(find.textContaining('owner@dairy.in'), findsOneWidget);

      await tester.tap(find.byKey(const Key('resendVerification')));
      await tester.pumpAndSettle();

      expect(resent, 1);
      expect(find.text('Verification email sent.'), findsOneWidget);
    });

    testWidgets('says so when the email is still not verified',
        (tester) async {
      await tester.pumpWidget(app(VerifyEmailScreen(
        email: 'owner@dairy.in',
        onResend: () async {},
        onCheck: () async => false,
        onLogout: () async {},
      )));

      await tester.tap(find.byKey(const Key('checkVerification')));
      await tester.pumpAndSettle();

      expect(find.text('Your email is not verified yet. Open the link in '
          'the email, then try again.'), findsOneWidget);
    });

    testWidgets('logout is always available', (tester) async {
      var loggedOut = false;

      await tester.pumpWidget(app(VerifyEmailScreen(
        email: 'owner@dairy.in',
        onResend: () async {},
        onCheck: () async => false,
        onLogout: () async => loggedOut = true,
      )));

      await tester.tap(find.byKey(const Key('verifyLogout')));
      await tester.pumpAndSettle();

      expect(loggedOut, isTrue);
    });
  });

  group('ChangePasswordScreen', () {
    Future<void> fill(WidgetTester tester, String current, String next,
        String confirm) async {
      await tester.enterText(find.byKey(const Key('currentPassword')), current);
      await tester.enterText(find.byKey(const Key('newPassword')), next);
      await tester.enterText(find.byKey(const Key('confirmPassword')), confirm);
      await tester.tap(find.byKey(const Key('savePassword')));
      await tester.pumpAndSettle();
    }

    testWidgets('changes the password and closes', (tester) async {
      final changes = <List<String>>[];

      await tester.pumpWidget(app(Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ChangePasswordScreen(
                  changePassword: (c, n) async => changes.add([c, n]),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await fill(tester, 'Old2026x', 'Dairy2026', 'Dairy2026');

      expect(changes, [
        ['Old2026x', 'Dairy2026'],
      ]);
      expect(find.byType(ChangePasswordScreen), findsNothing);
      expect(find.text('Password changed.'), findsOneWidget);
    });

    testWidgets('a weak or mismatched password is refused locally',
        (tester) async {
      var calls = 0;

      await tester.pumpWidget(app(ChangePasswordScreen(
        changePassword: (_, _) async => calls++,
      )));

      await fill(tester, 'Old2026x', 'short', 'short');
      expect(find.text('Use at least 8 characters, with a letter and a '
          'number.'), findsOneWidget);

      await fill(tester, 'Old2026x', 'Dairy2026', 'Dairy2027');
      expect(find.text('The new passwords do not match.'), findsOneWidget);

      expect(calls, 0);
    });

    testWidgets('a wrong current password shows a clear error',
        (tester) async {
      await tester.pumpWidget(app(ChangePasswordScreen(
        changePassword: (_, _) async =>
            throw FirebaseAuthException(code: 'invalid-credential'),
      )));

      await fill(tester, 'Wrong2026', 'Dairy2026', 'Dairy2026');

      expect(find.text('Your current password is incorrect.'), findsOneWidget);
      expect(find.byType(ChangePasswordScreen), findsOneWidget);
    });
  });
}
