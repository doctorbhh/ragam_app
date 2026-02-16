import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers.dart';
import '../../services/download_service.dart';
import '../../services/audio_cache_service.dart';
import '../../services/library_service.dart';
import '../../models/track.dart';
import '../theme/glass_theme.dart';
import '../widgets/animated_error_widget.dart';
import 'playlist_detail_screen.dart';

/// Library screen - user's playlists and saved content
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  List<Map<String, dynamic>> _playlists = [];
  bool _isLoading = true;
  String _filter = 'all';
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadLibrary();
  }

  Future<void> _loadLibrary() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      // Load locally saved items first
      await libraryService.init();
      final savedItems = libraryService.items
          .map((item) => {
                'id': item.id,
                'name': item.name,
                'type': item.type,
                'imageUrl': item.imageUrl,
                'owner': item.owner ?? '',
                'isSaved': true, // Mark as locally saved
              })
          .toList();

      // Load Spotify playlists
      List<Map<String, dynamic>> spotifyPlaylists = [];
      try {
        final spotifyService = ref.read(spotifyGqlProvider);
        final result = await spotifyService.getSavedPlaylists(limit: 50);
        final items = (result['items'] as List?) ?? [];
        spotifyPlaylists = items
            .map((item) => {
                  'id': item['id'] ?? item['uri'] ?? '',
                  'name': item['name'] ?? 'Unknown',
                  'type': 'Playlist',
                  'imageUrl': (item['images'] as List?)?.firstOrNull?['url'],
                  'owner': item['owner']?['display_name'] ?? 'Spotify',
                  'isSaved': false,
                })
            .toList()
            .cast<Map<String, dynamic>>();
      } catch (e) {
        // Spotify may not be logged in — that's fine, show saved items only
        print('Spotify library load: $e');
      }

      if (mounted) {
        // Merge: saved items first, then Spotify (deduplicate by id)
        final savedIds = savedItems.map((i) => i['id']).toSet();
        final merged = [
          ...savedItems,
          ...spotifyPlaylists.where((p) => !savedIds.contains(p['id'])),
        ];

        setState(() {
          _playlists = merged;
          _isLoading = false;
        });
      }
    } catch (e) {
      print('Library load error: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF0D0D0D),
      child: SafeArea(
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const CircleAvatar(
                    radius: 18,
                    backgroundColor: Color(0xFF1DB954),
                    child: Icon(Icons.person, color: Colors.black, size: 20),
                  ),
                  const SizedBox(width: 12),
                  const Text(
                    'Your Library',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.refresh, color: Colors.white),
                    onPressed: _loadLibrary,
                  ),
                ],
              ),
            ),

            // Filter chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  _buildFilterChip('All', 'all'),
                  _buildFilterChip('Saved', 'saved'),
                  _buildFilterChip('Offline', 'offline'),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Content
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: Color(0xFF1DB954),
                      ),
                    )
                  : _filter == 'offline'
                      ? _buildOfflineContent()
                      : _errorMessage != null
                          ? _buildErrorState()
                          : _playlists.isEmpty
                              ? _buildEmptyState()
                              : _buildLibraryList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChip(String label, String value) {
    final isSelected = _filter == value;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        selected: isSelected,
        onSelected: (selected) {
          setState(() => _filter = value);
        },
        backgroundColor: const Color(0xFF1A1A1A),
        selectedColor: GlassTheme.primaryColor,
        labelStyle: TextStyle(
          color: isSelected ? Colors.black : Colors.white,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: isSelected ? GlassTheme.primaryColor : Colors.transparent,
          ),
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return AnimatedErrorWidget.network(
      message: 'Failed to load library',
      detail: _errorMessage,
      onRetry: _loadLibrary,
    );
  }

  Widget _buildEmptyState() {
    return AnimatedErrorWidget.empty(
      message: 'Your library is empty',
      detail: 'Save playlists, albums, and artists',
      onRetry: _loadLibrary,
    );
  }

  Widget _buildLibraryList() {
    List<Map<String, dynamic>> filtered;
    if (_filter == 'all') {
      filtered = _playlists;
    } else if (_filter == 'saved') {
      filtered = _playlists.where((p) => p['isSaved'] == true).toList();
    } else {
      filtered = _playlists
          .where((p) =>
              p['type'].toString().toLowerCase() == _filter.replaceAll('s', ''))
          .toList();
    }

    return RefreshIndicator(
      onRefresh: _loadLibrary,
      color: GlassTheme.primaryColor,
      child: ListView.builder(
        padding: const EdgeInsets.only(left: 16, right: 16, bottom: 140),
        itemCount: filtered.length,
        itemBuilder: (context, index) {
          final item = filtered[index];
          return _buildLibraryItem(item);
        },
      ),
    );
  }

  Widget _buildLibraryItem(Map<String, dynamic> item) {
    final type = item['type'] ?? 'Playlist';
    final isArtist = type == 'Artist';

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 4),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(isArtist ? 30 : 4),
        child: Container(
          width: 60,
          height: 60,
          color: Colors.grey[800],
          child: item['imageUrl'] != null
              ? Image.network(
                  item['imageUrl'],
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Icon(
                    _getTypeIcon(type),
                    color: Colors.white54,
                  ),
                )
              : Icon(
                  _getTypeIcon(type),
                  color: Colors.white54,
                  size: 28,
                ),
        ),
      ),
      title: Text(
        item['name'] ?? 'Unknown',
        style: const TextStyle(color: Colors.white),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '$type • ${item['owner'] ?? ''}',
        style: TextStyle(color: Colors.grey[500], fontSize: 12),
      ),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PlaylistDetailScreen(
              playlistId: item['id'] ?? '',
              playlistName: item['name'] ?? 'Playlist',
              imageUrl: item['imageUrl'],
            ),
          ),
        );
      },
    );
  }

  IconData _getTypeIcon(String type) {
    switch (type) {
      case 'Playlist':
        return Icons.queue_music;
      case 'Album':
        return Icons.album;
      case 'Artist':
        return Icons.person;
      default:
        return Icons.music_note;
    }
  }

  Widget _buildOfflineContent() {
    final downloadService = DownloadService();

    return FutureBuilder(
      future: Future.wait([downloadService.init(), audioCacheService.init()]),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(color: Color(0xFF1DB954)),
          );
        }

        final downloads = downloadService.getAllDownloads();
        final cachedFiles = audioCacheService.getAllCached();

        // Merge: downloads first, then cached songs not already in downloads
        final downloadIds = downloads.map((d) => d.id).toSet();

        final List<Map<String, dynamic>> offlineItems = [];

        for (final download in downloads) {
          offlineItems.add({
            'track': download.trackInfo,
            'type': 'download',
            'filePath': download.filePath,
          });
        }

        for (final cached in cachedFiles) {
          if (!downloadIds.contains(cached.trackId) &&
              cached.trackInfo != null) {
            offlineItems.add({
              'track': cached.trackInfo!,
              'type': 'cached',
              'filePath': cached.filePath,
            });
          }
        }

        if (offlineItems.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.download_done_outlined,
                  size: 64,
                  color: Colors.grey[600],
                ),
                const SizedBox(height: 16),
                const Text(
                  'No offline songs',
                  style: TextStyle(color: Colors.white, fontSize: 18),
                ),
                const SizedBox(height: 8),
                Text(
                  'Songs you play are auto-cached\nDownloaded songs also appear here',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey[500], fontSize: 14),
                ),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.only(left: 16, right: 16, bottom: 140),
          itemCount: offlineItems.length,
          itemBuilder: (context, index) {
            final item = offlineItems[index];
            final track = item['track'] as Track;
            final isDownloaded = item['type'] == 'download';

            return ListTile(
              contentPadding: const EdgeInsets.symmetric(vertical: 4),
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  width: 50,
                  height: 50,
                  color: Colors.grey[800],
                  child: track.albumArtUrl != null
                      ? Image.network(
                          track.albumArtUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.music_note,
                            color: Colors.white54,
                          ),
                        )
                      : const Icon(
                          Icons.music_note,
                          color: Colors.white54,
                        ),
                ),
              ),
              title: Text(
                track.name,
                style: const TextStyle(color: Colors.white),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                track.artistName,
                style: TextStyle(color: Colors.grey[500], fontSize: 12),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isDownloaded ? Icons.download_done : Icons.cached,
                    color: isDownloaded
                        ? GlassTheme.primaryColor
                        : Colors.grey[400],
                    size: 20,
                  ),
                ],
              ),
              onTap: () async {
                final audioPlayer = ref.read(audioPlayerProvider);
                final allTracks =
                    offlineItems.map((i) => i['track'] as Track).toList();
                audioPlayer.setQueue(allTracks, startIndex: index);
                await audioPlayer.playTrack(track);
              },
            );
          },
        );
      },
    );
  }
}
