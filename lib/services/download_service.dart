import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../models/track.dart';
import 'youtube_service.dart';
import 'settings_service.dart';

/// Downloaded track entry
class DownloadedTrack {
  final String id;
  final String filePath;
  final Track trackInfo;
  final DateTime downloadedAt;

  DownloadedTrack({
    required this.id,
    required this.filePath,
    required this.trackInfo,
    required this.downloadedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'filePath': filePath,
        'trackInfo': {
          'id': trackInfo.id,
          'name': trackInfo.name,
          'artistName': trackInfo.artistName,
          'albumName': trackInfo.albumName,
          'durationMs': trackInfo.durationMs,
          'albumArtUrl': trackInfo.albumArtUrl,
        },
        'downloadedAt': downloadedAt.toIso8601String(),
      };

  factory DownloadedTrack.fromJson(Map<String, dynamic> json) {
    final trackJson = json['trackInfo'] as Map<String, dynamic>;
    return DownloadedTrack(
      id: json['id'] ?? '',
      filePath: json['filePath'] ?? '',
      trackInfo: Track(
        id: trackJson['id'] ?? '',
        name: trackJson['name'] ?? '',
        artistName: trackJson['artistName'] ?? '',
        albumName: trackJson['albumName'] ?? '',
        durationMs: trackJson['durationMs'] ?? 0,
        albumArtUrl: trackJson['albumArtUrl'],
      ),
      downloadedAt: DateTime.parse(
          json['downloadedAt'] ?? DateTime.now().toIso8601String()),
    );
  }
}

/// Download service for offline playback
/// Downloads audio files to local storage
class DownloadService {
  static final DownloadService _instance = DownloadService._internal();
  factory DownloadService() => _instance;
  DownloadService._internal();

  // In-memory index of downloaded tracks
  final Map<String, DownloadedTrack> _downloads = {};

  // Active downloads metadata
  final Map<String, Track> _activeDownloads = {};
  List<Track> getActiveDownloads() => _activeDownloads.values.toList();

  // Download progress callbacks
  final Map<String, double> _downloadProgress = {};

  // Stream controller for progress updates
  final _progressController = StreamController<Map<String, double>>.broadcast();
  Stream<Map<String, double>> get progressStream => _progressController.stream;

  // Notifications
  final FlutterLocalNotificationsPlugin _notificationsPlugin =
      FlutterLocalNotificationsPlugin();

  bool _isInitialized = false;

  /// Initialize and load existing downloads
  Future<void> init() async {
    if (_isInitialized) return;

    try {
      final indexFile = await _getIndexFile();
      if (await indexFile.exists()) {
        final content = await indexFile.readAsString();
        final List<dynamic> items = jsonDecode(content);
        for (final item in items) {
          final downloaded = DownloadedTrack.fromJson(item);
          // Verify file exists
          if (await File(downloaded.filePath).exists()) {
            _downloads[downloaded.id] = downloaded;
          }
        }
      }
      _isInitialized = true;
      print('✅ Download service initialized: ${_downloads.length} tracks');

      // Initialize notifications
      const androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidSettings);
      await _notificationsPlugin.initialize(initSettings);

      // Request permission on Android 13+
      if (Platform.isAndroid) {
        await _notificationsPlugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.requestNotificationsPermission();
      }
    } catch (e) {
      print('❌ Failed to init download service: $e');
      _isInitialized = true;
    }
  }

  Future<void> _showProgressNotification(
      String id, String title, int progress) async {
    final androidDetails = AndroidNotificationDetails(
      'downloads',
      'Downloads',
      channelDescription: 'Download progress',
      importance: Importance.low,
      priority: Priority.low,
      onlyAlertOnce: true,
      showProgress: true,
      maxProgress: 100,
      progress: progress,
      ongoing: true,
      autoCancel: false,
    );
    final details = NotificationDetails(android: androidDetails);
    await _notificationsPlugin.show(
      id.hashCode,
      'Downloading $title',
      '$progress%',
      details,
    );
  }

  Future<void> _showCompletionNotification(String id, String title) async {
    final androidDetails = AndroidNotificationDetails(
      'downloads',
      'Downloads',
      channelDescription: 'Download complete',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      ongoing: false,
      autoCancel: true,
    );
    final details = NotificationDetails(android: androidDetails);
    await _notificationsPlugin.show(
      id.hashCode,
      'Download Complete',
      title,
      details,
    );
  }

