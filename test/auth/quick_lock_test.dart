import 'package:doodhdiary/features/auth/services/quick_lock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('lockOnStart', () {
    test('locks when quick unlock is on for this login', () {
      expect(QuickLockRules.lockOnStart(enabledUid: 'u1', currentUid: 'u1'),
          isTrue);
    });

    test('does not lock when it is off', () {
      expect(QuickLockRules.lockOnStart(enabledUid: null, currentUid: 'u1'),
          isFalse);
    });

    test('another login on this phone never uses it', () {
      expect(QuickLockRules.lockOnStart(enabledUid: 'u1', currentUid: 'u2'),
          isFalse);
    });

    test('no login, no lock', () {
      expect(QuickLockRules.lockOnStart(enabledUid: 'u1', currentUid: null),
          isFalse);
    });
  });

  group('lockOnResume', () {
    final paused = DateTime(2026, 12, 12, 10, 0, 0);

    test('locks after the app was away for the timeout or longer', () {
      expect(
        QuickLockRules.lockOnResume(enabled: true, pausedAt: paused,
            now: paused.add(QuickLockRules.timeout)),
        isTrue,
      );
    });

    test('a short switch away does not lock', () {
      expect(
        QuickLockRules.lockOnResume(enabled: true, pausedAt: paused,
            now: paused.add(const Duration(seconds: 20))),
        isFalse,
      );
    });

    test('never locks when quick unlock is off', () {
      expect(
        QuickLockRules.lockOnResume(enabled: false, pausedAt: paused,
            now: paused.add(const Duration(hours: 5))),
        isFalse,
      );
    });

    // Regression: the phone's own fingerprint/PIN prompt makes the app
    // "resume" without having been sent away. Locking then re-opened the
    // prompt again and again.
    test('a resume with no recorded time away does not lock again', () {
      expect(
        QuickLockRules.lockOnResume(enabled: true, pausedAt: null,
            now: paused),
        isFalse,
      );
    });
  });
}
