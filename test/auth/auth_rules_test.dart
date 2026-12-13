import 'package:doodhdiary/features/auth/services/auth_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('sessionStage', () {
    test('every role must verify the email before any data loads', () {
      expect(
        AuthRules.sessionStage(isAnonymous: false, emailVerified: false),
        SessionStage.verifyEmail,
      );
    });

    test('a verified email login goes on to load the profile', () {
      expect(
        AuthRules.sessionStage(isAnonymous: false, emailVerified: true),
        SessionStage.loadProfile,
      );
    });

    test('an old code-login (anonymous) customer must set an email first',
        () {
      expect(
        AuthRules.sessionStage(isAnonymous: true, emailVerified: false),
        SessionStage.setEmail,
      );
    });
  });

  group('rolesOf', () {
    test('a single-role login keeps working unchanged', () {
      expect(
        AuthRules.rolesOf({'role': 'customer', 'userId': 'c1'}),
        {'customer': 'c1'},
      );
    });

    test('extra roles are added, the main role first', () {
      final roles = AuthRules.rolesOf({
        'role': 'customer',
        'userId': 'c1',
        'roles': {'milkman': 'm1'},
      });
      expect(roles, {'customer': 'c1', 'milkman': 'm1'});
      expect(roles.keys.first, 'customer');
    });

    test('the main role cannot be overridden or set to an unknown role', () {
      expect(
        AuthRules.rolesOf({
          'role': 'customer',
          'userId': 'c1',
          'roles': {'customer': 'x', 'admin': 'a', 'milkman': ''},
        }),
        {'customer': 'c1'},
      );
    });

    test('a missing or broken member record has no roles', () {
      expect(AuthRules.rolesOf(null), isEmpty);
      expect(AuthRules.rolesOf({'role': 'owner'}), isEmpty);
    });
  });

  group('newPasswordError', () {
    test('accepts a password with 8+ characters, a letter and a number', () {
      expect(AuthRules.newPasswordError('old-pass1', 'Dairy2026', 'Dairy2026'),
          isNull);
    });

    test('rejects an empty current password', () {
      expect(AuthRules.newPasswordError('', 'Dairy2026', 'Dairy2026'),
          'Enter your current password.');
    });

    test('rejects a short password', () {
      expect(AuthRules.newPasswordError('old', 'Ab1', 'Ab1'),
          'Use at least 8 characters, with a letter and a number.');
    });

    test('rejects a password without a number or without a letter', () {
      expect(AuthRules.newPasswordError('old', 'onlyletters', 'onlyletters'),
          'Use at least 8 characters, with a letter and a number.');
      expect(AuthRules.newPasswordError('old', '12345678', '12345678'),
          'Use at least 8 characters, with a letter and a number.');
    });

    test('rejects a confirmation that does not match', () {
      expect(AuthRules.newPasswordError('old', 'Dairy2026', 'Dairy2027'),
          'The new passwords do not match.');
    });

    test('rejects reusing the current password', () {
      expect(AuthRules.newPasswordError('Dairy2026', 'Dairy2026', 'Dairy2026'),
          'Choose a password different from the current one.');
    });
  });

  group('validEmail', () {
    test('needs text on both sides of @ and a dot in the domain', () {
      expect(AuthRules.validEmail('owner@dairy.in'), isTrue);
      expect(AuthRules.validEmail(' owner@dairy.in '), isTrue);
      expect(AuthRules.validEmail('owner@'), isFalse);
      expect(AuthRules.validEmail('owner'), isFalse);
      expect(AuthRules.validEmail('owner@dairy'), isFalse);
    });
  });
}
