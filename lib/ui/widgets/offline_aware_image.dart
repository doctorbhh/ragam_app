import 'dart:io';
import 'package:flutter/material.dart';
import '../../services/audio_cache_service.dart';

/// An image widget that checks for a locally cached art file first,
/// then falls back to the network URL. When offline, the cached
/// version is served automatically — no SocketException thrown.
class OfflineAwareImage extends StatefulWidget {
  final String? imageUrl;
  final String? trackId;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final Widget? placeholder;
  final Widget? errorWidget;

  const OfflineAwareImage({
    super.key,
    this.imageUrl,
    this.trackId,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.placeholder,
    this.errorWidget,
  });

  @override
  State<OfflineAwareImage> createState() => _OfflineAwareImageState();
}

class _OfflineAwareImageState extends State<OfflineAwareImage> {
  _ResolvedImage? _resolved;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant OfflineAwareImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only re-resolve if the track or URL actually changed
    if (oldWidget.trackId != widget.trackId ||
        oldWidget.imageUrl != widget.imageUrl) {
      _resolve();
    }
  }

  Future<void> _resolve() async {
    String? localPath;
    bool isOnline =
        audioCacheService.networkMonitor.state != NetworkState.offline;

    if (widget.trackId != null) {
      localPath = await audioCacheService.getCachedArtPath(widget.trackId!);
    }

    if (mounted) {
      setState(() {
        _resolved = _ResolvedImage(localPath: localPath, isOnline: isOnline);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // While loading, show the PREVIOUS image if available, otherwise placeholder
    if (_loading && _resolved == null) {
      return widget.placeholder ?? _buildFallback();
    }

    final resolved = _resolved;
    if (resolved == null) return _buildFallback();

    if (resolved.localPath != null) {
      return ClipRRect(
        borderRadius: widget.borderRadius ?? BorderRadius.zero,
        child: Image.file(
          File(resolved.localPath!),
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
          errorBuilder: (_, __, ___) => _buildNetworkSafe(resolved.isOnline),
        ),
      );
    }

    return _buildNetworkSafe(resolved.isOnline);
  }

  /// Only attempt network image if we're online — prevents SocketException
  Widget _buildNetworkSafe(bool isOnline) {
    if (!isOnline || widget.imageUrl == null || widget.imageUrl!.isEmpty) {
      return _buildFallback();
    }

    return ClipRRect(
      borderRadius: widget.borderRadius ?? BorderRadius.zero,
      child: Image.network(
        widget.imageUrl!,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        errorBuilder: (_, __, ___) => _buildFallback(),
      ),
    );
  }

  Widget _buildFallback() {
    return widget.errorWidget ??
        widget.placeholder ??
        Container(
          width: widget.width,
          height: widget.height,
          color: const Color(0xFF2A2A2A),
          child: const Center(
            child: Icon(Icons.music_note, color: Colors.white54, size: 28),
          ),
        );
  }
}

class _ResolvedImage {
  final String? localPath;
  final bool isOnline;
  _ResolvedImage({this.localPath, required this.isOnline});
}

// ── Global helper for safe network images ──────────────────
// Use this anywhere you need Image.network but want to avoid SocketException

/// Returns true if the device is currently online
bool isDeviceOnline() {
  return audioCacheService.networkMonitor.state != NetworkState.offline;
}

/// Safe replacement for Image.network — returns placeholder when offline
Widget safeNetworkImage(
  String? url, {
  double? width,
  double? height,
  BoxFit fit = BoxFit.cover,
  Widget? placeholder,
}) {
  final fallback = placeholder ??
      Container(
        width: width,
        height: height,
        color: const Color(0xFF2A2A2A),
        child: const Center(
          child: Icon(Icons.music_note, color: Colors.white54, size: 28),
        ),
      );

  if (url == null || url.isEmpty || !isDeviceOnline()) {
    return fallback;
  }

  return Image.network(
    url,
    width: width,
    height: height,
    fit: fit,
    errorBuilder: (_, __, ___) => fallback,
  );
}

/// Safe replacement for NetworkImage — returns null when offline.
/// Use in DecorationImage. Returns null if offline or no URL.
DecorationImage? safeDecorationImage(
  String? url, {
  BoxFit fit = BoxFit.cover,
  ColorFilter? colorFilter,
}) {
  if (url == null || url.isEmpty || !isDeviceOnline()) {
    return null;
  }
  return DecorationImage(
    image: NetworkImage(url),
    fit: fit,
    colorFilter: colorFilter,
  );
}
