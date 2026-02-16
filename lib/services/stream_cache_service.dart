import 'dart:developer' as dev;
import '../models/track.dart';

/// Cached URL entry with expiry tracking
class CachedStreamUrl {
  final String videoId;
  final String lowQualityUrl;
  final String highQualityUrl;
  final int expireAt; // Unix timestamp
  final Track? trackInfo; // Track metadata for offline display

  CachedStreamUrl({
    required this.videoId,
    required this.lowQualityUrl,
    required this.highQualityUrl,
    required this.expireAt,
    this.trackInfo,
  });

  bool get isExpired {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return now + 350 > expireAt; // 5 min buffer before actual expiry
  }

  Map<String, dynamic> toJson() => {
        'videoId': videoId,
        'lowQualityUrl': lowQualityUrl,
        'highQualityUrl': highQualityUrl,
        'expireAt': expireAt,
      };

  factory CachedStreamUrl.fromJson(Map<String, dynamic> json) {
    return CachedStreamUrl(
      videoId: json['videoId'] ?? '',
      lowQualityUrl: json['lowQualityUrl'] ?? '',
      highQualityUrl: json['highQualityUrl'] ?? '',
      expireAt: json['expireAt'] ?? 0,
    );
  }
}

/// Stream URL cache service
/// Caches YouTube stream URLs to avoid re-fetching
class StreamCacheService {
  static final StreamCacheService _instance = StreamCacheService._internal();
  factory StreamCacheService() => _instance;
  StreamCacheService._internal();

  // In-memory cache (could be extended to persist)
  final Map<String, CachedStreamUrl> _cache = {};

  /// Put URL in cache with optional track info
  void put(String videoId, String lowUrl, String highUrl, int expireAt,
      {Track? track}) {
    _cache[videoId] = CachedStreamUrl(
      videoId: videoId,
      lowQualityUrl: lowUrl,
      highQualityUrl: highUrl,
      expireAt: expireAt,
      trackInfo: track,
    );
    dev.log('Cached: $videoId, expires: $expireAt', name: 'StreamCache');
  }

  /// Get cached URL if valid
  CachedStreamUrl? get(String videoId) {
    final cached = _cache[videoId];
    if (cached == null) return null;

    if (cached.isExpired) {
      _cache.remove(videoId);
      dev.log('Cache expired: $videoId', name: 'StreamCache');
      return null;
    }

    dev.log('Cache hit: $videoId', name: 'StreamCache');
    return cached;
  }

  /// Check if URL is cached and valid
  bool has(String videoId) {
    final cached = _cache[videoId];
    if (cached == null) return false;
    if (cached.isExpired) {
      _cache.remove(videoId);
      return false;
    }
    return true;
  }

  /// Remove from cache
  void remove(String videoId) {
    _cache.remove(videoId);
  }

  /// Clear all cache
  void clear() {
    _cache.clear();
    dev.log('Cache cleared', name: 'StreamCache');
  }

  /// Get all cached entries (valid only)
  List<CachedStreamUrl> getAllCached() {
    // Remove expired entries first
    _cache.removeWhere((_, entry) => entry.isExpired);
    return _cache.values.toList();
  }

  /// Get cache stats
  Map<String, int> get stats => {
        'total': _cache.length,
        'valid': _cache.values.where((c) => !c.isExpired).length,
      };
}
