import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers.dart';
import '../theme/glass_theme.dart';
import '../widgets/mini_player.dart';
import 'home_screen.dart';
import 'search_screen.dart';
import 'library_screen.dart';
import 'downloads_screen.dart';

/// Global key to allow sub-screens to access the shell's nested navigator
final mainShellNavigatorKeys = [
  GlobalKey<NavigatorState>(debugLabel: 'Home'),
  GlobalKey<NavigatorState>(debugLabel: 'Search'),
  GlobalKey<NavigatorState>(debugLabel: 'Library'),
  GlobalKey<NavigatorState>(debugLabel: 'Downloads'),
];

/// Main app shell with bottom navigation and persistent mini player
/// Uses nested navigators so sub-screens keep the nav bar and mini player visible
class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell>
    with WidgetsBindingObserver {
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkAuthInBackground();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      // Save player state when app goes to background or is killed
      final audioPlayer = ref.read(audioPlayerProvider);
      audioPlayer.savePlayerStatePublic();
    }
  }

  Future<void> _checkAuthInBackground() async {
    // Lightweight background token refresh — SplashScreen already handled auth routing
    final auth = ref.read(authServiceProvider);
    try {
      if (auth.credentials?.spDcCookie != null && !auth.isAuthenticated) {
        print('🔄 Background auth refresh...');
        await auth.refresh();
        if (mounted) setState(() {});
      }
    } catch (e) {
      print('⚠️ Background auth refresh failed: $e');
      // Silently fail - user stays as guest
    }
  }

  final List<Widget> _tabRoots = const [
    HomeContent(),
    SearchScreen(),
    LibraryScreen(),
    DownloadsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Handle back button: pop nested navigator first, then allow app exit
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final navState = mainShellNavigatorKeys[_currentIndex].currentState;
        if (navState != null && navState.canPop()) {
          navState.pop();
        } else if (_currentIndex != 0) {
          // Go to home tab first
          setState(() => _currentIndex = 0);
        } else {
          // Already at home root, let system handle back
          Navigator.of(context).maybePop();
        }
      },
      child: Scaffold(
        backgroundColor: GlassTheme.scaffoldBg,
        body: Stack(
          children: [
            // ── Full-screen content (extends behind mini player + nav) ──
            Positioned.fill(
              child: IndexedStack(
                index: _currentIndex,
                children: List.generate(4, (index) {
                  return Navigator(
                    key: mainShellNavigatorKeys[index],
                    onGenerateRoute: (settings) {
                      return MaterialPageRoute(
                        builder: (_) => _tabRoots[index],
                      );
                    },
                  );
                }),
              ),
            ),

            // ── Floating mini player + glass nav bar at bottom ──
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Mini player
                  const MiniPlayer(),
                  // Glass bottom nav
                  _buildGlassBottomNav(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGlassBottomNav() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            GlassTheme.scaffoldBg.withOpacity(0.8),
            GlassTheme.scaffoldBg,
          ],
          stops: const [0.0, 0.4, 1.0],
        ),
      ),
      child: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) {
          HapticFeedback.heavyImpact();
          if (index == _currentIndex) {
            mainShellNavigatorKeys[index]
                .currentState
                ?.popUntil((r) => r.isFirst);
          } else {
            setState(() => _currentIndex = index);
          }
        },
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.transparent,
        elevation: 0,
        selectedItemColor: GlassTheme.primaryColor,
        unselectedItemColor: GlassTheme.textTertiary,
        selectedFontSize: 12,
        unselectedFontSize: 12,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            activeIcon: Icon(Icons.home_filled),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.search),
            activeIcon: Icon(Icons.search),
            label: 'Search',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.library_music_outlined),
            activeIcon: Icon(Icons.library_music),
            label: 'Library',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.download_outlined),
            activeIcon: Icon(Icons.download),
            label: 'Downloads',
          ),
        ],
      ),
    );
  }
}

/// Home content without its own scaffold (for use in shell)
class HomeContent extends ConsumerStatefulWidget {
  const HomeContent({super.key});

  @override
  ConsumerState<HomeContent> createState() => _HomeContentState();
}

class _HomeContentState extends ConsumerState<HomeContent> {
  @override
  Widget build(BuildContext context) {
    return const HomeScreen();
  }
}
