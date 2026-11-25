import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/domain/track.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/music_service.dart';

class LikedTracksState {
  final List<Track> tracks;
  final Set<String> likedIds;
  final bool isLoading;

  const LikedTracksState({
    this.tracks = const [],
    this.likedIds = const {},
    this.isLoading = false,
  });

  bool isLiked(String trackId) =>
      trackId.isNotEmpty && likedIds.contains(trackId);

  bool isTrackLiked(Track track) {
    if (track.id.isNotEmpty && likedIds.contains(track.id)) return true;
    final yid = track.youtubeId ?? '';
    return yid.isNotEmpty && likedIds.contains(yid);
  }

  LikedTracksState copyWith({
    List<Track>? tracks,
    Set<String>? likedIds,
    bool? isLoading,
  }) {
    return LikedTracksState(
      tracks: tracks ?? this.tracks,
      likedIds: likedIds ?? this.likedIds,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

final likedTracksProvider =
    StateNotifierProvider<LikedTracksNotifier, LikedTracksState>((ref) {
  final musicService = ref.watch(musicServiceProvider);
  final user = ref.watch(authUserProvider);
  return LikedTracksNotifier(musicService, user);
});

class LikedTracksNotifier extends StateNotifier<LikedTracksState> {
  final MusicService _musicService;
  final AuthUser? _user;
  int _mutationVersion = 0;
  final Set<String> _inFlightTracks = {};
  final Map<String, DateTime> _lastToggleAt = {};

  LikedTracksNotifier(this._musicService, this._user)
      : super(const LikedTracksState()) {
    _loadCached();
    refresh();
  }

  String get _cacheKey => 'liked_tracks_${_user?.userId ?? 'guest'}';

  String get _token {
    final user = _user;
    if (user != null && user.token.isNotEmpty) return user.token;
    if (Hive.isBoxOpen('user_prefs')) {
      return Hive.box('user_prefs').get('token') as String? ?? '';
    }
    return '';
  }

  Set<String> _buildIdSet(List<Track> tracks) {
    final ids = <String>{};
    for (final t in tracks) {
      if (t.id.isNotEmpty) ids.add(t.id);
      if (t.youtubeId != null && t.youtubeId!.isNotEmpty) {
        ids.add(t.youtubeId!);
      }
    }
    return ids;
  }

  void _loadCached() {
    try {
      if (!Hive.isBoxOpen('user_prefs')) return;
      final raw = Hive.box('user_prefs').get(_cacheKey);
      if (raw is String && raw.isNotEmpty) {
        final decoded = json.decode(raw);
        if (decoded is List) {
          final parsed = decoded
              .whereType<Map>()
              .map((m) => Track.fromBackendJson(Map<String, dynamic>.from(m))
                  .copyWith(isLiked: true))
              .where((t) => t.id.isNotEmpty)
              .toList();
          state = state.copyWith(
            tracks: parsed,
            likedIds: _buildIdSet(parsed),
          );
        }
      }
    } catch (_) {}
  }

  void _saveCached(List<Track> tracks) {
    try {
      if (!Hive.isBoxOpen('user_prefs')) return;
      final encoded = json.encode(tracks.map((t) => t.toJson()).toList());
      Hive.box('user_prefs').put(_cacheKey, encoded);
    } catch (_) {}
  }

  Future<void> refresh() async {
    final token = _token;
    if (token.isEmpty) return;
    final startVersion = _mutationVersion;
    state = state.copyWith(isLoading: true);
    final serverTracks = await _musicService.getLikedTracks(token);
    if (!mounted) return;
    // Не затираем оптимистичный лайк пользователя устаревшим ответом refresh()
    if (_mutationVersion != startVersion) {
      state = state.copyWith(isLoading: false);
      return;
    }
    if (serverTracks != null) {
      state = state.copyWith(
        tracks: serverTracks,
        likedIds: _buildIdSet(serverTracks),
        isLoading: false,
      );
      _saveCached(serverTracks);
    } else {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<bool> toggleLike(Track track) async {
    final key = track.id.isNotEmpty ? track.id : (track.youtubeId ?? '');
    if (key.isEmpty) return false;
    final normalized = track.id.isNotEmpty ? track : track.copyWith(id: key);

    final currentlyLiked = state.isTrackLiked(normalized);
    final now = DateTime.now();
    final last = _lastToggleAt[key];
    if (_inFlightTracks.contains(key) ||
        (last != null && now.difference(last) < const Duration(milliseconds: 200))) {
      return currentlyLiked;
    }
    _lastToggleAt[key] = now;
    _inFlightTracks.add(key);

    try {
      _mutationVersion++;
      final localVersion = _mutationVersion;
      final nextLiked = !currentlyLiked;

      final updatedTracks = List<Track>.from(state.tracks);
      updatedTracks.removeWhere(
        (t) =>
            t.id == normalized.id ||
            (normalized.youtubeId != null &&
                normalized.youtubeId!.isNotEmpty &&
                (t.id == normalized.youtubeId || t.youtubeId == normalized.youtubeId)),
      );
      if (nextLiked) {
        updatedTracks.insert(0, normalized.copyWith(isLiked: true));
      }

      state = state.copyWith(
        tracks: updatedTracks,
        likedIds: _buildIdSet(updatedTracks),
      );
      _saveCached(updatedTracks);

      final token = _token;
      if (token.isNotEmpty) {
        final confirmed = await _musicService.toggleLikeTrack(
          normalized,
          token,
          liked: nextLiked,
        );
        if (confirmed != null &&
            confirmed != nextLiked &&
            mounted &&
            _mutationVersion == localVersion) {
          await refresh();
          return confirmed;
        }
      }
      return nextLiked;
    } finally {
      _inFlightTracks.remove(key);
    }
  }
}
