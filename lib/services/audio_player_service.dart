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
import 'stream_cache_service.dart';
import 'streaming_server.dart';
import 'settings_service.dart';
import 'download_service.dart';
import 'audio_cache_service.dart';
import 'audio_handler.dart';
import 'source_preference_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:home_widget/home_widget.dart';
import 'home_widget_service.dart';

// Background Callback for Home Widget
@pragma('vm:entry-point')
Future<void> _homeWidgetBackgroundCallback(Uri? uri) async {
  if (uri == null) return;
  print('📱 Widget Callback: $uri');

  final audioPlayer = AudioPlayerService();
  if (uri.host == 'playpause') {
    if (audioPlayer.player.state.playing) {
      await audioPlayer.player.pause();
    } else {
      await audioPlayer.player.play();
    }
  } else if (uri.host == 'next') {
    await audioPlayer.playNext();
  } else if (uri.host == 'prev') {
    await audioPlayer.playPrevious();
  }
}

/// Audio source types
enum AudioSourceType { ytmusic, youtube, jiosaavn }

/// Audio Player Service with queue, shuffle, repeat, and preload support
/// Extends ChangeNotifier for reactive UI updates
class AudioPlayerService extends ChangeNotifier {
  // Singleton pattern with factory constructor
  static AudioPlayerService? _instance;

  factory AudioPlayerService() {
    if (_instance == null) {
      _instance = AudioPlayerService._internal();
      print('🆕 Created AudioPlayerService singleton: ${_instance.hashCode}');
    } else {
      print('♻️ Returning AudioPlayerService singleton: ${_instance.hashCode}');
    }
    return _instance!;
  }

  late final Player _player;
  final YouTubeService _youtubeService = YouTubeService();
  final JioSaavnService _jiosaavnService = JioSaavnService();
  final YTMusicService _ytMusicService = YTMusicService();
  final StreamCacheService _cacheService = StreamCacheService();
  final DownloadService _downloadService = DownloadService();
  final StreamingServer _server = StreamingServer.instance;

  // Expose cache service for downloads
  StreamCacheService get cacheService => _cacheService;

  // Current track info
  Track? _currentTrack;
  Track? get currentTrack => _currentTrack;

  String? _currentVideoTitle;
  String? get currentVideoTitle => _currentVideoTitle;

  String? _currentVideoId;
  String? get currentVideoId => _currentVideoId;

  AudioSourceType? _currentSource;
  AudioSourceType? get currentSource => _currentSource;

  // Queue system
  List<Track> _queue = [];
  List<Track> get queue => List.unmodifiable(_queue);

  int _currentIndex = -1;
  int get currentIndex => _currentIndex;

  bool _isShuffled = false;
  bool get isShuffled => _isShuffled;

  int _repeatMode = 0; // 0: off, 1: all, 2: one
  int get repeatMode => _repeatMode;

  // Preloaded next track URL
  String?
      _preloadedNextUrl; // Deprecated, kept for safety but unused in new logic
  String? _preloadedTrackId;
  String? _preloadedVideoId;
  String? _preloadedJioSaavnUrl;
  bool _isPreloading = false;

  // Loading state for UI
  bool _isLoading = false;
  bool get isLoading => _isLoading;

  Player get player => _player;
  bool _isRetrying = false;
  int _retryCount = 0;

  // State persistence
  DateTime _lastStateSave = DateTime.now();
  static const _stateKey = 'player_state';
  int? _savedPositionMs;

  // Audio handler for media notifications (initialized internally)
  MobileAudioHandler? _audioHandler;

  // Completer to track initialization status
  final Completer<void> _initCompleter = Completer<void>();
  Future<void> get initializationDone => _initCompleter.future;

  /// Update media notification with current track info
  void _updateNotification() {
    print('🔔 _updateNotification called');
    final track = _currentTrack;
    if (track == null) {
      print('⚠️ _updateNotification: track is null');
      return;
    }
    if (_audioHandler == null) {
      print('⚠️ _updateNotification: _audioHandler is null');
      return;
    }

    print('🔔 Sending MediaItem for: ${track.name}');
    _audioHandler!.addItem(MediaItem(
      id: track.id,
      title: track.name,
      artist: track.artistName,
      album: track.albumName ?? '',
      duration: Duration(milliseconds: track.durationMs ?? 0),
      artUri: track.albumArtUrl != null ? Uri.parse(track.albumArtUrl!) : null,
      playable: true,
    ));
    print('📱 Updated media notification: ${track.name}');
  }

