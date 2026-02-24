import 'package:shared_preferences/shared_preferences.dart';

/// Audio source preference - ytmusic is default
enum PreferredAudioSource { ytmusic, youtube, jiosaavn }

/// Settings service for app preferences
class SettingsService {
  static const String _keyAudioSource = 'preferred_audio_source';
  static const String _keyAudioQuality = 'audio_quality';
  static const String _keyAutoPlay = 'auto_play';
  static const String _keyCacheEnabled = 'cache_enabled';
  static const String _keyCacheSizeLimit = 'cache_size_limit_mb';
  static const String _keyDownloadPath = 'download_path';
  static const String _keyGuestMode = 'guest_mode';
  static const String _keyEndlessPlayback = 'endless_playback';

  SharedPreferences? _prefs;

  /// Initialize shared preferences
  Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
  }

  /// Get preferred audio source - defaults to ytmusic
  Future<PreferredAudioSource> getAudioSource() async {
    await init();
    final value = _prefs?.getString(_keyAudioSource);
    switch (value) {
      case 'youtube':
        return PreferredAudioSource.youtube;
      case 'jiosaavn':
        return PreferredAudioSource.jiosaavn;
      case 'ytmusic':
      default:
        return PreferredAudioSource.ytmusic; // Default
    }
  }

  /// Set preferred audio source
  Future<void> setAudioSource(PreferredAudioSource source) async {
    await init();
    String value;
    switch (source) {
      case PreferredAudioSource.youtube:
        value = 'youtube';
        break;
      case PreferredAudioSource.jiosaavn:
        value = 'jiosaavn';
        break;
      case PreferredAudioSource.ytmusic:
        value = 'ytmusic';
        break;
    }
    await _prefs?.setString(_keyAudioSource, value);
  }

  /// Get audio quality (High/Low)
  Future<String> getAudioQuality() async {
    await init();
    return _prefs?.getString(_keyAudioQuality) ?? 'High';
  }

  /// Set audio quality
  Future<void> setAudioQuality(String quality) async {
    await init();
    await _prefs?.setString(_keyAudioQuality, quality);
  }

  /// Get auto-play preference
  Future<bool> getAutoPlay() async {
    await init();
    return _prefs?.getBool(_keyAutoPlay) ?? true;
  }

  /// Set auto-play preference
  Future<void> setAutoPlay(bool value) async {
    await init();
    await _prefs?.setBool(_keyAutoPlay, value);
  }

  // ==================== CACHE SETTINGS ====================

  /// Get cache enabled preference (default: true)
  Future<bool> getCacheEnabled() async {
    await init();
    return _prefs?.getBool(_keyCacheEnabled) ?? true;
  }

  /// Set cache enabled preference
  Future<void> setCacheEnabled(bool value) async {
    await init();
    await _prefs?.setBool(_keyCacheEnabled, value);
  }

  /// Get cache size limit in MB (default: 500)
  Future<int> getCacheSizeLimit() async {
    await init();
    return _prefs?.getInt(_keyCacheSizeLimit) ?? 500;
  }

  /// Set cache size limit in MB
  Future<void> setCacheSizeLimit(int limitMB) async {
    await init();
    await _prefs?.setInt(_keyCacheSizeLimit, limitMB);
  }

  // ==================== DOWNLOAD SETTINGS ====================

  /// Get custom download path (null means default)
  Future<String?> getDownloadPath() async {
    await init();
    return _prefs?.getString(_keyDownloadPath);
  }

  /// Set custom download path
  Future<void> setDownloadPath(String? path) async {
    await init();
    if (path == null) {
      await _prefs?.remove(_keyDownloadPath);
    } else {
      await _prefs?.setString(_keyDownloadPath, path);
    }
  }

  // ==================== GUEST MODE ====================

  /// Get guest mode enabled (default: false)
  Future<bool> getGuestMode() async {
    await init();
    return _prefs?.getBool(_keyGuestMode) ?? false;
  }

  /// Set guest mode
  Future<void> setGuestMode(bool value) async {
    await init();
    await _prefs?.setBool(_keyGuestMode, value);
  }

  // ==================== ENDLESS PLAYBACK ====================

  /// Get endless playback enabled (default: true)
  Future<bool> getEndlessPlayback() async {
    await init();
    return _prefs?.getBool(_keyEndlessPlayback) ?? true;
  }

  /// Set endless playback
  Future<void> setEndlessPlayback(bool value) async {
    await init();
    await _prefs?.setBool(_keyEndlessPlayback, value);
  }
}

/// Global settings instance
final settingsService = SettingsService();
