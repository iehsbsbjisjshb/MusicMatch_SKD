// ============================================================
// ПРОВАЙДЕРЫ ПЛЕЙЛИСТОВ И ЛАЙКОВ
// ============================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/models/playlist.dart';
import '../../../core/models/track.dart';
import '../../../core/services/music_service.dart';
import '../../../core/services/auth_service.dart';

// -----------------------------------------------------------
// Набор ID понравившихся треков для мгновенной O(1) проверки
// -----------------------------------------------------------
final likedTracksProvider = StateNotifierProvider<LikedTracksNotifier, Set<String>>((ref) {
  final musicService = ref.watch(musicServiceProvider);
  final user = ref.watch(authUserProvider);
  return LikedTracksNotifier(musicService, user?.userId, ref);
});

class LikedTracksNotifier extends StateNotifier<Set<String>> {
  final MusicService _musicService;
  final String? _userId;
  final Ref _ref;

  LikedTracksNotifier(this._musicService, this._userId, this._ref) : super(const {}) {
    if (_userId != null && _userId!.isNotEmpty) {
      loadLikedTrackIds();
    }
  }

  Future<void> loadLikedTrackIds() async {
    try {
      final ids = await _musicService.getLikedTrackIds();
      state = ids;
    } catch (_) {}
  }

  bool isLiked(String trackId) => state.contains(trackId);

  Future<bool> toggleLike(Track track) async {
    final trackId = track.id;
    final wasLiked = state.contains(trackId);
    final optimistic = Set<String>.from(state);

    if (wasLiked) {
      optimistic.remove(trackId);
    } else {
      optimistic.add(trackId);
    }
    state = optimistic;

    try {
      final serverLiked = await _musicService.toggleLike(track);
      final synced = Set<String>.from(state);
      if (serverLiked) {
        synced.add(trackId);
      } else {
        synced.remove(trackId);
      }
      state = synced;

      // Обновляем список плейлистов, чтобы на плейлисте «Понравившиеся треки» обновился счетчик
      _ref.read(playlistsProvider.notifier).refresh();

      return serverLiked;
    } catch (_) {
      // Откат оптимистичного обновления в случае ошибки сети
      final rollback = Set<String>.from(state);
      if (wasLiked) {
        rollback.add(trackId);
      } else {
        rollback.remove(trackId);
      }
      state = rollback;
      return wasLiked;
    }
  }
}

// -----------------------------------------------------------
// Провайдер списка плейлистов пользователя
// -----------------------------------------------------------
final playlistsProvider = StateNotifierProvider<PlaylistsNotifier, AsyncValue<List<Playlist>>>((ref) {
  final musicService = ref.watch(musicServiceProvider);
  final user = ref.watch(authUserProvider);
  return PlaylistsNotifier(musicService, user?.userId);
});

class PlaylistsNotifier extends StateNotifier<AsyncValue<List<Playlist>>> {
  final MusicService _musicService;
  final String? _userId;

  PlaylistsNotifier(this._musicService, this._userId) : super(const AsyncValue.loading()) {
    if (_userId != null && _userId!.isNotEmpty) {
      loadPlaylists();
    } else {
      state = const AsyncValue.data([]);
    }
  }

  Future<void> loadPlaylists() async {
    try {
      state = const AsyncValue.loading();
      final list = await _musicService.getPlaylists();
      state = AsyncValue.data(list);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> refresh() async {
    try {
      final list = await _musicService.getPlaylists();
      state = AsyncValue.data(list);
    } catch (_) {}
  }

  Future<Playlist> createPlaylist(String title, {String? description}) async {
    final playlist = await _musicService.createPlaylist(title, description: description);
    final current = state.value ?? [];
    state = AsyncValue.data([...current, playlist]);
    return playlist;
  }

  Future<void> deletePlaylist(String playlistId) async {
    await _musicService.deletePlaylist(playlistId);
    final current = state.value ?? [];
    state = AsyncValue.data(current.where((p) => p.id != playlistId).toList());
  }
}
