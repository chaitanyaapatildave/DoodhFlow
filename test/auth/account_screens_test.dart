import 'package:doodhdiary/features/auth/screens/choose_role_screen.dart';
import 'package:doodhdiary/features/auth/screens/set_email_password_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget app(Widget child) => MaterialApp(home: child);

void main() {
  group('SetEmailPasswordScreen', () {
    Future<void> fill(WidgetTester tester, String email, String a, String b) async {
      await tester.enterText(find.byKey(const Key('newEmail')), email);
      await tester.enterText(find.byKey(const Key('newPassword')), a);
      await tester.enterText(find.byKey(const Key('confirmPassword')), b);
      await tester.tap(find.byKey(const Key('saveEmailLogin')));
      await tester.pumpAndSettle();
    }

    testWidgets('links the email and password, then reports success',
        (tester) async {
      final calls = <String>[];
      var done = false;
      await tester.pumpWidget(app(SetEmailPasswordScreen(
        link: ({required email, required password}) async =>
            calls.add('$email|$password'),
        onDone: () => done = true,
        onLogout: () {},
      )));

      await fill(tester, ' Amit@Example.com ', 'Dairy2026', 'Dairy2026');

      expect(calls, ['amit@example.com|Dairy2026']);
      expect(done, isTrue);
    });

    testWidgets('a bad email or weak / mismatched password is not sent',
        (tester) async {
      var called = false;
      await tester.pumpWidget(app(SetEmailPasswordScreen(
        link: ({required email, required password}) async => called = true,
        onDone: () {},
        onLogout: () {},
      )));

      await fill(tester, 'amit', 'short', 'other');
      expect(called, isFalse);
      expect(find.text('Please enter a valid email address.'), findsOneWidget);
      expect(find.text('Use at least 8 characters, with a letter and a number.'),
          findsOneWidget);

      await fill(tester, 'amit@example.com', 'Dairy2026', 'Dairy2027');
      expect(called, isFalse);
      expect(find.text('The passwords do not match.'), findsOneWidget);
    });

    testWidgets('a refused email shows the reason and stays', (tester) async {
      await tester.pumpWidget(app(SetEmailPasswordScreen(
        link: ({required email, required password}) async =>
            throw StateError('This email already has a DoodhFlow login. '
                'Use another email, or ask your dairy for help.'),
        onDone: () {},
        onLogout: () {},
      )));

      await fill(tester, 'amit@example.com', 'Dairy2026', 'Dairy2026');
      expect(find.textContaining('already has a DoodhFlow login'),
          findsOneWidget);
    });
  });

  group('ChooseRoleScreen', () {
    testWidgets('shows only the roles this login has and returns the choice',
        (tester) async {
      String? picked;
      await tester.pumpWidget(app(ChooseRoleScreen(
        name: 'Rahul Patil',
        roles: const ['customer', 'milkman'],
        onChoose: (r) => picked = r,
        onLogout: () {},
      )));

      expect(find.textContaining('Rahul Patil'), findsOneWidget);
      expect(find.byKey(const Key('role-customer')), findsOneWidget);
      expect(find.byKey(const Key('role-milkman')), findsOneWidget);
      expect(find.byKey(const Key('role-owner')), findsNothing);

      await tester.tap(find.byKey(const Key('role-milkman')));
      await tester.pump();
      expect(picked, 'milkman');
    });
  });
}
