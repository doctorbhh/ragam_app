import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:developer' as dev;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../models/track.dart';
import 'settings_service.dart';

enum NetworkState { wifi, cellular, offline }

class NetworkMonitor {
  NetworkState _state = NetworkState.wifi;
  NetworkState get state => _state;

  StreamSubscription? _subscription;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    final connectivity = Connectivity();
    final result = await connectivity.checkConnectivity();
    _state = _toState(result);

    _subscription = connectivity.onConnectivityChanged.listen((result) {
      _state = _toState(result);
    });
    _initialized = true;
  }

  NetworkState _toState(List<ConnectivityResult> results) {
    if (results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.ethernet)) {
      return NetworkState.wifi;
    } else if (results.contains(ConnectivityResult.mobile)) {
      return NetworkState.cellular;
    }
    return NetworkState.offline;
  }

  void dispose() => _subscription?.cancel();
}

/// Cached audio file entry with LRU tracking
class CachedAudioFile {
  final String trackId;
  final String filePath;
  final String? artPath; // Added art path
  final int fileSize; // bytes
  final DateTime cachedAt;
  DateTime lastAccessedAt;
  final Track? trackInfo;

  CachedAudioFile({
    required this.trackId,
    required this.filePath,
    this.artPath,
    required this.fileSize,
    required this.cachedAt,
    required this.lastAccessedAt,
    this.trackInfo,
  });

  Map<String, dynamic> toJson() => {
        'trackId': trackId,
        'filePath': filePath,
        'artPath': artPath,
        'fileSize': fileSize,
        'cachedAt': cachedAt.millisecondsSinceEpoch,
        'lastAccessedAt': lastAccessedAt.millisecondsSinceEpoch,
        'track': trackInfo?.toJson(),
      };

  factory CachedAudioFile.fromJson(Map<String, dynamic> json) {
    return CachedAudioFile(
      trackId: json['trackId'] ?? '',
      filePath: json['filePath'] ?? '',
      artPath: json['artPath'],
      fileSize: json['fileSize'] ?? 0,
      cachedAt: DateTime.fromMillisecondsSinceEpoch(json['cachedAt'] ?? 0),
      lastAccessedAt:
          DateTime.fromMillisecondsSinceEpoch(json['lastAccessedAt'] ?? 0),
      trackInfo: json['track'] != null ? Track.fromJson(json['track']) : null,
    );
  }
}

/// Audio cache service with LRU eviction
/// Separate from downloads - for temporary streaming cache
class AudioCacheService {
  static final AudioCacheService _instance = AudioCacheService._internal();
  factory AudioCacheService() => _instance;
  AudioCacheService._internal();

  // Cache index
  final Map<String, CachedAudioFile> _cacheIndex = {};
  bool _initialized = false;

  final NetworkMonitor networkMonitor = NetworkMonitor();

  // Default limit: 500 MB
  static const int defaultSizeLimitMB = 500;

  /// Initialize and load existing cache index + import downloads
  Future<void> init() async {
    if (_initialized) return;

    await networkMonitor.init();
    try {
      final indexFile = await _getIndexFile();
      if (await indexFile.exists()) {
        final content = await indexFile.readAsString();
        final List<dynamic> list = jsonDecode(content);
        for (final item in list) {
          final cached = CachedAudioFile.fromJson(item);
          // Verify file still exists
          if (await File(cached.filePath).exists()) {
            _cacheIndex[cached.trackId] = cached;
          }
        }
      }

      // NOTE: Downloads are NOT imported as cache entries.
      // Downloads (user-initiated) and cache (auto-cached during playback)
      // are kept separate to respect cache settings and size limits.

      dev.log('Cache loaded: ${_cacheIndex.length} files', name: 'AudioCache');
      _initialized = true;
    } catch (e) {
      dev.log('Cache init error: $e', name: 'AudioCache');
      _initialized = true;
    }
  }

  /// Get cache directory - uses external app-specific files folder
  /// Path: Android/data/com.example.ragam/files/
  Future<Directory> _getCacheDir() async {
    // on Android, getApplicationDocumentsDirectory() maps to AppData/files
    // i.e., Android/data/com.example.ragam/files/
    final cacheDir = await getApplicationDocumentsDirectory();
    final audioDir = Directory('${cacheDir.path}/audio_cache');
    if (!await audioDir.exists()) {
      await audioDir.create(recursive: true);
    }
    return audioDir;
  }

