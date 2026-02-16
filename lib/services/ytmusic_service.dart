import 'dart:convert';
import 'dart:developer';
import 'package:http/http.dart' as http;

/// YouTube Music Service for searching and streaming from YT Music
class YTMusicService {
  static YTMusicService? _instance;

  static const String _httpsYtmDomain = 'https://music.youtube.com';
  static const String _baseApiEndpoint = '/youtubei/v1/';
  static const String _ytmParams =
      '?alt=json&key=AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30';

  Map<String, String> _headers = {};
  Map<String, dynamic> _context = {};
  String? _visitorId;

  bool _isInitialized = false;

  YTMusicService._();

  factory YTMusicService() {
    _instance ??= YTMusicService._();
    return _instance!;
  }

  /// Initialize the service
  Future<void> init() async {
    if (_isInitialized) return;

    _headers = await _initializeHeaders();
    _context = _initializeContext();

    if (!_headers.containsKey('X-Goog-Visitor-Id')) {
      _visitorId = await _getVisitorId();
      if (_visitorId != null) {
        _headers['X-Goog-Visitor-Id'] = _visitorId!;
      }
    }

    _isInitialized = true;
    print('✅ YT Music service initialized');
  }

  Map<String, String> _initializeHeaders() {
    return {
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
      'Accept': '*/*',
      'Accept-Encoding': 'gzip, deflate',
      'Content-Type': 'application/json',
      'Origin': 'https://music.youtube.com',
      'Referer': 'https://music.youtube.com/',
      'Cookie': 'CONSENT=YES+1',
      'Accept-Language': 'en',
    };
  }

  Map<String, dynamic> _initializeContext() {
    final now = DateTime.now();
    final date =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';

    return {
      'context': {
        'client': {
          'hl': 'en',
          'gl': 'IN',
          'clientName': 'WEB_REMIX',
          'clientVersion': '1.$date.01.00',
        },
        'user': {}
      }
    };
  }

  Future<String?> _getVisitorId() async {
    try {
      final response = await http.get(
        Uri.parse(_httpsYtmDomain),
        headers: _headers,
      );

      final reg = RegExp(r'ytcfg\.set\s*\(\s*({.+?})\s*\)\s*;');
      final match = reg.firstMatch(response.body);

      if (match != null) {
        final ytcfg = json.decode(match.group(1)!);
        return ytcfg['VISITOR_DATA']?.toString();
      }
    } catch (e) {
      log('Failed to get visitor ID: $e', name: 'YTMusic');
    }
    return null;
  }

  /// Send a request to YT Music API
  Future<Map<String, dynamic>> _sendRequest(
    String endpoint,
    Map<String, dynamic> body, {
    String additionalParams = '',
  }) async {
    await init();

    final requestBody = {...body, ..._context};

    final uri = Uri.parse(
        '$_httpsYtmDomain$_baseApiEndpoint$endpoint$_ytmParams$additionalParams');

    try {
      final response = await http.post(
        uri,
        headers: _headers,
        body: jsonEncode(requestBody),
      );

      if (response.statusCode == 200) {
        return json.decode(response.body) as Map<String, dynamic>;
      }
    } catch (e) {
      log('YTMusic request failed: $e', name: 'YTMusic');
    }

    return {};
  }

  /// Search for songs on YT Music
  Future<List<Map<String, dynamic>>> searchSongs(String query) async {
    await init();

    final results = await _sendRequest('search', {
      'query': query,
      'params': 'EgWKAQIIAWoKEAMQBBAKEAkQBQ%3D%3D', // Songs filter
    });

    return _parseSearchResults(results);
  }

  /// Search with match for track + artist
  Future<String?> searchTrack(String trackName, String artistName,
      {int? durationMs}) async {
    await init();

    final query = '$trackName $artistName';
    final songs = await searchSongs(query);

    if (songs.isEmpty) return null;

    // Try to find best match based on duration if provided
    if (durationMs != null) {
      for (final song in songs) {
        final songDuration = song['duration_ms'] as int? ?? 0;
        // Allow 5 second difference
        if ((songDuration - durationMs).abs() < 5000) {
          return song['videoId'] as String?;
        }
      }
    }

    // Return first result
    return songs.firstOrNull?['videoId'] as String?;
  }

  List<Map<String, dynamic>> _parseSearchResults(Map<String, dynamic> data) {
    final songs = <Map<String, dynamic>>[];

    try {
      final contents = _nav(data, [
        'contents',
        'tabbedSearchResultsRenderer',
        'tabs',
        0,
        'tabRenderer',
        'content',
        'sectionListRenderer',
        'contents',
      ]) as List?;

      if (contents == null) return songs;

      for (final section in contents) {
        final items = _nav(section, [
          'musicShelfRenderer',
          'contents',
        ]) as List?;

        if (items == null) continue;

        for (final item in items) {
          try {
            final songData = _parseSongItem(item);
            if (songData != null) {
              songs.add(songData);
            }
          } catch (e) {
            log('Parse song error: $e', name: 'YTMusic');
          }
        }
      }
    } catch (e) {
      log('Parse results error: $e', name: 'YTMusic');
    }

    return songs;
  }

