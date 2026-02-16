import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:media_kit/media_kit.dart';
import 'audio_player_service.dart';

class MobileAudioHandler extends BaseAudioHandler {
  AudioSession? _session;
  final AudioPlayerService audioPlayer;

  // Keep track of the last item to repost it if session inits late
  MediaItem? _lastMediaItem;

  MobileAudioHandler(this.audioPlayer) {
    _init();
  }

  Future<void> _init() async {
    // 1. Configure AudioSession
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
    _session = session;
    print('🔧 [AudioHandler] AudioSession configured');

    // 2. Handle AudioSession events
    session.interruptionEventStream.listen((event) async {
      if (event.begin) {
        switch (event.type) {
          case AudioInterruptionType.duck:
            await audioPlayer.player.setVolume(50);
            break;
          case AudioInterruptionType.pause:
          case AudioInterruptionType.unknown:
            await audioPlayer.pause();
            break;
        }
      } else {
        switch (event.type) {
          case AudioInterruptionType.duck:
            await audioPlayer.player.setVolume(100);
            break;
          case AudioInterruptionType.pause:
            await audioPlayer.play();
            break;
          default:
            break;
        }
      }
    });

    session.becomingNoisyEventStream.listen((_) {
      audioPlayer.pause();
    });

    // 3. Listen to player streams
    audioPlayer.player.stream.playing.listen((playing) {
      print('🔧 [AudioHandler] Playing state changed: $playing');
      if (playing) {
        _session?.setActive(true);
      }
      playbackState.add(_transformEvent());
    });

    audioPlayer.player.stream.position.listen((pos) {
      playbackState.add(_transformEvent());
    });

    audioPlayer.player.stream.buffer.listen((pos) {
      playbackState.add(_transformEvent());
    });

    // 4. Force initial state update
    playbackState.add(_transformEvent());

    // 5. If an item was added before session was ready, activate now
    if (_lastMediaItem != null) {
      addItem(_lastMediaItem!);
    }

    print('✅ [AudioHandler] MobileAudioHandler fully initialized');
  }

  Future<void> addItem(MediaItem item) async {
    print('📱 [AudioHandler] addItem called: ${item.title}');
    _lastMediaItem = item;
    mediaItem.add(item);

    // Ensure session is active when metadata updates
    _session?.setActive(true);

    // Force state update to refresh notification content
    playbackState.add(_transformEvent());
    print('📱 Media notification updated: ${item.title}');
  }

  @override
  Future<void> play() async {
    // STRICTLY play, do not toggle
    print('🎮 [AudioHandler] play() called');
    await audioPlayer.play();
  }

  @override
  Future<void> pause() async {
    print('🎮 [AudioHandler] pause() called');
    await audioPlayer.pause();
  }

  @override
  Future<void> seek(Duration position) => audioPlayer.seek(position);

  @override
  Future<void> stop() async {
    print('🎮 [AudioHandler] stop() called');
    await audioPlayer.stop();
    await super.stop();
  }

  @override
  Future<void> skipToNext() => audioPlayer.playNext();

  @override
  Future<void> skipToPrevious() => audioPlayer.playPrevious();

  @override
  Future<void> onTaskRemoved() async {
    await audioPlayer.stop();
    if (defaultTargetPlatform == TargetPlatform.android) {
      // Stop the service properly
      await stop();
    }
  }

  PlaybackState _transformEvent() {
    final isPlaying = audioPlayer.player.state.playing;

    return PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        isPlaying ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
        MediaControl.stop,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
      },
      androidCompactActionIndices: const [0, 1, 2],
      playing: isPlaying,
      updatePosition: audioPlayer.player.state.position,
      bufferedPosition: audioPlayer.player.state.buffer,
      speed: audioPlayer.player.state.rate,
      queueIndex: audioPlayer.currentIndex,
      processingState: audioPlayer.isLoading
          ? AudioProcessingState.loading
          : AudioProcessingState.ready,
    );
  }
}
