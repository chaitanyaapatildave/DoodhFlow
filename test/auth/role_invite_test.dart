import 'package:doodhdiary/features/auth/services/role_invite_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const invite = RoleInvite(
    id: 'dairy_1_milkman_milkman_2',
    businessId: 'dairy_1',
    role: 'milkman',
    userId: 'milkman_2',
    name: 'Amit',
  );

  group('acceptWrites', () {
    final writes = RoleInviteService.acceptWrites(
      invite,
      authUid: 'uid_7',
      email: ' Amit@Example.com ',
      timestamp: 'NOW',
    );

    test('marks the invite accepted by this login', () {
      expect(writes['roleInvites/dairy_1_milkman_milkman_2'], {
        'status': 'accepted',
        'acceptedBy': 'uid_7',
        'acceptedAt': 'NOW',
      });
    });

    test('adds only the invited role to the same login', () {
      expect(writes['businesses/dairy_1/members/uid_7'], {
        'roles.milkman': 'milkman_2',
        'lastInvite': 'dairy_1_milkman_milkman_2',
      });
    });

    test('links the invited profile to this login', () {
      expect(writes['businesses/dairy_1/users/milkman_2'], {
        'authUid': 'uid_7',
        'authLinked': true,
        'email': 'amit@example.com',
        'updatedAt': 'NOW',
      });
    });

    test('writes nothing else', () => expect(writes.length, 3));
  });

  test('reads an invite document', () {
    final i = RoleInvite.fromMap('x', {
      'businessId': 'b', 'role': 'customer', 'userId': 'reg_1', 'name': 'A',
    });
    expect(i.role, 'customer');
    expect(i.userId, 'reg_1');
  });

  // Phone bug: a milkman invited as milkman got the invite again and
  // again with "Unable to save". Such an invite can only be declined.
  group('canAccept', () {
    test('a new role can be accepted', () {
      expect(RoleInviteService.canAccept(invite, held: ['customer']), isTrue);
    });

    test('a role this login already holds cannot', () {
      expect(RoleInviteService.canAccept(invite, held: ['milkman']), isFalse);
      expect(
        RoleInviteService.canAccept(invite, held: ['owner', 'milkman']),
        isFalse,
      );
    });
  });

  test('declining writes only the status and time', () {
    expect(RoleInviteService.declineWrite(timestamp: 'NOW'),
        {'status': 'declined', 'declinedAt': 'NOW'});
  });

  test('an owner invite is never accepted', () {
    expect(
      () => RoleInviteService.acceptWrites(
        const RoleInvite(id: 'x', businessId: 'b', role: 'owner',
            userId: 'o', name: ''),
        authUid: 'u', email: 'a@b.in', timestamp: 0,
      ),
      throwsArgumentError,
    );
  });
}
