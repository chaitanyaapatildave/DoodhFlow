import 'dart:async';

/// Thrown by [AuthRules.safeLogout] when changes made on this phone
/// (for example deliveries marked offline) have not reached the server.
class PendingChangesException implements Exception {
  const PendingChangesException();

  @override
  String toString() => 'PendingChangesException';
}

enum SessionStage { setEmail, verifyEmail, loadProfile }

/// Login and account rules that need no Firebase, so they can be tested.
class AuthRules {
  AuthRules._();

  static const roleNames = ['owner', 'milkman', 'customer'];

  /// What a signed-in login must do next. Every role uses email and
  /// password, and the security rules refuse business data until the
  /// email is verified, so verification comes before loading anything.
  /// An anonymous login is a customer from the retired login codes: it
  /// first gets an email and password (same account, same records).
  static SessionStage sessionStage({
    required bool isAnonymous,
    required bool emailVerified,
  }) {
    if (isAnonymous) return SessionStage.setEmail;
    if (!emailVerified) return SessionStage.verifyEmail;
    return SessionStage.loadProfile;
  }

  /// Roles of a login in its dairy, role -> profile id, from its
  /// members/{uid} record: the main [role]/[userId] first, then any extra
  /// [roles] the person accepted. The main role is never overridden.
  static Map<String, String> rolesOf(Map<String, dynamic>? member) {
    final result = <String, String>{};
    final role = member?['role']?.toString() ?? '';
    final userId = member?['userId']?.toString() ?? '';
    if (!roleNames.contains(role) || userId.isEmpty) return result;
    result[role] = userId;

    final extra = member?['roles'];
    if (extra is Map) {
      extra.forEach((key, value) {
        final r = key.toString();
        final id = value?.toString() ?? '';
        if (roleNames.contains(r) && id.isNotEmpty) {
          result.putIfAbsent(r, () => id);
        }
      });
    }
    return result;
  }

  static final RegExp _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  static bool validEmail(String email) => _email.hasMatch(email.trim());

  static final RegExp _letter = RegExp(r'[A-Za-z]');
  static final RegExp _digit = RegExp(r'[0-9]');

  /// English error text (translated by the screen), or null when the
  /// change may be sent to Firebase.
  static String? newPasswordError(
    String current,
    String next,
    String confirm,
  ) {
    if (current.isEmpty) return 'Enter your current password.';

    if (next.length < 8 || !_letter.hasMatch(next) || !_digit.hasMatch(next)) {
      return 'Use at least 8 characters, with a letter and a number.';
    }

    if (next != confirm) return 'The new passwords do not match.';

    if (next == current) {
      return 'Choose a password different from the current one.';
    }

    return null;
  }

  /// Logs out so the next person on a shared phone sees none of this
  /// user's data:
  /// 1. waits up to [timeout] for unsent changes to reach the server;
  ///    if they don't (offline), throws [PendingChangesException] and
  ///    changes nothing, unless [force] is set;
  /// 2. signs out;
  /// 3. clears the offline copy kept on the phone. A failure here is
  ///    ignored: the user is already signed out, and the next login
  ///    can only read what the security rules allow it.
  static Future<void> safeLogout({
    required Future<void> Function() waitForWrites,
    required Future<void> Function() signOut,
    required Future<void> Function() clearCache,
    bool force = false,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (!force) {
      try {
        await waitForWrites().timeout(timeout);
      } on TimeoutException {
        throw const PendingChangesException();
      }
    }

    await signOut();

    try {
      await clearCache();
    } catch (_) {
      // Signed out already; see the doc comment.
    }
  }
}
