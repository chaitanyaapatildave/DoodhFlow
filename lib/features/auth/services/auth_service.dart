import '../../../core/business/current_business.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'auth_rules.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static String get businessId => CurrentBusiness.id;

  User? get currentUser => _auth.currentUser;

  Stream<User?> get authStateChanges => _auth.authStateChanges();

  Future<UserCredential> login({
    required String email,
    required String password,
  }) async {
    return _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
  }

  // Default source: server when online, phone cache when offline, so a
  // milkman can reopen the app without a connection.
  static const GetOptions _serverOptions = GetOptions();

  /// Returns the signed-in user's profile with `userId`, `role`, `name`
  /// and `businessName`. For milkmen and customers `userId` is their
  /// milkmen/ or customers/ document id.
  /// Profile of the signed-in login for [role] (default: its main role).
  /// The result's 'roles' lists every role this login holds in its dairy.
  Future<Map<String, dynamic>?> getUserProfile({String? role}) async {
    final user = _auth.currentUser;

    if (user == null) return null;

    CurrentBusiness.id = await _businessIdFor(user.uid);

    final business = _db.collection('businesses').doc(businessId);

    // 1. Preferred: members/{authUid} index (role, userId, extra roles).
    try {
      final member = await business
          .collection('members')
          .doc(user.uid)
          .get(_serverOptions);

      final roles = AuthRules.rolesOf(member.data());
      final chosen = role ?? member.data()?['role']?.toString();
      final userId = roles[chosen];

      if (member.exists && userId != null) {
        final profile = await _profileFor(business, userId, user.uid);
        if (profile == null || profile['role'] != chosen) return null;
        return {...profile, 'roles': roles.keys.toList()};
      }
    } on FirebaseException catch (e) {
      // Older rules without the members index deny this read.
      if (e.code != 'permission-denied') rethrow;
    }

    // 2. Fallback for the original demo accounts.
    return _legacyProfile(business, user.uid);
  }

  /// userBusinesses/{authUid} says which dairy a login belongs to.
  /// Logins made before that index existed belong to the original dairy.
  Future<String> _businessIdFor(String uid) async {
    try {
      final doc = await _db
          .collection('userBusinesses')
          .doc(uid)
          .get(_serverOptions);
      final id = doc.data()?['businessId']?.toString();
      if (id != null && id.isNotEmpty) return id;
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied' && e.code != 'unavailable') rethrow;
    }

    return CurrentBusiness.legacyId;
  }

  /// Creates a new dairy with the signed-up user as its owner.
  /// Security rules allow this only once per login.
  Future<void> createBusiness({
    required String email,
    required String password,
    required String businessName,
    required String ownerName,
    required String phone,
  }) async {
    final data = buildNewBusiness(
      businessName: businessName,
      ownerName: ownerName,
      phone: phone,
    );

    final credential = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );

    final uid = credential.user!.uid;
    final businessRef = _db.collection('businesses').doc();
    final now = FieldValue.serverTimestamp();

    final batch = _db.batch();

    batch.set(businessRef, {
      ...data['business']!,
      'ownerUid': uid,
      'createdAt': now,
    });

    batch.set(businessRef.collection('users').doc(uid), {
      ...data['owner']!,
      'businessId': businessRef.id,
      'authUid': uid,
      'createdAt': now,
    });

    batch.set(businessRef.collection('members').doc(uid), {
      'businessId': businessRef.id,
      'userId': uid,
      'role': 'owner',
      'status': 'active',
    });

    batch.set(_db.collection('userBusinesses').doc(uid), {
      'businessId': businessRef.id,
    });

    try {
      await batch.commit();
    } catch (_) {
      // Do not leave a login without a dairy behind.
      await credential.user!.delete();
      rethrow;
    }

    CurrentBusiness.id = businessRef.id;

    // The owner must verify the email before using the dairy. A failure
    // here is not fatal: the verify screen has a Resend button.
    try {
      await credential.user!.sendEmailVerification();
    } catch (_) {}
  }

  /// Validated documents for a new dairy. Pure; throws [StateError].
  static Map<String, Map<String, dynamic>> buildNewBusiness({
    required String businessName,
    required String ownerName,
    required String phone,
  }) {
    final name = businessName.trim();
    final owner = ownerName.trim();
    final ph = phone.trim();

    if (name.length < 2 || name.length > 80) {
      throw StateError('Business name must be 2 to 80 characters.');
    }

    if (owner.length < 2 || owner.length > 80) {
      throw StateError('Enter a valid name.');
    }

    if (!RegExp(r'^[0-9]{10}$').hasMatch(ph)) {
      throw StateError('Enter a valid 10-digit number.');
    }

    return {
      'business': {
        'businessName': name,
        'phone': ph,
        'address': '',
        'billNote': '',
        'currency': 'INR',
        'timezone': 'Asia/Kolkata',
      },
      'owner': {
        'name': owner,
        'phone': ph,
        'role': 'owner',
        'status': 'active',
        'authLinked': true,
        'isDemo': false,
      },
    };
  }

  Future<Map<String, dynamic>?> _profileFor(
    DocumentReference<Map<String, dynamic>> business,
    String userId,
    String uid,
  ) async {
    final document = await business
        .collection('users')
        .doc(userId)
        .get(_serverOptions);

    final data = document.data();

    if (data == null ||
        data['authUid'] != uid ||
        data['authLinked'] != true ||
        data['status'] != 'active' ||
        data['businessId'] != businessId ||
        !['owner', 'milkman', 'customer'].contains(data['role'])) {
      return null;
    }

    final businessDoc = await business.get(_serverOptions);

    if (!businessDoc.exists) {
      throw StateError('Business not found');
    }

    return {
      ...data,
      'userId': userId,
      'businessName': businessDoc.data()?['businessName'],
    };
  }

  Future<Map<String, dynamic>?> _legacyProfile(
    DocumentReference<Map<String, dynamic>> business,
    String uid,
  ) async {
    const userIds = ['demo_owner', 'milkman_1', 'customer_001'];

    for (final userId in userIds) {
      try {
        final document = await business
            .collection('users')
            .doc(userId)
            .get(_serverOptions);

        final data = document.data();

        if (data != null &&
            data['authUid'] == uid &&
            data['authLinked'] == true &&
            data['status'] == 'active' &&
            data['businessId'] == businessId &&
            ['owner', 'milkman', 'customer'].contains(data['role'])) {
          final businessDoc = await business.get(_serverOptions);

          if (!businessDoc.exists) {
            throw StateError('Business not found');
          }

          return {
            ...data,
            'userId': userId,
            'businessName': businessDoc.data()?['businessName'],
          };
        }
      } on FirebaseException catch (e) {
        if (e.code != 'permission-denied') {
          rethrow;
        }
      }
    }

    return null;
  }

  /// Signs out and clears this user's offline copy from the phone, so the
  /// next person on a shared phone cannot see it. Throws
  /// [PendingChangesException] (and stays signed in) while changes made
  /// offline have not reached the server, unless [force] is set.
  Future<void> logout({bool force = false}) {
    return AuthRules.safeLogout(
      force: force,
      waitForWrites: _db.waitForPendingWrites,
      signOut: _auth.signOut,
      clearCache: () async {
        await _db.terminate();
        await _db.clearPersistence();
      },
    );
  }

  // ==========================================
  // EMAIL VERIFICATION AND PASSWORDS
  // ==========================================

  bool get emailVerified => _auth.currentUser?.emailVerified ?? false;

  String get email => _auth.currentUser?.email ?? '';

  Future<void> sendPasswordReset(String email) {
    return _auth.sendPasswordResetEmail(email: email.trim());
  }

  Future<void> sendEmailVerification() async {
    await _auth.currentUser?.sendEmailVerification();
  }

  /// A login from the retired customer login codes (no email).
  bool get isAnonymous => _auth.currentUser?.isAnonymous ?? false;

  /// Gives an anonymous (code-login) customer an email and password.
  /// The account keeps its id, so all its records stay linked; then the
  /// verification email is sent. Throws [StateError] with English text.
  Future<void> upgradeAnonymous({
    required String email,
    required String password,
  }) async {
    final user = _auth.currentUser;
    if (user == null || !user.isAnonymous) {
      throw StateError('Please sign in again.');
    }
    try {
      await user.linkWithCredential(
        EmailAuthProvider.credential(
          email: email.trim().toLowerCase(),
          password: password,
        ),
      );
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case 'email-already-in-use':
        case 'credential-already-in-use':
          throw StateError('This email already has a DoodhFlow login. '
              'Use another email, or ask your dairy for help.');
        case 'invalid-email':
          throw StateError('Please enter a valid email address.');
        case 'weak-password':
          throw StateError(
              'Use at least 8 characters, with a letter and a number.');
        case 'network-request-failed':
          throw StateError('Check your internet connection.');
      }
      rethrow;
    }
    await _auth.currentUser?.sendEmailVerification();
  }

  /// Fetches the latest login state; true once the email is verified.
  Future<bool> reloadEmailVerified() async {
    final user = _auth.currentUser;
    if (user == null) return false;
    await user.reload();
    final verified = _auth.currentUser?.emailVerified ?? false;
    // The security rules read email_verified from the login token, so
    // fetch a fresh one as soon as the email is verified.
    if (verified) await _auth.currentUser?.getIdToken(true);
    return verified;
  }

  /// Checks [current] with Firebase, then sets [next].
  Future<void> changePassword(String current, String next) async {
    final user = _auth.currentUser;
    final address = user?.email;

    if (user == null || address == null) {
      throw FirebaseAuthException(code: 'requires-recent-login');
    }

    await user.reauthenticateWithCredential(
      EmailAuthProvider.credential(email: address, password: current),
    );
    await user.updatePassword(next);
  }
}
