import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import '../models/track.dart';
import 'youtube_service.dart';
import 'jiosaavn_service.dart';
import 'ytmusic_service.dart';

import 'streaming_server.dart';
import 'settings_service.dart';
import 'download_service.dart';
import 'audio_cache_service.dart';
import 'audio_handler.dart';
import 'source_preference_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:home_widget/home_widget.dart';
import 'home_widget_service.dart';

@pragma('vm:entry-point')
Future<void> _homeWidgetBackgroundCallback(Uri? uri) async {
  if (uri == null) return;
  debugPrint('[HomeWidget] Callback: $uri');

  final audioPlayer = AudioPlayerService();
  switch (uri.host) {
    case 'playpause':
      if (audioPlayer.player.state.playing) {
        await audioPlayer.pause();
      } else {
        await audioPlayer.play();
      }
      break;
    case 'next':
      await audioPlayer.playNext();
      break;
    case 'prev':
      await audioPlayer.playPrevious();
      break;
  }
}

/// Audio source types
enum AudioSourceType { ytmusic, youtube, jiosaavn }

/// Reactive audio player with queue, shuffle, repeat, preloading, and
/// multi-source playback (YT Music, YouTube, JioSaavn).
class AudioPlayerService extends ChangeNotifier {
  // ─── Constants ─────────────────────────────────────
  static const bool _verbose = true;
  static const int _bufferSizeBytes = 32 * 1024 * 1024;
  static const double _preloadRatioWifi = 0.80;
  static const double _preloadRatioCellular = 0.90;
  static const int _stateSaveIntervalSec = 5;
  static const int _autoCacheDelaySec = 10;
  static const int _maxSkipAttempts = 5;
  static const int _maxEndlessTracks = 15;
  static const int _restartThresholdSec = 3;
  static const int _retryDelayMs = 1500;
  static const int _videoIdLength = 11;
  static const int _minDurationForPreloadSec = 10;
  static const String _stateKey = 'player_state';

  // ─── Singleton ─────────────────────────────────────
  static AudioPlayerService? _instance;

  factory AudioPlayerService() {
    _instance ??= AudioPlayerService._internal();
    return _instance!;
  }

  // ─── Dependencies ──────────────────────────────────
  late final Player _player;
  final YouTubeService _youtubeService = YouTubeService();
  final JioSaavnService _jiosaavnService = JioSaavnService();
  final YTMusicService _ytMusicService = YTMusicService();
  final DownloadService _downloadService = DownloadService();
  final StreamingServer _server = StreamingServer.instance;

  // ─── Current Track State ───────────────────────────
  Track? _currentTrack;
  Track? get currentTrack => _currentTrack;

  String? _currentVideoTitle;
  String? get currentVideoTitle => _currentVideoTitle;

  String? _currentVideoId;
  String? get currentVideoId => _currentVideoId;

  AudioSourceType? _currentSource;
  AudioSourceType? get currentSource => _currentSource;

  // ─── Queue ─────────────────────────────────────────
  List<Track> _queue = [];
  List<Track> get queue => List.unmodifiable(_queue);

  int _currentIndex = -1;
  int get currentIndex => _currentIndex;

  bool _isShuffled = false;
  bool get isShuffled => _isShuffled;

  /// 0 = off, 1 = repeat all, 2 = repeat one
  int _repeatMode = 0;
  int get repeatMode => _repeatMode;

  // ─── Preload State ─────────────────────────────────
  String? _preloadedTrackId;
  String? _preloadedVideoId;
  String? _preloadedJioSaavnUrl;
  bool _isPreloading = false;

  // ─── Loading / Retry / Buffering / Switch ──────────
  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool _isBuffering = false;
  bool get isBuffering => _isBuffering;

  bool _switchedToLocal = false;

  Player get player => _player;
  bool _isRetrying = false;
  int _retryCount = 0;

  // ─── Persistence ───────────────────────────────────
  DateTime _lastStateSave = DateTime.now();
  int? _savedPositionMs;

  // ─── Audio Handler ─────────────────────────────────
  MobileAudioHandler? _audioHandler;
  final Completer<void> _initCompleter = Completer<void>();
  Future<void> get initializationDone => _initCompleter.future;

  // ─── Stream Subscriptions (FEAT-3) ─────────────────
  final List<StreamSubscription> _subscriptions = [];

  // ─── Logging ───────────────────────────────────────
  void _log(String message) {
    if (_verbose) debugPrint('[AudioPlayer] $message');
  }

  // ─── Construction & Initialization ─────────────────

  AudioPlayerService._internal() {
    _player = Player(
      configuration: const PlayerConfiguration(
        title: 'Ragam',
        bufferSize: _bufferSizeBytes,
      ),
    );
    _initialize();
    _setupListeners();
  }

  Future<void> _initialize() async {
    await _server.start();
    await _initAudioHandler();
    await _configureAudioSession();

    _log('Audio player ready with queue support');

    if (!_initCompleter.isCompleted) {
      _initCompleter.complete();
      _log('Initialization complete — ready for playback');
    }

    HomeWidget.setAppGroupId('group.com.example.ragam');
    HomeWidget.registerInteractivityCallback(_homeWidgetBackgroundCallback);

    await restorePlayerState();
  }