  Map<String, dynamic>? _parseSongItem(Map<String, dynamic> item) {
    final renderer = item['musicResponsiveListItemRenderer'];
    if (renderer == null) return null;

    final flexColumns = renderer['flexColumns'] as List?;
    if (flexColumns == null || flexColumns.isEmpty) return null;

    // Get video ID
    final overlay = renderer['overlay'];
    final playNavigationEndpoint = _nav(overlay, [
      'musicItemThumbnailOverlayRenderer',
      'content',
      'musicPlayButtonRenderer',
      'playNavigationEndpoint',
    ]) as Map?;

    final videoId = _nav(playNavigationEndpoint, [
      'watchEndpoint',
      'videoId',
    ]) as String?;

    if (videoId == null) return null;

    // Get title
    final titleRuns = _nav(flexColumns, [
      0,
      'musicResponsiveListItemFlexColumnRenderer',
      'text',
      'runs',
    ]) as List?;
    final title = titleRuns?.firstOrNull?['text'] as String? ?? '';

    // Get artist
    String artist = '';
    if (flexColumns.length > 1) {
      final artistRuns = _nav(flexColumns, [
        1,
        'musicResponsiveListItemFlexColumnRenderer',
        'text',
        'runs',
      ]) as List?;

      if (artistRuns != null && artistRuns.isNotEmpty) {
        artist = artistRuns.map((r) => r['text']).join('');
      }
    }

    // Get thumbnail
    final thumbnails = _nav(renderer, [
      'thumbnail',
      'musicThumbnailRenderer',
      'thumbnail',
      'thumbnails',
    ]) as List?;
    final thumbnail = thumbnails?.lastOrNull?['url'] as String?;

    // Get duration
    final durationText = _nav(flexColumns, [
      1,
      'musicResponsiveListItemFlexColumnRenderer',
      'text',
      'runs',
    ]) as List?;

    int durationMs = 0;
    if (durationText != null) {
      for (final run in durationText) {
        final text = run['text'] as String? ?? '';
        if (RegExp(r'^\d+:\d+').hasMatch(text)) {
          durationMs = _parseDuration(text);
          break;
        }
      }
    }

    return {
      'videoId': videoId,
      'title': title,
      'artist': artist,
      'thumbnail': thumbnail,
      'duration_ms': durationMs,
      'perma_url': 'https://music.youtube.com/watch?v=$videoId',
    };
  }

  int _parseDuration(String duration) {
    final parts = duration.split(':').map((p) => int.tryParse(p) ?? 0).toList();
    if (parts.length == 2) {
      return (parts[0] * 60 + parts[1]) * 1000;
    } else if (parts.length == 3) {
      return (parts[0] * 3600 + parts[1] * 60 + parts[2]) * 1000;
    }
    return 0;
  }

  dynamic _nav(dynamic root, List<dynamic> items) {
    try {
      for (final k in items) {
        root = root?[k];
      }
      return root;
    } catch (e) {
      return null;
    }
  }

  /// Get related songs for a video
  Future<List<Map<String, dynamic>>> getRelatedSongs(String videoId) async {
    await init();

    final results = await _sendRequest('next', {
      'videoId': videoId,
      'isAudioOnly': true,
      'enablePersistentPlaylistPanel': true,
    });

    return _parseRelatedSongs(results);
  }

  List<Map<String, dynamic>> _parseRelatedSongs(Map<String, dynamic> data) {
    final songs = <Map<String, dynamic>>[];

    try {
      final tabs = _nav(data, [
        'contents',
        'singleColumnMusicWatchNextResultsRenderer',
        'tabbedRenderer',
        'watchNextTabbedResultsRenderer',
        'tabs',
      ]) as List?;

      if (tabs == null) return songs;

      for (final tab in tabs) {
        final content = _nav(tab, [
          'tabRenderer',
          'content',
          'musicQueueRenderer',
          'content',
          'playlistPanelRenderer',
          'contents',
        ]) as List?;

        if (content == null) continue;

        for (final item in content) {
          final renderer = item['playlistPanelVideoRenderer'];
          if (renderer == null) continue;

          final videoId = renderer['videoId'] as String?;
          if (videoId == null) continue;

          final title =
              _nav(renderer, ['title', 'runs', 0, 'text']) as String? ?? '';

          final longText = _nav(renderer, ['longBylineText', 'runs']) as List?;
          String artist = '';
          if (longText != null) {
            artist = longText.map((r) => r['text']).join('');
          }

          final thumbnails =
              _nav(renderer, ['thumbnail', 'thumbnails']) as List?;
          final thumbnail = thumbnails?.lastOrNull?['url'] as String?;

          songs.add({
            'videoId': videoId,
            'title': title,
            'artist': artist,
            'thumbnail': thumbnail,
            'perma_url': 'https://music.youtube.com/watch?v=$videoId',
          });
        }
      }
    } catch (e) {
      log('Parse related error: $e', name: 'YTMusic');
    }

    return songs;
  }
}
