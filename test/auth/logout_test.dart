import 'dart:async';

import 'package:doodhdiary/features/auth/services/auth_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<String> calls;

  Future<void> run({
    required Future<void> Function() waitForWrites,
    bool force = false,
  }) {
    return AuthRules.safeLogout(
      waitForWrites: waitForWrites,
      signOut: () async => calls.add('signOut'),
      clearCache: () async => calls.add('clearCache'),
      force: force,
      timeout: const Duration(milliseconds: 50),
    );
  }

  setUp(() => calls = []);

  test('sends pending changes, then signs out, then clears the phone copy',
      () async {
    await run(waitForWrites: () async => calls.add('sync'));

    expect(calls, ['sync', 'signOut', 'clearCache']);
  });

  test('offline with unsent changes: stays signed in and keeps the data',
      () async {
    final never = Completer<void>();

    await expectLater(
      run(waitForWrites: () => never.future),
      throwsA(isA<PendingChangesException>()),
    );

    expect(calls, isEmpty);
  });

  test('forced logout skips the wait but still clears the phone copy',
      () async {
    final never = Completer<void>();

    await run(waitForWrites: () => never.future, force: true);

    expect(calls, ['signOut', 'clearCache']);
  });

  test('a failure clearing the copy does not keep the user signed in',
      () async {
    await expectLater(
      AuthRules.safeLogout(
        waitForWrites: () async {},
        signOut: () async => calls.add('signOut'),
        clearCache: () async => throw StateError('busy'),
        timeout: const Duration(milliseconds: 50),
      ),
      completes,
    );

    expect(calls, ['signOut']);
  });
}
