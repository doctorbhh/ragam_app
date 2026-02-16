import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Service to fetch and manage lyrics using LRCLIB API
class LyricsService {
  static const String _baseUrl = 'https://lrclib.net/';
  static const String _searchEndpoint = 'api/search';
  static const String _getEndpoint = 'api/get';
  static const String _prefsKey = 'saved_lyrics_';

  /// Get lyrics for a track - tries saved first, then API
  Future<LyricsResult> getLyrics({
    required String trackName,
    required String artistName,
    String? albumName,
    int? durationSeconds,
  }) async {
    // Check saved preferences first
    final saved = await _getSavedLyrics(trackName, artistName);
    if (saved != null) {
      return LyricsResult(
        lyrics: saved,
        source: 'saved',
        isSynced: saved.contains('['),
        trackName: trackName,
        artistName: artistName,
      );
    }

    // Try direct GET first (more accurate if we have all params)
    if (albumName != null && durationSeconds != null) {
      try {
        final result = await _getLyricsDirect(
          trackName,
          artistName,
          albumName,
          durationSeconds,
        );
        if (result.hasLyrics) return result;
      } catch (e) {
        print('📝 Direct lyrics get failed: $e');
      }
    }

    // Fallback to search
    try {
      final results = await searchLyrics('$trackName $artistName');
      if (results.isNotEmpty) {
        // Return best match (first result)
        return results.first;
      }
    } catch (e) {
      print('📝 Lyrics search failed: $e');
    }

    return LyricsResult(
      lyrics: '',
      source: 'none',
      isSynced: false,
      error: 'Lyrics not found',
    );
  }

  /// Direct GET request with full track info
  Future<LyricsResult> _getLyricsDirect(
    String trackName,
    String artistName,
    String albumName,
    int durationSeconds,
  ) async {
    final uri = Uri.parse('$_baseUrl$_getEndpoint').replace(queryParameters: {
      'track_name': trackName,
      'artist_name': artistName,
      'album_name': albumName,
      'duration': durationSeconds.toString(),
    });

    print('📝 Fetching lyrics: $uri');
    final response = await http.get(
      uri,
      headers: {
        'User-Agent': 'Ragam/1.0',
        'Accept': 'application/json',
      },
    ).timeout(const Duration(seconds: 30));

    if (response.statusCode == 200) {
      final data = json.decode(utf8.decode(response.bodyBytes));

      final syncedLyrics = data['syncedLyrics'] as String?;
      final plainLyrics = data['plainLyrics'] as String?;

      if ((syncedLyrics?.isNotEmpty ?? false) ||
          (plainLyrics?.isNotEmpty ?? false)) {
        return LyricsResult(
          lyrics: syncedLyrics ?? plainLyrics ?? '',
          source: 'lrclib',
          isSynced: syncedLyrics?.isNotEmpty ?? false,
          trackName: data['trackName'] as String?,
          artistName: data['artistName'] as String?,
        );
      }
    }

    throw Exception('No lyrics found');
  }

  /// Search for lyrics with a query
  Future<List<LyricsResult>> searchLyrics(String query,
      [String? artist]) async {
    final results = <LyricsResult>[];

    try {
      // Build search query - combine and URL encode properly
      String searchQuery = query;
      if (artist != null && artist.isNotEmpty) {
        searchQuery = '$query $artist';
      }

      final uri =
          Uri.parse('$_baseUrl$_searchEndpoint').replace(queryParameters: {
        'q': searchQuery,
      });

      print('📝 Searching lyrics: $uri');
      final response = await http.get(
        uri,
        headers: {
          'User-Agent': 'Ragam/1.0',
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 30));

      if (response.statusCode == 200) {
        final data = json.decode(utf8.decode(response.bodyBytes)) as List;

        for (final item in data.take(15)) {
          final syncedLyrics = item['syncedLyrics'] as String?;
          final plainLyrics = item['plainLyrics'] as String?;
          final trackName = item['trackName'] as String? ?? '';
          final artistName = item['artistName'] as String? ?? '';
          final albumName = item['albumName'] as String? ?? '';

          // Only add if has lyrics
          if ((syncedLyrics?.isNotEmpty ?? false) ||
              (plainLyrics?.isNotEmpty ?? false)) {
            results.add(LyricsResult(
              lyrics: syncedLyrics ?? plainLyrics ?? '',
              source: 'lrclib',
              isSynced: syncedLyrics?.isNotEmpty ?? false,
              trackName: trackName,
              artistName: artistName,
              albumName: albumName,
            ));
          }
        }
      }
    } catch (e) {
      print('📝 Lyrics search error: $e');
    }

    return results;
  }

  /// Save user's preferred lyrics for a track
  Future<void> saveLyrics(
      String trackName, String artistName, String lyrics) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _getKey(trackName, artistName);
    await prefs.setString(key, lyrics);
    print('📝 Saved lyrics preference for: $trackName');
  }

  /// Get saved lyrics for a track
  Future<String?> _getSavedLyrics(String trackName, String artistName) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _getKey(trackName, artistName);
    return prefs.getString(key);
  }

  /// Clear saved lyrics for a track
  Future<void> clearSavedLyrics(String trackName, String artistName) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _getKey(trackName, artistName);
    await prefs.remove(key);
  }

  String _getKey(String trackName, String artistName) {
    // Normalize the key
    final normalizedTrack = trackName.toLowerCase().trim();
    final normalizedArtist = artistName.toLowerCase().trim();
    return '$_prefsKey${normalizedTrack}_$normalizedArtist';
  }
}

/// Result of lyrics fetch
class LyricsResult {
  final String lyrics;
  final String source;
  final bool isSynced;
  final String? error;
  final String? trackName;
  final String? artistName;
  final String? albumName;

  LyricsResult({
    required this.lyrics,
    required this.source,
    required this.isSynced,
    this.error,
    this.trackName,
    this.artistName,
    this.albumName,
  });

  bool get hasLyrics => lyrics.isNotEmpty && error == null;

  @override
  String toString() =>
      'LyricsResult(track: $trackName, artist: $artistName, synced: $isSynced, hasLyrics: $hasLyrics)';
}