  Future<void> _initAudioHandler() async {
    try {
      _audioHandler = await AudioService.init(
        builder: () => MobileAudioHandler(this),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.example.ragam.audio.v3',
          androidNotificationChannelName: 'Ragam Music',
          androidNotificationChannelDescription: 'Ragam Media Controls',
          androidNotificationOngoing: false,
          androidStopForegroundOnPause: true,
          androidNotificationIcon: 'mipmap/ic_launcher',
          artDownscaleWidth: 300,
          artDownscaleHeight: 300,
        ),
      );
      _log('AudioService handler initialized');
    } catch (e) {
      _log('AudioService init failed: $e');
    }
  }

  Future<void> _configureAudioSession() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration(
      avAudioSessionCategory: AVAudioSessionCategory.playback,
      avAudioSessionCategoryOptions: AVAudioSessionCategoryOptions.duckOthers,
      avAudioSessionMode: AVAudioSessionMode.defaultMode,
      androidAudioAttributes: AndroidAudioAttributes(
        contentType: AndroidAudioContentType.music,
        usage: AndroidAudioUsage.media,
      ),
      androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
      androidWillPauseWhenDucked: true,
    ));
  }

  // ─── Stream Listeners (FEAT-3: stored for cleanup) ─

  void _setupListeners() {
    _subscriptions.add(_player.stream.playing.listen((playing) {
      _log('Playing: $playing');
      notifyListeners();
      HomeWidgetService.updateWidget(track: _currentTrack, isPlaying: playing);
    }));

    _subscriptions.add(_player.stream.duration.listen((duration) {
      if (duration.inSeconds > 0) {
        _log(
            'Duration: ${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}');
        notifyListeners();
      }
    }));

    _subscriptions.add(_player.stream.position.listen(_onPositionChanged));

    _subscriptions.add(_player.stream.completed.listen((completed) async {
      if (completed) {
        _log('Track completed, playing next…');
        await playNext();
      }
    }));

    // FEAT-1: expose buffering state to UI
    _subscriptions.add(_player.stream.buffering.listen((buffering) {
      _isBuffering = buffering;
      if (buffering) _log('Buffering…');
      notifyListeners();
    }));

    _subscriptions.add(_player.stream.error.listen((error) {
      _log('Player stream error: $error');
      if (_currentTrack != null && !_isRetrying) {
        _retryWithFallback(_currentTrack!);
      }
    }));
  }

  Future<void> _onPositionChanged(Duration position) async {
    final duration = _player.state.duration;

    if (duration.inSeconds > 0) {
      HomeWidgetService.updateWidget(
        track: _currentTrack,
        isPlaying: _player.state.playing,
        position: position,
        duration: duration,
      );
    }

    _preloadIfNeeded(position, duration);
    _throttledStateSave();
  }

  void _preloadIfNeeded(Duration position, Duration duration) {
    if (duration.inSeconds <= _minDurationForPreloadSec) return;

    final ratio = position.inMilliseconds / duration.inMilliseconds;
    final triggerRatio =
        audioCacheService.networkMonitor.state == NetworkState.wifi
            ? _preloadRatioWifi
            : _preloadRatioCellular;

    if (ratio >= triggerRatio &&
        !_isPreloading &&
        audioCacheService.networkMonitor.state != NetworkState.offline) {
      _preloadNextTrack();
    }
  }

  void _throttledStateSave() {
    final now = DateTime.now();
    if (now.difference(_lastStateSave).inSeconds >= _stateSaveIntervalSec) {
      _lastStateSave = now;
      _savePlayerState();
    }
  }

  // ─── Media Notification ────────────────────────────

  void _updateNotification() {
    final track = _currentTrack;
    if (track == null || _audioHandler == null) return;

    _audioHandler!.addItem(MediaItem(
      id: track.id,
      title: track.name,
      artist: track.artistName,
      album: track.albumName ?? '',
      duration: Duration(milliseconds: track.durationMs ?? 0),
      artUri: track.albumArtUrl != null ? Uri.parse(track.albumArtUrl!) : null,
      playable: true,
    ));
    _log('Updated notification: ${track.name}');
  }

  // ─── Queue Management ──────────────────────────────

  void setQueue(List<Track> tracks,
      {int startIndex = 0, bool shuffle = false}) {
    _queue = List.from(tracks);
    _currentIndex = startIndex;
    _isShuffled = shuffle;

    if (shuffle && _queue.isNotEmpty) {
      _queue.shuffle(Random());
      _currentIndex = 0;
    }

    _log('Queue set: ${_queue.length} tracks, shuffle: $shuffle');
    notifyListeners();
  }

  void addToQueue(Track track) {
    _log('Added to queue: ${track.name}');
    _queue.add(track);
    notifyListeners();
  }

  void clearQueue() {
    _log('Cleared queue');
    _queue.clear();
    _currentIndex = -1;
    notifyListeners();
  }

  void toggleShuffle() {
    _isShuffled = !_isShuffled;

    if (_isShuffled && _queue.isNotEmpty && _currentIndex >= 0) {
      final current = _currentTrack;
      final remaining = _queue.sublist(_currentIndex + 1)..shuffle(Random());
      final played = _queue.sublist(0, _currentIndex);
      _queue = [...played, if (current != null) current, ...remaining];
      if (current != null) _currentIndex = played.length;
    }

    _log('Shuffle: $_isShuffled');
    notifyListeners();
  }

  void cycleRepeat() {
    _repeatMode = (_repeatMode + 1) % 3;
    _log('Repeat mode: $_repeatMode');
    notifyListeners();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length) return;

    final removed = _queue.removeAt(index);
    _log('Removed from queue: ${removed.name}');

    if (index < _currentIndex) {
      _currentIndex--;
    } else if (index == _currentIndex && _currentIndex >= _queue.length) {
      _currentIndex = _queue.length - 1;
    }

    notifyListeners();
  }

  // ─── Index Helpers ─────────────────────────────────

  int _getNextIndex() {
    if (_queue.isEmpty) return -1;
    if (_repeatMode == 2) return _currentIndex; // Repeat one
    final next = _currentIndex + 1;
    if (next >= _queue.length) {
      return _repeatMode == 1 ? 0 : -1; // Repeat all or end
    }
    return next;
  }

  // ─── Preloading ────────────────────────────────────

  Future<void> _preloadNextTrack() async {
    if (_isPreloading || _queue.isEmpty) return;

    final nextIndex = _getNextIndex();
    if (nextIndex < 0 || nextIndex >= _queue.length) return;

    _isPreloading = true;
    try {
      final nextTrack = _queue[nextIndex];

      // BUG-2 FIX: early-return without leaking _isPreloading
      if (_preloadedTrackId == nextTrack.id) {
        _isPreloading = false;
        return;
      }

      // CACHE-1: skip network preload if already cached on disk
      await audioCacheService.init();
      final cachedPath = await audioCacheService.getCachedPath(nextTrack.id);
      if (cachedPath != null) {
        _log('Preload skipped — already cached: ${nextTrack.name}');
        _isPreloading = false;
        return;
      }

      // Also skip if downloaded
      await _downloadService.init();
      if (_downloadService.isDownloaded(nextTrack.id)) {
        _log('Preload skipped — already downloaded: ${nextTrack.name}');
        _isPreloading = false;
        return;
      }

      _log('Preloading: ${nextTrack.name}');
      _clearPreloadState();

      final resolved = await _resolveAudioSource(nextTrack);

      if (resolved.source == PreferredAudioSource.jiosaavn) {
        await _preloadFromJioSaavn(nextTrack);
      } else {
        await _preloadFromYouTube(nextTrack, resolved.preference);
      }
    } catch (e) {
      _log('Preload failed: $e');
    } finally {
      _startBackgroundPrefetch(_getNextIndex());
      _isPreloading = false;
    }
  }

  void _clearPreloadState() {
    _preloadedTrackId = null;
    _preloadedVideoId = null;
    _preloadedJioSaavnUrl = null;
  }

  Future<void> _preloadFromJioSaavn(Track track) async {
    final url = await _jiosaavnService.getAudioUrl(
      track.name,
      track.artistName,
    );
    if (url != null && url.isNotEmpty) {
      _preloadedTrackId = track.id;
      _preloadedJioSaavnUrl = url;
      _log('Preloaded JioSaavn: ${track.name}');
    }
  }

  Future<void> _preloadFromYouTube(
      Track track, PreferredTrack? savedPreference) async {
    String? videoId;
    if (savedPreference != null && savedPreference.id.isNotEmpty) {
      videoId = savedPreference.id;
    } else {
      videoId = await _searchVideoId(track);
    }

    if (videoId != null) {
      if (!_server.hasSource(videoId)) {
        final streamInfo = await _youtubeService.getAudioStreamInfo(videoId);
        if (streamInfo != null) {
          _server.setSource(videoId, streamInfo);
        }
      }
      _preloadedTrackId = track.id;
      _preloadedVideoId = videoId;
      _log('Preloaded YouTube: ${track.name}');
    }
  }

  void _startBackgroundPrefetch(int nextIndex) {
    if (nextIndex < 0 || nextIndex >= _queue.length) return;

    if (_preloadedVideoId != null && _preloadedTrackId != null) {
      final serverUrl = _server.getStreamUrl(_preloadedVideoId!);
      audioCacheService
          .cacheAudio(_preloadedTrackId!, serverUrl,
              track: _queue[nextIndex], isPrefetch: true)
          .then((path) {
        if (path != null) _log('Prefetched audio to disk: $_preloadedTrackId');
      });
    } else if (_preloadedJioSaavnUrl != null && _preloadedTrackId != null) {
      audioCacheService
          .cacheAudio(_preloadedTrackId!, _preloadedJioSaavnUrl!,
              track: _queue[nextIndex], isPrefetch: true)
          .then((path) {
        if (path != null) _log('Prefetched audio to disk: $_preloadedTrackId');
      });
    }
  }

  /// Search YT Music first, fall back to YouTube.
  Future<String?> _searchVideoId(Track track) async {
    final ytMusicId = await _ytMusicService.searchTrack(
      track.name,
      track.artistName,
      durationMs: track.durationMs,
    );
    if (ytMusicId != null) return ytMusicId;

    return _youtubeService.searchTrack(
      track.name,
      track.artistName,
      durationMs: track.durationMs,
    );
  }

  // ─── Navigation ────────────────────────────────────

  Future<void> playNext() async {
    if (_queue.isEmpty) return;

    for (var attempt = 0; attempt < _maxSkipAttempts; attempt++) {
      final nextIndex = _getNextIndex();
      if (nextIndex < 0) {
        if (await _tryEndlessPlayback()) {
          final newNext = _getNextIndex();
          if (newNext >= 0) {
            _currentIndex = newNext;
            _log('Endless: playing ${_queue[_currentIndex].name}');
            await playTrack(_queue[_currentIndex]);
            return;
          }
        }
        _log('End of queue');
        return;
      }

      _currentIndex = nextIndex;
      final nextTrack = _queue[_currentIndex];

      if (nextTrack.name.isEmpty) {
        _log('Skipping unavailable track at index $_currentIndex');
        continue;
      }

      _log('Playing next: ${nextTrack.name}');
      await playTrack(nextTrack);
      return;
    }
    _log('Could not find a playable track after $_maxSkipAttempts attempts');
  }

  Future<void> playPrevious() async {
    if (_queue.isEmpty) return;

    if (_player.state.position.inSeconds > _restartThresholdSec) {
      await seek(Duration.zero);
      return;
    }

    if (_currentIndex > 0) {
      _currentIndex--;
      await playTrack(_queue[_currentIndex]);
    }
  }

  Future<void> playFromQueue(int index) async {
    if (index < 0 || index >= _queue.length) return;

    final track = _queue[index];
    if (track.name.isEmpty) {
      _log('Track at index $index is unavailable, skipping');
      _currentIndex = index;
      await playNext();
      return;
    }

    _currentIndex = index;
    _log('Playing from queue index $index: ${track.name}');
    await playTrack(track);
  }

  // ─── Endless Playback ──────────────────────────────

  Future<bool> _tryEndlessPlayback() async {
    try {
      final endlessEnabled = await settingsService.getEndlessPlayback();
      if (!endlessEnabled) return false;

      final videoId = _currentVideoId ?? _currentTrack?.id;
      if (videoId == null || videoId.length != _videoIdLength) return false;

      _log('Endless: fetching watch playlist for $videoId');
      final watchPlaylist = await _ytMusicService.getWatchPlaylist(videoId);
      final tracks =
          watchPlaylist['tracks'] as List<Map<String, dynamic>>? ?? [];

      if (tracks.isEmpty) {
        _log('No tracks in watch playlist');
        return false;
      }

      _log('Watch playlist returned ${tracks.length} tracks');

      final existingIds = _queue.map((t) => t.id).toSet()..add(videoId);
      final newTracks = _buildEndlessTracks(tracks, existingIds);

      if (newTracks.isEmpty) {
        _log('All watch playlist tracks already in queue');
        return false;
      }

      final toAdd = newTracks.take(_maxEndlessTracks).toList();
      _queue.addAll(toAdd);
      _log('Added ${toAdd.length} tracks from watch playlist');
      notifyListeners();
      return true;
    } catch (e) {
      _log('Endless playback error: $e');
      return false;
    }
  }

  List<Track> _buildEndlessTracks(
      List<Map<String, dynamic>> songs, Set<String> existingIds) {
    final result = <Track>[];
    for (final song in songs) {
      final id = song['videoId'] as String?;
      if (id == null || existingIds.contains(id)) continue;
      result.add(Track(
        id: id,
        name: song['title'] as String? ?? '',
        artistName: song['artist'] as String? ?? '',
        albumArtUrl: song['thumbnail'] as String?,
        durationMs: song['duration_ms'] as int? ?? 0,
      ));
    }
    return result;
  }

  /// Resolve `_currentVideoId` for a track so endless playback can fetch
  /// related songs even for cached tracks.
  Future<void> _resolveVideoIdForTrack(Track track) async {
    if (track.id.length == _videoIdLength) {
      _currentVideoId = track.id;
      return;
    }
    try {
      await sourcePreferenceService.init();
      final pref = await sourcePreferenceService.getPreference(track.id);
      if (pref != null &&
          (pref.source == 'ytmusic' || pref.source == 'youtube') &&
          pref.id.length == _videoIdLength) {
        _currentVideoId = pref.id;
        _log('Resolved videoId from preferences: ${pref.id}');
      }
    } catch (e) {
      _log('Could not resolve videoId: $e');
    }
  }

  /// Proactively fetch related songs when a track starts playing.
  void _eagerEndlessPlayback() {
    final hasUpcoming = _currentIndex >= 0 && _currentIndex < _queue.length - 1;
    if (hasUpcoming) return;

    Future(() async {
      try {
        if (await _tryEndlessPlayback()) {
          _log('Eager: related songs added to queue');
        }
      } catch (e) {
        _log('Eager endless error: $e');
      }
    });
  }

  // ─── Error Handling ────────────────────────────────

  // BUG-1 & BUG-A FIX: Unified bidirectional fallback and retry pipeline
  Future<void> _retryWithFallback(Track track) async {
    if (_isRetrying) return;
    _isRetrying = true;
    _retryCount++;

    try {
      // First attempt: Retry the exact same source
      if (_retryCount == 1) {
        _log('Retry attempt 1/2 for: ${track.name} (Same source)');
        await Future.delayed(const Duration(milliseconds: _retryDelayMs));
        _isRetrying = false;
        await playTrack(track);
        return;
      }

      // Second attempt: Fallback to alternative source
      if (_retryCount == 2) {
        _log('Retry attempt 2/2 for: ${track.name} (Source fallback)');
        await Future.delayed(const Duration(milliseconds: _retryDelayMs));

        if (_currentSource == AudioSourceType.youtube ||
            _currentSource == AudioSourceType.ytmusic) {
          _log('Trying JioSaavn fallback…');
          final jiosaavnUrl = await _jiosaavnService.getAudioUrl(
            track.name,
            track.artistName,
          );

          if (jiosaavnUrl != null && jiosaavnUrl.isNotEmpty) {
            _log('Playing from JioSaavn (fallback)');
            _currentSource = AudioSourceType.jiosaavn;
            await _player.open(Media(jiosaavnUrl, extras: _trackToMap(track)),
                play: true);
            _eagerEndlessPlayback();
            _scheduleBackgroundCache(jiosaavnUrl);
            _finishLoading();
            _isRetrying = false;
            return;
          }
        } else if (_currentSource == AudioSourceType.jiosaavn) {
          _log('Trying YouTube fallback…');
          final videoId = await _searchVideoId(track);
          if (videoId != null) {
            _log('Playing from YouTube (fallback)');
            _currentSource = AudioSourceType.youtube;
            await playYouTubeVideo(videoId, track.name, track: track);
            _finishLoading();
            _isRetrying = false;
            return;
          }
        }
      }

      // Third attempt: All failed, skip to next
      _log('All retries and fallbacks failed, skipping to next track');
      _retryCount = 0;
      _isRetrying = false;
      if (_queue.isNotEmpty) {
        await playNext();
      } else {
        _finishLoading();
      }
    } catch (e) {
      _log('Error during retry/fallback: $e');
      _isRetrying = false;
      await _retryWithFallback(track); // Recursively triggers next stage
    }
  }

  // ─── Source Resolution ─────────────────────────────

  /// Determine which audio source to use for a track.
  Future<({PreferredAudioSource source, PreferredTrack? preference})>
      _resolveAudioSource(Track track) async {
    await sourcePreferenceService.init();
    final savedPreference =
        await sourcePreferenceService.getPreference(track.id);

    if (savedPreference != null) {
      final source = savedPreference.source == 'jiosaavn'
          ? PreferredAudioSource.jiosaavn
          : PreferredAudioSource.ytmusic;
      return (source: source, preference: savedPreference);
    }

    final source = await settingsService.getAudioSource();
    return (source: source, preference: null);
  }

  // ─── Core Playback ─────────────────────────────────

  /// Play a track — resolves the best source automatically.
  Future<void> playTrack(Track track) async {
    await initializationDone;

    try {
      _prepareTrackState(track);
      notifyListeners();
      _updateNotification();
      _updateHomeWidget(track);

      await _player.stop();

      // 1. Try offline / cached files
      if (await _tryPlayFromLocal(track)) return;

      // 2. Try preloaded source
      if (await _tryPlayFromPreload(track)) return;

      // 3. Resolve source and play from network
      await _playFromNetwork(track);
    } catch (e) {
      _isLoading = false;
      notifyListeners();
      _log('Playback error: $e');
      await _retryWithFallback(track);
    }
  }

  // BUG-1 FIX: reset _retryCount on every new track attempt
  void _prepareTrackState(Track track) {
    if (_currentTrack?.id != track.id) {
      _retryCount = 0;
    }
    _currentTrack = track;
    _currentVideoTitle = track.name;
    _isRetrying = false;
    _switchedToLocal = false;
    _isLoading = true;
    _log('Playing: ${track.name} by ${track.artistName}');

    // CACHE-3: clean up stale streaming server sources
    _cleanupStaleServerSources();
  }

  void _updateHomeWidget(Track track) {
    HomeWidgetService.updateWidget(
      track: track,
      isPlaying: true,
      duration: Duration(milliseconds: track.durationMs ?? 0),
      position: Duration.zero,
    );
  }

  /// CACHE-4: prune server sources for tracks no longer in queue.
  void _cleanupStaleServerSources() {
    final keepIds = _queue.map((t) => t.id).toSet();
    if (_currentVideoId != null) keepIds.add(_currentVideoId!);
    if (_preloadedVideoId != null) keepIds.add(_preloadedVideoId!);
    _server.cleanupExcept(keepIds);
  }

  Future<bool> _tryPlayFromLocal(Track track) async {
    await _downloadService.init();
    if (_downloadService.isDownloaded(track.id)) {
      final path = _downloadService.getDownloadedPath(track.id);
      if (path != null) {
        _log('Found downloaded file: ${track.name}');
        await playLocalFile(path, track);
        await _resolveVideoIdForTrack(track);
        _eagerEndlessPlayback();
        return true;
      }
    }

    await audioCacheService.init();
    final cachedPath = await audioCacheService.getCachedPath(track.id);
    if (cachedPath != null) {
      _log('Found cached file: ${track.name}');
      await playLocalFile(cachedPath, track);
      await _resolveVideoIdForTrack(track);
      _eagerEndlessPlayback();
      return true;
    }

    return false;
  }

  Future<bool> _tryPlayFromPreload(Track track) async {
    if (_preloadedTrackId != track.id) return false;

    if (_preloadedJioSaavnUrl != null) {
      _log('Using preloaded JioSaavn URL');
      await _playFromJioSaavn(_preloadedJioSaavnUrl!, track: track);
      _finishLoading();
      return true;
    }

    if (_preloadedVideoId != null) {
      _log('Using preloaded YouTube ID');
      await playYouTubeVideo(_preloadedVideoId!, track.name, track: track);
      _finishLoading();
      return true;
    }

    return false;
  }

  Future<void> _playFromNetwork(Track track) async {
    final resolved = await _resolveAudioSource(track);
    final savedPreference = resolved.preference;

    // Track ID is already a YouTube videoId — play directly
    if (track.id.length == _videoIdLength && savedPreference == null) {
      _log('Track ID looks like a videoId, playing directly: ${track.id}');
      sourcePreferenceService.setPreference(
        track.id,
        PreferredTrack(source: 'ytmusic', id: track.id, title: track.name),
      );
      await playYouTubeVideo(track.id, track.name, track: track);
      _finishLoading();
      return;
    }

    // Saved preference
    if (savedPreference != null) {
      _log(
          'Found saved preference: ${savedPreference.source} — ${savedPreference.title}');
      if (await _playFromSavedPreference(track, savedPreference)) return;
    }

    // Search preferred source, then fall back
    final preferredSource = resolved.source;
    if (await _searchAndPlayFromPreferred(
        track, preferredSource, savedPreference)) {
      return;
    }

    // Nothing worked
    _isLoading = false;
    notifyListeners();
    throw Exception('Track not found on any source');
  }

  Future<bool> _playFromSavedPreference(
      Track track, PreferredTrack pref) async {
    if (pref.source == 'ytmusic' || pref.source == 'youtube') {
      await playYouTubeVideo(pref.id, pref.title, track: track);
      _finishLoading();
      return true;
    }

    if (pref.source == 'jiosaavn') {
      // Try cached URL first (JioSaavn URLs are stable)
      String? url = pref.url;
      if (url != null && url.isNotEmpty) {
        try {
          await _playFromJioSaavn(url, track: track);
          _finishLoading();
          return true;
        } catch (e) {
          _log('JioSaavn cached URL failed, re-searching…');
        }
      }

      // Fallback: fresh search by name
      url = await _jiosaavnService.getAudioUrl(pref.title, track.artistName);
      if (url != null && url.isNotEmpty) {
        // Update stored URL for next time
        sourcePreferenceService.setPreference(
          track.id,
          PreferredTrack(
              source: 'jiosaavn', id: track.id, title: pref.title, url: url),
        );
        await _playFromJioSaavn(url, track: track);
        _finishLoading();
        return true;
      }
      _log('Preferred JioSaavn track not found, falling back…');
    }

    return false;
  }

  Future<bool> _searchAndPlayFromPreferred(
      Track track,
      PreferredAudioSource preferredSource,
      PreferredTrack? savedPreference) async {
    // Try preferred source first
    if (preferredSource == PreferredAudioSource.ytmusic) {
      if (await _searchAndPlayYouTube(track, savedPreference,
          service: 'YT Music', searcher: _ytMusicService)) {
        return true;
      }
      _log('YT Music not found, trying YouTube…');
    }

    if (preferredSource == PreferredAudioSource.jiosaavn) {
      if (await _searchAndPlayJioSaavn(track, savedPreference)) return true;
      _log('JioSaavn not found, trying YouTube…');
    }

    // YouTube fallback
    if (await _searchAndPlayYouTube(track, savedPreference,
        service: 'YouTube', searcher: _youtubeService)) {
      return true;
    }

    // JioSaavn fallback (if not already tried)
    if (preferredSource != PreferredAudioSource.jiosaavn) {
      _log('YouTube not found, trying JioSaavn…');
      if (await _searchAndPlayJioSaavn(track, savedPreference)) return true;
    }

    return false;
  }

  Future<bool> _searchAndPlayYouTube(
      Track track, PreferredTrack? savedPreference,
      {required String service, required dynamic searcher}) async {
    _log('Searching $service…');
    final videoId = await (searcher as dynamic).searchTrack(
      track.name,
      track.artistName,
      durationMs: track.durationMs,
    ) as String?;

    if (videoId == null) return false;

    if (savedPreference == null) {
      final sourceName = service == 'YT Music' ? 'ytmusic' : 'youtube';
      sourcePreferenceService.setPreference(
        track.id,
        PreferredTrack(source: sourceName, id: videoId, title: track.name),
      );
    }
    await playYouTubeVideo(videoId, track.name, track: track);
    _finishLoading();
    return true;
  }

  Future<bool> _searchAndPlayJioSaavn(
      Track track, PreferredTrack? savedPreference) async {
    _log('Searching JioSaavn…');
    final url = await _jiosaavnService.getAudioUrl(
      track.name,
      track.artistName,
    );

    if (url == null || url.isEmpty) return false;

    if (savedPreference == null) {
      sourcePreferenceService.setPreference(
        track.id,
        PreferredTrack(
            source: 'jiosaavn', id: track.id, title: track.name, url: url),
      );
    }
    await _playFromJioSaavn(url, track: track);
    _finishLoading();
    return true;
  }

  void _finishLoading() {
    _isLoading = false;
    notifyListeners();
  }

  // _retryOrSkip naturally subsumed by _retryWithFallback

  // ─── Source-Specific Playback ──────────────────────

  Future<void> playYouTubeVideo(String videoId, String title,
      {Track? track}) async {
    try {
      _currentVideoTitle = title;
      _currentVideoId = videoId;
      _currentSource = AudioSourceType.youtube;
      if (track != null) {
        _currentTrack = track;
        _updateNotification();
      }
      _log('Loading: $title');
      notifyListeners();

      _log('Fetching stream info…');

      if (!_server.hasSource(videoId)) {
        final streamInfo = await _youtubeService.getAudioStreamInfo(videoId);
        if (streamInfo == null) throw Exception('No audio stream available');

        _log(
            'Bitrate: ${streamInfo.bitrate.kiloBitsPerSecond.toStringAsFixed(0)} kbps');
        _server.setSource(videoId, streamInfo);
      } else {
        final info = _server.getSource(videoId)!;
        _log('Using pre-fetched stream info from server');
        _log(
            'Bitrate: ${info.bitrate.kiloBitsPerSecond.toStringAsFixed(0)} kbps');
      }

      final serverUrl = _server.getStreamUrl(videoId);
      _log('Playing from server: $serverUrl');

      await _player.open(Media(serverUrl), play: true);
      _log('Playback started (YouTube)');
      notifyListeners();

      _eagerEndlessPlayback();

      // Ensure we cache the actual external URL for background downloads
      final info = _server.getSource(videoId);
      if (info != null) {
        _scheduleBackgroundCache(info.url.toString());
      }
    } catch (e) {
      _log('YouTube playback error: $e');
      rethrow;
    }
  }

  Future<void> _playFromJioSaavn(String url, {Track? track}) async {
    try {
      _currentVideoTitle = track?.name ?? 'Unknown Track';
      _currentSource = AudioSourceType.jiosaavn;
      _log('Loading JioSaavn stream…');
      notifyListeners();

      await _player.open(
        Media(url, extras: track != null ? _trackToMap(track) : null),
        play: true,
      );
      _log('JioSaavn playback started');
      notifyListeners();

      _eagerEndlessPlayback();
      _scheduleBackgroundCache(url);
    } catch (e) {
      _log('JioSaavn playback error: $e');
      rethrow;
    }
  }

  Future<List<JioSaavnTrack>> getAlternatives(
      String trackName, String artistName) {
    return _jiosaavnService.searchAlternatives('$trackName $artistName');
  }

  // BUG-4 FIX: guard against null _currentTrack
  Future<void> playJioSaavnTrack(JioSaavnTrack track) async {
    try {
      _currentVideoTitle = track.name;
      _currentSource = AudioSourceType.jiosaavn;
      _log('Playing JioSaavn: ${track.name}');
      notifyListeners();

      await _player.stop();
      await _player.open(
        Media(track.url,
            extras: _currentTrack != null ? _trackToMap(_currentTrack!) : null),
        play: true,
      );
      _log('JioSaavn playback started');
      notifyListeners();

      _eagerEndlessPlayback();
      _scheduleBackgroundCache(track.url);
    } catch (e) {
      _log('JioSaavn playback error: $e');
      rethrow;
    }
  }

  // BUG-3 FIX: verify track is still current before caching
  void _scheduleBackgroundCache(String url) {
    if (_currentTrack == null) return;
    final trackToCache = _currentTrack!;
    final trackId = trackToCache.id;
    Future.delayed(const Duration(seconds: _autoCacheDelaySec), () async {
      if (_currentTrack?.id != trackId) return;
      // Skip if already cached
      await audioCacheService.init();
      final existingPath = await audioCacheService.getCachedPath(trackId);
      if (existingPath != null) return;
      audioCacheService.cacheAudio(trackToCache.id, url, track: trackToCache);
    });
  }

  // ─── Basic Controls ────────────────────────────────

  Future<void> play() async {
    _log('[Audio Action] play() called');
    if (_currentTrack == null) {
      await _tryRestoreFromPlaylist();
    }

    if (_currentTrack != null && _player.state.playlist.medias.isEmpty) {
      await _resumeRestoredTrack();
      return;
    }

    if (_currentTrack != null && !_switchedToLocal) {
      final switched = await _trySwitchToLocalFile();
      if (switched) {
        _switchedToLocal = true;
        return;
      }
    }

    await _player.play();
    _updateNotification();
    notifyListeners();
  }

  Future<void> _tryRestoreFromPlaylist() async {
    _log('_currentTrack is null — attempting restoration…');
    final playlist = _player.state.playlist;

    if (playlist.medias.isEmpty) {
      _log('Playlist is empty — cannot restore');
      return;
    }

    final index = playlist.index;
    if (index < 0 || index >= playlist.medias.length) return;

    final media = playlist.medias[index];
    if (media.extras == null || media.extras!.isEmpty) {
      _log('Media has no extras (old session?)');
      return;
    }

    try {
      _currentTrack = _mapToTrack(media.extras!);
      _log('Restored track state: ${_currentTrack!.name}');
    } catch (e) {
      _log('Failed to restore track state: $e');
    }
  }

  Future<void> _resumeRestoredTrack() async {
    _log('Loading restored track: ${_currentTrack!.name}');
    final savedPos = _savedPositionMs;
    _savedPositionMs = null;
    await playTrack(_currentTrack!);
    if (savedPos != null && savedPos > 0) {
      await Future.delayed(const Duration(milliseconds: 500));
      await seek(Duration(milliseconds: savedPos));
    }
  }

  // BUG-6 FIX: added null guard
  Future<bool> _trySwitchToLocalFile() async {
    if (_currentTrack == null) return false;

    final currentUri = _player.state.playlist.medias.isNotEmpty
        ? _player.state.playlist.medias[_player.state.playlist.index].uri
        : '';

    if (!currentUri.startsWith('http')) return false;

    await _downloadService.init();
    await audioCacheService.init();

    String? localPath;
    if (_downloadService.isDownloaded(_currentTrack!.id)) {
      localPath = _downloadService.getDownloadedPath(_currentTrack!.id);
    } else {
      localPath = await audioCacheService.getCachedPath(_currentTrack!.id);
    }

    if (localPath == null) return false;

    // IMPORTANT: capture position BEFORE open() resets it to 0
    final savedPosition = _player.state.position;
    _log('Switching to local file (pos: $savedPosition): $localPath');

    // Open without auto-play so we can seek first
    await _player.open(
      Media(localPath, extras: _trackToMap(_currentTrack!)),
      play: false,
    );

    // Wait for the new source to initialize before seeking
    if (savedPosition.inMilliseconds > 0) {
      await Future.delayed(const Duration(milliseconds: 300));
      await _player.seek(savedPosition);
    }

    // Now start playback from the correct position
    await _player.play();

    _updateNotification();
    notifyListeners();
    return true;
  }

  Future<void> pause() async {
    _log('[Audio Action] pause() called');
    await _player.pause();
    notifyListeners();
  }

  Future<void> stop() async {
    _log('[Audio Action] stop() called');
    await _player.stop();
    _currentTrack = null;
    _currentVideoTitle = null;
    _currentVideoId = null;
    _currentSource = null;
    notifyListeners();
  }

  Future<void> seek(Duration position) async {
    _log('[Audio Action] seek() called to $position');
    await _player.seek(position);
  }

  Future<void> playLocalFile(String filePath, Track track) async {
    try {
      _currentTrack = track;
      _currentVideoTitle = track.name;
      _isLoading = true;
      _log('Playing offline: ${track.name}');
      notifyListeners();

      _updateNotification();

      await _player.stop();
      await _player.open(
        Media(filePath, extras: _trackToMap(track)),
        play: true,
      );

      _isLoading = false;
      _currentSource = null;
      _log('Offline playback started');
      notifyListeners();
    } catch (e) {
      _isLoading = false;
      notifyListeners();
      _log('Offline playback error: $e');
      rethrow;
    }
  }

  // ─── Serialization ─────────────────────────────────

  Map<String, dynamic> _trackToMap(Track track) {
    return {
      'id': track.id,
      'name': track.name,
      'artist': track.artistName,
      'album': track.albumName,
      'image': track.albumArtUrl,
      'duration': track.durationMs,
    };
  }

  Track _mapToTrack(Map<String, dynamic> map) {
    return Track(
      id: map['id'],
      name: map['name'],
      artistName: map['artist'],
      albumName: map['album'],
      albumArtUrl: map['image'],
      durationMs: map['duration'],
    );
  }

  // ─── Lifecycle ─────────────────────────────────────

  // FEAT-3: cancel stream subscriptions to prevent listener leaks
  @override
  void dispose() {
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
    _savePlayerState();
    _player.dispose();
    _youtubeService.dispose();

    _server.stop();
    super.dispose();
  }

  // ─── State Persistence ─────────────────────────────

  // FEAT-2: persist shuffle & repeat mode
  Future<void> _savePlayerState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final state = {
        'queue': _queue.map((t) => t.toJson()).toList(),
        'currentIndex': _currentIndex,
        'positionMs': _player.state.position.inMilliseconds,
        'wasPlaying': _player.state.playing,
        'isShuffled': _isShuffled,
        'repeatMode': _repeatMode,
      };
      await prefs.setString(_stateKey, jsonEncode(state));
    } catch (e) {
      _log('Failed to save player state: $e');
    }
  }

  Future<void> savePlayerStatePublic() => _savePlayerState();

  // FEAT-2: restore shuffle & repeat mode
  Future<void> restorePlayerState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stateJson = prefs.getString(_stateKey);
      if (stateJson == null) return;

      final state = jsonDecode(stateJson) as Map<String, dynamic>;
      final queueData = state['queue'] as List<dynamic>?;
      final savedIndex = state['currentIndex'] as int? ?? -1;
      final positionMs = state['positionMs'] as int? ?? 0;

      if (queueData == null || queueData.isEmpty || savedIndex < 0) return;

      _queue = queueData
          .map((t) => Track.fromJson(t as Map<String, dynamic>))
          .toList();
      _currentIndex = savedIndex.clamp(0, _queue.length - 1);

      // Restore shuffle & repeat mode
      _isShuffled = state['isShuffled'] as bool? ?? false;
      _repeatMode = state['repeatMode'] as int? ?? 0;

      final track = _queue[_currentIndex];
      if (track.name.isEmpty) return;

      _log(
          'Restored state: ${track.name} at ${Duration(milliseconds: positionMs)}');

      _currentTrack = track;
      _currentVideoTitle = track.name;
      _savedPositionMs = positionMs;
      notifyListeners();

      _log('Player state restored (paused)');
    } catch (e) {
      _log('Failed to restore player state: $e');
    }
  }
}

/// Global audio player instance
AudioPlayerService getAudioPlayerService() {
  return AudioPlayerService();
}
