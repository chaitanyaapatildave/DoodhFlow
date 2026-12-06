import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'strings_hi.dart';
import 'strings_mr.dart';

/// The app's display language: English, Marathi or Hindi.
///
/// Screens call [tr] with the English text; Marathi / Hindi come from
/// [stringsMr] / [stringsHi]. Missing entries fall back to English.
class AppLanguage {
  static const List<String> codes = ['en', 'mr', 'hi'];

  static const Map<String, String> names = {
    'en': 'English',
    'mr': 'मराठी',
    'hi': 'हिंदी',
  };

  static final ValueNotifier<String> current = ValueNotifier('en');

  static const String _box = 'settings';
  static const String _key = 'language';

  static Box<dynamic>? _settings;

  /// Whether the user picked a language on this phone.
  static bool get chosen => _settings?.get(_key) != null;

  static Locale get locale => Locale(current.value);

  /// Loads the saved choice. Safe to skip (tests): stays English.
  static Future<void> load() async {
    await Hive.initFlutter();
    _settings = await Hive.openBox(_box);

    final saved = _settings!.get(_key)?.toString();

    if (saved != null && codes.contains(saved)) current.value = saved;
  }

  static Future<void> set(String code) async {
    if (!codes.contains(code)) return;

    current.value = code;
    _rebuildAll();
    await _settings?.put(_key, code);
  }

  /// Screens read [tr] while building, so redraw every open screen.
  static void _rebuildAll() {
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(mark);
  }

  /// Uses [code] only if the user never picked a language on this phone.
  static Future<void> suggest(String code) async {
    if (!chosen && codes.contains(code) && code != current.value) {
      current.value = code;
      _rebuildAll();
    }
  }
}

/// Translates English [text] into the current language.
/// `{name}` placeholders are filled from [args].
String tr(String text, [Map<String, Object?> args = const {}]) {
  return translate(AppLanguage.current.value, text, args);
}

String translate(
  String code,
  String text, [
  Map<String, Object?> args = const {},
]) {
  final table = switch (code) {
    'mr' => stringsMr,
    'hi' => stringsHi,
    _ => const <String, String>{},
  };

  var result = table[text] ?? text;

  args.forEach((key, value) {
    result = result.replaceAll('{$key}', '$value');
  });

  return result;
}

/// App-bar button to switch language.
class LanguageButton extends StatelessWidget {
  const LanguageButton({super.key});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: tr('Language'),
      icon: const Icon(Icons.translate),
      // Switch only after the menu has fully closed: redrawing every
      // screen while the menu animates crashed it.
      onSelected: (code) => Future.delayed(
        const Duration(milliseconds: 350),
        () => AppLanguage.set(code),
      ),
      itemBuilder: (_) => [
        for (final code in AppLanguage.codes)
          CheckedPopupMenuItem(
            value: code,
            checked: code == AppLanguage.current.value,
            child: Text(AppLanguage.names[code]!),
          ),
      ],
    );
  }
}
