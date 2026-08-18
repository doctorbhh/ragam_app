import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:ui';
import '../theme/glass_theme.dart';
import '../widgets/synced_lyrics_view.dart';
import '../widgets/offline_aware_image.dart';
import '../../providers.dart';
import '../../services/download_service.dart';
import '../../services/lyrics_service.dart';
import '../../services/streaming_server.dart';
import 'fullscreen_lyrics_screen.dart';
import 'queue_modal.dart';

/// Spotify-style full-featured player screen
class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key});

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen>
    with SingleTickerProviderStateMixin {
  // Player state
  double _volume = 1.0;

  String? _lastTrackId;

  // Lyrics state
  final LyricsService _lyricsService = LyricsService();
  LyricsResult? _lyrics;
  bool _isLoadingLyrics = false;
  String? _lastLyricsTrack;
  bool _showLyricsOverlay = false; // Toggle for lyrics on album art
  late PageController _pageController; // For swipe between art/lyrics
  int _currentPage = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: 0);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final audioPlayer = ref.watch(audioPlayerProvider);
    final screenSize = MediaQuery.of(context).size;

    final currentId = audioPlayer.currentTrack?.id;
    if (currentId != null && currentId != _lastTrackId) {
      _lastTrackId = currentId;
      // Reset lyrics (will be reloaded by _buildAlbumArt and _buildLyricsTab)
      _lastLyricsTrack = null;
      _lyrics = null;
      _isLoadingLyrics = false;
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0D0D0D),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFF535353),
              const Color(0xFF0D0D0D),
            ],
            stops: const [0.0, 0.4],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              // Top Bar
              _buildTopBar(audioPlayer),

              // Main Content - Scrollable
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    children: [
                      const SizedBox(height: 20),

                      // Album Art
                      _buildAlbumArt(audioPlayer, screenSize),

                      const SizedBox(height: 32),

                      // Track Info
                      _buildTrackInfo(audioPlayer),

                      const SizedBox(height: 24),

                      // Progress Bar
                      _buildProgressBar(audioPlayer),

                      const SizedBox(height: 16),

                      // Main Controls
                      _buildMainControls(audioPlayer),

                      const SizedBox(height: 24),

                      // Volume Control
                      _buildVolumeControl(audioPlayer),

                      const SizedBox(height: 24),

                      // Bottom Tools Row (Queue, Lyrics, etc.)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            IconButton(
                              icon:
                                  Icon(Icons.queue_music, color: Colors.white),
                              onPressed: () => _showQueueModal(context),
                              tooltip: 'Queue',
                            ),
                            // Space for other future bottom icons (like lyrics summary etc)
                            const SizedBox(width: 48),
                          ],
                        ),
                      ),

                      const SizedBox(height: 48), // Padding at very bottom
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(audioPlayer) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.keyboard_arrow_down, size: 32),
            color: Colors.white,
            onPressed: () => Navigator.pop(context),
          ),
          Column(
            children: [
              Text(
                'PLAYING FROM',
                style: TextStyle(
                  color: Colors.grey[400],
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _getSourceName(audioPlayer.currentSource),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.more_vert),
            color: Colors.white,
            onPressed: () => _showOptionsMenu(),
          ),
        ],
      ),
    );
  }

  Widget _buildAlbumArt(audioPlayer, Size screenSize) {
    final artSize = screenSize.width - 64;
    final artUrl = audioPlayer.currentTrack?.albumArtUrl;
    final isLoading = audioPlayer.isLoading;

    // Auto-load lyrics if track changed
    final track = audioPlayer.currentTrack;
    if (track != null && _lastLyricsTrack != track.id) {
      _lastLyricsTrack = track.id;
      _loadLyricsForOverlay(track.name, track.artistName);
    }

    return Column(
      children: [
        // PageView for swipe between album art and lyrics
        SizedBox(
          width: artSize,
          height: artSize,
          child: PageView(
            controller: _pageController,
            onPageChanged: (index) => setState(() => _currentPage = index),
            children: [
              // Page 0: Album Art
              _buildAlbumArtImage(artSize, artUrl, isLoading),
              // Page 1: Lyrics
              _buildLyricsPage(artSize, artUrl, audioPlayer),
            ],
          ),
        ),
        // Page indicator dots
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _buildPageDot(0),
            const SizedBox(width: 8),
            _buildPageDot(1),
          ],
        ),
      ],
    );
  }

  Widget _buildPageDot(int index) {
    final isActive = _currentPage == index;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: isActive ? 24 : 8,
      height: 8,
      decoration: BoxDecoration(
        color: isActive ? GlassTheme.primaryColor : Colors.grey[600],
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }

  /// Upgrade a YT Music thumbnail URL to high resolution for the player screen.
  String _getHighResThumbnail(String url) {
    // YT Music URLs: =w60-h60, =w226-h226, =s576 etc.
    // Replace with large size for full-screen player display
    final upgraded = url
        .replaceAll(RegExp(r'=w\d+-h\d+-'), '=w544-h544-')
        .replaceAll(RegExp(r'=s\d+'), '=s544');
    return upgraded;
  }

  Widget _buildAlbumArtImage(double artSize, String? artUrl, bool isLoading) {
    final highResUrl = artUrl != null ? _getHighResThumbnail(artUrl) : null;
    final audioPlayer = ref.read(audioPlayerProvider);
    final trackId = audioPlayer.currentTrack?.id;

    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: artSize,
          height: artSize,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.5),
                blurRadius: 30,
                offset: const Offset(0, 20),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: OfflineAwareImage(
              imageUrl: highResUrl,
              trackId: trackId,
              width: artSize,
              height: artSize,
              fit: BoxFit.cover,
              errorWidget: _buildDefaultArt(),
            ),
          ),
        ),
        // Swipe hint
        Positioned(
          bottom: 12,
          right: 12,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.swipe_left, size: 14, color: Colors.white70),
                const SizedBox(width: 4),
                Text(
                  'Swipe for lyrics',
                  style: TextStyle(color: Colors.white70, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
        // Loading overlay
        if (isLoading)
          Container(
            width: artSize,
            height: artSize,
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.6),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const CircularProgressIndicator(
                  color: Color(0xFF1DB954),
                  strokeWidth: 3,
                ),
                const SizedBox(height: 16),
                Text(
                  'Loading...',
                  style: TextStyle(color: Colors.grey[300], fontSize: 14),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildLyricsPage(double artSize, String? artUrl, audioPlayer) {
    return Stack(
      children: [
        Container(
          width: artSize,
          height: artSize,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.5),
                blurRadius: 30,
                offset: const Offset(0, 20),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SyncedLyricsView(
              syncedLyrics: _lyrics?.isSynced == true ? _lyrics?.lyrics : null,
              plainLyrics: _lyrics?.isSynced != true ? _lyrics?.lyrics : null,
              positionStream: audioPlayer.player.stream.position,
              albumArtUrl: artUrl,
              isLoading: _isLoadingLyrics,
            ),
          ),
        ),
        // Fullscreen button
        Positioned(
          bottom: 12,
          right: 12,
          child: GestureDetector(
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const FullscreenLyricsScreen(),
                ),
              );
            },
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(8),
              ),
              child:
                  const Icon(Icons.fullscreen, color: Colors.white, size: 24),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _loadLyricsForOverlay(
      String trackName, String artistName) async {
    setState(() => _isLoadingLyrics = true);

    final result = await _lyricsService.getLyrics(
      trackName: trackName,
      artistName: artistName,
    );

    if (mounted) {
      setState(() {
        _lyrics = result;
        _isLoadingLyrics = false;
      });
    }
  }

  Widget _buildDefaultArt() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.black,
        image: const DecorationImage(
          image: AssetImage('assets/logo.png'),
          fit: BoxFit.cover,
          opacity: 0.6,
        ),
      ),
      child: Center(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Image.asset(
            'assets/logo.png',
            width: 150,
            height: 150,
            fit: BoxFit.contain,
          ),
        ),
      ),
    );
  }

  Widget _buildTrackInfo(audioPlayer) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                audioPlayer.currentVideoTitle ??
                    audioPlayer.currentTrack?.name ??
                    'Unknown Track',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                audioPlayer.currentTrack?.artistName ?? 'Unknown Artist',
                style: TextStyle(
                  color: Colors.grey[400],
                  fontSize: 16,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        // Download button
        _buildDownloadButton(audioPlayer),
        // Like button
        IconButton(
          icon: const Icon(Icons.favorite_border),
          color: Colors.white,
          onPressed: () {
            // TODO: Add to liked songs
          },
        ),
      ],
    );
  }

  Widget _buildDownloadButton(audioPlayer) {
    final downloadService = DownloadService();
    final track = audioPlayer.currentTrack;
    final videoId = audioPlayer.currentVideoId;

    if (track == null) {
      return const SizedBox.shrink();
    }

    final isDownloaded = downloadService.isDownloaded(track.id);
    final isDownloading = downloadService.isDownloading(track.id);

    return IconButton(
      icon: Icon(
        isDownloaded
            ? Icons.download_done
            : isDownloading
                ? Icons.downloading
                : Icons.download_for_offline_outlined,
        color: isDownloaded ? GlassTheme.primaryColor : Colors.white,
      ),
      onPressed: isDownloaded || isDownloading || videoId == null
          ? null
          : () => _downloadCurrentTrack(track, videoId),
    );
  }

  Future<void> _downloadCurrentTrack(track, String videoId) async {
    final downloadService = DownloadService();
    final server = StreamingServer.instance;

    // Get stream URL from the currently active server source
    final info = server.getSource(videoId);

    if (info != null) {
      await downloadService.downloadTrack(track, info.url.toString());
      if (mounted) {
        setState(() {}); // Refresh UI
      }
    } else {
      // Do nothing if play first is required
    }
  }

  Widget _buildProgressBar(audioPlayer) {
    // Use current player state as initial data to preserve state on screen rebuild
    return StreamBuilder<Duration>(
      stream: audioPlayer.player.stream.position,
      initialData: audioPlayer.player.state.position,
      builder: (context, posSnapshot) {
        return StreamBuilder<Duration>(
          stream: audioPlayer.player.stream.duration,
          initialData: audioPlayer.player.state.duration,
          builder: (context, durSnapshot) {
            final position =
                posSnapshot.data ?? audioPlayer.player.state.position;
            final duration =
                durSnapshot.data ?? audioPlayer.player.state.duration;
            final maxSeconds =
                duration.inSeconds > 0 ? duration.inSeconds.toDouble() : 1.0;

            return Column(
              children: [
                SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 4,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 14,
                    ),
                    activeTrackColor: Colors.white,
                    inactiveTrackColor: Colors.grey[800],
                    thumbColor: Colors.white,
                    overlayColor: Colors.white.withOpacity(0.2),
                  ),
                  child: Slider(
                    value: position.inSeconds.toDouble().clamp(0, maxSeconds),
                    max: maxSeconds,
                    onChanged: (value) {
                      audioPlayer.seek(Duration(seconds: value.toInt()));
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _formatDuration(position),
                        style: TextStyle(
                          color: Colors.grey[400],
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        _formatDuration(duration),
                        style: TextStyle(
                          color: Colors.grey[400],
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildMainControls(audioPlayer) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        // Shuffle - synced with audioPlayer state
        IconButton(
          icon: Icon(
            Icons.shuffle,
            color: audioPlayer.isShuffled
                ? GlassTheme.primaryColor
                : Colors.grey[400],
          ),
          iconSize: 24,
          onPressed: () {
            HapticFeedback.selectionClick();
            audioPlayer.toggleShuffle();
            setState(() {});
          },
        ),

        // Previous
        IconButton(
          icon: const Icon(Icons.skip_previous),
          color: Colors.white,
          iconSize: 36,
          onPressed: () async {
            HapticFeedback.selectionClick();
            await audioPlayer.playPrevious();
          },
        ),

        // Play/Pause - StreamBuilder for reactive state
        StreamBuilder<bool>(
          stream: audioPlayer.player.stream.playing,
          initialData: audioPlayer.player.state.playing,
          builder: (context, snapshot) {
            final isPlaying = snapshot.data ?? audioPlayer.player.state.playing;
            return GestureDetector(
              onTap: () async {
                HapticFeedback.selectionClick();
                if (isPlaying) {
                  await audioPlayer.pause();
                } else {
                  await audioPlayer.play();
                }
              },
              child: Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isPlaying ? Icons.pause : Icons.play_arrow,
                  color: Colors.black,
                  size: 36,
                ),
              ),
            );
          },
        ),

        // Next
        IconButton(
          icon: const Icon(Icons.skip_next),
          color: Colors.white,
          iconSize: 36,
          onPressed: () async {
            HapticFeedback.selectionClick();
            await audioPlayer.playNext();
          },
        ),

        // Repeat - synced with audioPlayer state
        IconButton(
          icon: Icon(
            audioPlayer.repeatMode == 2 ? Icons.repeat_one : Icons.repeat,
            color: audioPlayer.repeatMode > 0
                ? GlassTheme.primaryColor
                : Colors.grey[400],
          ),
          iconSize: 24,
          onPressed: () {
            HapticFeedback.selectionClick();
            audioPlayer.cycleRepeat();
            setState(() {});
          },
        ),
      ],
    );
  }

  Widget _buildVolumeControl(audioPlayer) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Icon(
            _volume == 0 ? Icons.volume_off : Icons.volume_down,
            color: Colors.grey[400],
            size: 20,
          ),
          Expanded(
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 5,
                ),
                activeTrackColor: Colors.white,
                inactiveTrackColor: Colors.grey[800],
                thumbColor: Colors.white,
              ),
              child: Slider(
                value: _volume,
                onChanged: (value) {
                  setState(() => _volume = value);
                  audioPlayer.player.setVolume(value * 100);
                },
              ),
            ),
          ),
          Icon(
            Icons.volume_up,
            color: Colors.grey[400],
            size: 20,
          ),
        ],
      ),
    );
  }

  void _showQueueModal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent, // Let the Glass handle background
      builder: (context) => const QueueModal(),
    );
  }

  void _showOptionsMenu() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1A1A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildMenuItem(Icons.favorite_border, 'Like'),
            _buildMenuItem(Icons.playlist_add, 'Add to playlist'),
            _buildMenuItem(Icons.download_outlined, 'Download'),
            _buildMenuItem(Icons.share_outlined, 'Share'),
            _buildMenuItem(Icons.person_outline, 'View artist'),
            _buildMenuItem(Icons.album_outlined, 'View album'),
          ],
        ),
      ),
    );
  }

  Widget _buildMenuItem(IconData icon, String label) {
    return ListTile(
      leading: Icon(icon, color: Colors.white),
      title: Text(label, style: const TextStyle(color: Colors.white)),
      onTap: () {
        Navigator.pop(context);
        // TODO: Implement action
      },
    );
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  String _getSourceName(dynamic source) {
    if (source == null) return 'YOUTUBE';
    final str = source.toString();
    if (str.contains('youtube')) return 'YOUTUBE';
    if (str.contains('jiosaavn')) return 'JIOSAAVN';
    return 'YOUTUBE';
  }
}
