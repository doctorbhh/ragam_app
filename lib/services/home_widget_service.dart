import 'package:home_widget/home_widget.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import '../models/track.dart';

class HomeWidgetService {
  static const String _androidWidgetName = 'MusicWidgetProvider';

  static String? _lastAlbumArtUrl;

  static Future<void> updateWidget({
    required Track? track,
    required bool isPlaying,
    Duration? position,
    Duration? duration,
  }) async {
    if (track == null) return;

    // Save Data
    await HomeWidget.saveWidgetData<String>('widget_title', track.name);
    await HomeWidget.saveWidgetData<String>('widget_artist', track.artistName);
    await HomeWidget.saveWidgetData<bool>('widget_is_playing', isPlaying);

    // Album Art
    if (track.albumArtUrl != null && track.albumArtUrl != _lastAlbumArtUrl) {
      _lastAlbumArtUrl = track.albumArtUrl;
      final path = await _downloadAlbumArt(track.albumArtUrl!);
      if (path != null) {
        await HomeWidget.saveWidgetData<String>('widget_album_art_path', path);
      }
    }

    // Progress
    if (position != null && duration != null && duration.inSeconds > 0) {
      final progress = (position.inSeconds / duration.inSeconds * 100).toInt();
      await HomeWidget.saveWidgetData<int>('widget_progress', progress);

      await HomeWidget.saveWidgetData<String>(
          'widget_curr_time', _formatDuration(position));
      await HomeWidget.saveWidgetData<String>(
          'widget_total_time', _formatDuration(duration));
    }

    // Update Widget
    await HomeWidget.updateWidget(
      name: _androidWidgetName,
      androidName: _androidWidgetName,
    );
  }

  static Future<String?> _downloadAlbumArt(String url) async {
    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final directory = await getApplicationDocumentsDirectory();
        final file = File('${directory.path}/widget_album_art.jpg');
        await file.writeAsBytes(response.bodyBytes);
        return file.path;
      }
    } catch (e) {
      print('❌ Widget Album Art Error: $e');
    }
    return null;
  }

  static String _formatDuration(Duration d) {
    final minutes = d.inMinutes;
    final seconds = d.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}
