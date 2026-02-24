import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../theme/glass_theme.dart';
import '../../providers.dart';
import '../../models/home_section.dart';
import '../../models/track.dart';
import '../widgets/animated_error_widget.dart';
import 'settings_screen.dart';
import 'playlist_detail_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  List<HomeSection> _homeSections = [];
  bool _isLoadingHome = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadHomeSections();
  }

  Future<void> _loadHomeSections() async {
    setState(() {
      _isLoadingHome = true;
      _errorMessage = null;
    });

    try {
      final authService = ref.read(authServiceProvider);
      final creds = authService.credentials;

      List<dynamic> sectionsData;

      if (creds?.sapisid != null && creds?.cookieString != null) {
        // Fetch from YT Music API
        final ytMusicService = ref.read(ytMusicServiceProvider);
        sectionsData =
            await ytMusicService.getHome(creds!.sapisid!, creds.cookieString!);
      } else {
        // Fetch from Spotify GraphQL
        final spotifyService = ref.read(spotifyGqlProvider);
        sectionsData = await spotifyService.getHome();
      }

      if (mounted) {
        setState(() {
          _homeSections = sectionsData
              .map((data) => HomeSection.fromJson(data as Map<String, dynamic>))
              .toList();
          _isLoadingHome = false;
        });
      }
    } catch (e) {
      print('❌ Home load error: $e');
      if (mounted) {
        setState(() {
          _isLoadingHome = false;
          _errorMessage = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GlassTheme.scaffoldBg,
      body: Container(
        decoration: const BoxDecoration(
          gradient: GlassTheme.screenGradient,
        ),
        child: SafeArea(
          child: Column(
            children: [
              // Header
              _buildHeader(),

              // Content
              Expanded(
                child: _isLoadingHome
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: Color(0xFF1DB954),
                        ),
                      )
                    : _buildHomeSections(),
              ),
              // Note: MiniPlayer is in MainShell, not here
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: GlassTheme.surfaceColor,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Image.asset(
                'assets/logo.png',
                width: 20,
                height: 20,
                fit: BoxFit.contain,
              ),
            ),
          ),
          const SizedBox(width: 8),
          const Text(
            'Ragam',
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.settings_outlined, color: Colors.white),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.white),
            onPressed: _loadHomeSections,
          ),
        ],
      ),
    );
  }

  Widget _buildHomeSections() {
    if (_errorMessage != null) {
      return AnimatedErrorWidget.network(
        message: 'Could not load home',
        detail: _errorMessage,
        onRetry: _loadHomeSections,
      );
    }

    if (_homeSections.isEmpty) {
      return AnimatedErrorWidget.empty(
        message: 'No content available',
        onRetry: _loadHomeSections,
      );
    }

    return RefreshIndicator(
      onRefresh: _loadHomeSections,
      color: GlassTheme.primaryColor,
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 140),
        itemCount: _homeSections.length,
        itemBuilder: (context, index) {
          final section = _homeSections[index];
          return _buildSection(section);
        },
      ),
    );
  }

  Widget _buildSection(HomeSection section) {
    if (section.items.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section title
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              section.title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Horizontal list of items
          SizedBox(
            height: 200,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: section.items.length,
              itemBuilder: (context, index) {
                final item = section.items[index];
                return _buildSectionItem(item, section.title);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionItem(HomeSectionItem item, String sectionTitle) {
    return GestureDetector(
      onTap: () => _onItemTap(item),
      child: Container(
        width: 150,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Image
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  color: GlassTheme.surfaceColor,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: item.imageUrl != null
                    ? CachedNetworkImage(
                        imageUrl: item.imageUrl!,
                        httpHeaders: const {
                          'User-Agent':
                              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
                        },
                        fit: BoxFit.cover,
                        placeholder: (_, __) => Container(
                          color: Colors.grey[800],
                          child: const Center(
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white30,
                              ),
                            ),
                          ),
                        ),
                        errorWidget: (_, __, ___) => _buildPlaceholder(item),
                      )
                    : _buildPlaceholder(item),
              ),
            ),
            const SizedBox(height: 8),
            // Title
            Text(
              item.name,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            // Subtitle
            if (item.description != null && item.description!.isNotEmpty)
              Text(
                item.description!,
                style: const TextStyle(
                  color: GlassTheme.textSecondary,
                  fontSize: 12,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              )
            else if (item.owner != null)
              Text(
                item.owner!.displayName,
                style: const TextStyle(
                  color: GlassTheme.textSecondary,
                  fontSize: 12,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlaceholder(HomeSectionItem item) {
    return Container(
      color: Colors.grey[800],
      child: Center(
        child: Icon(
          _getIconForType(item.objectType),
          size: 48,
          color: Colors.grey[600],
        ),
      ),
    );
  }

  IconData _getIconForType(String type) {
    switch (type.toLowerCase()) {
      case 'playlist':
        return Icons.queue_music;
      case 'album':
        return Icons.album;
      case 'artist':
        return Icons.person;
      case 'track':
        return Icons.music_note;
      default:
        return Icons.music_note;
    }
  }

  void _onItemTap(HomeSectionItem item) {
    if (item.objectType == 'Track') {
      final audioPlayer = ref.read(audioPlayerProvider);
      final track = Track(
        id: item.id,
        name: item.name,
        artistName: item.description ?? '',
        albumArtUrl: item.imageUrl,
      );
      audioPlayer.playYouTubeVideo(item.uri, item.name, track: track);
    } else {
      // For playlists, albums — navigate to detail screen
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PlaylistDetailScreen(
            playlistId: item.uri,
            playlistName: item.name,
            imageUrl: item.imageUrl,
          ),
        ),
      );
    }
  }
}

/// Alias for use in MainShell
typedef HomeContent = HomeScreen;
