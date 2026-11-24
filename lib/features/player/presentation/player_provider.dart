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
  final bool autoRadio;
  final bool isFetchingRadio;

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
    this.autoRadio = true,
    this.isFetchingRadio = false,
  });

  bool get hasTrack => currentTrack != null;

  double get progress =>
      duration.inMilliseconds > 0
          ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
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
    bool? autoRadio,
    bool? isFetchingRadio,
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
      autoRadio: autoRadio ?? this.autoRadio,
      isFetchingRadio: isFetchingRadio ?? this.isFetchingRadio,
    );
  }
}

final playerProvider = StateNotifierProvider<PlayerNotifier, PlayerState>(
  (ref) => PlayerNotifier(ref.watch(musicServiceProvider)),
);

class PlayerNotifier extends StateNotifier<PlayerState> {
  final MusicService _musicService;
  final AudioPlayer _player = AudioPlayer();

  PlayerNotifier(this._musicService)
      : super(
          PlayerState(
            autoRadio: Hive.isBoxOpen('user_prefs')
                ? (Hive.box('user_prefs').get('pref_auto_radio', defaultValue: true) as bool)
                : true,
          ),
        ) {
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
    final currentIndex = effectiveQueue.indexWhere((t) => t.id == track.id);
    if (prewarmNext && currentIndex >= 0 && currentIndex < effectiveQueue.length - 1) {
      final nextTrack = effectiveQueue[currentIndex + 1];
      if (nextTrack.youtubeId != null && nextTrack.youtubeId!.isNotEmpty) {
        _musicService.prewarm(nextTrack.youtubeId!);
      }
    }

    // Если это последний трек в очереди и включено «Радио по треку» — заранее подкидываем похожие
    if (state.autoRadio &&
        state.loopMode == LoopMode.off &&
        currentIndex >= 0 &&
        currentIndex >= effectiveQueue.length - 1) {
      _appendRadioTracks(track);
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
  int _currentQueueIndex() {
    final current = state.currentTrack;
    if (current == null || state.queue.isEmpty) return -1;
    final exactIdx = state.queue.indexOf(current);
    if (exactIdx >= 0) return exactIdx;
    return state.queue.indexWhere((t) => t.id == current.id);
  }

  Future<void> skipNext() async {
    final queue = state.queue;
    if (queue.isEmpty || state.currentTrack == null) return;
    final currentIndex = _currentQueueIndex();
    if (currentIndex >= 0 && currentIndex < queue.length - 1) {
      await play(queue[currentIndex + 1], queue: queue);
    } else if (state.loopMode == LoopMode.all && queue.isNotEmpty) {
      await play(queue.first, queue: queue);
    } else if (state.autoRadio && state.currentTrack != null) {
      final added = await _appendRadioTracks(state.currentTrack!);
      if (added.isNotEmpty) {
        await play(added.first, queue: state.queue);
      }
    }
  }

  /// Включает / выключает бесконечное автопродолжение («Радио по треку»).
  void toggleAutoRadio() {
    final next = !state.autoRadio;
    state = state.copyWith(autoRadio: next);
    if (Hive.isBoxOpen('user_prefs')) {
      Hive.box('user_prefs').put('pref_auto_radio', next);
    }
    if (next && state.currentTrack != null) {
      final idx = _currentQueueIndex();
      if (idx >= 0 && idx >= state.queue.length - 1) {
        _appendRadioTracks(state.currentTrack!);
      }
    }
  }

  Future<List<Track>> _appendRadioTracks(Track seed) async {
    if (state.isFetchingRadio) return const [];
    state = state.copyWith(isFetchingRadio: true);
    try {
      final existingIds = state.queue.map((t) => t.id).toSet();
      existingIds.add(seed.id);
      final radioTracks = await _musicService.getRadioTracks(
        seed,
        excludeIds: existingIds.toList(),
        limit: 5,
      );
      if (radioTracks.isEmpty) {
        state = state.copyWith(isFetchingRadio: false);
        return const [];
      }
      final currentQueueIds = state.queue.map((t) => t.id).toSet();
      final fresh =
          radioTracks.where((t) => !currentQueueIds.contains(t.id)).toList();
      if (fresh.isNotEmpty) {
        state = state.copyWith(
          queue: [...state.queue, ...fresh],
          isFetchingRadio: false,
        );
      } else {
        state = state.copyWith(isFetchingRadio: false);
      }
      return fresh;
    } catch (_) {
      state = state.copyWith(isFetchingRadio: false);
      return const [];
    }
  }

  Future<void> skipPrevious() async {
    if (state.currentTrack == null) return;
    // Если прошло больше 3 секунд — перемотать в начало
    if (state.position.inSeconds > 3) {
      await _player.seek(Duration.zero);
      return;
    }
    final queue = state.queue;
    final currentIndex = _currentQueueIndex();
    if (currentIndex > 0) {
      await play(queue[currentIndex - 1], queue: queue);
    } else {
      await _player.seek(Duration.zero);
    }
  }

  // -----------------------------------------------------------
  // Перемотка
  // -----------------------------------------------------------
  Future<void> seek(Duration position) async {
    final maxMs = state.duration.inMilliseconds;
    final clampedMs = maxMs > 0
        ? position.inMilliseconds.clamp(0, maxMs)
        : (position.inMilliseconds < 0 ? 0 : position.inMilliseconds);
    await _player.seek(Duration(milliseconds: clampedMs));
  }

  Future<void> seekBy(Duration delta) async {
    if (!state.hasTrack) return;
    await seek(state.position + delta);
  }

  // -----------------------------------------------------------
  // Управление очередью
  // -----------------------------------------------------------
  Future<void> playFromQueue(int index) async {
    if (index < 0 || index >= state.queue.length) return;
    await play(state.queue[index], queue: state.queue);
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= state.queue.length) return;
    final target = state.queue[index];
    if (state.currentTrack?.id == target.id) return;
    final updated = List<Track>.from(state.queue)..removeAt(index);
    state = state.copyWith(queue: updated);
  }

  void clearUpNext() {
    final current = state.currentTrack;
    if (current == null) {
      state = state.copyWith(queue: const []);
      return;
    }
    final idx = _currentQueueIndex();
    if (idx < 0) {
      state = state.copyWith(queue: [current]);
      return;
    }
    state = state.copyWith(queue: state.queue.sublist(0, idx + 1));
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
