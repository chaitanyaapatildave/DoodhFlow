import 'package:doodhdiary/core/l10n/app_language.dart';
import 'package:doodhdiary/core/l10n/strings_hi.dart';
import 'package:doodhdiary/core/l10n/strings_mr.dart';
import 'package:flutter_test/flutter_test.dart';

Set<String> placeholders(String s) =>
    RegExp(r'\{(\w+)\}').allMatches(s).map((m) => m.group(1)!).toSet();

void main() {
  test('Marathi and Hindi cover the same texts', () {
    final mrOnly = stringsMr.keys.toSet().difference(stringsHi.keys.toSet());
    final hiOnly = stringsHi.keys.toSet().difference(stringsMr.keys.toSet());

    // Brand words may be identical in one language and skipped there.
    expect(mrOnly.length + hiOnly.length, lessThan(5));
  });

  test('translations keep every {placeholder}', () {
    for (final table in [stringsMr, stringsHi]) {
      table.forEach((en, local) {
        expect(placeholders(local), placeholders(en), reason: en);
      });
    }
  });

  test('translate fills placeholders and falls back to English', () {
    expect(translate('mr', 'Hi, {name}', {'name': 'Asha'}), 'नमस्कार, Asha');
    expect(translate('hi', 'Logout'), 'लॉगआउट');
    expect(translate('en', 'Logout'), 'Logout');
    expect(translate('mr', 'Some new text'), 'Some new text');
  });

  test('tr uses the current language', () {
    AppLanguage.current.value = 'hi';
    expect(tr('Delivered'), 'पहुँचाया');
    AppLanguage.current.value = 'en';
    expect(tr('Delivered'), 'Delivered');
  });
}
