import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'firebase_options.dart';
import 'screens/splash_screen.dart';
import 'utils/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Sign in the player anonymously
  if (FirebaseAuth.instance.currentUser == null) {
    await FirebaseAuth.instance.signInAnonymously();
  }

  runApp(const RajaRaniApp());
}

class RajaRaniApp extends StatelessWidget {
  const RajaRaniApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Raja Rani',
      theme: ThemeData(
        scaffoldBackgroundColor: AppColors.warmPaper,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.ballpointBlue,
          primary: AppColors.ballpointBlue,
          surface: AppColors.paperWhite,
        ),
        useMaterial3: true,
      ),
      home: const SplashScreen(),
    );
  }
}

