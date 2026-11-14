import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'config.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/auth_service.dart';
import 'services/employee_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Works offline: restores any saved login without a network call.
  await Supabase.initialize(
    url: supabaseUrl,
    anonKey: supabaseAnonKey,
  );

  // Ask for the login on first use and after signing out. Otherwise open
  // the app directly, even offline or with a login that has lapsed: entries
  // are saved on the device and the home screen asks to sign in again when
  // it needs to upload.
  final auth = AuthService();
  final hasSavedLists = (await EmployeeService().getEmployees()).isNotEmpty;
  final startAtLogin =
      await auth.signedOutOnPurpose || (!auth.hasSession && !hasSavedLists);

  runApp(MyApp(startAtLogin: startAtLogin));
}

class MyApp extends StatelessWidget {
  final bool startAtLogin;

  const MyApp({super.key, required this.startAtLogin});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Factory Tracker',
      // Romanian for Flutter's own texts too (date picker, paste menu...).
      locale: const Locale('ro'),
      supportedLocales: const [Locale('ro')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
      ),
      home: startAtLogin ? const LoginScreen() : const HomeScreen(),
    );
  }
}
