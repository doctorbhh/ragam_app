import 'dart:io';
import 'dart:async';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'youtube_service.dart';

/// Streaming server using BloomeeTunes approach
/// Uses ytExplode.videos.streams.get() with range parameters
class StreamingServer {
  static StreamingServer? _instance;
  HttpServer? _server;
  int _port = 0;

  final Map<String, AudioOnlyStreamInfo> _sources = {};

  static StreamingServer get instance {
    _instance ??= StreamingServer._();
    return _instance!;
  }

  StreamingServer._();

  int get port => _port;
  String getStreamUrl(String videoId) =>
      'http://127.0.0.1:$_port/stream/$videoId';

  Future<void> start() async {
    if (_server != null) return;

    final router = Router();
    router.head('/stream/<videoId>', _handleHead);
    router.get('/stream/<videoId>', _handleStream);

    try {
      _server = await shelf_io.serve(
        const Pipeline().addMiddleware(logRequests()).addHandler(router.call),
        InternetAddress.loopbackIPv4,
        0,
      );
      _port = _server!.port;
      print('🌐 Server on port $_port');
    } catch (e) {
      print('❌ Server failed: $e');
    }
  }

  void setSource(String videoId, AudioOnlyStreamInfo streamInfo) {
    _sources[videoId] = streamInfo;
    print('📺 Source: $videoId');
  }

  bool hasSource(String videoId) => _sources.containsKey(videoId);

  AudioOnlyStreamInfo? getSource(String videoId) => _sources[videoId];

  Future<Response> _handleHead(Request request, String videoId) async {
    final info = _sources[videoId];
    if (info == null) return Response.notFound('Not found');

    return Response.ok(null, headers: {
      'Content-Type': info.codec.mimeType,
      'Content-Length': info.size.totalBytes.toString(),
      'Accept-Ranges': 'bytes',
    });
  }

  Future<Response> _handleStream(Request request, String videoId) async {
    final info = _sources[videoId];
    if (info == null) return Response.notFound('Not found');

    final totalSize = info.size.totalBytes;
    final contentType = info.codec.mimeType;

    // Parse range header
    final rangeHeader = request.headers['range'];
    int start = 0;
    int? end;

    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      final parts = rangeHeader.substring(6).split('-');
      start = int.tryParse(parts[0]) ?? 0;
      if (parts.length > 1 && parts[1].isNotEmpty) {
        end = int.tryParse(parts[1]);
      }
    }

    end ??= totalSize - 1;
    end = end.clamp(start, totalSize - 1);
    final length = end - start + 1;

    print('📤 Serving $start-$end / $totalSize');

    // Use BloomeeTunes approach: ytExplode.videos.streams.get() with range
    final yt = YouTubeService().yt;

    try {
      // Get stream with range parameters (BloomeeTunes style)
      final stream = yt.videos.streams.get(
        info,
        start: start,
        end: end,
      );

      // Track bytes sent
      final controller = StreamController<List<int>>();
      int sent = 0;

      stream.listen(
        (chunk) {
          controller.add(chunk);
          sent += chunk.length;
          if (sent % 102400 < chunk.length) {
            print('📊 Sent: ${(sent / 1024).toStringAsFixed(0)} KB');
          }
        },
        onDone: () {
          print('✅ Complete: $sent bytes');
          controller.close();
        },
        onError: (e) {
          print('❌ Stream error: $e');
          controller.addError(e);
          controller.close();
        },
        cancelOnError: true,
      );

      return Response(
        206,
        body: controller.stream,
        headers: {
          'Content-Type': contentType,
          'Content-Length': length.toString(),
          'Content-Range': 'bytes $start-$end/$totalSize',
          'Accept-Ranges': 'bytes',
        },
      );
    } catch (e, st) {
      print('❌ Error: $e\n$st');
      return Response.internalServerError(body: 'Stream error: $e');
    }
  }

  /// Remove sources not in the keepIds set to prevent memory growth.
  void cleanupExcept(Set<String> keepIds) {
    _sources.removeWhere((id, _) => !keepIds.contains(id));
  }

  void stop() {
    _sources.clear();
    _server?.close();
    _server = null;
  }
}
