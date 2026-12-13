import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:local_auth/local_auth.dart';

/// When the app must ask for the phone's own fingerprint, face, PIN,
/// pattern or password before showing a signed-in account.
class QuickLockRules {
  /// Away this long or more locks the app again.
  static const timeout = Duration(minutes: 2);

  /// On app start: only the login that turned quick unlock on.
  static bool lockOnStart({
    required String? enabledUid,
    required String? currentUid,
  }) =>
      currentUid != null && enabledUid != null && enabledUid == currentUid;

  /// On return to the app, only after it was really sent away. The
  /// phone's own unlock prompt also "resumes" the app without a recorded
  /// pause; locking then would ask again and again. (App start is covered
  /// by [lockOnStart].)
  static bool lockOnResume({
    required bool enabled,
    required DateTime? pausedAt,
    required DateTime now,
  }) {
    if (!enabled || pausedAt == null) return false;
    return now.difference(pausedAt) >= timeout;
  }
}

/// Quick unlock on this phone. It only unlocks the existing Firebase
/// session (it never signs anyone in), so it also works offline. Only the
/// UID of the login that turned it on is stored; never a PIN or password.
class QuickLock {
  static const _boxName = 'quickLock';
  static const _key = 'uid';

  static final LocalAuthentication _auth = LocalAuthentication();

  static Future<Box> _box() async =>
      Hive.isBoxOpen(_boxName) ? Hive.box(_boxName) : Hive.openBox(_boxName);

  /// The login quick unlock is on for, if any.
  static Future<String?> enabledUid() async {
    try {
      return (await _box()).get(_key) as String?;
    } catch (e) {
      debugPrint('Quick lock read error: $e');
      return null;
    }
  }

  static Future<bool> isOnFor(String uid) async => await enabledUid() == uid;

  /// Whether the phone has a fingerprint, face or screen lock to use.
  static Future<bool> available() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// Asks the phone's own lock. False if cancelled, failed or unavailable.
  static Future<bool> unlock(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        persistAcrossBackgrounding: true,
      );
    } catch (e) {
      debugPrint('Quick unlock error: $e');
      return false;
    }
  }

  /// Turns it on for [uid] after the phone's lock confirms it.
  static Future<bool> enable(String uid, String reason) async {
    if (!await available() || !await unlock(reason)) return false;
    await (await _box()).put(_key, uid);
    return true;
  }

  /// Off (and on logout or another login), so no account stays linked.
  static Future<void> disable() async {
    try {
      await (await _box()).delete(_key);
    } catch (e) {
      debugPrint('Quick lock clear error: $e');
    }
  }
}
