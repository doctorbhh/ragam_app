import 'dart:convert';
import 'dart:developer' as dev;
import 'package:http/http.dart' as http;

/// JioSaavn search result
class JioSaavnTrack {
  final String id;
  final String name;
  final String url; // Direct playable URL (320kbps)
  final int durationMs;
  final String albumName;
  final String albumId;
  final String imageUrl;
  final String artistName;
  final bool isJioSaavn;

  JioSaavnTrack({
    required this.id,
    required this.name,
    required this.url,
    required this.durationMs,
    required this.albumName,
    required this.albumId,
    required this.imageUrl,
    required this.artistName,
    this.isJioSaavn = true,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        'durationMs': durationMs,
        'albumName': albumName,
        'albumId': albumId,
        'imageUrl': imageUrl,
        'artistName': artistName,
        'isJioSaavn': isJioSaavn,
      };
}

/// JioSaavn Service - Search and get audio URLs
class JioSaavnService {
  static const String _apiUrl =
      'https://jiosavan-ytify.vercel.app/api/search/songs';

  /// Search JioSaavn with multi-attempt retry logic
  Future<List<JioSaavnTrack>> searchWithRetry(
      String trackName, String artistName) async {
    List<JioSaavnTrack> results = [];

    // ATTEMPT 1: Strict Search (Name + Artist)
    try {
      final query1 = '$trackName $artistName'.trim();
      dev.log('Attempt 1 (Strict): "$query1"', name: 'JioSaavn');

      if (query1.isNotEmpty) {
        results = await _search(query1);
        dev.log('Attempt 1: ${results.length} results', name: 'JioSaavn');
      }
    } catch (e) {
      dev.log('Attempt 1 failed: $e', name: 'JioSaavn');
    }

    // ATTEMPT 2: Loose Search (Name Only)
    if (results.isEmpty) {
      try {
        final query2 = trackName.trim();
        dev.log('Attempt 2 (Name Only): "$query2"', name: 'JioSaavn');

        if (query2.isNotEmpty) {
          results = await _search(query2);
          dev.log('Attempt 2: ${results.length} results', name: 'JioSaavn');
        }
      } catch (e) {
        dev.log('Attempt 2 failed: $e', name: 'JioSaavn');
      }
    }

    // ATTEMPT 3: Clean Search (Remove "From Movie" / "feat")
    if (results.isEmpty) {
      try {
        // Remove common suffixes like "- From Movie", "(feat. Artist)"
        final cleanName = trackName
            .split(RegExp(r'[\(\-\[]|feat\.', caseSensitive: false))[0]
            .trim();

        if (cleanName.isNotEmpty && cleanName != trackName) {
          dev.log('Attempt 3 (Clean Name): "$cleanName"', name: 'JioSaavn');
          results = await _search(cleanName);
          dev.log('Attempt 3: ${results.length} results', name: 'JioSaavn');
        }
      } catch (e) {
        dev.log('Attempt 3 failed: $e', name: 'JioSaavn');
      }
    }

    return results;
  }

  /// Get audio URL for a track
  Future<String?> getAudioUrl(String trackName, String artistName) async {
    final results = await searchWithRetry(trackName, artistName);

    if (results.isEmpty) {
      dev.log('No results found for: $trackName - $artistName',
          name: 'JioSaavn');
      return null;
    }

    return results.first.url;
  }

  /// Search JioSaavn API
  Future<List<JioSaavnTrack>> _search(String query) async {
    try {
      final uri = Uri.parse(
          '$_apiUrl?query=${Uri.encodeComponent(query)}&page=0&limit=10');
      final response = await http.get(uri);

      if (response.statusCode != 200) {
        throw Exception('JioSaavn API failed: ${response.statusCode}');
      }

      final json = jsonDecode(response.body);

      // Support both 'data.results' (new API) and 'results' (old API) patterns
      final List<dynamic> rawResults =
          json['data']?['results'] ?? json['results'] ?? [];

      return rawResults.map((item) => _parseTrack(item)).toList();
    } catch (e) {
      dev.log('Search error: $e', name: 'JioSaavn');
      return [];
    }
  }

  /// Parse track from API response
  JioSaavnTrack _parseTrack(Map<String, dynamic> item) {
    // 1. EXTRACT BEST AUDIO URL (320kbps preferred)
    String downloadUrl = '';
    final downloadUrls = item['downloadUrl'];
    if (downloadUrls is List && downloadUrls.isNotEmpty) {
      // Sort by quality (descending) to get 320kbps first
      final sorted = List<Map<String, dynamic>>.from(downloadUrls);
      sorted.sort((a, b) {
        final qA = int.tryParse(
                a['quality']?.toString().replaceAll('kbps', '') ?? '0') ??
            0;
        final qB = int.tryParse(
                b['quality']?.toString().replaceAll('kbps', '') ?? '0') ??
            0;
        return qB - qA;
      });
      downloadUrl = sorted.first['url'] ?? sorted.first['link'] ?? '';
    } else if (downloadUrls is String) {
      downloadUrl = downloadUrls;
    }

    // 2. EXTRACT BEST IMAGE
    String imageUrl = '';
    final images = item['image'];
    if (images is List && images.isNotEmpty) {
      imageUrl = images.last['url'] ?? images.last['link'] ?? '';
    } else if (images is String) {
      imageUrl = images;
    }

    // 3. EXTRACT ARTISTS
    String artistName = 'Unknown Artist';
    final artists = item['artists'];
    if (artists is Map && artists['primary'] is List) {
      final primary = artists['primary'] as List;
      if (primary.isNotEmpty) {
        artistName = primary.first['name'] ?? 'Unknown Artist';
      }
    } else if (item['primaryArtists'] is String) {
      artistName = item['primaryArtists'];
    }

    // 4. DURATION
    final durationSeconds =
        int.tryParse(item['duration']?.toString() ?? '0') ?? 0;

    return JioSaavnTrack(
      id: item['id']?.toString() ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      name: item['name'] ?? item['title'] ?? 'Unknown',
      url: downloadUrl,
      durationMs: durationSeconds * 1000,
      albumName: item['album']?['name'] ?? 'Unknown Album',
      albumId: item['album']?['id']?.toString() ?? '',
      imageUrl: imageUrl,
      artistName: artistName,
    );
  }

  /// Search JioSaavn and return results for alternative tracks
  Future<List<JioSaavnTrack>> searchAlternatives(String query) async {
    try {
      return await _search(query);
    } catch (e) {
      dev.log('Alternatives search failed: $e', name: 'JioSaavn');
      return [];
    }
  }
}
