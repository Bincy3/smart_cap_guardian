import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:provider/provider.dart';
import 'theme/app_theme.dart';
import 'firebase_options.dart';
import 'providers/auth_provider.dart' as app_auth;
import 'providers/location_provider.dart';
import 'screens/guardian_dashboard.dart';
import 'screens/device_status.dart';
import 'providers/alert_provider.dart';
import 'providers/device_status_provider.dart';
import 'services/messaging_service.dart';
import 'providers/tcp_provider.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';
import 'screens/camera_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/settings_screen.dart';
import 'services/notification_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Firebase
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Initialize notifications
  await NotificationService.initialize();

  // Ensure Firebase Auth uses a default locale to avoid null X-Firebase-Locale warnings
  FirebaseAuth.instance.setLanguageCode('en');

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => app_auth.AuthProvider()..init()),
        ChangeNotifierProvider(create: (_) => LocationProvider(deviceId: FirebaseAuth.instance.currentUser?.uid ?? 'device-unknown')),
        ChangeNotifierProvider(create: (_) => AlertProvider()),
        ChangeNotifierProvider(create: (_) => DeviceStatusProvider(deviceId: FirebaseAuth.instance.currentUser?.uid ?? 'device-unknown')),
        ChangeNotifierProvider(create: (_) => TcpProvider()),
      ],
      child: MaterialApp(
        title: 'Smart Guide',
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeMode.system,
        home: const SplashScreen(),
        builder: (context, child) {
          // Start listening for incoming messages on device-side
          MessagingService().listenForMessages(FirebaseAuth.instance.currentUser?.uid ?? 'device-unknown');
          return child!;
        },
        routes: {
          '/login': (context) => const LoginScreen(),
          '/home': (context) => const HomeScreen(),
          '/settings': (context) => const SettingsScreen(),
          '/guardian': (context) => const GuardianDashboard(),
          '/deviceStatus': (context) => DeviceStatusScreen(deviceId: FirebaseAuth.instance.currentUser?.uid ?? 'device-unknown'),
          '/camera': (context) => const CameraScreen(),
        },
      ),
    );
  }
}