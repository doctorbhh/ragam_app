import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
// import 'package:open_filex/open_filex.dart'; // Unused now
import '../../providers.dart';
import '../../services/settings_service.dart';
import '../../services/audio_cache_service.dart';
import '../../services/spotify_auth_service.dart';
import 'splash_screen.dart';

/// Settings screen for app preferences
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  PreferredAudioSource _audioSource = PreferredAudioSource.ytmusic;
  String _audioQuality = 'High';
  bool _autoPlay = true;
  bool _endlessPlayback = true;
  bool _cacheEnabled = true;
  int _cacheSizeLimitMB = 500;
  double _currentCacheSizeMB = 0;
  String? _downloadPath;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final source = await settingsService.getAudioSource();
    final quality = await settingsService.getAudioQuality();
    final autoPlay = await settingsService.getAutoPlay();
    final endlessPlayback = await settingsService.getEndlessPlayback();
    final cacheEnabled = await settingsService.getCacheEnabled();
    final cacheSizeLimit = await settingsService.getCacheSizeLimit();
    final currentCacheSize = await audioCacheService.getCacheSizeMB();
    final downloadPath = await settingsService.getDownloadPath();
    // final cachePath = await audioCacheService.getCachePath();

    // Determine downloads path - public Music folder on Android
    /*
    String downloadsPath;
    if (downloadPath != null && downloadPath.isNotEmpty) {
      downloadsPath = downloadPath;
    } else {
      // Default: public Music folder on Android
      downloadsPath = '/storage/emulated/0/Music/Ragam';
    }
    */

    if (mounted) {
      setState(() {
        _audioSource = source;
        _audioQuality = quality;
        _autoPlay = autoPlay;
        _endlessPlayback = endlessPlayback;
        _cacheEnabled = cacheEnabled;
        _cacheSizeLimitMB = cacheSizeLimit;
        _currentCacheSizeMB = currentCacheSize;
        _downloadPath = downloadPath;
        _isLoading = false;
      });
    }
  }

  Future<void> _logout() async {
    final auth = ref.read(authServiceProvider);
    await auth.logout();

    if (mounted) {
      // Navigate to splash screen
      Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const SplashScreen()),
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authServiceProvider);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Settings',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(
                  left: 16, right: 16, top: 16, bottom: 140),
              children: [
                _buildSectionTitle('Account'),
                _buildAccountCard(auth),
                const SizedBox(height: 24),
                _buildSectionTitle('Audio Source'),
                _buildAudioSourceCard(),
                const SizedBox(height: 24),
                _buildSectionTitle('Audio Quality'),
                _buildQualityCard(),
                const SizedBox(height: 24),
                _buildSectionTitle('Playback'),
                _buildPlaybackCard(auth),
                const SizedBox(height: 24),
                _buildSectionTitle('Cache'),
                _buildCacheCard(),
                const SizedBox(height: 24),
                _buildSectionTitle('Storage'),
                _buildStorageCard(),
                const SizedBox(height: 24),
                _buildSectionTitle('About'),
                _buildAboutCard(),
              ],
            ),
    );
  }

  Widget _buildAccountCard(final dynamic auth) {
    final bool isLoggedIn = auth.isAuthenticated;
    final bool isYouTube = auth.credentials?.sapisid != null;
    final Color brandColor =
        isYouTube ? const Color(0xFFFF0000) : const Color(0xFF1DB954);
    final String serviceName = isYouTube ? 'YouTube Music' : 'Spotify';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: isLoggedIn ? brandColor : Colors.grey[700],
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Icon(
                  isLoggedIn ? Icons.check : Icons.person_outline,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isLoggedIn ? '$serviceName Connected' : 'Not Logged In',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isLoggedIn
                          ? 'Your library is synced'
                          : 'Using YouTube Music only',
                      style: TextStyle(
                        color: Colors.grey[400],
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (isLoggedIn) ...[
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _logout,
                icon: const Icon(Icons.logout, color: Colors.red),
                label: Text(
                  'Logout from $serviceName',
                  style: const TextStyle(color: Colors.red),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Colors.red),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, left: 4),
      child: Text(
        title,
        style: TextStyle(
          color: Colors.grey[400],
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _buildAudioSourceCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Column(
        children: [
          _buildSourceTile(
            'YouTube Music',
            'Stream from YT Music (recommended)',
            Icons.music_video,
            PreferredAudioSource.ytmusic,
          ),
          Divider(height: 1, color: Colors.white.withOpacity(0.1)),
          _buildSourceTile(
            'YouTube',
            'Stream from YouTube',
            Icons.play_circle_outline,
            PreferredAudioSource.youtube,
          ),
          Divider(height: 1, color: Colors.white.withOpacity(0.1)),
          _buildSourceTile(
            'JioSaavn',
            'Stream from JioSaavn (320kbps)',
            Icons.music_note_outlined,
            PreferredAudioSource.jiosaavn,
          ),
        ],
      ),
    );
  }

  Widget _buildSourceTile(
    String title,
    String subtitle,
    IconData icon,
    PreferredAudioSource source,
  ) {
    final isSelected = _audioSource == source;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          gradient: isSelected
              ? const LinearGradient(
                  colors: [Color(0xFF1DB954), Color(0xFF1ed760)],
                )
              : null,
          color: isSelected ? null : Colors.white.withOpacity(0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          icon,
          color: isSelected ? Colors.white : Colors.grey[400],
        ),
      ),
      title: Text(
        title,
        style: TextStyle(
          color: isSelected ? Colors.white : Colors.grey[300],
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          color: Colors.grey[500],
          fontSize: 12,
        ),
      ),
      trailing: isSelected
          ? const Icon(Icons.check_circle, color: Color(0xFF1DB954))
          : Icon(Icons.circle_outlined, color: Colors.grey[600]),
      onTap: () async {
        setState(() => _audioSource = source);
        await settingsService.setAudioSource(source);
      },
    );
  }

  Widget _buildQualityCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Column(
        children: [
          _buildQualityTile('High', 'Best quality (uses more data)'),
          Divider(height: 1, color: Colors.white.withOpacity(0.1)),
          _buildQualityTile('Low', 'Lower quality (saves data)'),
        ],
      ),
    );
  }

  Widget _buildQualityTile(String quality, String description) {
    final isSelected = _audioQuality == quality;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      title: Text(
        quality,
        style: TextStyle(
          color: isSelected ? Colors.white : Colors.grey[300],
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      subtitle: Text(
        description,
        style: TextStyle(color: Colors.grey[500], fontSize: 12),
      ),
      trailing: isSelected
          ? const Icon(Icons.check_circle, color: Color(0xFF1DB954))
          : Icon(Icons.circle_outlined, color: Colors.grey[600]),
      onTap: () async {
        setState(() => _audioQuality = quality);
        await settingsService.setAudioQuality(quality);
      },
    );
  }

  Widget _buildPlaybackCard(SpotifyAuthService auth) {
    final isYtMusicLoggedIn = auth.credentials?.sapisid != null;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Column(
        children: [
          SwitchListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            title: const Text(
              'Auto-play next track',
              style: TextStyle(color: Colors.white),
            ),
            subtitle: Text(
              'Automatically play related tracks',
              style: TextStyle(color: Colors.grey[500], fontSize: 12),
            ),
            value: _autoPlay,
            activeColor: const Color(0xFF1DB954),
            onChanged: (value) async {
              setState(() => _autoPlay = value);
              await settingsService.setAutoPlay(value);
            },
          ),
          if (isYtMusicLoggedIn) ...[
            Divider(height: 1, color: Colors.white.withOpacity(0.1)),
            SwitchListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              secondary: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: _endlessPlayback
                      ? const LinearGradient(
                          colors: [Color(0xFFFF0000), Color(0xFFCC0000)],
                        )
                      : null,
                  color:
                      _endlessPlayback ? null : Colors.white.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.all_inclusive,
                    color: Colors.white, size: 20),
              ),
              title: const Text(
                'Endless Playback',
                style: TextStyle(color: Colors.white),
              ),
              subtitle: Text(
                'Auto-queue related songs from YT Music when queue ends',
                style: TextStyle(color: Colors.grey[500], fontSize: 12),
              ),
              value: _endlessPlayback,
              activeColor: const Color(0xFFFF0000),
              onChanged: (value) async {
                setState(() => _endlessPlayback = value);
                await settingsService.setEndlessPlayback(value);
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCacheCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Enable cache toggle
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Enable Audio Cache',
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
            subtitle: Text(
              'Cache streamed songs for faster playback',
              style: TextStyle(color: Colors.grey[500], fontSize: 12),
            ),
            value: _cacheEnabled,
            activeColor: Colors.green,
            onChanged: (value) async {
              setState(() => _cacheEnabled = value);
              await settingsService.setCacheEnabled(value);
            },
          ),

          const Divider(color: Colors.white24),

          // Cache size limit
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Cache Size Limit',
                  style: TextStyle(color: Colors.white, fontSize: 14),
                ),
                Text(
                  '$_cacheSizeLimitMB MB',
                  style: TextStyle(color: Colors.grey[400], fontSize: 14),
                ),
              ],
            ),
          ),
          Slider(
            value: _cacheSizeLimitMB.toDouble(),
            min: 100,
            max: 2000,
            divisions: 19,
            activeColor: Colors.green,
            inactiveColor: Colors.grey[700],
            label: '$_cacheSizeLimitMB MB',
            onChanged: (value) {
              HapticFeedback.selectionClick();
              setState(() => _cacheSizeLimitMB = value.round());
            },
            onChangeEnd: (value) async {
              await settingsService.setCacheSizeLimit(value.round());
            },
          ),

          const Divider(color: Colors.white24),

          // Current cache size
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Current Cache Size',
                  style: TextStyle(color: Colors.white, fontSize: 14),
                ),
                Text(
                  '${_currentCacheSizeMB.toStringAsFixed(1)} MB',
                  style: TextStyle(color: Colors.grey[400], fontSize: 14),
                ),
              ],
            ),
          ),

          const SizedBox(height: 8),

          // Clear cache button
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _currentCacheSizeMB > 0
                  ? () async {
                      await audioCacheService.clearCache();
                      final newSize = await audioCacheService.getCacheSizeMB();
                      setState(() => _currentCacheSizeMB = newSize);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Cache cleared!')),
                        );
                      }
                    }
                  : null,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Clear Cache'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red.withOpacity(0.2),
                foregroundColor: Colors.red[300],
                disabledBackgroundColor: Colors.grey[800],
                disabledForegroundColor: Colors.grey[500],
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStorageCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Download Path
          const Text(
            'Download Location',
            style: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: () async {
              String? selectedDirectory =
                  await FilePicker.platform.getDirectoryPath(
                dialogTitle: 'Choose Download Folder',
              );
              if (selectedDirectory != null) {
                await settingsService.setDownloadPath(selectedDirectory);
                setState(() => _downloadPath = selectedDirectory);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                        content:
                            Text('Download path set to: $selectedDirectory')),
                  );
                }
              }
            },
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.05),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.white.withOpacity(0.1)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.folder, color: Colors.amber, size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _downloadPath ?? 'Default (App Documents)',
                      style: TextStyle(color: Colors.grey[400], fontSize: 13),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Icon(Icons.edit, color: Colors.grey, size: 18),
                ],
              ),
            ),
          ),

          if (_downloadPath != null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () async {
                await settingsService.setDownloadPath(null);
                setState(() => _downloadPath = null);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Reset to default download path')),
                  );
                }
              },
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Reset to Default'),
              style: TextButton.styleFrom(
                foregroundColor: Colors.grey[500],
                padding: EdgeInsets.zero,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAboutCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.asset(
                  'assets/logo.png',
                  width: 48,
                  height: 48,
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(width: 16),
              const Text(
                'Ragam',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Version 1.0.0',
            style: TextStyle(color: Colors.grey[500], fontSize: 14),
          ),
          const SizedBox(height: 12),
          Text(
            'A beautiful music streaming app with YouTube and JioSaavn support.',
            style: TextStyle(color: Colors.grey[400], fontSize: 14),
          ),
        ],
      ),
    );
  }
}
