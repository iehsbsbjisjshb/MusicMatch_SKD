// ============================================================
// ПРОВАЙДЕР АУДИО-ПЛЕЕРА
// Управляет воспроизведением, очередью, громкостью
// ============================================================

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../../../core/domain/track.dart';
import '../../../core/services/music_service.dart';

// Состояние плеера
class PlayerState {
  final Track? currentTrack;
  final List<Track> queue;
  final bool isPlaying;
  final bool isLoading;
  final Duration position;
  final Duration duration;
  final double volume;
  final LoopMode loopMode;
  final bool isShuffled;

  const PlayerState({
    this.currentTrack,
    this.queue = const [],
    this.isPlaying = false,
    this.isLoading = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.volume = 1.0,
    this.loopMode = LoopMode.off,
    this.isShuffled = false,
  });

  bool get hasTrack => currentTrack != null;

  double get progress =>
      duration.inMilliseconds > 0
          ? position.inMilliseconds / duration.inMilliseconds
          : 0.0;

  PlayerState copyWith({
    Track? currentTrack,
    bool clearTrack = false,
    List<Track>? queue,
    bool? isPlaying,
    bool? isLoading,
    Duration? position,
    Duration? duration,
    double? volume,
    LoopMode? loopMode,
    bool? isShuffled,
  }) {
    return PlayerState(
      currentTrack: clearTrack ? null : (currentTrack ?? this.currentTrack),
      queue: queue ?? this.queue,
      isPlaying: isPlaying ?? this.isPlaying,
      isLoading: isLoading ?? this.isLoading,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      volume: volume ?? this.volume,
      loopMode: loopMode ?? this.loopMode,
      isShuffled: isShuffled ?? this.isShuffled,
    );
  }
}

final playerProvider = StateNotifierProvider<PlayerNotifier, PlayerState>(
  (ref) => PlayerNotifier(ref.watch(musicServiceProvider)),
);

class PlayerNotifier extends StateNotifier<PlayerState> {
  final MusicService _musicService;
  final AudioPlayer _player = AudioPlayer();

  PlayerNotifier(this._musicService) : super(const PlayerState()) {
    _initListeners();
  }

  void _initListeners() {
    // Слушаем позицию
    _player.positionStream.listen((pos) {
      state = state.copyWith(position: pos);
    });

    // Слушаем длительность
    _player.durationStream.listen((dur) {
      if (dur != null) state = state.copyWith(duration: dur);
    });

    // Слушаем уровень громкости
    _player.volumeStream.listen((vol) {
      state = state.copyWith(volume: vol);
    });

    // Слушаем статус воспроизведения
    _player.playerStateStream.listen((playerState) {
      state = state.copyWith(
        isPlaying: playerState.playing,
        isLoading: playerState.processingState == ProcessingState.loading ||
            playerState.processingState == ProcessingState.buffering,
      );

      // Автоматически переключаем на следующий (если включено в настройках)
      if (playerState.processingState == ProcessingState.completed) {
        final autoPlay = Hive.isBoxOpen('user_prefs')
            ? (Hive.box('user_prefs').get('pref_auto_play', defaultValue: true) as bool)
            : true;
        if (autoPlay) {
          skipNext();
        }
      }
    });
  }