  /// Get downloads directory - uses public Music folder
  /// Path: /storage/emulated/0/Music/Ragam/ (accessible without root)
  Future<Directory> _getDownloadsDir() async {
    // Check if custom path is set
    final customPath = await settingsService.getDownloadPath();
    if (customPath != null && customPath.isNotEmpty) {
      final customDir = Directory(customPath);
      if (!await customDir.exists()) {
        await customDir.create(recursive: true);
      }
      return customDir;
    }

    // Use public Music folder on Android
    if (Platform.isAndroid) {
      // Public Music folder: /storage/emulated/0/Music/Ragam/
      final musicDir = Directory('/storage/emulated/0/Music/Ragam');
      try {
        if (!await musicDir.exists()) {
          await musicDir.create(recursive: true);
        }
        return musicDir;
      } catch (e) {
        // Fallback to app documents if permission denied
        print('Could not create Music folder, using app docs: $e');
      }
    }

    // Fallback for iOS/Desktop or if Music folder fails
    final appDir = await getApplicationDocumentsDirectory();
    final downloadsDir = Directory('${appDir.path}/offline_music');
    if (!await downloadsDir.exists()) {
      await downloadsDir.create(recursive: true);
    }
    return downloadsDir;
  }

  /// Get index file - save in app's private documents (not public Music folder)
  Future<File> _getIndexFile() async {
    // Index file goes to app's private documents to avoid permissions issues
    final appDir = await getApplicationDocumentsDirectory();
    return File('${appDir.path}/downloads_index.json');
  }

  /// Save index to disk
  Future<void> _saveIndex() async {
    try {
      final indexFile = await _getIndexFile();
      final items = _downloads.values.map((d) => d.toJson()).toList();
      await indexFile.writeAsString(jsonEncode(items));
    } catch (e) {
      print('❌ Failed to save download index: $e');
    }
  }

  /// Download a track (fire-and-forget with retry)
  /// Returns immediately, download continues in background
  void queueDownload(Track track, String audioUrl) {
    // Don't queue if already downloaded or downloading
    if (_downloads.containsKey(track.id) ||
        _activeDownloads.containsKey(track.id)) {
      return;
    }

    // Fire and forget - download runs independently
    _executeDownload(track, audioUrl);
  }

  /// Download a track (awaitable version)
  Future<bool> downloadTrack(Track track, String audioUrl) async {
    await init();

    if (_downloads.containsKey(track.id)) {
      print('ℹ️ Track already downloaded: ${track.name}');
      return true;
    }

    return _executeDownload(track, audioUrl);
  }

  /// Download a track by searching for URL first (for batch downloads)
  Future<bool> downloadWithSearch(Track track) async {
    await init();

    if (_downloads.containsKey(track.id)) {
      print('ℹ️ Track already downloaded: ${track.name}');
      return true;
    }

    try {
      // Search for the track on YouTube
      final youtubeService = YouTubeService();
      final videoId = await youtubeService.searchTrack(
        track.name,
        track.artistName,
        durationMs: track.durationMs,
      );

      if (videoId == null) {
        print('❌ No video found for: ${track.name}');
        return false;
      }

      // Get stream URL using refreshLink
      final urls = await youtubeService.refreshLink(videoId);
      if (urls['success'] != true) {
        print('❌ No stream URL for: ${track.name}');
        return false;
      }

      final audioUrl = urls['highUrl'] ?? urls['lowUrl'];
      if (audioUrl == null || audioUrl.toString().isEmpty) {
        print('❌ Empty stream URL for: ${track.name}');
        return false;
      }

      return _executeDownload(track, audioUrl.toString());
    } catch (e) {
      print('❌ Download search failed for ${track.name}: $e');
      return false;
    }
  }

