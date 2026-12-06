import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:firebase_core/firebase_core.dart';

import 'firebase_options.dart';
import 'app/theme/app_theme.dart';
import 'core/l10n/app_language.dart';
import 'features/splash/screens/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  await AppLanguage.load();

  runApp(const DoodhFlowApp());
}

class DoodhFlowApp extends StatelessWidget {
  const DoodhFlowApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Rebuilds the whole app when the language changes.
    return ValueListenableBuilder<String>(
      valueListenable: AppLanguage.current,
      builder: (context, code, _) => MaterialApp(
        title: 'DoodhFlow',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        locale: Locale(code),
        supportedLocales: [for (final c in AppLanguage.codes) Locale(c)],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const SplashScreen(),
      ),
    );
  }
}
