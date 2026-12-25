import 'package:tracko/Init.dart';
import 'package:tracko/config/api_config.dart';
import 'package:tracko/di/di.dart';
import 'package:tracko/pages/backend_setup_page/backend_setup_page.dart';
import 'package:tracko/pages/login_page/login_page.dart';
import 'package:tracko/pages/route.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:tracko/Utils/ssl_bypass.dart'
    if (dart.library.html) 'package:tracko/Utils/ssl_bypass_web.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kDebugMode) {
    enableSslBypass(); // Only bypass SSL in debug/dev builds for localhost
  }
  await setupDI();
  await InitializeApp.initialize();
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  // This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    final lightColors = ColorScheme.fromSeed(seedColor: Colors.teal);
    final darkColors = ColorScheme.fromSeed(
        seedColor: Colors.teal, brightness: Brightness.dark);
    return MaterialApp(
      title: 'Trako',
      onGenerateRoute: Routes.onGenerateRoute,
      theme: ThemeData(
        brightness: Brightness.light,
        colorScheme: lightColors,
        scaffoldBackgroundColor: Colors.white,
        textTheme: ThemeData(brightness: Brightness.light).textTheme.apply(
              fontFamily: 'Inter',
            ),
        cardTheme: CardThemeData(
          elevation: 2,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        colorScheme: darkColors,
        // Flutter's default for a dark theme is the near-black surface colour.
        primaryColor: darkColors.primary,
        scaffoldBackgroundColor: const Color(0xFF121212),
        textTheme: ThemeData(brightness: Brightness.dark).textTheme.apply(
              fontFamily: 'Inter',
            ),
        cardTheme: CardThemeData(
          elevation: 2,
          color: const Color(0xFF1E1E1E),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1E1E1E),
          elevation: 0,
        ),
        bottomNavigationBarTheme: const BottomNavigationBarThemeData(
          backgroundColor: Color(0xFF1E1E1E),
        ),
      ),
      themeMode: ThemeMode.dark,
      home: ApiConfig.isConfigured ? LoginPage() : const BackendSetupPage(),
    );
  }
}
