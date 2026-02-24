import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'services/spotify_auth_service.dart';
import 'services/spotify_gql_service.dart';
import 'services/audio_player_service.dart';
import 'services/youtube_service.dart';
import 'services/ytmusic_service.dart';

/// Spotify Auth Service Provider
final authServiceProvider = Provider<SpotifyAuthService>((ref) {
  final service = SpotifyAuthService();
  ref.onDispose(() => service.dispose());
  return service;
});

/// Spotify GraphQL API Provider
final spotifyGqlProvider = Provider<SpotifyGqlService>((ref) {
  final auth = ref.watch(authServiceProvider);
  return SpotifyGqlService(auth);
});

/// YouTube Service Provider
final youtubeServiceProvider = Provider<YouTubeService>((ref) {
  final service = YouTubeService();
  ref.onDispose(() => service.dispose());
  return service;
});

/// YouTube Music API Provider
final ytMusicServiceProvider = Provider<YTMusicService>((ref) {
  return YTMusicService();
});

/// Audio Player Provider - ChangeNotifier for reactive UI updates
final audioPlayerProvider = ChangeNotifierProvider<AudioPlayerService>((ref) {
  return getAudioPlayerService();
});

/// Auth State Provider - reactive auth state
final isAuthenticatedProvider = StreamProvider<bool>((ref) {
  final auth = ref.watch(authServiceProvider);
  return auth.authStateStream.map((state) =>
      state == 'login' || state == 'recovered' || state == 'refreshed');
});
