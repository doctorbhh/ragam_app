import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Preferred track data - stores the specific result selected by user
class PreferredTrack {
  final String source; // 'ytmusic', 'youtube', 'jiosaavn'
  final String id; // videoId for YT, songId for JioSaavn
  final String title;
  final String? url; // Direct URL for JioSaavn

  PreferredTrack({
    required this.source,
    required this.id,
    required this.title,
    this.url,
  });

  Map<String, dynamic> toJson() => {
        'source': source,
        'id': id,
        'title': title,
        'url': url,
      };

  factory PreferredTrack.fromJson(Map<String, dynamic> json) => PreferredTrack(
        source: json['source'] as String,
        id: json['id'] as String,
        title: json['title'] as String,
        url: json['url'] as String?,
      );
}

/// Service to manage user's preferred specific track per Spotify track
class SourcePreferenceService {
  static final SourcePreferenceService _instance =
      SourcePreferenceService._internal();
  factory SourcePreferenceService() => _instance;
  SourcePreferenceService._internal();

  static const String _prefKey = 'track_specific_preferences';

  Map<String, PreferredTrack> _preferences = {};
  bool _isInitialized = false;

  /// Initialize and load preferences from storage
  Future<void> init() async {
    if (_isInitialized) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_prefKey);

      if (jsonStr != null) {
        final Map<String, dynamic> data = jsonDecode(jsonStr);
        _preferences = data.map((key, value) => MapEntry(
            key, PreferredTrack.fromJson(value as Map<String, dynamic>)));
      }

      _isInitialized = true;
      print('✅ Track preferences loaded: ${_preferences.length} entries');
    } catch (e) {
      print('❌ Failed to load track preferences: $e');
      _preferences = {};
      _isInitialized = true;
    }
  }

  /// Set preferred specific track for a Spotify track ID
  Future<void> setPreference(
      String spotifyTrackId, PreferredTrack preferred) async {
    await init();
    _preferences[spotifyTrackId] = preferred;
    await _savePreferences();
    print(
        '✅ Set preference for $spotifyTrackId: ${preferred.source} - ${preferred.title}');
  }

  /// Get preferred track (null if not set)
  Future<PreferredTrack?> getPreference(String spotifyTrackId) async {
    await init();
    return _preferences[spotifyTrackId];
  }

  /// Check if track has a preference set
  Future<bool> hasPreference(String spotifyTrackId) async {
    await init();
    return _preferences.containsKey(spotifyTrackId);
  }

  /// Check if a specific result is the preferred one
  bool isPreferred(String spotifyTrackId, String source, String resultId) {
    final pref = _preferences[spotifyTrackId];
    if (pref == null) return false;
    return pref.source == source && pref.id == resultId;
  }

  /// Remove preference for a track
  Future<void> removePreference(String spotifyTrackId) async {
    await init();
    _preferences.remove(spotifyTrackId);
    await _savePreferences();
    print('🗑️ Removed preference for $spotifyTrackId');
  }

  /// Get all preferences (for debugging)
  Map<String, PreferredTrack> get allPreferences =>
      Map.unmodifiable(_preferences);

  Future<void> _savePreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data =
          _preferences.map((key, value) => MapEntry(key, value.toJson()));
      await prefs.setString(_prefKey, jsonEncode(data));
    } catch (e) {
      print('❌ Failed to save track preferences: $e');
    }
  }
}

/// Global instance
final sourcePreferenceService = SourcePreferenceService();
