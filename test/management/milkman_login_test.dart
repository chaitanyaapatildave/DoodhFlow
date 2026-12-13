import 'dart:math';

import 'package:doodhdiary/features/management/services/milkman_login_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('linkDocuments', () {
    final docs = MilkmanLoginService.linkDocuments(
      businessId: 'dairy_1',
      milkmanId: 'milkman_2',
      authUid: 'uid_9',
      email: ' Ravi@Dairy.in ',
      timestamp: 'NOW',
    );

    test('writes exactly the member entry, the user link and the index', () {
      expect(docs.keys.toSet(), {
        'businesses/dairy_1/members/uid_9',
        'businesses/dairy_1/users/milkman_2',
        'userBusinesses/uid_9',
      });
    });

    test('member entry grants only the milkman role, for this milkman', () {
      expect(docs['businesses/dairy_1/members/uid_9'], {
        'businessId': 'dairy_1',
        'userId': 'milkman_2',
        'role': 'milkman',
        'status': 'active',
      });
    });

    test('user record is linked to the new login with a tidy email', () {
      expect(docs['businesses/dairy_1/users/milkman_2'], {
        'authUid': 'uid_9',
        'authLinked': true,
        'email': 'ravi@dairy.in',
        'updatedAt': 'NOW',
      });
    });

    test('dairy index points the login to this dairy only', () {
      expect(docs['userBusinesses/uid_9'], {'businessId': 'dairy_1'});
    });
  });

  group('customer logins', () {
    final docs = MilkmanLoginService.linkDocuments(
      businessId: 'dairy_1',
      milkmanId: 'reg_R1',
      authUid: 'uid_c',
      email: 'amit@example.com',
      timestamp: 'NOW',
      role: 'customer',
    );

    test('a customer login grants only the customer role', () {
      expect(docs['businesses/dairy_1/members/uid_c']!['role'], 'customer');
      expect(docs['businesses/dairy_1/members/uid_c']!['userId'], 'reg_R1');
    });

    test('the owner role can never be given', () {
      expect(
        () => MilkmanLoginService.linkDocuments(businessId: 'd',
            milkmanId: 'x', authUid: 'u', email: 'a@b.in', timestamp: 0,
            role: 'owner'),
        throwsArgumentError,
      );
    });
  });

  group('role invites (email already has a login)', () {
    test('one invite id per dairy, role and profile', () {
      expect(MilkmanLoginService.inviteId('dairy_1', 'milkman', 'milkman_2'),
          'dairy_1_milkman_milkman_2');
    });

    test('invite document has exactly the fields the rules accept', () {
      final d = MilkmanLoginService.inviteDocument(
        businessId: 'dairy_1', role: 'customer', userId: 'reg_R1',
        name: 'Amit', email: ' Amit@Example.com ', ownerUid: 'own',
        timestamp: 'NOW',
      );
      expect(d, {
        'businessId': 'dairy_1', 'role': 'customer', 'userId': 'reg_R1',
        'name': 'Amit', 'email': 'amit@example.com', 'status': 'pending',
        'createdBy': 'own', 'createdAt': 'NOW',
      });
    });
  });

  group('setupPassword', () {
    test('is long, mixed and never repeats', () {
      final a = MilkmanLoginService.setupPassword();
      final b = MilkmanLoginService.setupPassword();

      expect(a.length, greaterThanOrEqualTo(32));
      expect(a, isNot(b));
      expect(a, matches(RegExp(r'[A-Za-z]')));
      expect(a, matches(RegExp(r'[0-9]')));
    });

    test('uses the random source it is given', () {
      expect(MilkmanLoginService.setupPassword(Random(1)),
          MilkmanLoginService.setupPassword(Random(1)));
    });
  });

  group('MilkmanLogin.fromUser', () {
    test('a linked record shows its email', () {
      final login = MilkmanLogin.fromUser(
          {'authLinked': true, 'email': 'ravi@dairy.in', 'status': 'active'});
      expect(login.linked, isTrue);
      expect(login.email, 'ravi@dairy.in');
    });

    test('an unlinked or missing record has no login', () {
      expect(MilkmanLogin.fromUser({'authLinked': false}).linked, isFalse);
      expect(MilkmanLogin.fromUser(null).linked, isFalse);
      expect(MilkmanLogin.fromUser(null).email, '');
    });

    test('a linked demo record without email is still linked', () {
      final login = MilkmanLogin.fromUser({'authLinked': true});
      expect(login.linked, isTrue);
      expect(login.email, '');
    });
  });
}
