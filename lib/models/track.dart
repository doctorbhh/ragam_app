class Track {
  final String id;
  final String name;
  final String artistName;
  final String? albumName;
  final String? albumArtUrl;
  final int? durationMs;

  Track({
    required this.id,
    required this.name,
    required this.artistName,
    this.albumName,
    this.albumArtUrl,
    this.durationMs,
  });

  factory Track.fromSpotifyJson(Map<String, dynamic> json) {
    // Handle both album and track formats
    final item = json['track'] ?? json;

    return Track(
      id: item['id'] ?? '',
      name: item['name'] ?? 'Unknown',
      artistName: (item['artists'] as List?)?.isNotEmpty == true
          ? item['artists'][0]['name']
          : 'Unknown Artist',
      albumName: item['album']?['name'] ?? item['name'],
      albumArtUrl: (item['album']?['images'] as List?)?.isNotEmpty == true
          ? item['album']['images'][0]['url']
          : (item['images'] as List?)?.isNotEmpty == true
              ? item['images'][0]['url']
              : null,
      durationMs: item['duration_ms'],
    );
  }

  /// Create from generic JSON (for cache serialization)
  factory Track.fromJson(Map<String, dynamic> json) {
    return Track(
      id: json['id'] ?? '',
      name: json['name'] ?? 'Unknown',
      artistName: json['artistName'] ?? 'Unknown Artist',
      albumName: json['albumName'],
      albumArtUrl: json['albumArtUrl'],
      durationMs: json['durationMs'],
    );
  }

  /// Convert to JSON (for cache serialization)
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'artistName': artistName,
        'albumName': albumName,
        'albumArtUrl': albumArtUrl,
        'durationMs': durationMs,
      };

  String get durationFormatted {
    if (durationMs == null) return '';
    final duration = Duration(milliseconds: durationMs!);
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}
