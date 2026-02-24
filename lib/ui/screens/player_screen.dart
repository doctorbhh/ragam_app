import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:ui';
import '../theme/glass_theme.dart';
import '../widgets/synced_lyrics_view.dart';
import '../../providers.dart';
import '../../services/jiosaavn_service.dart';
import '../../services/download_service.dart';
import '../../services/ytmusic_service.dart';
import '../../services/youtube_service.dart';
import '../../services/source_preference_service.dart';
import '../../services/lyrics_service.dart';
import 'fullscreen_lyrics_screen.dart';

/// Spotify-style full-featured player screen
class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key});

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  // Player state
  double _volume = 1.0;

  // Related tab state
  bool _relatedLoaded = false;
  bool _relatedLoading = false;
  List<JioSaavnTrack> _jiosaavnResults = [];
  List<Map<String, dynamic>> _ytMusicResults = [];
  List<Map<String, dynamic>> _youtubeResults = [];
  PreferredTrack? _currentPreferredTrack;

  String? _lastTrackId;

  // Lyrics state
  final LyricsService _lyricsService = LyricsService();
  LyricsResult? _lyrics;
  bool _isLoadingLyrics = false;
  String? _lastLyricsTrack;
  final TextEditingController _lyricsSearchController = TextEditingController();
  List<LyricsResult> _lyricsSearchResults = [];
  bool _showLyricsOverlay = false; // Toggle for lyrics on album art
  late PageController _pageController; // For swipe between art/lyrics
  int _currentPage = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _pageController = PageController(initialPage: 0);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _lyricsSearchController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final audioPlayer = ref.watch(audioPlayerProvider);
    final screenSize = MediaQuery.of(context).size;

    // Detect track change and reset all cached state
    final currentId = audioPlayer.currentTrack?.id;
    if (currentId != null && currentId != _lastTrackId) {
      _lastTrackId = currentId;
      // Reset related tab
      _relatedLoaded = false;
      _relatedLoading = false;
      _jiosaavnResults = [];
      _ytMusicResults = [];
      _youtubeResults = [];
      _currentPreferredTrack = null;
      // Reset lyrics (will be reloaded by _buildAlbumArt and _buildLyricsTab)
      _lastLyricsTrack = null;
      _lyrics = null;
      _lyricsSearchResults = [];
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

                      // Tab Bar for Queue/Lyrics/Alternatives
                      _buildTabSection(audioPlayer),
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
            child: highResUrl != null
                ? Image.network(
                    highResUrl,
                    fit: BoxFit.cover,
                    width: artSize,
                    height: artSize,
                    cacheWidth: 544,
                    errorBuilder: (_, __, ___) => _buildDefaultArt(),
                  )
                : _buildDefaultArt(),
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
    final audioPlayer = ref.read(audioPlayerProvider);
    final downloadService = DownloadService();

    // Get cached stream URL
    final cacheService = audioPlayer.cacheService;
    final cached = cacheService.get(videoId);

    if (cached != null) {
      await downloadService.downloadTrack(track, cached.highQualityUrl);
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

  Widget _buildTabSection(audioPlayer) {
    return Column(
      children: [
        TabBar(
          controller: _tabController,
          indicatorColor: GlassTheme.primaryColor,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.grey[500],
          tabs: const [
            Tab(text: 'Up Next'),
            Tab(text: 'Related'),
          ],
        ),
        SizedBox(
          height: 300,
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildQueueTab(audioPlayer),
              _buildRelatedTab(audioPlayer),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildQueueTab(audioPlayer) {
    final queue = audioPlayer.queue;
    final currentIndex = audioPlayer.currentIndex;

    if (queue.isEmpty) {
      return ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          _buildQueueItem(
            title: audioPlayer.currentVideoTitle ??
                audioPlayer.currentTrack?.name ??
                'Now Playing',
            artist: audioPlayer.currentTrack?.artistName ?? 'Unknown',
            isPlaying: true,
            onTap: null,
            onDismissed: null,
            trackIndex: -1,
            audioPlayer: audioPlayer,
          ),
          const Divider(color: Colors.grey, height: 32),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Queue is empty',
              style: TextStyle(color: Colors.grey[500]),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: queue.length + 1, // +1 for header
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${queue.length} tracks in queue',
                  style: TextStyle(color: Colors.grey[500], fontSize: 12),
                ),
                GestureDetector(
                  onTap: () {
                    audioPlayer.clearQueue();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Queue cleared')),
                      );
                      setState(() {});
                    }
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.delete_sweep,
                          color: Colors.grey[500], size: 16),
                      const SizedBox(width: 4),
                      Text(
                        'Clear',
                        style: TextStyle(color: Colors.grey[500], fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        final trackIndex = index - 1;
        final track = queue[trackIndex];
        final isCurrent = trackIndex == currentIndex;
        final trackTitle = track.name.isNotEmpty ? track.name : 'Unavailable';
        final trackArtist =
            track.artistName.isNotEmpty ? track.artistName : 'Unknown Artist';

        return _buildQueueItem(
          title: trackTitle,
          artist: trackArtist,
          isPlaying: isCurrent,
          trackIndex: trackIndex,
          trackId: track.id,
          audioPlayer: audioPlayer,
          onTap: () async {
            if (track.name.isEmpty) return; // Skip unavailable tracks
            await audioPlayer.playFromQueue(trackIndex);
          },
          onDismissed: isCurrent
              ? null
              : (direction) async {
                  audioPlayer.removeFromQueue(trackIndex);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Removed "$trackTitle" from queue'),
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  }
                },
        );
      },
    );
  }

  Widget _buildQueueItem({
    required String title,
    required String artist,
    required int trackIndex,
    required audioPlayer,
    String? trackId,
    bool isPlaying = false,
    VoidCallback? onTap,
    Function(DismissDirection)? onDismissed,
  }) {
    final tile = ListTile(
      onTap: onTap,
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: Colors.grey[800],
          borderRadius: BorderRadius.circular(4),
        ),
        child: Icon(
          isPlaying ? Icons.equalizer : Icons.music_note,
          color: isPlaying ? GlassTheme.primaryColor : Colors.white54,
        ),
      ),
      title: Text(
        title,
        style: TextStyle(
          color: title == 'Unavailable'
              ? Colors.grey
              : isPlaying
                  ? GlassTheme.primaryColor
                  : Colors.white,
          fontWeight: isPlaying ? FontWeight.bold : FontWeight.normal,
          fontStyle:
              title == 'Unavailable' ? FontStyle.italic : FontStyle.normal,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        artist,
        style: TextStyle(color: Colors.grey[500]),
      ),
      trailing: isPlaying
          ? Icon(Icons.play_arrow, color: GlassTheme.primaryColor)
          : const Icon(Icons.drag_handle, color: Colors.grey),
    );

    // Wrap with Dismissible for swipe gestures (unless currently playing)
    if (onDismissed != null && !isPlaying && trackIndex >= 0) {
      return Dismissible(
        key: ValueKey('queue_${trackId ?? trackIndex}_$trackIndex'),
        direction: DismissDirection.endToStart,
        confirmDismiss: (direction) async {
          onDismissed(direction);
          return false; // We already removed it; returning false avoids the "still in tree" error
        },
        background: Container(
          color: Colors.red,
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          child: const Icon(Icons.delete, color: Colors.white),
        ),
        child: tile,
      );
    }

    return tile;
  }

  Widget _buildLyricsTab() {
    final audioPlayer = ref.read(audioPlayerProvider);
    final track = audioPlayer.currentTrack;

    // Auto-load lyrics when track changes
    if (track != null && _lastLyricsTrack != track.id) {
      _lastLyricsTrack = track.id;
      _loadLyrics(track.name, track.artistName);
    }

    return Column(
      children: [
        // Search bar for manual lyrics search
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _lyricsSearchController,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Search lyrics...',
                    hintStyle: TextStyle(color: Colors.grey[500], fontSize: 14),
                    prefixIcon:
                        Icon(Icons.search, color: Colors.grey[500], size: 20),
                    filled: true,
                    fillColor: Colors.grey[900],
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding:
                        const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                    isDense: true,
                  ),
                  onSubmitted: (query) => _searchLyrics(query),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                icon: const Icon(Icons.search, color: Colors.white),
                onPressed: () => _searchLyrics(_lyricsSearchController.text),
              ),
            ],
          ),
        ),

        // Lyrics content
        Expanded(
          child: _isLoadingLyrics
              ? const Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      Text('Loading lyrics...',
                          style: TextStyle(color: Colors.grey)),
                    ],
                  ),
                )
              : _lyricsSearchResults.isNotEmpty
                  ? _buildLyricsSearchResults()
                  : _lyrics?.hasLyrics == true
                      ? _buildLyricsDisplay()
                      : _buildNoLyrics(),
        ),
      ],
    );
  }

  Widget _buildLyricsDisplay() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Source: ${_lyrics?.source ?? "unknown"}',
                style: TextStyle(color: Colors.grey[500], fontSize: 12),
              ),
              Row(
                children: [
                  if (_lyrics?.isSynced == true)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: GlassTheme.primaryColor,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        'SYNCED',
                        style: TextStyle(color: Colors.white, fontSize: 10),
                      ),
                    ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.refresh, size: 18),
                    color: Colors.grey,
                    onPressed: _clearAndReloadLyrics,
                    tooltip: 'Find different lyrics',
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            _lyrics?.lyrics ?? '',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              height: 1.8,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLyricsSearchResults() {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: _lyricsSearchResults.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${_lyricsSearchResults.length} results found',
                  style: TextStyle(color: Colors.grey[500], fontSize: 12),
                ),
                TextButton(
                  onPressed: () => setState(() => _lyricsSearchResults = []),
                  child: const Text('Clear'),
                ),
              ],
            ),
          );
        }

        final result = _lyricsSearchResults[index - 1];
        return ListTile(
          title: Text(
            result.trackName ?? 'Unknown',
            style: const TextStyle(color: Colors.white),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            result.artistName ?? '',
            style: TextStyle(color: Colors.grey[500]),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (result.isSynced)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  margin: const EdgeInsets.only(right: 8),
                  decoration: BoxDecoration(
                    color: GlassTheme.primaryColor,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text('SYNCED',
                      style: TextStyle(fontSize: 9, color: Colors.white)),
                ),
              const Icon(Icons.arrow_forward_ios, size: 16, color: Colors.grey),
            ],
          ),
          onTap: () => _selectLyrics(result),
        );
      },
    );
  }

  Widget _buildNoLyrics() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.lyrics_outlined, size: 48, color: Colors.grey[600]),
          const SizedBox(height: 16),
          Text(
            _lyrics?.error ?? 'Lyrics not available',
            style: TextStyle(color: Colors.grey[500], fontSize: 16),
          ),
          const SizedBox(height: 8),
          Text(
            'Try searching manually above',
            style: TextStyle(color: Colors.grey[600], fontSize: 14),
          ),
        ],
      ),
    );
  }

  Future<void> _loadLyrics(String trackName, String artistName) async {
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

  Future<void> _searchLyrics(String query) async {
    if (query.isEmpty) return;

    // Dismiss keyboard
    FocusScope.of(context).unfocus();

    setState(() => _isLoadingLyrics = true);

    final results = await _lyricsService.searchLyrics(query);

    if (mounted) {
      setState(() {
        _lyricsSearchResults = results;
        _isLoadingLyrics = false;
      });
    }
  }

  void _selectLyrics(LyricsResult result) {
    final audioPlayer = ref.read(audioPlayerProvider);
    final track = audioPlayer.currentTrack;

    if (track != null) {
      _lyricsService.saveLyrics(track.name, track.artistName, result.lyrics);
    }

    setState(() {
      _lyrics = result;
      _lyricsSearchResults = [];
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Lyrics saved!')),
    );
  }

  void _clearAndReloadLyrics() {
    final audioPlayer = ref.read(audioPlayerProvider);
    final track = audioPlayer.currentTrack;

    if (track != null) {
      _lyricsService.clearSavedLyrics(track.name, track.artistName);
      _lastLyricsTrack = null; // Force reload
      setState(() {
        _lyrics = null;
        _lyricsSearchResults = [];
      });
    }
  }

  Widget _buildRelatedTab(audioPlayer) {
    // Show "Load Related" button if not loaded yet (lazy loading for data saving)
    if (!_relatedLoaded && !_relatedLoading) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search, size: 48, color: Colors.grey[600]),
            const SizedBox(height: 16),
            Text(
              'Find alternative sources',
              style: TextStyle(color: Colors.grey[500], fontSize: 16),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => _loadRelatedSources(audioPlayer),
              icon: const Icon(Icons.refresh),
              label: const Text('Load Sources'),
              style: ElevatedButton.styleFrom(
                backgroundColor: GlassTheme.primaryColor,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      );
    }

    // Loading state
    if (_relatedLoading) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Searching sources...', style: TextStyle(color: Colors.grey)),
          ],
        ),
      );
    }

    // Show results grouped by source
    final hasResults = _ytMusicResults.isNotEmpty ||
        _youtubeResults.isNotEmpty ||
        _jiosaavnResults.isNotEmpty;

    if (!hasResults) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.album_outlined, size: 48, color: Colors.grey[600]),
            const SizedBox(height: 16),
            Text('No alternatives found',
                style: TextStyle(color: Colors.grey[500])),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () => _loadRelatedSources(audioPlayer),
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        // YT Music section
        if (_ytMusicResults.isNotEmpty) ...[
          _buildSourceHeader(
              'YouTube Music', Icons.music_note, _ytMusicResults.length),
          ..._ytMusicResults.take(5).map((r) => _buildRelatedItem(
                title: r['title'] ?? '',
                artist: r['artist'] ?? '',
                imageUrl: r['thumbnail'],
                source: 'ytmusic',
                resultId: r['videoId'] ?? '',
                onPlay: () async {
                  final videoId = r['videoId'];
                  if (videoId != null) {
                    await audioPlayer.playYouTubeVideo(
                        videoId, r['title'] ?? 'Unknown');
                  }
                },
                audioPlayer: audioPlayer,
              )),
        ],

        // YouTube section
        if (_youtubeResults.isNotEmpty) ...[
          _buildSourceHeader(
              'YouTube', Icons.play_circle_outline, _youtubeResults.length),
          ..._youtubeResults.take(5).map((r) => _buildRelatedItem(
                title: r['title'] ?? '',
                artist: r['artist'] ?? '',
                imageUrl: r['thumbnail'],
                source: 'youtube',
                resultId: r['videoId'] ?? '',
                onPlay: () async {
                  final videoId = r['videoId'];
                  if (videoId != null) {
                    await audioPlayer.playYouTubeVideo(
                        videoId, r['title'] ?? 'Unknown');
                  }
                },
                audioPlayer: audioPlayer,
              )),
        ],

        // JioSaavn section
        if (_jiosaavnResults.isNotEmpty) ...[
          _buildSourceHeader(
              'JioSaavn', Icons.library_music, _jiosaavnResults.length),
          ..._jiosaavnResults.take(5).map((track) => _buildRelatedItem(
                title: track.name,
                artist: track.artistName,
                imageUrl: track.imageUrl,
                source: 'jiosaavn',
                resultId: track.id,
                url: track.url,
                onPlay: () async {
                  await audioPlayer.playJioSaavnTrack(track);
                },
                audioPlayer: audioPlayer,
              )),
        ],
      ],
    );
  }

  Widget _buildSourceHeader(String name, IconData icon, int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Row(
        children: [
          Icon(icon, color: GlassTheme.primaryColor, size: 20),
          const SizedBox(width: 8),
          Text(
            name,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '($count)',
            style: TextStyle(color: Colors.grey[500], fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildRelatedItem({
    required String title,
    required String artist,
    String? imageUrl,
    required String source,
    required String resultId,
    String? url,
    required VoidCallback onPlay,
    required dynamic audioPlayer,
  }) {
    final spotifyTrackId = audioPlayer.currentTrack?.id ?? '';
    final isPreferred = _currentPreferredTrack != null &&
        _currentPreferredTrack!.source == source &&
        _currentPreferredTrack!.id == resultId;

    return ListTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: imageUrl != null && imageUrl.isNotEmpty
            ? Image.network(
                imageUrl,
                width: 48,
                height: 48,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _buildPlaceholderArt(),
              )
            : _buildPlaceholderArt(),
      ),
      title: Text(
        title,
        style: TextStyle(
          color: isPreferred ? Colors.amber : Colors.white,
          fontWeight: isPreferred ? FontWeight.bold : FontWeight.normal,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        artist,
        style: TextStyle(color: Colors.grey[500], fontSize: 12),
        maxLines: 1,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Preference button
          IconButton(
            icon: Icon(
              isPreferred ? Icons.star : Icons.star_border,
              color: isPreferred ? Colors.amber : Colors.grey[600],
              size: 20,
            ),
            onPressed: () => _togglePreference(
              spotifyTrackId: spotifyTrackId,
              source: source,
              resultId: resultId,
              title: title,
              url: url,
            ),
            tooltip: isPreferred ? 'Remove as default' : 'Set as default',
          ),
          // Play button
          IconButton(
            icon: const Icon(Icons.play_circle_outline),
            color: GlassTheme.primaryColor,
            onPressed: onPlay,
          ),
        ],
      ),
    );
  }

  Widget _buildPlaceholderArt() {
    return Container(
      width: 48,
      height: 48,
      color: Colors.grey[800],
      child: const Icon(Icons.music_note, color: Colors.white54),
    );
  }

  Future<void> _loadRelatedSources(dynamic audioPlayer) async {
    final track = audioPlayer.currentTrack;
    if (track == null) return;

    setState(() {
      _relatedLoading = true;
      _relatedLoaded = false;
    });

    final query = '${track.name} ${track.artistName}';

    try {
      // Fetch from all sources in parallel
      final results = await Future.wait([
        YTMusicService()
            .searchSongs(query)
            .catchError((_) => <Map<String, dynamic>>[]),
        YouTubeService()
            .searchVideosAsMap(query, limit: 5)
            .catchError((_) => <Map<String, dynamic>>[]),
        JioSaavnService()
            .searchAlternatives(query)
            .catchError((_) => <JioSaavnTrack>[]),
        sourcePreferenceService.getPreference(track.id),
      ]);

      // Load current preference
      final savedPref = results[3] as PreferredTrack?;

      if (mounted) {
        setState(() {
          _ytMusicResults = List<Map<String, dynamic>>.from(results[0] as List);
          _youtubeResults = List<Map<String, dynamic>>.from(results[1] as List);
          _jiosaavnResults = List<JioSaavnTrack>.from(results[2] as List);
          _currentPreferredTrack = savedPref;
          _relatedLoading = false;
          _relatedLoaded = true;
        });
      }
    } catch (e) {
      print('❌ Failed to load related sources: $e');
      if (mounted) {
        setState(() {
          _relatedLoading = false;
          _relatedLoaded = true;
        });
      }
    }
  }

  Future<void> _togglePreference({
    required String spotifyTrackId,
    required String source,
    required String resultId,
    required String title,
    String? url,
  }) async {
    if (spotifyTrackId.isEmpty) return;

    // Check if this specific result is already preferred
    final isCurrentlyPreferred = _currentPreferredTrack != null &&
        _currentPreferredTrack!.source == source &&
        _currentPreferredTrack!.id == resultId;

    if (isCurrentlyPreferred) {
      // Remove preference
      await sourcePreferenceService.removePreference(spotifyTrackId);
      setState(() => _currentPreferredTrack = null);
    } else {
      // Check if there's an existing download and delete it
      final downloadService = DownloadService();
      await downloadService.init();
      final existingDownload = downloadService.getDownload(spotifyTrackId);

      if (existingDownload != null) {
        await downloadService.deleteDownload(spotifyTrackId);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  'Cleared old cache for "${existingDownload.trackInfo.name}"'),
              backgroundColor: Colors.orange,
              duration: const Duration(seconds: 2),
            ),
          );
        }
      }

      // Set new preference with specific track
      final preferred = PreferredTrack(
        source: source,
        id: resultId,
        title: title,
        url: url,
      );
      await sourcePreferenceService.setPreference(spotifyTrackId, preferred);
      setState(() => _currentPreferredTrack = preferred);
    }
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
