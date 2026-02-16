import 'dart:async';
import 'dart:developer' as dev;
import 'dart:io';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// URL Cache entry with expiry
class _CachedUrl {
  final String lowQualityUrl;
  final String highQualityUrl;
  final int expireAt;

  _CachedUrl({
    required this.lowQualityUrl,
    required this.highQualityUrl,
    required this.expireAt,
  });

  bool get isExpired {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return now + 350 > expireAt;
  }
}

/// YouTube Servicess
/// Uses androidVr client which works better for streaming
class YouTubeService {
  static final YouTubeService _instance = YouTubeService._internal();
  factory YouTubeService() => _instance;
  YouTubeService._internal();

  final YoutubeExplode _yt = YoutubeExplode();
  final Map<String, _CachedUrl> _urlCache = {};

  /// Search for videos
  Future<List<Video>> searchVideos(String query, {int limit = 10}) async {
    try {
      final searchList = await _yt.search.search(query);
      return searchList.take(limit).toList();
    } catch (e) {
      dev.log('YouTube search error: $e', name: 'YouTubeService');
      return [];
    }
  }

  /// Search for videos and return as Map for UI compatibility
  Future<List<Map<String, dynamic>>> searchVideosAsMap(String query,
      {int limit = 5}) async {
    try {
      final videos = await searchVideos(query, limit: limit);
      return videos
          .map((v) => {
                'videoId': v.id.value,
                'title': v.title,
                'artist': v.author,
                'thumbnail': v.thumbnails.mediumResUrl,
                'duration': v.duration?.inMilliseconds ?? 0,
              })
          .toList();
    } catch (e) {
      dev.log('YouTube search map error: $e', name: 'YouTubeService');
      return [];
    }
  }

  /// Search for a track and return best match video ID
  Future<String?> searchTrack(String trackName, String artistName,
      {int? durationMs}) async {
    try {
      final query = '$trackName $artistName';
      final videos = await searchVideos(query);

      if (videos.isEmpty) return null;

      Video? bestMatch;
      int bestScore = -1;

      for (final video in videos) {
        int score = 0;

        if (durationMs != null && video.duration != null) {
          final diff = (video.duration!.inMilliseconds - durationMs).abs();
          if (diff <= 10000)
            score += 60;
          else if (diff <= 30000)
            score += 40;
          else if (diff <= 60000) score += 20;
        }

        final title = video.title.toLowerCase();
        final lowerArtist = artistName.toLowerCase();

        if (title.contains('official audio'))
          score += 35;
        else if (title.contains('audio')) score += 25;

        if (video.author.toLowerCase().contains(lowerArtist)) score += 30;

        if (score > bestScore) {
          bestScore = score;
          bestMatch = video;
        }
      }

      return bestMatch?.id.value ?? videos.first.id.value;
    } catch (e) {
      dev.log('Track search error: $e', name: 'YouTubeService');
      return null;
    }
  }

  /// Get stream manifest using androidVr client (BloomeeTunes approach)
  Future<StreamManifest?> _getManifest(String videoId) async {
    try {
      // Use androidVr client like BloomeeTunes does
      final manifest = await _yt.videos.streams.getManifest(
        videoId,
        ytClients: [YoutubeApiClient.androidVr],
      );
      return manifest;
    } catch (e) {
      dev.log('Manifest fetch error: $e', name: 'YouTubeService');
      return null;
    }
  }

  /// Refresh link - returns low and high quality URLs
  Future<Map<String, dynamic>> refreshLink(String videoId,
      {String quality = 'Low'}) async {
    try {
      dev.log('Refreshing link for: $videoId', name: 'YouTubeService');

      final manifest = await _getManifest(videoId);
      if (manifest == null) {
        return {'id': videoId, 'success': false, 'lowUrl': '', 'highUrl': ''};
      }

      final sortedStreams = manifest.audioOnly.sortByBitrate();
      if (sortedStreams.isEmpty) {
        return {'id': videoId, 'success': false, 'lowUrl': '', 'highUrl': ''};
      }

      // On iOS/macOS, prefer m4a codec
      List<AudioOnlyStreamInfo> streams = sortedStreams;
      if (Platform.isIOS || Platform.isMacOS) {
        final m4aStreams =
            sortedStreams.where((s) => s.audioCodec.contains('mp4')).toList();
        if (m4aStreams.isNotEmpty) {
          streams = m4aStreams;
        }
      }

      final lowUrl = streams.first.url.toString();
      final highUrl = streams.last.url.toString();

      // Parse expiry from URL
      final expireMatch = RegExp(r'expire=(\d+)').firstMatch(lowUrl);
      final expireAt = expireMatch != null
          ? int.parse(expireMatch.group(1)!)
          : (DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600 * 5);

      // Cache the URLs
      _urlCache[videoId] = _CachedUrl(
        lowQualityUrl: lowUrl,
        highQualityUrl: highUrl,
        expireAt: expireAt,
      );

      dev.log('Link refreshed. Expires at: $expireAt', name: 'YouTubeService');

      return {
        'id': videoId,
        'success': true,
        'lowUrl': lowUrl,
        'highUrl': highUrl,
        'expireAt': expireAt,
      };
    } catch (e) {
      dev.log('Error refreshing link: $e', name: 'YouTubeService');
      return {'id': videoId, 'success': false, 'lowUrl': '', 'highUrl': ''};
    }
  }

  /// Get stream URL with caching
  Future<String?> getStreamUrl(String videoId,
      {String quality = 'High'}) async {
    // Check cache first
    final cached = _urlCache[videoId];
    if (cached != null && !cached.isExpired) {
      dev.log('Using cached URL for: $videoId', name: 'YouTubeService');
      return quality == 'High' ? cached.highQualityUrl : cached.lowQualityUrl;
    }

    // Refresh if expired or not cached
    final result = await refreshLink(videoId, quality: quality);
    if (result['success'] == true) {
      return quality == 'High' ? result['highUrl'] : result['lowUrl'];
    }

    return null;
  }

  /// Get audio stream info for streaming server
  Future<AudioOnlyStreamInfo?> getAudioStreamInfo(String videoId) async {
    try {
      print('🎬 Fetching stream info for: $videoId');

      // Use androidVr client like BloomeeTunes
      final manifest = await _getManifest(videoId);
      if (manifest == null) {
        print('❌ Failed to get manifest');
        return null;
      }

      final audioStreams = manifest.audioOnly.sortByBitrate();

      if (audioStreams.isNotEmpty) {
        final best = audioStreams.last;
        print(
            '✅ Stream found: ${best.bitrate.kiloBitsPerSecond.toStringAsFixed(0)} kbps');
        return best;
      }
    } catch (e) {
      print('❌ Stream fetch failed: $e');
    }
    return null;
  }

  /// Get YoutubeExplode instance for streaming
  YoutubeExplode get yt => _yt;

  void dispose() {
    _urlCache.clear();
  }
}

/// Shared instance
final sharedYoutubeClient = YouTubeService()._yt;