  /// Internal download with retry logic
  Future<bool> _executeDownload(Track track, String audioUrl,
      {int retryCount = 0}) async {
    await init();

    const maxRetries = 3;
    File? tempFile;

    try {
      print(
          '📥 Downloading: ${track.name}${retryCount > 0 ? ' (retry $retryCount)' : ''}');
      _downloadProgress[track.id] = 0.0;
      _activeDownloads[track.id] = track;

      final dir = await _getDownloadsDir();
      final fileName = '${track.id}.m4a';
      final filePath = '${dir.path}/$fileName';
      tempFile = File(filePath);

      // Use a streamed request with timeout
      final client = http.Client();
      final request = http.Request('GET', Uri.parse(audioUrl));

      request.headers.addAll({
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        'Accept': '*/*',
        'Accept-Encoding': 'identity', // Disable compression for streaming
        'Connection': 'keep-alive',
        'Range': 'bytes=0-', // Request full file
      });

      final response = await client.send(request).timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw TimeoutException('Connection timed out'),
          );

      if (response.statusCode == 200 || response.statusCode == 206) {
        final totalBytes = response.contentLength ?? 0;
        int receivedBytes = 0;
        int lastProgressPrint = 0;

        final sink = tempFile.openWrite();

        try {
          await for (final chunk in response.stream) {
            sink.add(chunk);
            receivedBytes += chunk.length;

            if (totalBytes > 0) {
              final progress = receivedBytes / totalBytes;
              _downloadProgress[track.id] = progress;
              _progressController.add({track.id: progress});

              final percentage = (progress * 100).toInt();
              if (percentage - lastProgressPrint >= 5) {
                lastProgressPrint = percentage;
                _showProgressNotification(track.id, track.name, percentage);
              }
            }
          }
        } finally {
          await sink.flush();
          await sink.close();
          client.close();
        }

        // Verify file size
        final fileSize = await tempFile.length();
        if (totalBytes > 0 && fileSize < totalBytes * 0.95) {
          throw Exception('Incomplete download: $fileSize/$totalBytes bytes');
        }

        // Save to index
        final downloaded = DownloadedTrack(
          id: track.id,
          filePath: filePath,
          trackInfo: track,
          downloadedAt: DateTime.now(),
        );
        _downloads[track.id] = downloaded;
        await _saveIndex();

        _downloadProgress.remove(track.id);
        _activeDownloads.remove(track.id);
        _progressController.add({track.id: 1.0});
        _showCompletionNotification(track.id, track.name);

        print('✅ Downloaded: ${track.name}');
        return true;
      } else {
        throw Exception('HTTP ${response.statusCode}');
      }
    } catch (e) {
      print('❌ Download error: $e');

      // Cleanup partial file
      if (tempFile != null && await tempFile.exists()) {
        await tempFile.delete();
      }

      // Retry logic
      if (retryCount < maxRetries) {
        final delay =
            Duration(seconds: (retryCount + 1) * 2); // Exponential backoff
        print('🔄 Retrying in ${delay.inSeconds}s...');
        await Future.delayed(delay);
        return _executeDownload(track, audioUrl, retryCount: retryCount + 1);
      }

      // Final failure
      _downloadProgress.remove(track.id);
      _activeDownloads.remove(track.id);
      return false;
    }
  }

  /// Check if track is downloaded
  bool isDownloaded(String trackId) {
    return _downloads.containsKey(trackId);
  }

  /// Get downloaded track path
  String? getDownloadedPath(String trackId) {
    return _downloads[trackId]?.filePath;
  }

  /// Get all downloaded tracks
  List<DownloadedTrack> getAllDownloads() {
    return _downloads.values.toList()
      ..sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
  }

  /// Delete a downloaded track
  Future<void> deleteDownload(String trackId) async {
    final downloaded = _downloads[trackId];
    if (downloaded != null) {
      try {
        final file = File(downloaded.filePath);
        if (await file.exists()) {
          await file.delete();
        }
        _downloads.remove(trackId);
        await _saveIndex();
        print('🗑️ Deleted: ${downloaded.trackInfo.name}');
      } catch (e) {
        print('❌ Failed to delete: $e');
      }
    }
  }

  /// Get download by track ID
  DownloadedTrack? getDownload(String trackId) {
    return _downloads[trackId];
  }

  /// Get download progress (0.0 - 1.0)
  double? getProgress(String trackId) {
    return _downloadProgress[trackId];
  }

  /// Check if currently downloading
  bool isDownloading(String trackId) {
    return _downloadProgress.containsKey(trackId);
  }

  /// Get total downloaded size
  Future<int> getTotalSize() async {
    int total = 0;
    final downloads =
        _downloads.values.toList(); // Copy to avoid concurrent modification
    for (final download in downloads) {
      try {
        final file = File(download.filePath);
        if (await file.exists()) {
          total += await file.length();
        }
      } catch (_) {}
    }
    return total;
  }

  /// Clear all downloads
  Future<void> clearAll() async {
    final downloads =
        _downloads.values.toList(); // Copy to avoid concurrent modification
    for (final download in downloads) {
      try {
        final file = File(download.filePath);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}
    }
    _downloads.clear();
    await _saveIndex();
    print('🗑️ All downloads cleared');
  }
}
