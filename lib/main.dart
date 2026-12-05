import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import 'firebase_options.dart';
import 'screens/splash_screen.dart';
import 'utils/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  runApp(const RajaRaniApp());
}

class RajaRaniApp extends StatelessWidget {
  const RajaRaniApp({super.key});

  @override
  Widget build(BuildContext context) {
    final baseTheme = ThemeData(
      scaffoldBackgroundColor: AppColors.deskBackdrop,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.inkNavy,
        primary: AppColors.inkNavy,
        surface: AppColors.notebookPaper,
      ),
      useMaterial3: true,
    );

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Raja Rani',
      theme: baseTheme.copyWith(
        textTheme: GoogleFonts.patrickHandTextTheme(baseTheme.textTheme).apply(
          bodyColor: AppColors.inkNavy,
          displayColor: AppColors.inkNavy,
        ),
      ),
      home: const SplashScreen(),
    );
  }
}

