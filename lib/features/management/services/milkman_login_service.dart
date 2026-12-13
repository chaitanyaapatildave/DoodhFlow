import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../core/business/current_business.dart';

/// Whether a milkman has a login, as stored on users/{milkmanId}.
class MilkmanLogin {
  const MilkmanLogin({required this.linked, required this.email});

  final bool linked;
  final String email;

  factory MilkmanLogin.fromUser(Map<String, dynamic>? data) {
    return MilkmanLogin(
      linked: data?['authLinked'] == true,
      email: data?['email']?.toString() ?? '',
    );
  }
}

/// What createLogin did.
enum LoginResult {
  /// A new login was made and the password-setup email sent.
  created,

  /// The email already has a DoodhFlow login: that person was invited to
  /// add this role to it, and accepts after logging in (same account).
  invited,
}

/// Owner gives a milkman or customer their own email login.
///
/// The Firebase login is created through a second, separate Firebase
/// connection, so the owner stays signed in. It gets a long random
/// password that is never shown or stored; the milkman sets their own
/// with the emailed setup link. One batch then links the login to the
/// milkman (checked by the security rules).
class MilkmanLoginService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static const _appName = 'staffLogins';

  static const _chars =
      'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';

  /// A throw-away password nobody ever sees.
  static String setupPassword([Random? random]) {
    final r = random ?? Random.secure();
    final body = List.generate(32, (_) => _chars[r.nextInt(_chars.length)]);
    // Always a letter and a digit, whatever Firebase's policy is.
    return '${body.join()}a7';
  }

  /// The three documents written together to link [authUid] to
  /// [milkmanId]. Paths are from the database root.
  static Map<String, Map<String, Object?>> linkDocuments({
    required String businessId,
    required String milkmanId,
    required String authUid,
    required String email,
    required Object timestamp,
    String role = 'milkman',
  }) {
    if (!staffRoles.contains(role)) {
      throw ArgumentError.value(role, 'role', 'only milkman or customer');
    }
    final base = 'businesses/$businessId';
    return {
      '$base/members/$authUid': {
        'businessId': businessId,
        'userId': milkmanId,
        'role': role,
        'status': 'active',
      },
      '$base/users/$milkmanId': {
        'authUid': authUid,
        'authLinked': true,
        'email': email.trim().toLowerCase(),
        'updatedAt': timestamp,
      },
      'userBusinesses/$authUid': {'businessId': businessId},
    };
  }

  /// Roles an owner may give a login. Never 'owner'.
  static const staffRoles = ['milkman', 'customer'];

  /// One invite per dairy, role and profile, so inviting twice is harmless.
  static String inviteId(String businessId, String role, String userId) =>
      '${businessId}_${role}_$userId';

  /// Invite for an email that already has a login (checked by the rules).
  static Map<String, Object?> inviteDocument({
    required String businessId,
    required String role,
    required String userId,
    required String name,
    required String email,
    required String ownerUid,
    required Object timestamp,
  }) {
    if (!staffRoles.contains(role)) {
      throw ArgumentError.value(role, 'role', 'only milkman or customer');
    }
    return {
      'businessId': businessId,
      'role': role,
      'userId': userId,
      'name': name,
      'email': email.trim().toLowerCase(),
      'status': 'pending',
      'createdBy': ownerUid,
      'createdAt': timestamp,
    };
  }

  CollectionReference<Map<String, dynamic>> get _users => _db
      .collection('businesses')
      .doc(CurrentBusiness.id)
      .collection('users');

  /// Login status of every milkman, by milkman id.
  Future<Map<String, MilkmanLogin>> getLogins() async {
    final snapshot = await _users.where('role', isEqualTo: 'milkman').get();
    return {
      for (final doc in snapshot.docs) doc.id: MilkmanLogin.fromUser(doc.data()),
    };
  }

  /// Creates a login for the milkman (or, with [role] 'customer', the
  /// active customer) [milkmanId] and emails the password-setup link. If
  /// the email already has a login, invites it to this role instead.
  /// Throws [StateError] with an English message the screen translates.
  Future<LoginResult> createLogin({
    required String milkmanId,
    required String email,
    String role = 'milkman',
    String name = '',
  }) async {
    if (!staffRoles.contains(role)) {
      throw ArgumentError.value(role, 'role', 'only milkman or customer');
    }
    final address = email.trim().toLowerCase();
    final businessId = CurrentBusiness.id;

    var current = await _users.doc(milkmanId).get();
    if (MilkmanLogin.fromUser(current.data()).linked) {
      throw StateError(role == 'customer'
          ? 'This customer already has a login.'
          : 'This milkman already has a login.');
    }
    if (role == 'customer' && !current.exists) {
      // The customer's (unlinked) login record, before the login exists.
      await _users.doc(milkmanId).set({
        'businessId': businessId,
        'isDemo': false,
        'role': 'customer',
        'name': name,
        'status': 'active',
        'authLinked': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
      current = await _users.doc(milkmanId).get();
    }

    final app = await _staffApp();
    final auth = FirebaseAuth.instanceFor(app: app);

    try {
      final UserCredential credential;
      try {
        credential = await auth.createUserWithEmailAndPassword(
          email: address,
          password: setupPassword(),
        );
      } on FirebaseAuthException catch (e) {
        if (e.code == 'email-already-in-use') {
          // The same person already has this role here: an invite could
          // never be accepted.
          final same = await _users
              .where('role', isEqualTo: role)
              .where('email', isEqualTo: address)
              .limit(1)
              .get();
          if (same.docs.isNotEmpty) {
            throw StateError(role == 'customer'
                ? 'This email is already the login of another customer.'
                : 'This email is already the login of another milkman.');
          }
          await _invite(businessId, role, milkmanId,
              current.data()?['name']?.toString() ?? name, address);
          return LoginResult.invited;
        }
        if (e.code == 'invalid-email') {
          throw StateError('Please enter a valid email address.');
        }
        rethrow;
      }

      final user = credential.user!;
      final docs = linkDocuments(
        businessId: businessId,
        milkmanId: milkmanId,
        authUid: user.uid,
        email: address,
        timestamp: FieldValue.serverTimestamp(),
        role: role,
      );

      // Written by the owner (default connection), checked by the rules.
      final batch = _db.batch();
      docs.forEach((path, data) {
        final ref = _db.doc(path);
        if (path.contains('/users/')) {
          batch.update(ref, data);
        } else {
          batch.set(ref, data);
        }
      });

      try {
        await batch.commit();
      } catch (_) {
        // Do not leave an unlinked login behind.
        try {
          await user.delete();
        } catch (_) {}
        rethrow;
      }

      // The "reset password" email is the setup link. The first login
      // then asks to verify the email.
      await auth.sendPasswordResetEmail(email: address);
      return LoginResult.created;
    } finally {
      try {
        await auth.signOut();
      } catch (_) {}
    }
  }

  Future<void> _invite(String businessId, String role, String userId,
      String name, String email) async {
    final ownerUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    await _db.collection('roleInvites')
        .doc(inviteId(businessId, role, userId))
        .set(inviteDocument(
          businessId: businessId, role: role, userId: userId, name: name,
          email: email, ownerUid: ownerUid,
          timestamp: FieldValue.serverTimestamp(),
        ));
  }

  /// Sends the password-setup link again. Needs no sign-in.
  Future<void> resendSetupEmail(String email) {
    return FirebaseAuth.instance.sendPasswordResetEmail(email: email.trim());
  }

  Future<FirebaseApp> _staffApp() async {
    for (final app in Firebase.apps) {
      if (app.name == _appName) return app;
    }
    return Firebase.initializeApp(
      name: _appName,
      options: Firebase.app().options,
    );
  }
}
