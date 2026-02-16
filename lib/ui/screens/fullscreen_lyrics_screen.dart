import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import '../../providers.dart';
import '../../services/lyrics_service.dart';
import '../theme/glass_theme.dart';
import '../widgets/lyrics_menu.dart';

/// Optimized fullscreen lyrics screen - BloomeeTunes style
class FullscreenLyricsScreen extends ConsumerStatefulWidget {
  const FullscreenLyricsScreen({super.key});

  @override
  ConsumerState<FullscreenLyricsScreen> createState() =>
      _FullscreenLyricsScreenState();
}

class _FullscreenLyricsScreenState extends ConsumerState<FullscreenLyricsScreen>
    with SingleTickerProviderStateMixin {
  // Lyrics state
  final LyricsService _lyricsService = LyricsService();
  LyricsResult? _lyrics;
  List<_LrcLine> _parsedLines = [];
  bool _isLoading = false;
  String? _lastTrackId;

  // Scroll controller for precise item scrolling
  final ItemScrollController _itemScrollController = ItemScrollController();
  final ItemPositionsListener _itemPositionsListener =
      ItemPositionsListener.create();

  // Position tracking with StreamSubscription
  StreamSubscription<Duration>? _positionSubscription;
  int _currentIndex = -1;
  int _lastScrolledIndex = -1;

  // User scroll detection
  bool _userScrolling = false;
  Timer? _userScrollTimer;

  // Controls fade animation
  late AnimationController _fadeController;
  bool _showControls = true;
  Timer? _hideControlsTimer;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: 1.0,
    );
    _startHideControlsTimer();

    // Set immersive mode
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    // Setup position listener after first frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _setupPositionListener();
    });
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _hideControlsTimer?.cancel();
    _positionSubscription?.cancel();
    _userScrollTimer?.cancel();
    // Restore system UI
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _setupPositionListener() {
    final audioPlayer = ref.read(audioPlayerProvider);
    _positionSubscription =
        audioPlayer.player.stream.position.listen((position) {
      if (!mounted || _parsedLines.isEmpty) return;

      final newIndex = _findCurrentLyricIndex(position);
      if (newIndex != _currentIndex) {
        setState(() => _currentIndex = newIndex);
        _scrollToCurrentLyric();
      }
    });
  }

  int _findCurrentLyricIndex(Duration position) {
    if (_parsedLines.isEmpty) return 0;

    for (int i = 0; i < _parsedLines.length; i++) {
      final currentStart = _parsedLines[i].time;
      final nextStart = i + 1 < _parsedLines.length
          ? _parsedLines[i + 1].time
          : const Duration(hours: 999);

      if (position >= currentStart && position < nextStart) {
        return i;
      }
    }
    return _parsedLines.length - 1;
  }

  void _scrollToCurrentLyric() {
    if (_userScrolling) return;
    if (!_itemScrollController.isAttached) return;
    if (_currentIndex < 0 || _currentIndex == _lastScrolledIndex) return;

    _lastScrolledIndex = _currentIndex;
    _itemScrollController.scrollTo(
      index: _currentIndex,
      alignment: 0.4,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOutCubic,
    );
  }

  void _onUserScroll() {
    _userScrolling = true;
    _userScrollTimer?.cancel();
    _userScrollTimer = Timer(const Duration(seconds: 3), () {
      _userScrolling = false;
      _scrollToCurrentLyric();
    });
    _onInteraction();
  }

  void _onLyricTap(int index) {
    if (index < 0 || index >= _parsedLines.length) return;
    final audioPlayer = ref.read(audioPlayerProvider);
    audioPlayer.seek(_parsedLines[index].time);
    _onInteraction();
  }

  void _startHideControlsTimer() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _showControls) {
        setState(() => _showControls = false);
        _fadeController.reverse();
      }
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) {
      _fadeController.forward();
      _startHideControlsTimer();
    } else {
      _fadeController.reverse();
      _hideControlsTimer?.cancel();
    }
  }

  void _onInteraction() {
    if (!_showControls) {
      setState(() => _showControls = true);
      _fadeController.forward();
    }
    _startHideControlsTimer();
  }

  Future<void> _loadLyrics(String trackName, String artistName) async {
    setState(() => _isLoading = true);

    final result = await _lyricsService.getLyrics(
      trackName: trackName,
      artistName: artistName,
    );

    if (mounted) {
      _applyLyrics(result);
    }
  }

  void _applyLyrics(LyricsResult result) {
    setState(() {
      _lyrics = result;
      _isLoading = false;
      _currentIndex = -1;
      _lastScrolledIndex = -1;

      if (result.isSynced && result.lyrics.isNotEmpty) {
        _parsedLines = _parseLrc(result.lyrics);
      } else if (result.hasLyrics) {
        _parsedLines = result.lyrics
            .split('\n')
            .where((l) => l.trim().isNotEmpty)
            .map((l) => _LrcLine(Duration.zero, l.trim()))
            .toList();
      } else {
        _parsedLines = [];
      }
    });
  }

  List<_LrcLine> _parseLrc(String lrcText) {
    final lines = <_LrcLine>[];
    final regex = RegExp(r'\[(\d{2}):(\d{2})\.(\d{2,3})\]\s*(.*)');

    for (final line in lrcText.split('\n')) {
      final match = regex.firstMatch(line.trim());
      if (match != null) {
        final minutes = int.parse(match.group(1)!);
        final seconds = int.parse(match.group(2)!);
        final msStr = match.group(3)!;
        final milliseconds = int.parse(msStr.padRight(3, '0'));
        final text = match.group(4)!.trim();

        if (text.isNotEmpty) {
          lines.add(_LrcLine(
            Duration(
                minutes: minutes, seconds: seconds, milliseconds: milliseconds),
            text,
          ));
        }
      }
    }

    lines.sort((a, b) => a.time.compareTo(b.time));
    return lines;
  }

  void _handleLyricsSelected(LyricsResult result) {
    final track = ref.read(audioPlayerProvider).currentTrack;
    if (track != null) {
      _lyricsService.saveLyrics(track.name, track.artistName, result.lyrics);
    }
    _applyLyrics(result);
  }

  void _handleReset() {
    final track = ref.read(audioPlayerProvider).currentTrack;
    if (track != null) {
      _lyricsService.clearSavedLyrics(track.name, track.artistName);
      _lastTrackId = null;
      _loadLyrics(track.name, track.artistName);
    }
  }

  void _handleSave() {
    final track = ref.read(audioPlayerProvider).currentTrack;
    if (track != null && _lyrics?.hasLyrics == true) {
      _lyricsService.saveLyrics(track.name, track.artistName, _lyrics!.lyrics);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lyrics saved!')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final audioPlayer = ref.watch(audioPlayerProvider);
    final track = audioPlayer.currentTrack;

    // Auto-load lyrics when track changes
    if (track != null && _lastTrackId != track.id) {
      _lastTrackId = track.id;
      _loadLyrics(track.name, track.artistName);
    }

    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: false,
      body: GestureDetector(
        onTap: _toggleControls,
        behavior: HitTestBehavior.opaque,
        child: Stack(
          children: [
            // Background with cached album art blur
            _buildBackground(track),

            // Gradient overlay
            _buildGradientOverlay(),

            // Main content
            SafeArea(
              child: Column(
                children: [
                  // Top bar with fade
                  FadeTransition(
                    opacity: _fadeController,
                    child: _buildTopBar(track),
                  ),

                  // Lyrics area
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: _buildLyricsContent(),
                    ),
                  ),

                  // Bottom controls with fade
                  FadeTransition(
                    opacity: _fadeController,
                    child: _buildBottomControls(audioPlayer),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBackground(track) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 800),
      child: Container(
        key: ValueKey(track?.albumArtUrl),
        decoration: BoxDecoration(
          image: track?.albumArtUrl != null
              ? DecorationImage(
                  image: NetworkImage(track!.albumArtUrl!),
                  fit: BoxFit.cover,
                )
              : null,
        ),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 50, sigmaY: 50),
          child: Container(color: Colors.black.withOpacity(0.6)),
        ),
      ),
    );
  }

  Widget _buildGradientOverlay() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withOpacity(0.7),
            Colors.transparent,
            Colors.transparent,
            Colors.black.withOpacity(0.8),
          ],
          stops: const [0.0, 0.15, 0.85, 1.0],
        ),
      ),
    );
  }

  Widget _buildTopBar(track) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Colors.white,
              size: 32,
            ),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  track?.name ?? 'Unknown',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 2),
                Text(
                  track?.artistName ?? '',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.7),
                    fontSize: 13,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          // Lyrics Menu with Search/Reset/Save
          LyricsMenu(
            trackName: track?.name ?? '',
            artistName: track?.artistName ?? '',
            trackId: track?.id ?? '',
            currentLyrics: _lyrics,
            onLyricsSelected: _handleLyricsSelected,
            onReset: _handleReset,
            onSave: _handleSave,
          ),
        ],
      ),
    );
  }

  Widget _buildLyricsContent() {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    if (_parsedLines.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lyrics_outlined, size: 48, color: Colors.white38),
            const SizedBox(height: 16),
            Text(
              'No Lyrics Found',
              style: TextStyle(color: Colors.white70, fontSize: 18),
            ),
          ],
        ),
      );
    }

    final isSynced =
        _parsedLines.isNotEmpty && _parsedLines[0].time.inMilliseconds > 0;

    if (isSynced) {
      return _buildSyncedLyrics();
    } else {
      return _buildPlainLyrics();
    }
  }

  Widget _buildSyncedLyrics() {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollStartNotification &&
            notification.dragDetails != null) {
          _onUserScroll();
        }
        return false;
      },
      child: ShaderMask(
        shaderCallback: (Rect bounds) {
          return const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.white,
              Colors.white,
              Colors.transparent,
            ],
            stops: [0.0, 0.15, 0.85, 1.0],
          ).createShader(bounds);
        },
        blendMode: BlendMode.dstIn,
        child: ScrollablePositionedList.builder(
          itemScrollController: _itemScrollController,
          itemPositionsListener: _itemPositionsListener,
          itemCount: _parsedLines.length,
          padding: EdgeInsets.symmetric(
            vertical: MediaQuery.of(context).size.height * 0.3,
          ),
          physics: const BouncingScrollPhysics(),
          itemBuilder: (context, index) {
            final isCurrentLine = index == _currentIndex;
            final isPastLine = index < _currentIndex;

            return GestureDetector(
              onTap: () => _onLyricTap(index),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Text(
                  _parsedLines[index].text,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: isCurrentLine ? 24 : 20,
                    fontWeight:
                        isCurrentLine ? FontWeight.w700 : FontWeight.w500,
                    color: isCurrentLine
                        ? Colors.white
                        : isPastLine
                            ? Colors.white.withOpacity(0.35)
                            : Colors.white.withOpacity(0.55),
                    height: 1.5,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildPlainLyrics() {
    return ShaderMask(
      shaderCallback: (Rect bounds) {
        return const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent
          ],
          stops: [0.0, 0.08, 0.92, 1.0],
        ).createShader(bounds);
      },
      blendMode: BlendMode.dstIn,
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
          child: Text(
            _parsedLines.map((l) => l.text).join('\n'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w600,
              color: Colors.white,
              height: 2.0,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomControls(audioPlayer) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          IconButton(
            onPressed: () {
              audioPlayer.playPrevious();
              _onInteraction();
            },
            icon:
                const Icon(Icons.skip_previous, color: Colors.white, size: 32),
          ),
          StreamBuilder<bool>(
            stream: audioPlayer.player.stream.playing,
            initialData: audioPlayer.player.state.playing,
            builder: (context, snapshot) {
              final isPlaying = snapshot.data ?? false;
              return GestureDetector(
                onTap: () {
                  isPlaying ? audioPlayer.pause() : audioPlayer.play();
                  _onInteraction();
                },
                child: Container(
                  width: 70,
                  height: 70,
                  decoration: BoxDecoration(
                    color: GlassTheme.primaryColor,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: GlassTheme.primaryColor.withOpacity(0.4),
                        blurRadius: 20,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: Icon(
                    isPlaying ? Icons.pause : Icons.play_arrow,
                    color: Colors.white,
                    size: 36,
                  ),
                ),
              );
            },
          ),
          IconButton(
            onPressed: () {
              audioPlayer.playNext();
              _onInteraction();
            },
            icon: const Icon(Icons.skip_next, color: Colors.white, size: 32),
          ),
        ],
      ),
    );
  }
}

class _LrcLine {
  final Duration time;
  final String text;
  _LrcLine(this.time, this.text);
}
