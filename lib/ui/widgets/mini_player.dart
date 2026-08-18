import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers.dart';
import '../screens/player_screen.dart';
import '../theme/glass_theme.dart';
import 'offline_aware_image.dart';

/// Mini player widget — pill-shaped floating bar above bottom nav
/// Circular album art · track info + progress · prev/play/next · more
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audioPlayer = ref.watch(audioPlayerProvider);

    return StreamBuilder<bool>(
      stream: audioPlayer.player.stream.playing,
      initialData: false,
      builder: (context, playingSnapshot) {
        return StreamBuilder<Duration>(
          stream: audioPlayer.player.stream.duration,
          builder: (context, durationSnapshot) {
            final isPlaying = playingSnapshot.data ?? false;
            final hasDuration = (durationSnapshot.data?.inSeconds ?? 0) > 0;
            final hasTrack = audioPlayer.currentTrack != null ||
                audioPlayer.currentVideoTitle != null;

            if (!hasTrack && !isPlaying && !hasDuration) {
              return const SizedBox.shrink();
            }

            return _buildMiniPlayer(context, audioPlayer);
          },
        );
      },
    );
  }

  static bool _isNavigating = false;

  Widget _buildMiniPlayer(BuildContext context, audioPlayer) {
    return GestureDetector(
      onTap: () async {
        if (_isNavigating) return;
        _isNavigating = true;
        await Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute(builder: (_) => const PlayerScreen()),
        );
        _isNavigating = false;
      },
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        padding: const EdgeInsets.only(left: 6, right: 4, top: 8, bottom: 8),
        decoration: BoxDecoration(
          color: const Color.fromARGB(255, 37, 37, 37).withOpacity(0.90),
          borderRadius: BorderRadius.circular(40),
          border: Border.all(
            color: Colors.white.withOpacity(0.08),
            width: 0.5,
          ),
        ),
        child: Row(
          children: [
            // ── Circular album art ────
            _buildAlbumArt(audioPlayer),

            const SizedBox(width: 10),

            // ── Track info + progress bar ────
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Title
                  Text(
                    audioPlayer.currentVideoTitle ??
                        audioPlayer.currentTrack?.name ??
                        'Loading...',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  // Artist
                  Text(
                    audioPlayer.currentTrack?.artistName ?? 'Unknown Artist',
                    style: const TextStyle(
                      color: GlassTheme.textSecondary,
                      fontSize: 12,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 5),
                  // Progress bar
                  _buildProgressBar(audioPlayer),
                ],
              ),
            ),

            const SizedBox(width: 4),

            // ── Previous button ────
            _buildControlButton(
              icon: Icons.skip_previous_rounded,
              size: 24,
              onTap: () => audioPlayer.playPrevious(),
            ),

            // ── Play / Pause (green circle) ────
            _buildPlayPauseButton(audioPlayer),

            // ── Next button ────
            _buildControlButton(
              icon: Icons.skip_next_rounded,
              size: 24,
              onTap: () => audioPlayer.playNext(),
            ),

            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }

  // ─── Album Art (circular) ──────────────────────

  Widget _buildAlbumArt(audioPlayer) {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: GlassTheme.elevatedSurface,
        border: Border.all(
          color: Colors.white.withOpacity(0.10),
          width: 1.5,
        ),
      ),
      child: ClipOval(
        child: OfflineAwareImage(
          imageUrl: audioPlayer.currentTrack?.albumArtUrl,
          trackId: audioPlayer.currentTrack?.id,
          width: 48,
          height: 48,
          fit: BoxFit.cover,
          errorWidget: _buildArtPlaceholder(),
        ),
      ),
    );
  }

  Widget _buildArtPlaceholder() {
    return const Center(
      child: Icon(
        Icons.music_note,
        color: GlassTheme.primaryColor,
        size: 22,
      ),
    );
  }

  // ─── Progress Bar ──────────────────────────────

  Widget _buildProgressBar(audioPlayer) {
    return StreamBuilder<Duration>(
      stream: audioPlayer.player.stream.position,
      builder: (context, posSnapshot) {
        return StreamBuilder<Duration>(
          stream: audioPlayer.player.stream.duration,
          builder: (context, durSnapshot) {
            final position = posSnapshot.data ?? Duration.zero;
            final duration = durSnapshot.data ?? const Duration(seconds: 1);
            final progress = duration.inMilliseconds > 0
                ? position.inMilliseconds / duration.inMilliseconds
                : 0.0;

            return ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: progress.clamp(0.0, 1.0),
                minHeight: 3,
                backgroundColor: Colors.white.withOpacity(0.10),
                valueColor: const AlwaysStoppedAnimation<Color>(
                  GlassTheme.primaryColor,
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ─── Control Buttons ───────────────────────────

  Widget _buildControlButton({
    required IconData icon,
    required double size,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Icon(icon, color: Colors.white, size: size),
      ),
    );
  }

  Widget _buildPlayPauseButton(audioPlayer) {
    return StreamBuilder<bool>(
      stream: audioPlayer.player.stream.playing,
      builder: (context, snapshot) {
        final isPlaying = snapshot.data ?? false;
        return GestureDetector(
          onTap: () async {
            HapticFeedback.selectionClick();
            if (isPlaying) {
              await audioPlayer.pause();
            } else {
              await audioPlayer.play();
            }
          },
          child: Container(
            width: 40,
            height: 40,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: GlassTheme.primaryColor,
            ),
            child: Icon(
              isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              color: Colors.black,
              size: 26,
            ),
          ),
        );
      },
    );
  }
}
