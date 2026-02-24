import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers.dart';
import '../../models/track.dart';
import '../../services/download_service.dart';
import '../../services/library_service.dart';
import '../theme/glass_theme.dart';
import 'player_screen.dart';

/// Playlist/Album detail screen showing all tracks with queue support
class PlaylistDetailScreen extends ConsumerStatefulWidget {
  final String playlistId;
  final String playlistName;
  final String? imageUrl;

  const PlaylistDetailScreen({
    super.key,
    required this.playlistId,
    required this.playlistName,
    this.imageUrl,
  });

  @override
  ConsumerState<PlaylistDetailScreen> createState() =>
      _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends ConsumerState<PlaylistDetailScreen> {
  List<Map<String, dynamic>> _tracks = [];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _isNavigating = false;
  bool _isSavedToLibrary = false;
  int _totalTracks = 0;

  @override
  void initState() {
    super.initState();
    _checkIfSaved();
    _loadAllTracks();
  }

  /// Load ALL tracks from playlist or album using pagination
  Future<void> _loadAllTracks() async {
    setState(() => _isLoading = true);

    try {
      final spotifyService = ref.read(spotifyGqlProvider);

      // Extract ID and detect type from URI
      String id = widget.playlistId;
      bool isAlbum = id.contains(':album:');

      if (id.contains(':')) {
        id = id.split(':').last;
      }

      List<Map<String, dynamic>> allTracks = [];
      int offset = 0;
      const int limit = 100;
      bool hasMore = true;

      while (hasMore) {
        try {
          // Use appropriate API based on type
          final Map<String, dynamic> result;

          final authService = ref.read(authServiceProvider);
          final creds = authService.credentials;

          if (creds?.sapisid != null && creds?.cookieString != null) {
            final ytMusicService = ref.read(ytMusicServiceProvider);
            result = await ytMusicService.getPlaylist(id,
                sapisid: creds!.sapisid, cookieString: creds.cookieString);
          } else {
            if (isAlbum) {
              result = await spotifyService.getAlbumTracks(id,
                  offset: offset, limit: limit);
            } else {
              result = await spotifyService.getPlaylistTracks(id,
                  offset: offset, limit: limit);
            }
          }

          final trackItems = result['items'];
          if (trackItems == null || (trackItems as List).isEmpty) {
            print('⚠️ No items found');
            break;
          }

          final total = result['total'] as int? ?? 0;
          allTracks.addAll(trackItems.cast<Map<String, dynamic>>());
          offset += limit;
          hasMore = allTracks.length < total && trackItems.isNotEmpty;

          if (mounted) {
            setState(() {
              _tracks = List.from(allTracks);
              _totalTracks = total;
              _isLoading = false;
              _isLoadingMore = hasMore;
            });
          }
        } catch (e) {
          print('⚠️ Error in pagination loop: $e');
          hasMore = false;
        }
      }

      // Fallback: If no tracks were loaded from the API (due to error/offline),
      // try to recover them from the local LibraryService.
      if (allTracks.isEmpty) {
        print(
            '⚠️ API fetch failed or empty, checking local LibraryService for offline tracks...');
        final savedItem = libraryService.getItem(widget.playlistId);
        if (savedItem != null &&
            savedItem.tracks != null &&
            savedItem.tracks!.isNotEmpty) {
          allTracks = List.from(savedItem.tracks!);
          print('📦 Loaded ${allTracks.length} tracks from local storage');

          if (mounted) {
            setState(() {
              _tracks = List.from(allTracks);
              _totalTracks = allTracks.length;
              _isLoading = false;
              _isLoadingMore = false;
            });
          }
        } else {
          // Throw exception so the catch block handles it
          throw Exception(
              'No tracks found online and no offline copy available');
        }
      }

      print(
          '✅ Loaded ${allTracks.length} tracks from ${isAlbum ? 'album' : 'playlist'}');
    } catch (e) {
      print('❌ Error loading tracks: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isLoadingMore = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error loading: $e')),
        );
      }
    }
  }

  /// Check if this playlist/album is saved to local library
  Future<void> _checkIfSaved() async {
    await libraryService.init();
    if (mounted) {
      setState(() {
        _isSavedToLibrary = libraryService.isSaved(widget.playlistId);
      });
    }
  }

  /// Toggle save to library
  Future<void> _toggleSaveToLibrary() async {
    final item = SavedLibraryItem(
      id: widget.playlistId,
      name: widget.playlistName,
      type: widget.playlistId.contains(':album:') ? 'Album' : 'Playlist',
      imageUrl: widget.imageUrl,
      tracks: _tracks,
    );
    final isSaved = await libraryService.toggle(item);
    if (mounted) {
      setState(() => _isSavedToLibrary = isSaved);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              isSaved ? 'Added to your Library' : 'Removed from your Library'),
          backgroundColor: isSaved ? GlassTheme.primaryColor : Colors.grey[700],
          duration: const Duration(seconds: 1),
        ),
      );
    }
  }

  /// Convert API track data to Track model
  Track _mapToTrack(Map<String, dynamic> data) {
    return Track(
      id: data['id'] ?? '',
      name: data['name'] ?? 'Unknown',
      artistName: (data['artists'] as List?)?.firstOrNull?['name'] ?? '',
      albumName: data['album']?['name'] ?? '',
      durationMs: data['duration_ms'] as int? ?? 0,
      albumArtUrl: (data['album']?['images'] as List?)?.firstOrNull?['url'],
    );
  }

  /// Play all tracks with queue support
  Future<void> _playAll({bool shuffle = false}) async {
    if (_tracks.isEmpty || _isNavigating) return;
    _isNavigating = true;

    try {
      final audioPlayer = ref.read(audioPlayerProvider);
      final trackModels = _tracks.map(_mapToTrack).toList();

      // Set the queue with all tracks
      audioPlayer.setQueue(trackModels, startIndex: 0, shuffle: shuffle);

      // Navigate first, then start playback (avoids double PlayerScreen if user taps mini player during load)
      audioPlayer.playTrack(audioPlayer.queue.first);

      if (mounted) {
        await Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute(builder: (_) => const PlayerScreen()),
        );
      }
    } finally {
      _isNavigating = false;
    }
  }

  /// Play a specific track and set queue from this point
  Future<void> _playTrack(int index) async {
    if (index < 0 || index >= _tracks.length || _isNavigating) return;
    _isNavigating = true;

    try {
      final audioPlayer = ref.read(audioPlayerProvider);
      final trackModels = _tracks.map(_mapToTrack).toList();

      // Set queue starting from this track
      audioPlayer.setQueue(trackModels, startIndex: index);

      // Navigate first, then start playback
      audioPlayer.playTrack(trackModels[index]);

      if (mounted) {
        await Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute(builder: (_) => const PlayerScreen()),
        );
      }
    } finally {
      _isNavigating = false;
    }
  }

  /// Download all tracks with confirmation
  void _downloadAll() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A1A),
        title: const Text(
          'Download All Tracks?',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          'This will download ${_tracks.length} tracks for offline playback.\n\nThis may use significant storage and data.',
          style: TextStyle(color: Colors.grey[400]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _startDownloadAll();
            },
            child: const Text(
              'Download All',
              style: TextStyle(color: GlassTheme.primaryColor),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _startDownloadAll() async {
    final downloadService = DownloadService();
    await downloadService.init();

    final trackModels = _tracks.map(_mapToTrack).toList();

    // Filter out already downloaded tracks
    final tracksToDownload =
        trackModels.where((t) => !downloadService.isDownloaded(t.id)).toList();

    if (tracksToDownload.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('All tracks already downloaded'),
            backgroundColor: Colors.green,
          ),
        );
      }
      return;
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Downloading ${tracksToDownload.length} tracks in background...'),
          backgroundColor: GlassTheme.primaryColor,
          duration: const Duration(seconds: 2),
        ),
      );
    }

    // Download tracks using downloadWithSearch which handles URL fetching
    for (final track in tracksToDownload) {
      try {
        // Use downloadWithSearch which searches YouTube for URL
        downloadService.downloadWithSearch(track);
      } catch (e) {
        print('⚠️ Failed to queue ${track.name}: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0D0D),
      body: CustomScrollView(
        slivers: [
          // App bar with image
          SliverAppBar(
            expandedHeight: 280,
            pinned: true,
            backgroundColor: const Color(0xFF0D0D0D),
            flexibleSpace: FlexibleSpaceBar(
              title: Text(
                widget.playlistName,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  shadows: [Shadow(blurRadius: 8, color: Colors.black)],
                ),
              ),
              background: Stack(
                fit: StackFit.expand,
                children: [
                  widget.imageUrl != null
                      ? Image.network(
                          widget.imageUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => _buildDefaultCover(),
                        )
                      : _buildDefaultCover(),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withOpacity(0.8),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Track count and controls
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Track count
                  Text(
                    '${_tracks.length} ${_totalTracks > 0 ? 'of $_totalTracks' : ''} tracks',
                    style: TextStyle(color: Colors.grey[500], fontSize: 14),
                  ),
                  const SizedBox(height: 16),

                  // Control buttons
                  Row(
                    children: [
                      // Shuffle play button
                      ElevatedButton.icon(
                        onPressed: _tracks.isNotEmpty
                            ? () => _playAll(shuffle: true)
                            : null,
                        icon: const Icon(Icons.shuffle, size: 20),
                        label: const Text('Shuffle'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: GlassTheme.primaryColor,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 20, vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      // Play button
                      FloatingActionButton(
                        heroTag: 'play_all',
                        onPressed: _tracks.isNotEmpty ? () => _playAll() : null,
                        backgroundColor: GlassTheme.primaryColor,
                        child: const Icon(Icons.play_arrow,
                            color: Colors.black, size: 32),
                      ),
                      const Spacer(),
                      // Save to library
                      IconButton(
                        icon: Icon(
                          _isSavedToLibrary
                              ? Icons.favorite
                              : Icons.favorite_border,
                          color: _isSavedToLibrary
                              ? GlassTheme.primaryColor
                              : Colors.white,
                        ),
                        onPressed: _toggleSaveToLibrary,
                        tooltip: _isSavedToLibrary
                            ? 'Remove from Library'
                            : 'Save to Library',
                      ),
                      // Download all
                      IconButton(
                        icon: const Icon(Icons.download_outlined,
                            color: Colors.white),
                        onPressed: _tracks.isNotEmpty ? _downloadAll : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Track list
          _isLoading
              ? const SliverFillRemaining(
                  child: Center(
                      child:
                          CircularProgressIndicator(color: Color(0xFF1DB954))),
                )
              : _tracks.isEmpty
                  ? SliverFillRemaining(
                      child: Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.music_off,
                                size: 48, color: Colors.grey[600]),
                            const SizedBox(height: 16),
                            Text('No tracks found',
                                style: TextStyle(color: Colors.grey[500])),
                          ],
                        ),
                      ),
                    )
                  : SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          if (index >= _tracks.length) {
                            return _isLoadingMore
                                ? const Padding(
                                    padding: EdgeInsets.all(16),
                                    child: Center(
                                        child: CircularProgressIndicator(
                                            color: Color(0xFF1DB954))),
                                  )
                                : null;
                          }
                          return _buildTrackItem(_tracks[index], index);
                        },
                        childCount: _tracks.length + (_isLoadingMore ? 1 : 0),
                      ),
                    ),

          // Bottom padding for mini player
          const SliverToBoxAdapter(child: SizedBox(height: 140)),
        ],
      ),
    );
  }

  Widget _buildDefaultCover() {
    return Container(
      color: Colors.grey[850],
      child: const Center(
        child: Icon(Icons.queue_music, size: 80, color: Colors.white38),
      ),
    );
  }

  Widget _buildTrackItem(Map<String, dynamic> track, int index) {
    final name = track['name'] ?? 'Unknown';
    final artists =
        (track['artists'] as List?)?.map((a) => a['name']).join(', ') ??
            'Unknown';
    final imageUrl = (track['album']?['images'] as List?)?.firstOrNull?['url'];
    final durationMs = track['duration_ms'] as int? ?? 0;
    final duration = Duration(milliseconds: durationMs);
    final durationStr =
        '${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 28,
            child: Text(
              '${index + 1}',
              style: TextStyle(color: Colors.grey[500], fontSize: 14),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(width: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Container(
              width: 44,
              height: 44,
              color: Colors.grey[800],
              child: imageUrl != null
                  ? Image.network(imageUrl, fit: BoxFit.cover)
                  : const Icon(Icons.music_note,
                      color: Colors.white54, size: 24),
            ),
          ),
        ],
      ),
      title: Text(
        name,
        style: const TextStyle(color: Colors.white, fontSize: 15),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        artists,
        style: TextStyle(color: Colors.grey[500], fontSize: 13),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(durationStr,
              style: TextStyle(color: Colors.grey[600], fontSize: 12)),
          IconButton(
            icon: const Icon(Icons.more_vert, color: Colors.grey, size: 20),
            onPressed: () => _showTrackOptions(track, index),
          ),
        ],
      ),
      onTap: () => _playTrack(index),
    );
  }

  void _showTrackOptions(Map<String, dynamic> track, int index) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1A1A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(top: 12),
            decoration: BoxDecoration(
              color: Colors.grey[600],
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 16),
          ListTile(
            leading: const Icon(Icons.play_arrow, color: Colors.white),
            title: const Text('Play', style: TextStyle(color: Colors.white)),
            onTap: () {
              Navigator.pop(context);
              _playTrack(index);
            },
          ),
          ListTile(
            leading: const Icon(Icons.playlist_add, color: Colors.white),
            title: const Text('Add to queue',
                style: TextStyle(color: Colors.white)),
            onTap: () {
              Navigator.pop(context);
              final audioPlayer = ref.read(audioPlayerProvider);
              audioPlayer.addToQueue(_mapToTrack(track));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Added to queue')),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.download_outlined, color: Colors.white),
            title:
                const Text('Download', style: TextStyle(color: Colors.white)),
            onTap: () => Navigator.pop(context),
          ),
          ListTile(
            leading: const Icon(Icons.share_outlined, color: Colors.white),
            title: const Text('Share', style: TextStyle(color: Colors.white)),
            onTap: () => Navigator.pop(context),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
