/// Model for Spotify home section data
class HomeSection {
  final String id;
  final String uri;
  final String title;
  final List<HomeSectionItem> items;

  HomeSection({
    required this.id,
    required this.uri,
    required this.title,
    required this.items,
  });

  factory HomeSection.fromJson(Map<String, dynamic> json) {
    return HomeSection(
      id: json['id'] ?? '',
      uri: json['uri'] ?? '',
      title: json['title'] ?? 'Section',
      items: (json['items'] as List? ?? [])
          .map((item) => HomeSectionItem.fromJson(item as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// Individual item in a home section (playlist, album, or artist)
class HomeSectionItem {
  final String objectType; // 'Playlist', 'Album', 'Artist'
  final String id;
  final String uri;
  final String name;
  final String? description;
  final List<ImageInfo> images;
  final List<ArtistInfo>? artists; // For albums
  final OwnerInfo? owner; // For playlists

  HomeSectionItem({
    required this.objectType,
    required this.id,
    required this.uri,
    required this.name,
    this.description,
    required this.images,
    this.artists,
    this.owner,
  });

  factory HomeSectionItem.fromJson(Map<String, dynamic> json) {
    return HomeSectionItem(
      objectType: json['objectType'] ?? 'Unknown',
      id: json['id'] ?? '',
      uri: json['uri'] ?? '',
      name: json['name'] ?? '',
      description: json['description'],
      images: (json['images'] as List? ?? [])
          .map((img) => ImageInfo.fromJson(img as Map<String, dynamic>))
          .toList(),
      artists: json['artists'] != null
          ? (json['artists'] as List)
              .map((a) => ArtistInfo.fromJson(a as Map<String, dynamic>))
              .toList()
          : null,
      owner: json['owner'] != null
          ? OwnerInfo.fromJson(json['owner'] as Map<String, dynamic>)
          : null,
    );
  }

  /// Get the best image URL (prefer medium size)
  String? get imageUrl {
    if (images.isEmpty) return null;
    // Try to find a medium-sized image (around 300px)
    final sorted = [...images]
      ..sort((a, b) => (a.width ?? 0).compareTo(b.width ?? 0));
    final medium = sorted.where((img) => (img.width ?? 0) >= 200).firstOrNull;
    return medium?.url ?? sorted.lastOrNull?.url;
  }
}

class ImageInfo {
  final String url;
  final int? width;
  final int? height;

  ImageInfo({required this.url, this.width, this.height});

  factory ImageInfo.fromJson(Map<String, dynamic> json) {
    return ImageInfo(
      url: json['url'] ?? '',
      width: json['width'],
      height: json['height'],
    );
  }
}

class ArtistInfo {
  final String id;
  final String uri;
  final String name;

  ArtistInfo({required this.id, required this.uri, required this.name});

  factory ArtistInfo.fromJson(Map<String, dynamic> json) {
    return ArtistInfo(
      id: json['id'] ?? '',
      uri: json['uri'] ?? '',
      name: json['name'] ?? '',
    );
  }
}

class OwnerInfo {
  final String id;
  final String displayName;
  final List<ImageInfo> images;

  OwnerInfo(
      {required this.id, required this.displayName, required this.images});

  factory OwnerInfo.fromJson(Map<String, dynamic> json) {
    return OwnerInfo(
      id: json['id'] ?? '',
      displayName: json['display_name'] ?? '',
      images: (json['images'] as List? ?? [])
          .map((img) => ImageInfo.fromJson(img as Map<String, dynamic>))
          .toList(),
    );
  }
}
