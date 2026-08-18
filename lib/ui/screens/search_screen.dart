import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers.dart';
import '../../models/track.dart';
import '../../services/ytmusic_service.dart';
import '../widgets/offline_aware_image.dart';

import 'player_screen.dart';
import 'playlist_detail_screen.dart';

/// Search screen with search functionality
/// Supports both Spotify (when logged in) and YT Music (guest mode)
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _searchController = TextEditingController();
  final _ytMusicService = YTMusicService();
  List<Map<String, dynamic>> _results = [];
  bool _isSearching = false;
  String _query = '';
  String _selectedFilter = 'all'; // Filter: all, track, album, playlist

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // Get filtered results based on selected filter
  List<Map<String, dynamic>> get _filteredResults {
    if (_selectedFilter == 'all') return _results;
    return _results.where((item) => item['type'] == _selectedFilter).toList();
  }

  Future<void> _search(String query) async {
    if (query.trim().isEmpty) {
      setState(() {
        _results = [];
        _query = '';
      });
      return;
    }

    setState(() {
      _isSearching = true;
      _query = query;
    });

    try {
      final auth = ref.read(authServiceProvider);

      // Use Spotify if authenticated, otherwise use YT Music
      if (auth.isAuthenticated) {
        await _searchSpotify(query);
      } else {
        await _searchYtMusic(query);
      }
    } catch (e) {
      print('Search error: $e');
      // Try YT Music as fallback
      try {
        await _searchYtMusic(query);
      } catch (e2) {
        if (mounted) {
          setState(() => _isSearching = false);
        }
      }
    }
  }

  Future<void> _searchSpotify(String query) async {
    final spotifyService = ref.read(spotifyGqlProvider);
    final searchResults = await spotifyService.searchAll(query);

    // Combine all result types into a single list with type field
    final List<Map<String, dynamic>> combined = [];

    // Add tracks
    for (final track in (searchResults['tracks'] as List? ?? [])) {
      combined.add({...track, 'type': 'track'});
    }
    // Add albums
    for (final album in (searchResults['albums'] as List? ?? [])) {
      combined.add({...album, 'type': 'album'});
    }
    // Add artists
    for (final artist in (searchResults['artists'] as List? ?? [])) {
      combined.add({...artist, 'type': 'artist'});
    }
    // Add playlists
    for (final playlist in (searchResults['playlists'] as List? ?? [])) {
      combined.add({...playlist, 'type': 'playlist'});
    }

    if (mounted) {
      setState(() {
        _results = combined;
        _isSearching = false;
      });
    }
  }

  Future<void> _searchYtMusic(String query) async {
    final songs = await _ytMusicService.searchSongs(query);

    // Convert YT Music results to common format
    final List<Map<String, dynamic>> combined = songs
        .map((song) => {
              'id': song['videoId'],
              'name': song['title'],
              'type': 'track',
              'artists': [
                {'name': song['artist']}
              ],
              'album': {
                'name': '',
                'images': [
                  {'url': song['thumbnail']}
                ]
              },
              'images': [
                {'url': song['thumbnail']}
              ],
              'duration_ms': song['duration_ms'] ?? 0,
              'videoId': song['videoId'],
            })
        .toList();

    if (mounted) {
      setState(() {
        _results = combined;
        _isSearching = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Search',
              style: TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),

          // Search Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _searchController,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'What do you want to listen to?',
                hintStyle: TextStyle(color: Colors.grey[500]),
                prefixIcon: const Icon(Icons.search, color: Colors.black),
                filled: true,
                fillColor: const Color.fromARGB(255, 106, 106, 106),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
              onSubmitted: _search,
            ),
          ),

          // Filter Chips
          if (_query.isNotEmpty) ...[
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  _buildFilterChip('All', 'all'),
                  const SizedBox(width: 8),
                  _buildFilterChip('Songs', 'track'),
                  const SizedBox(width: 8),
                  _buildFilterChip('Albums', 'album'),
                  const SizedBox(width: 8),
                  _buildFilterChip('Playlists', 'playlist'),
                ],
              ),
            ),
          ],

          const SizedBox(height: 16),

          // Results
          Expanded(
            child: _isSearching
                ? const Center(child: CircularProgressIndicator())
                : _query.isEmpty
                    ? _buildBrowseCategories()
                    : _buildSearchResults(),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, String filter) {
    final isSelected = _selectedFilter == filter;
    return GestureDetector(
      onTap: () => setState(() => _selectedFilter = filter),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.grey[800],
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.black : Colors.white,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Widget _buildBrowseCategories() {
    final categories = [
      {'name': 'Pop', 'color': Colors.pink},
      {'name': 'Hip-Hop', 'color': Colors.orange},
      {'name': 'Rock', 'color': Colors.red},
      {'name': 'Indie', 'color': Colors.purple},
      {'name': 'Dance', 'color': Colors.teal},
      {'name': 'R&B', 'color': Colors.blue},
      {'name': 'Bollywood', 'color': Colors.green},
      {'name': 'Chill', 'color': Colors.cyan},
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Browse all',
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.only(bottom: 140),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                childAspectRatio: 1.8,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
              ),
              itemCount: categories.length,
              itemBuilder: (context, index) {
                final cat = categories[index];
                return GestureDetector(
                  onTap: () => _search(cat['name'] as String),
                  child: Container(
                    decoration: BoxDecoration(
                      color: cat['color'] as Color,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      cat['name'] as String,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchResults() {
    final results = _filteredResults;
    if (results.isEmpty) {
      return Center(
        child: Text(
          _selectedFilter == 'all'
              ? 'No results for "$_query"'
              : 'No ${_selectedFilter}s found for "$_query"',
          style: TextStyle(color: Colors.grey[500]),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.only(left: 16, right: 16, bottom: 140),
      itemCount: results.length,
      itemBuilder: (context, index) {
        final item = results[index];
        return _buildResultItem(item);
      },
    );
  }

  Widget _buildResultItem(Map<String, dynamic> item) {
    final type = item['type'] ?? 'track';
    final name = item['name'] ?? 'Unknown';
    final artist = (item['artists'] as List?)?.firstOrNull?['name'] ??
        item['owner']?['display_name'] ??
        '';
    final imageUrl = (item['album']?['images'] as List?)?.firstOrNull?['url'] ??
        (item['images'] as List?)?.firstOrNull?['url'];

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 4),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(type == 'artist' ? 25 : 4),
        child: Container(
          width: 50,
          height: 50,
          color: Colors.grey[800],
          child: safeNetworkImage(
            imageUrl,
            width: 50,
            height: 50,
            fit: BoxFit.cover,
            placeholder: Icon(
              _getIconForType(type),
              color: Colors.white54,
            ),
          ),
        ),
      ),
      title: Text(
        name,
        style: const TextStyle(color: Colors.white),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${type.toString().toUpperCase()} • $artist',
        style: TextStyle(color: Colors.grey[500], fontSize: 12),
      ),
      onTap: () => _handleItemTap(item),
    );
  }

  IconData _getIconForType(String type) {
    switch (type) {
      case 'artist':
        return Icons.person;
      case 'album':
        return Icons.album;
      case 'playlist':
        return Icons.queue_music;
      default:
        return Icons.music_note;
    }
  }

  void _handleItemTap(Map<String, dynamic> item) {
    final type = item['type'] ?? 'track';

    if (type == 'album' || type == 'playlist') {
      // Build proper URI with type for detection
      final id = item['id'] ?? item['uri']?.toString().split(':').last ?? '';
      final uri =
          type == 'album' ? 'spotify:album:$id' : 'spotify:playlist:$id';

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PlaylistDetailScreen(
            playlistId: uri,
            playlistName: item['name'] ?? 'Playlist',
            imageUrl: (item['images'] as List?)?.firstOrNull?['url'],
          ),
        ),
      );
    } else if (type == 'track') {
      _playTrack(item);
    }
    // Artists can be handled later
  }

  bool _isNavigating = false;

  Future<void> _playTrack(Map<String, dynamic> item) async {
    if (_isNavigating) return;
    _isNavigating = true;

    try {
      final trackName = item['name'] ?? 'Unknown';
      final artistName = (item['artists'] as List?)?.firstOrNull?['name'] ?? '';
      final durationMs = item['duration_ms'] as int? ?? 0;
      final albumName = item['album']?['name'] ?? '';
      final albumArt = (item['album']?['images'] as List?)?.firstOrNull?['url'];

      final track = Track(
        id: item['id'] ?? '',
        name: trackName,
        artistName: artistName,
        albumName: albumName,
        durationMs: durationMs,
        albumArtUrl: albumArt,
      );

      final audioPlayer = ref.read(audioPlayerProvider);
      audioPlayer.setQueue([track], startIndex: 0);
      // Navigate first, then start playback
      audioPlayer.playTrack(track);

      if (mounted) {
        await Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute(builder: (_) => const PlayerScreen()),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e')),
        );
      }
    } finally {
      _isNavigating = false;
    }
  }
}