  /// Get the actual cache directory path
  Future<String> getCachePath() async {
    final dir = await _getCacheDir();
    return dir.path;
  }

  Future<File> _getIndexFile() async {
    final cacheDir = await _getCacheDir();
    return File('${cacheDir.path}/cache_index.json');
  }

  Future<void> _saveIndex() async {
    try {
      final indexFile = await _getIndexFile();
      final list = _cacheIndex.values.map((c) => c.toJson()).toList();
      await indexFile.writeAsString(jsonEncode(list));
    } catch (e) {
      dev.log('Save index error: $e', name: 'AudioCache');
    }
  }

  /// Check if caching is enabled
  Future<bool> isCacheEnabled() async {
    return await settingsService.getCacheEnabled();
  }

  /// Get cache size limit in bytes
  Future<int> getSizeLimitBytes() async {
    final limitMB = await settingsService.getCacheSizeLimit();
    return limitMB * 1024 * 1024;
  }

  /// Download and save art cover
  Future<String?> _cacheArtCover(String trackId, String url) async {
    try {
      if (url.isEmpty) return null;
      final response =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final cacheDir = await _getCacheDir();
        final ext = url.split('.').last.split('?').first;
        final fileExt = ['jpg', 'jpeg', 'png'].contains(ext) ? ext : 'jpg';
        final file = File('${cacheDir.path}/art_$trackId.$fileExt');
        await file.writeAsBytes(response.bodyBytes);
        return file.path;
      }
    } catch (e) {
      dev.log('Art cache error: $e', name: 'AudioCache');
    }
    return null;
  }

  /// Cache an audio file from URL
  Future<String?> cacheAudio(
    String trackId,
    String audioUrl, {
    Track? track,
    bool isPrefetch = false,
  }) async {
    await init();

    // Check if caching is enabled
    if (!await isCacheEnabled()) {
      return null;
    }

    // Network awareness for prefetching
    if (isPrefetch) {
      if (networkMonitor.state == NetworkState.offline) {
        dev.log('Skip prefetch (offline)', name: 'AudioCache');
        return null; // Don't prefetch offline
      }
      if (networkMonitor.state == NetworkState.cellular) {
        // Could add a setting "prefetch on cellular" later if needed
        dev.log('Skip prefetch to save cellular data', name: 'AudioCache');
        return null;
      }
    }

    // Already cached?
    if (_cacheIndex.containsKey(trackId)) {
      final existing = _cacheIndex[trackId]!;
      // Try to backfill missing art if track object provides it and wifi is good
      if (existing.artPath == null &&
          track?.albumArtUrl != null &&
          networkMonitor.state == NetworkState.wifi) {
        final artPath = await _cacheArtCover(trackId, track!.albumArtUrl!);
        if (artPath != null) {
          final updated = CachedAudioFile(
              trackId: existing.trackId,
              filePath: existing.filePath,
              fileSize: existing.fileSize,
              cachedAt: existing.cachedAt,
              lastAccessedAt: existing.lastAccessedAt,
              trackInfo: existing.trackInfo,
              artPath: artPath);
          _cacheIndex[trackId] = updated;
          await _saveIndex();
        }
      }
      return existing.filePath;
    }

    try {
      dev.log('Caching: $trackId (Prefetch: $isPrefetch)', name: 'AudioCache');

      // Download the audio with proper headers (YouTube requires User-Agent)
      final client = http.Client();
      final request = http.Request('GET', Uri.parse(audioUrl));
      request.headers.addAll({
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        'Accept': '*/*',
        'Accept-Encoding': 'identity',
        'Connection': 'keep-alive',
        'Range': 'bytes=0-',
      });

      final response = await client.send(request).timeout(
            const Duration(seconds: 45),
          );

      if (response.statusCode != 200 && response.statusCode != 206) {
        client.close();
        dev.log('Cache download failed: ${response.statusCode}',
            name: 'AudioCache');
        return null;
      }

      // Collect all bytes from the stream
      final bytes = await response.stream.toBytes();
      client.close();
      final fileSize = bytes.length;

      if (fileSize < 1024) {
        dev.log('Cache download too small: $fileSize bytes',
            name: 'AudioCache');
        return null;
      }

      // Check if we need to evict old files using LRU
      await _enforceLimit(fileSize);

      // Save to cache directory
      final cacheDir = await _getCacheDir();
      final filePath = '${cacheDir.path}/$trackId.m4a';
      await File(filePath).writeAsBytes(bytes);

      // Cache Album Art Cover
      String? artPath;
      if (track?.albumArtUrl != null) {
        artPath = await _cacheArtCover(trackId, track!.albumArtUrl!);
      }

      // Add to index
      final cached = CachedAudioFile(
        trackId: trackId,
        filePath: filePath,
        artPath: artPath,
        fileSize: fileSize,
        cachedAt: DateTime.now(),
        lastAccessedAt: DateTime.now(),
        trackInfo: track,
      );
      _cacheIndex[trackId] = cached;
      await _saveIndex();

      dev.log(
          'Cached: $trackId (${(fileSize / 1024 / 1024).toStringAsFixed(2)} MB)',
          name: 'AudioCache');
      return filePath;
    } catch (e) {
      dev.log('Cache error: $e', name: 'AudioCache');
      return null;
    }
  }

  /// Cache audio from bytes (for streaming cache)
  Future<String?> cacheAudioBytes(
    String trackId,
    List<int> bytes, {
    Track? track,
  }) async {
    await init();

    if (!await isCacheEnabled()) return null;
    if (_cacheIndex.containsKey(trackId)) return getCachedPath(trackId);

    try {
      final fileSize = bytes.length;
      await _enforceLimit(fileSize);

      final cacheDir = await _getCacheDir();
      final filePath = '${cacheDir.path}/$trackId.m4a';
      await File(filePath).writeAsBytes(bytes);

      String? artPath;
      if (track?.albumArtUrl != null &&
          networkMonitor.state != NetworkState.offline) {
        artPath = await _cacheArtCover(trackId, track!.albumArtUrl!);
      }

      final cached = CachedAudioFile(
        trackId: trackId,
        filePath: filePath,
        artPath: artPath,
        fileSize: fileSize,
        cachedAt: DateTime.now(),
        lastAccessedAt: DateTime.now(),
        trackInfo: track,
      );
      _cacheIndex[trackId] = cached;
      await _saveIndex();

      dev.log(
          'Cached bytes: $trackId (${(fileSize / 1024 / 1024).toStringAsFixed(2)} MB)',
          name: 'AudioCache');
      return filePath;
    } catch (e) {
      dev.log('Cache bytes error: $e', name: 'AudioCache');
      return null;
    }
  }

  /// Enforce size limit with LRU eviction
  Future<void> _enforceLimit(int newFileSize) async {
    final limitBytes = await getSizeLimitBytes();
    var currentSize = await getCacheSizeBytes();

    // Calculate target size (leave 10% buffer for new file)
    final targetSize = limitBytes - newFileSize - (limitBytes * 0.1).round();

    if (currentSize <= targetSize) return;

    dev.log('Cache limit reached, evicting old files...', name: 'AudioCache');

    // Sort by last accessed time (oldest first - LRU)
    final sorted = _cacheIndex.values.toList()
      ..sort((a, b) => a.lastAccessedAt.compareTo(b.lastAccessedAt));

    // Evict oldest files until under target
    for (final cached in sorted) {
      if (currentSize <= targetSize) break;

      try {
        final file = File(cached.filePath);
        if (await file.exists()) {
          await file.delete();
        }
        if (cached.artPath != null) {
          final artFile = File(cached.artPath!);
          if (await artFile.exists()) {
            await artFile.delete();
          }
        }
        currentSize -= cached.fileSize;
        _cacheIndex.remove(cached.trackId);
        dev.log('Evicted LRU: ${cached.trackId}', name: 'AudioCache');
      } catch (e) {
        dev.log('Eviction error: $e', name: 'AudioCache');
      }
    }

    await _saveIndex();
  }

  /// Get cached file path (null if not cached)
  Future<String?> getCachedPath(String trackId) async {
    await init();

    final cached = _cacheIndex[trackId];
    if (cached == null) return null;

    // Verify file exists
    if (!await File(cached.filePath).exists()) {
      _cacheIndex.remove(trackId);
      await _saveIndex();
      return null;
    }

    // Update last accessed time for LRU
    cached.lastAccessedAt = DateTime.now();
    await _saveIndex();

    return cached.filePath;
  }

  /// Get cached art path for track id
  Future<String?> getCachedArtPath(String trackId) async {
    await init();
    final cached = _cacheIndex[trackId];
    if (cached?.artPath != null) {
      if (await File(cached!.artPath!).exists()) {
        return cached.artPath;
      }
    }
    return null;
  }

  /// Check if track is cached
  Future<bool> isCached(String trackId) async {
    await init();
    final cached = _cacheIndex[trackId];
    if (cached == null) return false;
    return await File(cached.filePath).exists();
  }

  /// Get current cache size in bytes
  Future<int> getCacheSizeBytes() async {
    await init();
    int total = 0;
    for (final cached in _cacheIndex.values) {
      try {
        final file = File(cached.filePath);
        if (await file.exists()) {
          total += cached.fileSize;
        }
      } catch (_) {}
    }
    return total;
  }

  /// Get current cache size in MB
  Future<double> getCacheSizeMB() async {
    final bytes = await getCacheSizeBytes();
    return bytes / 1024 / 1024;
  }

  /// Get cache file count
  int get cacheCount => _cacheIndex.length;

  /// Remove a single cached track by ID (user-initiated delete)
  Future<void> removeCachedTrack(String trackId) async {
    await init();
    final cached = _cacheIndex[trackId];
    if (cached == null) return;

    try {
      final file = File(cached.filePath);
      if (await file.exists()) await file.delete();
      if (cached.artPath != null) {
        final artFile = File(cached.artPath!);
        if (await artFile.exists()) await artFile.delete();
      }
    } catch (_) {}

    _cacheIndex.remove(trackId);
    await _saveIndex();
    dev.log('Removed cached track: $trackId', name: 'AudioCache');
  }

  /// Clear all cache
  Future<void> clearCache() async {
    await init();

    for (final cached in _cacheIndex.values) {
      try {
        final file = File(cached.filePath);
        if (await file.exists()) {
          await file.delete();
        }
        if (cached.artPath != null) {
          final artFile = File(cached.artPath!);
          if (await artFile.exists()) {
            await artFile.delete();
          }
        }
      } catch (_) {}
    }

    _cacheIndex.clear();
    await _saveIndex();
    dev.log('Cache cleared', name: 'AudioCache');
  }

  /// Get all cached tracks
  List<CachedAudioFile> getAllCached() {
    return _cacheIndex.values.toList();
  }

  /// Register a file as cached without copying
  /// Used to register downloads as cache entries
  Future<void> registerCacheEntry(
    String trackId,
    String filePath, {
    Track? track,
  }) async {
    await init();

    if (_cacheIndex.containsKey(trackId)) return;

    try {
      final file = File(filePath);
      if (!await file.exists()) return;

      final stat = await file.stat();
      final cached = CachedAudioFile(
        trackId: trackId,
        filePath: filePath,
        fileSize: stat.size,
        cachedAt: stat.modified,
        lastAccessedAt: DateTime.now(),
        trackInfo: track,
      );
      _cacheIndex[trackId] = cached;
      await _saveIndex();
      dev.log('Registered cache entry: $trackId', name: 'AudioCache');
    } catch (e) {
      dev.log('Register cache error: $e', name: 'AudioCache');
    }
  }

  /// Import existing downloads as cache entries
  /// This allows downloaded songs to be found by cache lookup
  Future<int> importDownloadsAsCache(
    List<dynamic> downloads,
    String Function(dynamic) getTrackId,
    String Function(dynamic) getFilePath,
  ) async {
    await init();
    int imported = 0;

    for (final download in downloads) {
      try {
        final trackId = getTrackId(download);
        final filePath = getFilePath(download);

        if (!_cacheIndex.containsKey(trackId)) {
          final file = File(filePath);
          if (await file.exists()) {
            final stat = await file.stat();
            _cacheIndex[trackId] = CachedAudioFile(
              trackId: trackId,
              filePath: filePath,
              fileSize: stat.size,
              cachedAt: stat.modified,
              lastAccessedAt: DateTime.now(),
            );
            imported++;
          }
        }
      } catch (e) {
        dev.log('Import error: $e', name: 'AudioCache');
      }
    }

    if (imported > 0) {
      await _saveIndex();
      dev.log('Imported $imported downloads as cache', name: 'AudioCache');
    }

    return imported;
  }
}

/// Global instance
final audioCacheService = AudioCacheService();
