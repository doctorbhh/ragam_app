import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers.dart';
import '../../services/settings_service.dart';
import 'main_shell.dart';
import 'mobile_login_screen.dart';

/// Splash screen — modern Musicify-inspired design

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  bool _showLoginOption = false;

  static const Color _primary = Color(0xFF30E87A);
  static const Color _bgDark = Color(0xFF112117);

  @override
  void initState() {
    super.initState();

    _checkAuthAndRoute();
  }

  @override
  void dispose() {
    super.dispose();
  }

  // ─── Auth Logic ───────────────────────────────────────

  Future<void> _checkAuthAndRoute() async {
    final auth = ref.read(authServiceProvider);

    try {
      await auth.loadCredentials();

      if (auth.isAuthenticated) {
        print('✅ Auto-login: Existing session found');
        _navigateToHome();
        auth.refresh(); // background refresh
      } else if (auth.credentials?.spDcCookie != null) {
        print('🔄 Auto-login: Refreshing expired session...');
        try {
          await auth.refresh();
          print('✅ Session refreshed');
          _navigateToHome();
        } catch (e) {
          print('⚠️ Refresh failed, showing login option');
          setState(() => _showLoginOption = true);
        }
      } else {
        await Future.delayed(const Duration(milliseconds: 800));
        setState(() => _showLoginOption = true);
      }
    } catch (e) {
      print('❌ Auth check error: $e');
      await Future.delayed(const Duration(milliseconds: 800));
      setState(() => _showLoginOption = true);
    }
  }

  void _navigateToHome() {
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const MainShell()),
    );
  }

  Future<void> _loginWithSpotify() async {
    try {
      final cookies = await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => const MobileLoginScreen(isSpotify: true)),
      );

      if (cookies != null && cookies is Map<String, String?>) {
        setState(() => _showLoginOption = false); // show spinner
        final auth = ref.read(authServiceProvider);
        await auth.authenticateWithCookies(cookies);
        _navigateToHome();
      }
    } catch (e) {
      print('Login error: $e');
      if (mounted) {
        setState(() => _showLoginOption = true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Login failed: $e'),
            backgroundColor: Colors.red[700],
          ),
        );
      }
    }
  }

  Future<void> _loginWithYouTubeMusic() async {
    try {
      final credentials = await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => const MobileLoginScreen(isSpotify: false)),
      );

      if (credentials != null && credentials is Map<String, dynamic>) {
        setState(() => _showLoginOption = false); // show spinner
        final auth = ref.read(authServiceProvider);
        await auth.authenticateWithCookies(credentials.cast<String, String?>());
        _navigateToHome();
      }
    } catch (e) {
      print('Login error: $e');
      if (mounted) {
        setState(() => _showLoginOption = true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Login failed: $e'),
            backgroundColor: Colors.red[700],
          ),
        );
      }
    }
  }

  Future<void> _continueAsGuest() async {
    await settingsService.setGuestMode(true);
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const MainShell()),
    );
  }

  // ─── Build ────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // ── Layer 1: deep gradient background ────
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [_bgDark, Colors.black],
              ),
            ),
          ),

          // ── Layer 3: content ────
          SizedBox.expand(
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Top section: logo + headline ──
                    Expanded(
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            _buildLogo(),
                            const SizedBox(height: 32),
                            _buildHeadline(),
                          ],
                        ),
                      ),
                    ),

                    // ── Bottom section: actions ──
                    _showLoginOption ? _buildActions() : _buildLoading(),
                    const SizedBox(height: 40),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Components ───────────────────────────────────────

  Widget _buildLogo() {
    return Stack(
      alignment: Alignment.center,
      children: [
        // Glow behind logo
        Container(
          width: 120,
          height: 120,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: _primary.withOpacity(0.35),
                blurRadius: 50,
                spreadRadius: 15,
              ),
            ],
          ),
        ),
        // Logo circle
        Container(
          width: 96,
          height: 96,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.black,
            border: Border.all(
              color: _primary.withOpacity(0.20),
              width: 3.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.6),
                blurRadius: 25,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Center(
            child: Image.asset(
              'assets/logo.png',
              width: 64,
              height: 64,
              fit: BoxFit.contain,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeadline() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const Text(
          'Ragam',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white,
            fontSize: 36,
            fontWeight: FontWeight.bold,
            letterSpacing: -0.5,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Millions of songs.\nFree on Ragam.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.grey[500],
            fontSize: 17,
            fontWeight: FontWeight.w500,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildLoading() {
    return const Padding(
      padding: EdgeInsets.only(bottom: 40),
      child: Center(
        child: SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(
            strokeWidth: 3,
            color: _primary,
          ),
        ),
      ),
    );
  }

  Widget _buildActions() {
    return Column(
      children: [
        // ── Login with Spotify ──
        _buildOutlinedButton(
          label: 'Login with Spotify',
          icon: Icons.library_music_rounded,
          iconColor: const Color(0xFF1DB954),
          onTap: _loginWithSpotify,
        ),

        const SizedBox(height: 12),

        // ── Login with YouTube Music ──
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: _loginWithYouTubeMusic,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFF0000),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9999),
              ),
              shadowColor: const Color(0xFFFF0000).withOpacity(0.3),
              padding: const EdgeInsets.symmetric(horizontal: 24),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.play_circle_fill,
                    size: 22, color: Colors.white),
                const SizedBox(width: 10),
                const Text(
                  'Login with YouTube Music',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        // ── Continue as Guest ──
        _buildOutlinedButton(
          label: 'Continue as Guest',
          icon: Icons.headphones_outlined,
          onTap: _continueAsGuest,
        ),

        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildOutlinedButton({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
    Color? iconColor,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: Colors.grey[700]!),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(9999),
          ),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 20, color: iconColor ?? Colors.white),
            const SizedBox(width: 10),
            Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
