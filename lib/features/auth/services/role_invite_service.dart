import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// An owner's invitation for an existing login to take an extra role
/// (milkman or customer) in the owner's dairy.
class RoleInvite {
  const RoleInvite({
    required this.id,
    required this.businessId,
    required this.role,
    required this.userId,
    required this.name,
  });

  final String id;
  final String businessId;
  final String role;
  final String userId;
  final String name;

  factory RoleInvite.fromMap(String id, Map<String, dynamic> d) => RoleInvite(
    id: id,
    businessId: d['businessId']?.toString() ?? '',
    role: d['role']?.toString() ?? '',
    userId: d['userId']?.toString() ?? '',
    name: d['name']?.toString() ?? '',
  );
}

/// Finds and accepts role invites for the signed-in login. Accepting
/// adds the role to this same login (same UID, no second account); the
/// security rules allow it only for the invited, verified email.
class RoleInviteService {
  RoleInviteService({FirebaseFirestore? db, FirebaseAuth? auth})
    : _db = db ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _db;
  final FirebaseAuth _auth;

  /// The three updates written together to accept [invite]. Paths are
  /// from the database root; member keys use Firestore field paths.
  static Map<String, Map<String, Object?>> acceptWrites(
    RoleInvite invite, {
    required String authUid,
    required String email,
    required Object timestamp,
  }) {
    if (!['milkman', 'customer'].contains(invite.role)) {
      throw ArgumentError.value(invite.role, 'role', 'only milkman or customer');
    }
    final base = 'businesses/${invite.businessId}';
    return {
      'roleInvites/${invite.id}': {
        'status': 'accepted',
        'acceptedBy': authUid,
        'acceptedAt': timestamp,
      },
      '$base/members/$authUid': {
        'roles.${invite.role}': invite.userId,
        'lastInvite': invite.id,
      },
      '$base/users/${invite.userId}': {
        'authUid': authUid,
        'authLinked': true,
        'email': email.trim().toLowerCase(),
        'updatedAt': timestamp,
      },
    };
  }

  /// A login cannot take a role it already holds (the rules refuse it);
  /// such an invite can only be declined.
  static bool canAccept(RoleInvite invite, {required List<String> held}) =>
      ['milkman', 'customer'].contains(invite.role) &&
      !held.contains(invite.role);

  static Map<String, Object?> declineWrite({required Object timestamp}) => {
    'status': 'declined',
    'declinedAt': timestamp,
  };

  /// The invitee declines; the invite then stops showing.
  Future<void> decline(RoleInvite invite) => _db
      .collection('roleInvites')
      .doc(invite.id)
      .update(declineWrite(timestamp: FieldValue.serverTimestamp()));

  /// Pending invites for this login's verified email in [businessId].
  Future<List<RoleInvite>> pendingFor(String businessId) async {
    final user = _auth.currentUser;
    final email = user?.email;
    if (user == null || email == null || !user.emailVerified) return [];
    final snap = await _db
        .collection('roleInvites')
        .where('email', isEqualTo: email.toLowerCase())
        .where('status', isEqualTo: 'pending')
        .get();
    return snap.docs
        .map((d) => RoleInvite.fromMap(d.id, d.data()))
        .where((i) => i.businessId == businessId)
        .toList();
  }

  Future<void> accept(RoleInvite invite) async {
    final user = _auth.currentUser;
    if (user == null || user.email == null) {
      throw StateError('Please log in again.');
    }
    final writes = acceptWrites(
      invite,
      authUid: user.uid,
      email: user.email!,
      timestamp: FieldValue.serverTimestamp(),
    );
    final batch = _db.batch();
    writes.forEach((path, data) => batch.update(_db.doc(path), data));
    await batch.commit();
  }
}