  AudioPlayerService._internal() {
    _player = Player(
      configuration: const PlayerConfiguration(
        title: 'Ragam',
        bufferSize: 32 * 1024 * 1024,
      ),
    );

    _initialize();
    _setupListeners();
  }

  Future<void> _initialize() async {
    await _server.start();

    // Initialize AudioService handler INSIDE the player service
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
      print('✅ AudioService handler initialized internally');
    } catch (e) {
      print('⚠️ AudioService init failed: $e');
    }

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

    print('✅ Audio player ready with queue support');

    // Mark initialization as complete
    if (!_initCompleter.isCompleted) {
      _initCompleter.complete();
      print('✅ Initialization complete - ready for playback');
    }

    // Initialize Home Widget
    HomeWidget.setAppGroupId('group.com.example.ragam');
    HomeWidget.registerInteractivityCallback(_homeWidgetBackgroundCallback);

    // Restore previous player state
    await restorePlayerState();
  }

  void _setupListeners() {
    _player.stream.playing.listen((playing) {
      print('🎵 Playing: $playing');
      notifyListeners();
      HomeWidgetService.updateWidget(track: _currentTrack, isPlaying: playing);
    });

    _player.stream.duration.listen((duration) {
      if (duration.inSeconds > 0) {
        print(
            '⏱️ Duration: ${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}');
        notifyListeners();
      }
    });

    // Listen for position to preload next track & save state
    _player.stream.position.listen((position) async {
      final duration = _player.state.duration;

      // Update Widget Position (Throttled could be better, but we do every second here)
      if (duration.inSeconds > 0 && position.inSeconds % 1 == 0) {
        HomeWidgetService.updateWidget(
            track: _currentTrack,
            isPlaying: _player.state.playing,
            position: position,
            duration: duration);
      }

      if (duration.inSeconds > 10) {
        final remaining = duration - position;
        if (remaining.inSeconds <= 5 && remaining.inSeconds > 0) {
          await _preloadNextTrack();
        }
      }
      // Save state every 5 seconds
      final now = DateTime.now();
      if (now.difference(_lastStateSave).inSeconds >= 5) {
        _lastStateSave = now;
        _savePlayerState();
      }
    });

    // Auto-play next track when current ends
    _player.stream.completed.listen((completed) async {
      if (completed) {
        print('🔄 Track completed, playing next...');
        await playNext();
      }
    });

    _player.stream.buffering.listen((buffering) {
      if (buffering) print('⏳ Buffering...');
    });

    _player.stream.error.listen((error) {
      print('❌ Player Error: $error');
      _handlePlaybackError();
    });
  }

  /// Set queue from a list of tracks
  void setQueue(List<Track> tracks,
      {int startIndex = 0, bool shuffle = false}) {
    _queue = List.from(tracks);
    _currentIndex = startIndex;
    _isShuffled = shuffle;

    if (shuffle && _queue.isNotEmpty) {
      // Shuffle ALL tracks and start from a random position
      _queue.shuffle(Random());
      _currentIndex = 0; // Start from first (which is now random)
    }

    print('📋 Queue set: ${_queue.length} tracks, shuffle: $shuffle');
    notifyListeners();
  }

  /// Add track to queue
  void addToQueue(Track track) {
    _queue.add(track);
    notifyListeners();
  }

  /// Clear queue
  void clearQueue() {
    _queue.clear();
    _currentIndex = -1;
    notifyListeners();
  }

  /// Toggle shuffle - reshuffles remaining tracks
  void toggleShuffle() {
    _isShuffled = !_isShuffled;

    if (_isShuffled && _queue.isNotEmpty && _currentIndex >= 0) {
      // Get remaining tracks (after current)
      final current = _currentTrack;
      final remaining = _queue.sublist(_currentIndex + 1);
      remaining.shuffle(Random());

      // Rebuild queue: played + current + shuffled remaining
      final played = _queue.sublist(0, _currentIndex);
      _queue = [...played, if (current != null) current, ...remaining];
      if (current != null) _currentIndex = played.length;
    }

    print('🔀 Shuffle: $_isShuffled');
    notifyListeners();
  }

  /// Cycle repeat mode
  void cycleRepeat() {
    _repeatMode = (_repeatMode + 1) % 3;
    print('🔁 Repeat mode: $_repeatMode');
    notifyListeners();
  }

  /// Preload next track
  Future<void> _preloadNextTrack() async {
    if (_isPreloading || _queue.isEmpty) return;

    final nextIndex = _getNextIndex();
    if (nextIndex < 0 || nextIndex >= _queue.length) return;

    _isPreloading = true;
    try {
      final nextTrack = _queue[nextIndex];
      // Don't preload if already loaded
      if (_preloadedTrackId == nextTrack.id) return;

      print('🔄 Preloading: ${nextTrack.name}');

      // Clear previous preload
      _preloadedTrackId = null;
      _preloadedVideoId = null;
      _preloadedJioSaavnUrl = null;

      // Check user preference for this track (same logic as playTrack)
      await sourcePreferenceService.init();
      final savedPreference =
          await sourcePreferenceService.getPreference(nextTrack.id);

      PreferredAudioSource source = PreferredAudioSource.ytmusic;

      if (savedPreference != null) {
        if (savedPreference.source == 'jiosaavn') {
          source = PreferredAudioSource.jiosaavn;
        } else {
          source = PreferredAudioSource.ytmusic; // or youtube
        }
      } else {
        source = await settingsService.getAudioSource();
      }

      if (source == PreferredAudioSource.jiosaavn) {
        // Preload JioSaavn
        final url = await _jiosaavnService.getAudioUrl(
          nextTrack.name,
          nextTrack.artistName,
        );
        if (url != null && url.isNotEmpty) {
          _preloadedTrackId = nextTrack.id;
          _preloadedJioSaavnUrl = url;
          print('✅ Preloaded JioSaavn: ${nextTrack.name}');
        }
      } else {
        // Preload YouTube/YTMusic
        // 1. Get Video ID
        String? videoId;
        if (savedPreference != null && savedPreference.id.isNotEmpty) {
          videoId = savedPreference.id;
        } else {
          videoId = await _ytMusicService.searchTrack(
            nextTrack.name,
            nextTrack.artistName,
            durationMs: nextTrack.durationMs,
          );
          if (videoId == null) {
            videoId = await _youtubeService.searchTrack(
              nextTrack.name,
              nextTrack.artistName,
              durationMs: nextTrack.durationMs,
            );
          }
        }

        // 2. Fetch Stream Info if we have ID
        if (videoId != null) {
          // Check if already in server
          if (!_server.hasSource(videoId)) {
            final streamInfo =
                await _youtubeService.getAudioStreamInfo(videoId);
            if (streamInfo != null) {
              _server.setSource(videoId, streamInfo);
            }
          }
          _preloadedTrackId = nextTrack.id;
          _preloadedVideoId = videoId;
          print('✅ Preloaded YouTube: ${nextTrack.name}');
        }
      }
    } catch (e) {
      print('⚠️ Preload failed: $e');
    } finally {
      _isPreloading = false;
    }
  }

  int _getNextIndex() {
    if (_queue.isEmpty) return -1;
    if (_repeatMode == 2) return _currentIndex; // Repeat one

    int next = _currentIndex + 1;
    if (next >= _queue.length) {
      if (_repeatMode == 1) return 0; // Repeat all
      return -1; // End of queue
    }
    return next;
  }

  /// Play next track in queue
  Future<void> playNext() async {
    if (_queue.isEmpty) return;

    // Try up to 5 times to find a valid (non-empty name) track
    int attempts = 0;
    while (attempts < 5) {
      final nextIndex = _getNextIndex();
      if (nextIndex < 0) {
        // Queue exhausted — try endless playback
        final queued = await _tryEndlessPlayback();
        if (queued) {
          // New tracks were added, get the next index again
          final newNext = _getNextIndex();
          if (newNext >= 0) {
            _currentIndex = newNext;
            final nextTrack = _queue[_currentIndex];
            print('♾️ Endless: playing ${nextTrack.name}');
            await playTrack(nextTrack);
            return;
          }
        }
        print('📋 End of queue');
        return;
      }

      _currentIndex = nextIndex;
      final nextTrack = _queue[_currentIndex];

      // Skip tracks with empty names (unavailable)
      if (nextTrack.name.isEmpty) {
        print('⏩ Skipping unavailable track at index $_currentIndex');
        attempts++;
        continue;
      }

      print('⏭️ Playing next: ${nextTrack.name}');
      await playTrack(nextTrack);
      return;
    }
    print('⚠️ Could not find a playable track after $attempts attempts');
  }

  /// Try to auto-queue related songs from YT Music (endless playback).
  /// Returns true if new tracks were added to the queue.
  Future<bool> _tryEndlessPlayback() async {
    try {
      final endlessEnabled = await settingsService.getEndlessPlayback();
      if (!endlessEnabled) return false;

      // Need a current track with a videoId
      final videoId = _currentVideoId ?? _currentTrack?.id;
      if (videoId == null || videoId.length != 11) return false;

      print('♾️ Endless playback: fetching watch playlist for $videoId');
      final watchPlaylist = await _ytMusicService.getWatchPlaylist(videoId);
      final tracks =
          watchPlaylist['tracks'] as List<Map<String, dynamic>>? ?? [];

      if (tracks.isEmpty) {
        print('♾️ No tracks in watch playlist');
        return false;
      }

      print('♾️ Watch playlist returned ${tracks.length} tracks');

      // Collect existing queue IDs + current videoId to avoid duplicates
      final existingIds = _queue.map((t) => t.id).toSet();
      existingIds.add(videoId); // Don't re-add the currently playing song

      final newTracks = <Track>[];
      for (final song in tracks) {
        final id = song['videoId'] as String?;
        if (id == null || existingIds.contains(id)) continue;

        newTracks.add(Track(
          id: id,
          name: song['title'] as String? ?? '',
          artistName: song['artist'] as String? ?? '',
          albumArtUrl: song['thumbnail'] as String?,
          durationMs: song['duration_ms'] as int? ?? 0,
        ));
      }

      if (newTracks.isEmpty) {
        print('♾️ All watch playlist tracks already in queue');
        return false;
      }

      // Add up to 15 related tracks
      final toAdd = newTracks.take(15).toList();
      _queue.addAll(toAdd);
      print('♾️ Added ${toAdd.length} tracks to queue from watch playlist');
      notifyListeners();
      return true;
    } catch (e) {
      print('♾️ Endless playback error: $e');
      return false;
    }
  }

  /// Proactively fetch and queue related songs when a track starts playing.
  /// Runs in the background (fire-and-forget) so it doesn't block playback.
  void _eagerEndlessPlayback() {
    // Only fetch if there are no upcoming tracks after the current one
    final hasUpcoming = _currentIndex >= 0 && _currentIndex < _queue.length - 1;
    if (hasUpcoming) return;

    // Fire-and-forget — don't await
    Future(() async {
      try {
        final added = await _tryEndlessPlayback();
        if (added) {
          print('♾️ Eager: related songs added to queue');
        }
      } catch (e) {
        print('♾️ Eager endless error: $e');
      }
    });
  }

  /// Play previous track in queue
  Future<void> playPrevious() async {
    if (_queue.isEmpty) return;

    // If more than 3 seconds in, restart current track
    if (_player.state.position.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }

    if (_currentIndex > 0) {
      _currentIndex--;
      await playTrack(_queue[_currentIndex]);
    }
  }

  /// Play a specific track from queue by index
  Future<void> playFromQueue(int index) async {
    if (index < 0 || index >= _queue.length) return;

    final track = _queue[index];
    // Skip unavailable tracks
    if (track.name.isEmpty) {
      print('⏩ Track at index $index is unavailable, skipping to next');
      _currentIndex = index;
      await playNext();
      return;
    }

    _currentIndex = index;
    print('🎵 Playing from queue index $index: ${track.name}');
    await playTrack(track);
  }

  /// Remove a track from queue by index
  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length) return;

    final removed = _queue.removeAt(index);
    print('🗑️ Removed from queue: ${removed.name}');

    // Adjust current index if needed
    if (index < _currentIndex) {
      _currentIndex--;
    } else if (index == _currentIndex && _currentIndex >= _queue.length) {
      _currentIndex = _queue.length - 1;
    }

    notifyListeners();
  }

  Future<void> _handlePlaybackError() async {
    if (_isRetrying || _currentTrack == null) return;
    _isRetrying = true;

    try {
      if (_currentSource == AudioSourceType.youtube) {
        print('🔄 Trying JioSaavn fallback...');
        final track = _currentTrack!;
        final jiosaavnUrl = await _jiosaavnService.getAudioUrl(
          track.name,
          track.artistName,
        );

        if (jiosaavnUrl != null && jiosaavnUrl.isNotEmpty) {
          print('🎵 Playing from JioSaavn');
          _currentSource = AudioSourceType.jiosaavn;
          await _player.open(Media(jiosaavnUrl), play: true);
          print('✅ JioSaavn playback started');
          notifyListeners();
          return;
        }
      }
      print('❌ All sources failed');
    } catch (e) {
      print('❌ Fallback error: $e');
    } finally {
      _isRetrying = false;
    }
  }

  /// Play a track - respects user's preferred source
  Future<void> playTrack(Track track) async {
    // Wait for AudioHandler to be ready before doing anything
    await initializationDone;

    try {
      _currentTrack = track;
      _currentVideoTitle = track.name;
      _isRetrying = false;
      _isLoading = true; // Start loading
      print('🎵 Playing: ${track.name} by ${track.artistName}');

      // Notify UI immediately about track change and loading state
      notifyListeners();

      // Update media notification immediately
      _updateNotification();

      // Update Home Widget
      HomeWidgetService.updateWidget(
          track: track,
          isPlaying: true,
          duration: Duration(milliseconds: track.durationMs ?? 0),
          position: Duration.zero);

      await _player.stop();

      // Initialize download service & check for offline file (permanent)
      await _downloadService.init();
      if (_downloadService.isDownloaded(track.id)) {
        final path = _downloadService.getDownloadedPath(track.id);
        if (path != null) {
          print('📂 Found downloaded file for: ${track.name}');
          await playLocalFile(path, track);
          return;
        }
      }

      // Check audio cache (temporary cached files)
      await audioCacheService.init();
      final cachedPath = await audioCacheService.getCachedPath(track.id);
      if (cachedPath != null) {
        print('💾 Found cached file for: ${track.name}');
        await playLocalFile(cachedPath, track);
        return;
      }

      // CHECK PRELOAD
      if (_preloadedTrackId == track.id) {
        if (_preloadedJioSaavnUrl != null) {
          print('🚀 Using preloaded JioSaavn URL');
          await _playFromJioSaavn(_preloadedJioSaavnUrl!, track: track);
          _isLoading = false;
          notifyListeners();
          return;
        } else if (_preloadedVideoId != null) {
          print('🚀 Using preloaded YouTube ID');
          await playYouTubeVideo(_preloadedVideoId!, track.name, track: track);
          _isLoading = false;
          notifyListeners();
          return;
        }
      }

      // Check for track-specific preference (user selected a specific source)
      await sourcePreferenceService.init();
      final savedPreference =
          await sourcePreferenceService.getPreference(track.id);

      // If track ID is already a YouTube videoId (from YT Music), play directly
      // This avoids broken searches like "SongName Unknown" when artist is missing
      if (track.id.length == 11 && savedPreference == null) {
        print(
            '🎯 Track ID looks like a videoId, playing directly: ${track.id}');
        sourcePreferenceService.setPreference(
          track.id,
          PreferredTrack(source: 'ytmusic', id: track.id, title: track.name),
        );
        await playYouTubeVideo(track.id, track.name, track: track);
        _isLoading = false;
        notifyListeners();
        return;
      }

      if (savedPreference != null) {
        print(
            '⭐ Found saved preference: ${savedPreference.source} - ${savedPreference.title}');

        if (savedPreference.source == 'ytmusic' ||
            savedPreference.source == 'youtube') {
          // Play from YouTube using saved video ID
          await playYouTubeVideo(savedPreference.id, savedPreference.title);
          _isLoading = false;
          notifyListeners();
          return;
        } else if (savedPreference.source == 'jiosaavn') {
          // Use saved URL directly if available, otherwise search
          String? jiosaavnUrl = savedPreference.url;
          if (jiosaavnUrl == null || jiosaavnUrl.isEmpty) {
            print('🔍 Fetching JioSaavn URL for preferred track...');
            jiosaavnUrl = await _jiosaavnService.getAudioUrl(
              savedPreference.title,
              track.artistName,
            );
          } else {
            print('⚡ Using saved JioSaavn URL');
          }
          if (jiosaavnUrl != null && jiosaavnUrl.isNotEmpty) {
            await _playFromJioSaavn(jiosaavnUrl, track: track);
            _isLoading = false;
            notifyListeners();
            return;
          }
          print('⚠️ Preferred JioSaavn track not found, falling back...');
        }
      }

      final preferredSource = await settingsService.getAudioSource();

      // YT Music is default
      if (preferredSource == PreferredAudioSource.ytmusic) {
        print('🔍 Searching YT Music (preferred)...');
        final videoId = await _ytMusicService.searchTrack(
          track.name,
          track.artistName,
          durationMs: track.durationMs,
        );

        if (videoId != null) {
          // Auto-save lookup result for fast retrieval next time
          if (savedPreference == null) {
            sourcePreferenceService.setPreference(
              track.id,
              PreferredTrack(source: 'ytmusic', id: videoId, title: track.name),
            );
          }
          await playYouTubeVideo(videoId, track.name, track: track);
          _isLoading = false;
          notifyListeners();
          return;
        }
        print('⚠️ YT Music not found, trying YouTube...');
      }

      if (preferredSource == PreferredAudioSource.jiosaavn) {
        print('🔍 Searching JioSaavn (preferred)...');
        final jiosaavnUrl = await _jiosaavnService.getAudioUrl(
          track.name,
          track.artistName,
        );

        if (jiosaavnUrl != null && jiosaavnUrl.isNotEmpty) {
          // Auto-save lookup result for fast retrieval next time
          if (savedPreference == null) {
            sourcePreferenceService.setPreference(
              track.id,
              PreferredTrack(
                  source: 'jiosaavn',
                  id: track.id,
                  title: track.name,
                  url: jiosaavnUrl),
            );
          }
          await _playFromJioSaavn(jiosaavnUrl, track: track);
          _isLoading = false;
          notifyListeners();
          return;
        }
        print('⚠️ JioSaavn not found, trying YouTube...');
      }

      // Try regular YouTube
      print('🔍 Searching YouTube...');
      final videoId = await _youtubeService.searchTrack(
        track.name,
        track.artistName,
        durationMs: track.durationMs,
      );

      if (videoId != null) {
        // Auto-save lookup result for fast retrieval next time
        if (savedPreference == null) {
          sourcePreferenceService.setPreference(
            track.id,
            PreferredTrack(source: 'youtube', id: videoId, title: track.name),
          );
        }
        await playYouTubeVideo(videoId, track.name, track: track);
        _isLoading = false;
        notifyListeners();
        return;
      }

      // Fallback to JioSaavn
      if (preferredSource != PreferredAudioSource.jiosaavn) {
        print('⚠️ YouTube not found, trying JioSaavn...');
        final jiosaavnUrl = await _jiosaavnService.getAudioUrl(
          track.name,
          track.artistName,
        );

        if (jiosaavnUrl != null && jiosaavnUrl.isNotEmpty) {
          // Auto-save lookup result for fast retrieval next time
          if (savedPreference == null) {
            sourcePreferenceService.setPreference(
              track.id,
              PreferredTrack(
                  source: 'jiosaavn',
                  id: track.id,
                  title: track.name,
                  url: jiosaavnUrl),
            );
          }
          await _playFromJioSaavn(jiosaavnUrl, track: track);
          _isLoading = false;
          notifyListeners();
          return;
        }
      }

      _isLoading = false;
      notifyListeners();
      throw Exception('Track not found on any source');
    } catch (e) {
      _isLoading = false;
      notifyListeners();
      print('❌ Playback error: $e');

      // Retry up to 2 times
      _retryCount++;
      if (_retryCount <= 2) {
        print('🔄 Retry attempt $_retryCount/2 for: ${track.name}');
        await Future.delayed(const Duration(milliseconds: 1500));
        _isRetrying = false;
        await playTrack(track);
        return;
      }

      // All retries exhausted — skip to next track
      print('⏩ All retries failed, skipping to next track');
      _retryCount = 0;
      if (_queue.isNotEmpty) {
        await playNext();
      }
    }
  }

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
      print('🎵 Loading: $title');
      notifyListeners();

      final cached = _cacheService.get(videoId);
      if (cached != null) {
        print('📦 Using cached YouTube URL');
        await _player.open(
          Media(cached.highQualityUrl,
              extras: track != null ? _trackToMap(track) : null),
          play: true,
        );
        print('✅ Playback started (cached)');
        notifyListeners();
        _eagerEndlessPlayback();
        return;
      }

      print('🔍 Fetching stream info...');

      String url;

      // Check if server already has it (preloaded)
      if (_server.hasSource(videoId)) {
        print('🚀 Using pre-fetched stream info form server');
        final info = _server.getSource(videoId)!;
        url = info.url.toString();
        print(
            '🔊 Bitrate: ${info.bitrate.kiloBitsPerSecond.toStringAsFixed(0)} kbps');
      } else {
        final streamInfo = await _youtubeService.getAudioStreamInfo(videoId);

        if (streamInfo == null) {
          throw Exception('No audio stream available');
        }

        print(
            '🔊 Bitrate: ${streamInfo.bitrate.kiloBitsPerSecond.toStringAsFixed(0)} kbps');

        url = streamInfo.url.toString();
        final expireMatch = RegExp(r'expire=(\d+)').firstMatch(url);
        if (expireMatch != null) {
          _cacheService.put(
              videoId, url, url, int.parse(expireMatch.group(1)!));
        }

        _server.setSource(videoId, streamInfo);
      }
      final serverUrl = _server.getStreamUrl(videoId);
      print('🌐 Playing from: $serverUrl');

      await _player.open(Media(serverUrl), play: true);
      print('✅ Playback started (YouTube)');
      notifyListeners();

      // Proactively populate queue with related songs if no upcoming tracks
      _eagerEndlessPlayback();

      // Auto-cache in background (respects cache-enabled setting & size limit)
      if (_currentTrack != null) {
        final trackToCache = _currentTrack!;
        final urlToCache = url;
        Future.delayed(const Duration(seconds: 10), () {
          audioCacheService.cacheAudio(trackToCache.id, urlToCache,
              track: trackToCache);
        });
      }
    } catch (e) {
      print('❌ YouTube playback error: $e');
      rethrow;
    }
  }

  Future<void> _playFromJioSaavn(String url, {Track? track}) async {
    try {
      _currentVideoTitle = track?.name ?? 'Unknown Track';
      _currentSource = AudioSourceType.jiosaavn;
      print('🎵 Loading JioSaavn stream...');
      notifyListeners();

      await _player.open(
        Media(url, extras: track != null ? _trackToMap(track) : null),
        play: true,
      );
      print('✅ JioSaavn playback started');
      notifyListeners();

      // Auto-cache in background (respects cache-enabled setting & size limit)
      if (_currentTrack != null) {
        final trackToCache = _currentTrack!;
        final urlToCache = url;
        Future.delayed(const Duration(seconds: 10), () {
          audioCacheService.cacheAudio(trackToCache.id, urlToCache,
              track: trackToCache);
        });
      }
    } catch (e) {
      print('❌ JioSaavn playback error: $e');
      rethrow;
    }
  }

  Future<List<JioSaavnTrack>> getAlternatives(
      String trackName, String artistName) async {
    return _jiosaavnService.searchAlternatives('$trackName $artistName');
  }

  Future<void> playJioSaavnTrack(JioSaavnTrack track) async {
    try {
      _currentVideoTitle = track.name;
      _currentSource = AudioSourceType.jiosaavn;
      print('🎵 Playing JioSaavn: ${track.name}');
      notifyListeners();

      await _player.stop();
      await _player.open(Media(track.url, extras: _trackToMap(_currentTrack!)),
          play: true);
      print('✅ JioSaavn playback started');
      notifyListeners();

      // Auto-cache in background (respects cache-enabled setting & size limit)
      if (_currentTrack != null) {
        final trackToCache = _currentTrack!;
        final urlToCache = track.url;
        Future.delayed(const Duration(seconds: 10), () {
          audioCacheService.cacheAudio(trackToCache.id, urlToCache,
              track: trackToCache);
        });
      }
    } catch (e) {
      print('❌ JioSaavn playback error: $e');
      rethrow;
    }
  }

  Future<void> play() async {
    // Restore state if needed (e.g. after hot restart or memory clear)
    if (_currentTrack == null) {
      print('⚠️ _currentTrack is null. Attempting restoration...');
      final playlist = _player.state.playlist;
      print(
          '📊 Playlist length: ${playlist.medias.length}, Index: ${playlist.index}');

      if (playlist.medias.isNotEmpty) {
        final index = playlist.index;
        if (index >= 0 && index < playlist.medias.length) {
          final media = playlist.medias[index];
          print('📦 Media extras: ${media.extras}');

          if (media.extras != null && media.extras!.isNotEmpty) {
            try {
              _currentTrack = _mapToTrack(media.extras!);
              print('♻️ Restored track state: ${_currentTrack!.name}');
            } catch (e) {
              print('⚠️ Failed to restore track state: $e');
            }
          } else {
            print('⚠️ Media has no extras (Old session?)');
          }
        }
      } else {
        print('⚠️ Playlist is empty - cannot restore');
      }
    }

    // If track was restored from saved state but not loaded into player yet
    if (_currentTrack != null && _player.state.playlist.medias.isEmpty) {
      print('▶️ Loading restored track: ${_currentTrack!.name}');
      final savedPos = _savedPositionMs;
      _savedPositionMs = null;
      await playTrack(_currentTrack!);
      // Seek to saved position after loading
      if (savedPos != null && savedPos > 0) {
        await Future.delayed(const Duration(milliseconds: 500));
        seek(Duration(milliseconds: savedPos));
      }
      return;
    }

    await _player.play();
    // Ensure notification is active/updated when resuming
    _updateNotification();
    notifyListeners();
  }

  Future<void> pause() async {
    await _player.pause();
    notifyListeners();
  }

  Future<void> stop() async {
    await _player.stop();
    _currentTrack = null;
    _currentVideoTitle = null;
    _currentVideoId = null;
    _currentSource = null;
    notifyListeners();
  }

  Future<void> seek(Duration position) async => await _player.seek(position);

  /// Play a local file (for offline playback)
  Future<void> playLocalFile(String filePath, Track track) async {
    try {
      _currentTrack = track;
      _currentVideoTitle = track.name;
      _isLoading = true;
      print('🎵 Playing offline: ${track.name}');
      notifyListeners();

      // Update media notification
      _updateNotification();

      await _player.stop();
      await _player.open(Media(filePath, extras: _trackToMap(track)),
          play: true);

      _isLoading = false;
      _currentSource = null; // Local file
      print('✅ Offline playback started');
      notifyListeners();
    } catch (e) {
      _isLoading = false;
      notifyListeners();
      print('❌ Offline playback error: $e');
      rethrow;
    }
  }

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

  @override
  void dispose() {
    _savePlayerState();
    _player.dispose();
    _youtubeService.dispose();
    _cacheService.clear();
    _server.stop();
    super.dispose();
  }

  // ─── State Persistence ───────────────────────────

  /// Save current player state to SharedPreferences
  Future<void> _savePlayerState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final state = {
        'queue': _queue.map((t) => t.toJson()).toList(),
        'currentIndex': _currentIndex,
        'positionMs': _player.state.position.inMilliseconds,
        'wasPlaying': _player.state.playing,
      };
      await prefs.setString(_stateKey, jsonEncode(state));
    } catch (e) {
      print('⚠️ Failed to save player state: $e');
    }
  }

  /// Public wrapper for lifecycle save
  Future<void> savePlayerStatePublic() => _savePlayerState();

  /// Restore player state from SharedPreferences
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

      // Restore queue
      _queue = queueData
          .map((t) => Track.fromJson(t as Map<String, dynamic>))
          .toList();
      _currentIndex = savedIndex.clamp(0, _queue.length - 1);

      final track = _queue[_currentIndex];
      if (track.name.isEmpty) return;

      print(
          '🔄 Restored state: ${track.name} at ${Duration(milliseconds: positionMs)}');

      // Only restore metadata — do NOT auto-play
      _currentTrack = track;
      _currentVideoTitle = track.name;
      _savedPositionMs = positionMs;
      notifyListeners();

      print('✅ Player state restored (paused)');
    } catch (e) {
      print('⚠️ Failed to restore player state: $e');
    }
  }
}

/// Global audio player instance
AudioPlayerService getAudioPlayerService() {
  return AudioPlayerService();
}