  // -----------------------------------------------------------
  // Воспроизвести трек
  // -----------------------------------------------------------
  Future<void> play(Track track, {List<Track>? queue}) async {
    final effectiveQueue = queue ?? state.queue;
    state = state.copyWith(
      currentTrack: track,
      isLoading: true,
      queue: effectiveQueue,
    );

    // Сразу в фоне прогреваем следующий трек в очереди (если разрешено в настройках)
    final prewarmNext = Hive.isBoxOpen('user_prefs')
        ? (Hive.box('user_prefs').get('pref_prewarm_next', defaultValue: true) as bool)
        : true;
    final currentIndex = effectiveQueue.indexOf(track);
    if (prewarmNext && currentIndex >= 0 && currentIndex < effectiveQueue.length - 1) {
      final nextTrack = effectiveQueue[currentIndex + 1];
      if (nextTrack.youtubeId != null && nextTrack.youtubeId!.isNotEmpty) {
        _musicService.prewarm(nextTrack.youtubeId!);
      }
    }

    try {
      // Фиксируем прослушанного исполнителя в музыкальном профиле для знакомств
      final token = Hive.isBoxOpen('user_prefs')
          ? (Hive.box('user_prefs').get('token') as String? ?? '')
          : '';
      if (token.isNotEmpty) {
        _musicService.reportListen(
          artist: track.artist,
          genres: track.genres,
          token: token,
        );
      }

      final streamUrl = _musicService.getStreamProxyUrl(
        track.youtubeId!,
        title: track.title,
        artist: track.artist,
      );
      final setUrlFuture = _player.setAudioSource(
        AudioSource.uri(
          Uri.parse(streamUrl),
          tag: MediaItem(
            id: track.id,
            album: 'MusicMatch',
            title: track.title,
            artist: track.artist,
            artUri: track.thumbnailUrl != null
                ? Uri.tryParse(track.thumbnailUrl!)
                : null,
          ),
        ),
      );
      // Немедленно переводим плеер в статус воспроизведения без ожидания
      _player.play();
      await setUrlFuture;
    } catch (e) {
      state = state.copyWith(isLoading: false);
      rethrow;
    }
  }

  // -----------------------------------------------------------
  // Пауза / Воспроизведение
  // -----------------------------------------------------------
  Future<void> togglePlayPause() async {
    if (_player.playing) {
      await _player.pause();
    } else {
      await _player.play();
    }
  }

  // -----------------------------------------------------------
  // Следующий / Предыдущий трек
  // -----------------------------------------------------------
  Future<void> skipNext() async {
    final queue = state.queue;
    final currentIndex = queue.indexOf(state.currentTrack!);
    if (currentIndex < queue.length - 1) {
      await play(queue[currentIndex + 1], queue: queue);
    }
  }

  Future<void> skipPrevious() async {
    // Если прошло больше 3 секунд — перемотать в начало
    if (state.position.inSeconds > 3) {
      await _player.seek(Duration.zero);
      return;
    }
    final queue = state.queue;
    final currentIndex = queue.indexOf(state.currentTrack!);
    if (currentIndex > 0) {
      await play(queue[currentIndex - 1], queue: queue);
    }
  }

  // -----------------------------------------------------------
  // Перемотка
  // -----------------------------------------------------------
  Future<void> seek(Duration position) async {
    await _player.seek(position);
  }

  // -----------------------------------------------------------
  // Воспроизвести список треков в перемешанном порядке
  // -----------------------------------------------------------
  Future<void> playShuffled(List<Track> tracks) async {
    if (tracks.isEmpty) return;
    final shuffled = List<Track>.from(tracks)..shuffle();
    await play(shuffled.first, queue: shuffled);
  }

  // -----------------------------------------------------------
  // Добавить трек в очередь
  // -----------------------------------------------------------
  bool addToQueue(Track track) {
    if (state.queue.any((t) => t.id == track.id)) {
      return false;
    }
    state = state.copyWith(queue: [...state.queue, track]);
    return true;
  }

  // -----------------------------------------------------------
  // Переключение режима повтора
  // -----------------------------------------------------------
  Future<void> cycleLoopMode() async {
    final next = switch (state.loopMode) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.off,
    };
    await _player.setLoopMode(next);
    state = state.copyWith(loopMode: next);
  }

  // -----------------------------------------------------------
  // Перемешать очередь
  // -----------------------------------------------------------
  Future<void> toggleShuffle() async {
    await _player.setShuffleModeEnabled(!state.isShuffled);
    state = state.copyWith(isShuffled: !state.isShuffled);
  }

  double _lastNonZeroVolume = 1.0;

  // -----------------------------------------------------------
  // Регулирование громкости (0.0 .. 1.0)
  // -----------------------------------------------------------
  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    if (clamped > 0.0) {
      _lastNonZeroVolume = clamped;
    }
    await _player.setVolume(clamped);
    state = state.copyWith(volume: clamped);
  }

  // -----------------------------------------------------------
  // Включение / выключение звука (Mute)
  // -----------------------------------------------------------
  Future<void> toggleMute() async {
    if (state.volume > 0.0) {
      _lastNonZeroVolume = state.volume;
      await setVolume(0.0);
    } else {
      await setVolume(_lastNonZeroVolume > 0.0 ? _lastNonZeroVolume : 1.0);
    }
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }
}
