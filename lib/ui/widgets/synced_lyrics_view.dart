import 'package:flutter/material.dart';
import 'dart:async';

/// Parsed LRC line with timestamp
class LrcLine {
  final Duration time;
  final String text;

  LrcLine({required this.time, required this.text});

  @override
  String toString() => '[${time.inSeconds}] $text';
}

/// Parse LRC format lyrics into list of timed lines
List<LrcLine> parseLrc(String lrcText) {
  final lines = <LrcLine>[];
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
        lines.add(LrcLine(
          time: Duration(
            minutes: minutes,
            seconds: seconds,
            milliseconds: milliseconds,
          ),
          text: text,
        ));
      }
    }
  }

  // Sort by time
  lines.sort((a, b) => a.time.compareTo(b.time));
  return lines;
}

/// Synced lyrics widget that displays over album art
class SyncedLyricsView extends StatefulWidget {
  final String? syncedLyrics;
  final String? plainLyrics;
  final Stream<Duration> positionStream;
  final String? albumArtUrl;
  final VoidCallback? onTap;
  final bool isLoading;

  const SyncedLyricsView({
    super.key,
    this.syncedLyrics,
    this.plainLyrics,
    required this.positionStream,
    this.albumArtUrl,
    this.onTap,
    this.isLoading = false,
  });

  @override
  State<SyncedLyricsView> createState() => _SyncedLyricsViewState();
}

class _SyncedLyricsViewState extends State<SyncedLyricsView>
    with SingleTickerProviderStateMixin {
  List<LrcLine> _lines = [];
  int _currentIndex = 0;
  StreamSubscription<Duration>? _positionSub;
  final ScrollController _scrollController = ScrollController();
  bool _isSynced = false;
  double _itemHeight = 66.0; // Approximate height per line
  late AnimationController _loadingController;

  @override
  void initState() {
    super.initState();
    _loadingController = AnimationController(
      duration: const Duration(seconds: 1),
      vsync: this,
    )..repeat();
    _parseLyrics();
    _listenToPosition();
  }

  @override
  void didUpdateWidget(SyncedLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.syncedLyrics != widget.syncedLyrics ||
        oldWidget.plainLyrics != widget.plainLyrics) {
      _parseLyrics();
      _currentIndex = 0;
    }
  }

  void _parseLyrics() {
    if (widget.syncedLyrics != null && widget.syncedLyrics!.contains('[')) {
      _lines = parseLrc(widget.syncedLyrics!);
      _isSynced = _lines.isNotEmpty;
    } else {
      _lines = [];
      _isSynced = false;
    }
  }

  void _listenToPosition() {
    _positionSub?.cancel();
    _positionSub = widget.positionStream.listen((position) {
      if (!_isSynced || _lines.isEmpty) return;

      // Find current line based on position
      int newIndex = 0;
      for (int i = 0; i < _lines.length; i++) {
        if (_lines[i].time <= position) {
          newIndex = i;
        } else {
          break;
        }
      }

      if (newIndex != _currentIndex) {
        setState(() => _currentIndex = newIndex);
        _scrollToCurrentLine();
      }
    });
  }

  void _scrollToCurrentLine() {
    if (!_scrollController.hasClients) return;

    // Calculate offset to center the current line
    final viewportHeight = _scrollController.position.viewportDimension;
    final centerOffset = (viewportHeight / 2) - (_itemHeight / 2);
    final targetOffset = (_currentIndex * _itemHeight);

    _scrollController.animateTo(
      targetOffset.clamp(0.0, _scrollController.position.maxScrollExtent),
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _scrollController.dispose();
    _loadingController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          image: widget.albumArtUrl != null
              ? DecorationImage(
                  image: NetworkImage(widget.albumArtUrl!),
                  fit: BoxFit.cover,
                  colorFilter: ColorFilter.mode(
                    Colors.black.withOpacity(0.75),
                    BlendMode.darken,
                  ),
                )
              : null,
          color: widget.albumArtUrl == null ? Colors.grey[900] : null,
        ),
        child: _buildLyricsContent(),
      ),
    );
  }

  Widget _buildLyricsContent() {
    // Loading state
    if (widget.isLoading) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            RotationTransition(
              turns: _loadingController,
              child: Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withOpacity(0.3),
                    width: 3,
                  ),
                  gradient: SweepGradient(
                    colors: [
                      Colors.white,
                      Colors.white.withOpacity(0.1),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Loading lyrics...',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 16,
              ),
            ),
          ],
        ),
      );
    }

    // No lyrics available
    if ((widget.syncedLyrics == null || widget.syncedLyrics!.isEmpty) &&
        (widget.plainLyrics == null || widget.plainLyrics!.isEmpty)) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.lyrics_outlined, size: 40, color: Colors.white54),
              const SizedBox(height: 12),
              Text(
                'No lyrics available',
                style: TextStyle(color: Colors.white70, fontSize: 14),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                'Swipe left for album art',
                style: TextStyle(color: Colors.white38, fontSize: 11),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    // Synced lyrics
    if (_isSynced && _lines.isNotEmpty) {
      return _buildSyncedLyrics();
    }

    // Plain lyrics fallback
    return _buildPlainLyrics();
  }

  Widget _buildSyncedLyrics() {
    return ShaderMask(
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          Colors.white,
          Colors.white,
          Colors.transparent,
        ],
        stops: const [0.0, 0.2, 0.8, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: ListView.builder(
        controller: _scrollController,
        padding: EdgeInsets.symmetric(
          vertical: MediaQuery.of(context).size.width * 0.4,
          horizontal: 16,
        ),
        itemCount: _lines.length,
        itemBuilder: (context, index) {
          final line = _lines[index];
          final isCurrent = index == _currentIndex;
          final isPast = index < _currentIndex;

          return AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            height: _itemHeight,
            alignment: Alignment.center,
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 300),
              style: TextStyle(
                fontSize: isCurrent ? 22 : 16,
                fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
                color: isCurrent
                    ? Colors.white
                    : isPast
                        ? Colors.white30
                        : Colors.white54,
                shadows: isCurrent
                    ? [
                        Shadow(
                          color: Colors.black87,
                          blurRadius: 12,
                        ),
                      ]
                    : null,
              ),
              textAlign: TextAlign.center,
              child: Text(
                line.text,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPlainLyrics() {
    return ShaderMask(
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          Colors.white,
          Colors.white,
          Colors.transparent,
        ],
        stops: const [0.0, 0.1, 0.9, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Text(
          widget.plainLyrics ?? '',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            height: 1.8,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
