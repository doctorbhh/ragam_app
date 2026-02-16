import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'services/settings_service.dart';
import 'ui/theme/glass_theme.dart';
import 'ui/screens/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  // Initialize settings
  await settingsService.init();

  // Audio player is created lazily via Riverpod provider

  runApp(
    const ProviderScope(
      child: GlassSpotube(),
    ),
  );
}

class GlassSpotube extends StatelessWidget {
  const GlassSpotube({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ragam',
      theme: GlassTheme.themeData,
      home:
          const SplashScreen(), // Auth check first, then navigate to MainShell
      debugShowCheckedModeBanner: false,
    );
  }
}
