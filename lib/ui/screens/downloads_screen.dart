import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:async';
import '../../models/track.dart';
import '../../providers.dart';
import '../../services/download_service.dart';
import '../theme/glass_theme.dart';
import 'player_screen.dart';

/// Downloads screen - shows downloaded songs for offline playback
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  final DownloadService _downloadService = DownloadService();
  List<DownloadedTrack> _downloads = [];
  List<Track> _activeDownloads = [];
  Map<String, double> _progress = {};
  StreamSubscription? _progressSubscription;
  bool _isLoading = true;
  int _totalSize = 0;

  @override
  void initState() {
    super.initState();
    _loadDownloads();
    _subscribeToProgress();
  }

  @override
  void dispose() {
    _progressSubscription?.cancel();
    super.dispose();
  }

  void _subscribeToProgress() {
    _progressSubscription = _downloadService.progressStream.listen((data) {
      if (!mounted) return;
      setState(() {
        _progress.addAll(data);
      });

      // Check if we need to refresh lists
      final id = data.keys.first;
      final progress = data.values.first;

      if (progress >= 1.0) {
        // Download complete, refresh everything
        _loadDownloads();
      } else if (!_activeDownloads.any((t) => t.id == id)) {
        // New active download, refresh active list
        setState(() {
          _activeDownloads = _downloadService.getActiveDownloads();
        });
      }
    });
  }

  Future<void> _loadDownloads() async {
    // Don't show loading spinner on refresh to avoid flicker
    if (_downloads.isEmpty) setState(() => _isLoading = true);

    await _downloadService.init();
    final downloads = _downloadService.getAllDownloads();
    final active = _downloadService.getActiveDownloads();
    final size = await _downloadService.getTotalSize();

    if (mounted) {
      setState(() {
        _downloads = downloads;
        _activeDownloads = active;
        _totalSize = size;
        _isLoading = false;
      });
    }
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024)
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Downloads',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_downloads.length} songs • ${_formatSize(_totalSize)}',
                      style: TextStyle(
                        color: Colors.grey[500],
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
                // Options menu
                if (_downloads.isNotEmpty)
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert, color: Colors.white),
                    color: const Color(0xFF1A1A1A),
                    onSelected: (value) async {
                      if (value == 'clear_all') {
                        _showClearAllDialog();
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'clear_all',
                        child: Row(
                          children: [
                            Icon(Icons.delete_sweep, color: Colors.red),
                            SizedBox(width: 12),
                            Text('Clear All Downloads',
                                style: TextStyle(color: Colors.white)),
                          ],
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),

          // Content
          Expanded(
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(
                      color: GlassTheme.primaryColor,
                    ),
                  )
                : _downloads.isEmpty && _activeDownloads.isEmpty
                    ? _buildEmptyState()
                    : _buildDownloadsList(),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.download_for_offline_outlined,
            size: 80,
            color: Colors.grey[600],
          ),
          const SizedBox(height: 24),
          const Text(
            'No downloads yet',
            style: TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Download songs to listen offline',
            style: TextStyle(color: Colors.grey[500]),
          ),
          const SizedBox(height: 16),
          Text(
            'Tap the download icon on any song\nto save it for offline playback',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey[600], fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildDownloadsList() {
    final totalCount = _activeDownloads.length + _downloads.length;

    return ListView.builder(
      padding: const EdgeInsets.only(left: 16, right: 16, bottom: 140),
      itemCount: totalCount,
      itemBuilder: (context, index) {
        // Active downloads first
        if (index < _activeDownloads.length) {
          final track = _activeDownloads[index];
          final progress = _progress[track.id] ?? 0.0;

          return Card(
            color: Colors.white.withOpacity(0.05),
            margin: const EdgeInsets.symmetric(vertical: 4),
            child: ListTile(
              contentPadding: const EdgeInsets.all(8),
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: track.albumArtUrl != null
                    ? Image.network(
                        track.albumArtUrl!,
                        width: 50,
                        height: 50,
                        fit: BoxFit.cover,
                      )
                    : Container(
                        width: 50,
                        height: 50,
                        color: Colors.grey[800],
                        child:
                            const Icon(Icons.music_note, color: Colors.white54),
                      ),
              ),
              title: Text(
                track.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.artistName,
                    maxLines: 1,
                    style: TextStyle(color: Colors.grey[400], fontSize: 12),
                  ),
                  const SizedBox(height: 4),
                  LinearProgressIndicator(
                    value: progress,
                    backgroundColor: Colors.white10,
                    valueColor:
                        AlwaysStoppedAnimation<Color>(GlassTheme.primaryColor),
                    minHeight: 2,
                  ),
                ],
              ),
              trailing: Text(
                '${(progress * 100).toInt()}%',
                style: TextStyle(color: GlassTheme.primaryColor, fontSize: 12),
              ),
            ),
          );
        }

        // Completed downloads
        final downloadIndex = index - _activeDownloads.length;
        final download = _downloads[downloadIndex];
        final track = download.trackInfo;

        return Dismissible(
          key: Key(download.id),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 20),
            color: Colors.red,
            child: const Icon(Icons.delete, color: Colors.white),
          ),
          confirmDismiss: (direction) async {
            return await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    backgroundColor: const Color(0xFF1A1A1A),
                    title: const Text(
                      'Delete Download?',
                      style: TextStyle(color: Colors.white),
                    ),
                    content: Text(
                      'Are you sure you want to delete "${track.name}"?\n\nThis will remove the offline copy.',
                      style: TextStyle(color: Colors.grey[400]),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Cancel'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text(
                          'Delete',
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                    ],
                  ),
                ) ??
                false;
          },
          onDismissed: (direction) async {
            await _downloadService.deleteDownload(download.id);
            _loadDownloads();
          },
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(vertical: 4),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Container(
                width: 56,
                height: 56,
                color: Colors.grey[800],
                child: track.albumArtUrl != null
                    ? Image.network(
                        track.albumArtUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const Icon(
                          Icons.music_note,
                          color: Colors.white54,
                        ),
                      )
                    : const Icon(
                        Icons.music_note,
                        color: Colors.white54,
                      ),
              ),
            ),
            title: Text(
              track.name,
              style: const TextStyle(color: Colors.white),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              track.artistName,
              style: TextStyle(color: Colors.grey[500], fontSize: 12),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.download_done,
                  color: GlassTheme.primaryColor,
                  size: 20,
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.play_circle_fill,
                      color: GlassTheme.primaryColor, size: 36),
                  onPressed: () => _playOffline(download),
                ),
              ],
            ),
            onTap: () => _playOffline(download),
          ),
        );
      },
    );
  }

  bool _isNavigatingToPlayer = false;

  Future<void> _playOffline(DownloadedTrack download) async {
    if (_isNavigatingToPlayer) return;
    _isNavigatingToPlayer = true;

    try {
      final audioPlayer = ref.read(audioPlayerProvider);

      // Create a queue of all downloaded tracks
      final tracks = _downloads.map((d) => d.trackInfo).toList();
      final index = _downloads.indexWhere((d) => d.id == download.id);

      audioPlayer.setQueue(tracks, startIndex: index);

      // Navigate first, then start playback
      audioPlayer.playLocalFile(download.filePath, download.trackInfo);

      if (mounted) {
        await Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute(builder: (_) => const PlayerScreen()),
        );
      }
    } finally {
      _isNavigatingToPlayer = false;
    }
  }

  void _showClearAllDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A1A),
        title: const Text(
          'Clear All Downloads?',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          'This will delete ${_downloads.length} downloaded songs (${_formatSize(_totalSize)}). This action cannot be undone.',
          style: TextStyle(color: Colors.grey[400]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              await _downloadService.clearAll();
              _loadDownloads();
            },
            child: const Text(
              'Delete All',
              style: TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );
  }
}
