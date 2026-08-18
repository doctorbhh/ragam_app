import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../services/ytmusic_service.dart';
import '../../services/jiosaavn_service.dart';
import '../../services/youtube_service.dart';
import '../../services/source_preference_service.dart';
import '../theme/glass_theme.dart';
import '../../providers.dart';

class QueueModal extends ConsumerStatefulWidget {
  const QueueModal({super.key});

  @override
  ConsumerState<QueueModal> createState() => _QueueModalState();
}

class _QueueModalState extends ConsumerState<QueueModal>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  // State needed from the original player_screen for related tabs
  bool _relatedLoaded = false;
  bool _relatedLoading = false;
  List<dynamic> _jiosaavnResults = [];
  List<dynamic> _ytMusicResults = [];
  List<dynamic> _youtubeResults = [];
  PreferredTrack? _currentPreferredTrack;

  ScrollController? _queueScrollController;
  int? _lastScrolledToIndex;
  bool _isQueueReady =
      false; // Delays real queue render so modal opens instantly

  final _youtubeService = YouTubeService();
  final _ytMusicService = YTMusicService();
  final _jiosaavnService = JioSaavnService();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);

    // Delay queue rendering so the modal shell opens instantly with shimmer
    Future.delayed(const Duration(milliseconds: 150), () {
      if (mounted) setState(() => _isQueueReady = true);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadCurrentPreference();
    });
  }

  Future<void> _loadCurrentPreference() async {
    final audioPlayer = ref.read(audioPlayerProvider);
    final track = audioPlayer.currentTrack;
    if (track == null) return;

    await sourcePreferenceService.init();
    final pref = await sourcePreferenceService.getPreference(track.id);
    if (mounted) {
      setState(() => _currentPreferredTrack = pref);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _queueScrollController?.dispose();
    super.dispose();
  }

  // -- The search logic migrated from player_screen.dart --
  Future<void> _loadRelatedSources(audioPlayer) async {
    final track = audioPlayer.currentTrack;
    if (track == null) return;

    setState(() => _relatedLoading = true);

    try {
      final futures = <Future>[
        _youtubeService
            .searchVideosAsMap('${track.name} ${track.artistName}', limit: 5)
            .then((val) =>
                setState(() => _youtubeResults = val.take(5).toList())),
        _ytMusicService
            .searchSongs('${track.name} ${track.artistName}')
            .then((val) => setState(() => _ytMusicResults = val)),
        _jiosaavnService
            .searchAlternatives('${track.name} ${track.artistName}')
            .then((val) => setState(() => _jiosaavnResults = val)),
      ];

      await Future.wait(futures);
      await _loadCurrentPreference();

      if (mounted) {
        setState(() {
          _relatedLoaded = true;
          _relatedLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _relatedLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load sources: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final audioPlayer = ref.watch(audioPlayerProvider);

    return Scaffold(
      backgroundColor:
          Colors.transparent, // Background is transparent for glass modal
      body: Stack(
        children: [
          // Dismiss area at top
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: MediaQuery.of(context).size.height * 0.1,
            child: GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(color: Colors.transparent),
            ),
          ),

          // Main Modal Body
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: MediaQuery.of(context).size.height * 0.9,
            child: ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E1E).withOpacity(0.6),
                    border: Border(
                      top: BorderSide(
                          color: Colors.white.withOpacity(0.1), width: 1),
                    ),
                  ),
                  child: Column(
                    children: [
                      // Handle
                      Center(
                        child: Container(
                          margin: const EdgeInsets.only(top: 12, bottom: 4),
                          width: 40,
                          height: 5,
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.3),
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      ),

                      // Tabs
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

                      // Content Area
                      Expanded(
                        child: TabBarView(
                          controller: _tabController,
                          children: [
                            _buildQueueTab(audioPlayer),
                            _buildRelatedTab(audioPlayer),
                          ],
                        ),
                      ),

                      // Miniplayer at bottom
                      _buildMiniplayer(audioPlayer),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniplayer(audioPlayer) {
    if (audioPlayer.currentTrack == null) return const SizedBox.shrink();

    final track = audioPlayer.currentTrack!;

    return Container(
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.2),
        border: Border(
          top: BorderSide(color: Colors.white.withOpacity(0.05), width: 1),
        ),
      ),
      padding: const EdgeInsets.only(bottom: 24, top: 12, left: 16, right: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              // Track Info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      audioPlayer.currentVideoTitle ?? track.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      track.artistName,
                      style: TextStyle(
                        color: Colors.grey[400],
                        fontSize: 13,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),

              // Play/Pause Button
              StreamBuilder<bool>(
                stream: audioPlayer.player.stream.playing,
                initialData: audioPlayer.player.state.playing,
                builder: (context, snapshot) {
                  final isPlaying =
                      snapshot.data ?? audioPlayer.player.state.playing;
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
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isPlaying ? Icons.pause : Icons.play_arrow,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Progress Bar
          StreamBuilder<Duration>(
            stream: audioPlayer.player.stream.position,
            initialData: audioPlayer.player.state.position,
            builder: (context, posSnapshot) {
              final position =
                  posSnapshot.data ?? audioPlayer.player.state.position;
              return StreamBuilder<Duration>(
                stream: audioPlayer.player.stream.duration,
                initialData: audioPlayer.player.state.duration,
                builder: (context, durSnapshot) {
                  final duration =
                      durSnapshot.data ?? audioPlayer.player.state.duration;

                  double value = 0;
                  if (duration.inMilliseconds > 0) {
                    value = position.inMilliseconds / duration.inMilliseconds;
                  }

                  return ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: value.clamp(0.0, 1.0),
                      backgroundColor: Colors.white.withOpacity(0.1),
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                      minHeight: 3,
                    ),
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }

  // -- Copied from player_screen.dart & adapted slightly --
  Widget _buildQueueTab(audioPlayer) {
    // Show shimmer skeleton while queue is loading
    if (!_isQueueReady) return _buildShimmerList();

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
          const Divider(color: Colors.white10, height: 32),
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

    // Create/recreate ScrollController with initialScrollOffset targeting the current track.
    // Each queue item is approx 72px. Index in list = currentIndex + 1 (header is index 0).
    // This makes the list START at the right position, avoiding all timing issues.
    const double estimatedItemHeight = 72.0;
    if (_lastScrolledToIndex != currentIndex) {
      _lastScrolledToIndex = currentIndex;
      _queueScrollController?.dispose();
      _queueScrollController = ScrollController(
        initialScrollOffset: currentIndex >= 0
            ? ((currentIndex + 1) * estimatedItemHeight) // +1 for header row
                .clamp(0.0, double.infinity)
            : 0.0,
      );
    }

    return ListView.builder(
      controller: _queueScrollController,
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

        final item = _buildQueueItem(
          title: trackTitle,
          artist: trackArtist,
          imgUrl: track.albumArtUrl,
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

        return item;
      },
    );
  }

  Widget _buildQueueItem({
    required String title,
    required String artist,
    String? imgUrl,
    required int trackIndex,
    required audioPlayer,
    String? trackId,
    bool isPlaying = false,
    VoidCallback? onTap,
    Function(DismissDirection)? onDismissed,
  }) {
    final tile = ListTile(
      onTap: onTap,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Container(
          width: 48,
          height: 48,
          color: Colors.grey[800],
          child: imgUrl != null
              ? Image.network(imgUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => _defaultIcon(isPlaying))
              : _defaultIcon(isPlaying),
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
        style: TextStyle(color: Colors.grey[500], fontSize: 13),
      ),
      trailing: isPlaying
          ? Icon(Icons.volume_up, color: GlassTheme.primaryColor, size: 20)
          : const Icon(Icons.more_horiz, color: Colors.grey),
    );

    if (onDismissed != null && !isPlaying && trackIndex >= 0) {
      return Dismissible(
        key: ValueKey('queue_${trackId ?? trackIndex}_$trackIndex'),
        direction: DismissDirection.endToStart,
        confirmDismiss: (direction) async {
          onDismissed(direction);
          return false;
        },
        background: Container(
          color: Colors.red.withOpacity(0.8),
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          child: const Icon(Icons.delete, color: Colors.white),
        ),
        child: tile,
      );
    }
    return tile;
  }

  Widget _defaultIcon(bool isPlaying) {
    return Icon(
      isPlaying ? Icons.equalizer : Icons.music_note,
      color: isPlaying ? GlassTheme.primaryColor : Colors.white54,
    );
  }

  Widget _buildShimmerList() {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      itemCount: 10,
      itemBuilder: (context, index) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.05),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      height: 16,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.05),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: 150,
                      height: 12,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.05),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.05),
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildRelatedTab(audioPlayer) {
    if (!_relatedLoaded && !_relatedLoading) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search, size: 48, color: Colors.white.withOpacity(0.3)),
            const SizedBox(height: 16),
            Text(
              'Find alternative sources',
              style: TextStyle(color: Colors.grey[400], fontSize: 16),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => _loadRelatedSources(audioPlayer),
              icon: const Icon(Icons.refresh),
              label: const Text('Load Sources'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white.withOpacity(0.1),
                foregroundColor: Colors.white,
                elevation: 0,
              ),
            ),
          ],
        ),
      );
    }

    if (_relatedLoading) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(color: Colors.white),
            SizedBox(height: 16),
            Text('Searching sources...', style: TextStyle(color: Colors.grey)),
          ],
        ),
      );
    }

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
              child: const Text('Try again',
                  style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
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
                  if (videoId != null && audioPlayer.currentTrack != null) {
                    await audioPlayer.playYouTubeVideo(videoId, r['title']);
                  }
                },
              )),
        ],
        if (_jiosaavnResults.isNotEmpty) ...[
          _buildSourceHeader('JioSaavn', Icons.album, _jiosaavnResults.length),
          ..._jiosaavnResults.take(5).map((track) => _buildRelatedItem(
                title: track.name,
                artist: track.artistName,
                imageUrl: track.imageUrl,
                source: 'jiosaavn',
                resultId: track.id,
                url: track.url,
                onPlay: () async {
                  if (audioPlayer.currentTrack != null) {
                    await audioPlayer.playJioSaavnTrack(track);
                  }
                },
              )),
        ],
        if (_youtubeResults.isNotEmpty) ...[
          _buildSourceHeader('YouTube (Video)', Icons.play_circle_outline,
              _youtubeResults.length),
          ..._youtubeResults.take(5).map((r) => _buildRelatedItem(
                title: r['title'] ?? '',
                artist: r['author'] ?? '',
                imageUrl: r['thumbnail'],
                source: 'youtube',
                resultId: r['id'] ?? '',
                onPlay: () async {
                  final videoId = r['id'];
                  if (videoId != null && audioPlayer.currentTrack != null) {
                    await audioPlayer.playYouTubeVideo(videoId, r['title']);
                  }
                },
              )),
        ],
        const SizedBox(height: 48), // Padding above miniplayer
      ],
    );
  }

  Widget _buildSourceHeader(String title, IconData icon, int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Colors.grey[400]),
          const SizedBox(width: 8),
          Text(
            title,
            style: TextStyle(
              color: Colors.grey[400],
              fontSize: 14,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRelatedItem({
    required String title,
    required String artist,
    String? imageUrl,
    required VoidCallback onPlay,
    required String source,
    required String resultId,
    String? url,
  }) {
    final isSelected = _currentPreferredTrack != null &&
        _currentPreferredTrack!.source == source &&
        _currentPreferredTrack!.id == resultId;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: Colors.grey[900],
          borderRadius: BorderRadius.circular(4),
          border: isSelected
              ? Border.all(color: GlassTheme.primaryColor, width: 2)
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: imageUrl != null
              ? Image.network(imageUrl, fit: BoxFit.cover)
              : const Icon(Icons.music_note, color: Colors.grey),
        ),
      ),
      title: Text(
        title,
        style: TextStyle(
          color: isSelected ? GlassTheme.primaryColor : Colors.white,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        artist,
        style: TextStyle(color: Colors.grey[500]),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: Icon(
              isSelected ? Icons.star : Icons.star_border,
              color: isSelected ? Colors.amber : Colors.grey[600],
              size: 20,
            ),
            onPressed: () => _setPreference(
              ref.read(audioPlayerProvider),
              source,
              resultId,
              title,
              url: url,
            ),
            tooltip: isSelected ? 'Remove as default' : 'Set as default',
          ),
          IconButton(
            icon: const Icon(Icons.play_circle_outline),
            color: GlassTheme.primaryColor,
            onPressed: onPlay,
          ),
        ],
      ),
    );
  }

  Future<void> _setPreference(
      audioPlayer, String source, String id, String? title,
      {String? url}) async {
    final track = audioPlayer.currentTrack;
    if (track == null) return;

    final isSelected = _currentPreferredTrack != null &&
        _currentPreferredTrack!.source == source &&
        _currentPreferredTrack!.id == id;

    if (mounted) {
      if (isSelected) {
        await sourcePreferenceService.removePreference(track.id);
        setState(() => _currentPreferredTrack = null);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Source preference removed for "${track.name}"')),
        );
      } else {
        final pref = PreferredTrack(
          source: source,
          id: id,
          title: title ?? track.name,
          url: url,
        );
        await sourcePreferenceService.setPreference(track.id, pref);
        setState(() => _currentPreferredTrack = pref);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Source preference saved for "${track.name}"')),
        );
      }
    }
  }
}
