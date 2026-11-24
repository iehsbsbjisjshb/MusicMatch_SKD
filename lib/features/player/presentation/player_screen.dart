// ============================================================
// ПОЛНОЭКРАННЫЙ ПЛЕЕР
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import 'player_provider.dart';
import 'liked_tracks_provider.dart';
import 'track_actions_sheet.dart';
import 'vinyl_disc_widget.dart';
import '../../../core/presentation/liquid_glass.dart';
import '../../../core/presentation/music_animations.dart';
import '../../../core/presentation/streaming_logos.dart';
import '../../../core/services/discord_service.dart';
import '../../../core/services/telegram_service.dart';

class PlayerScreen extends ConsumerWidget {
  const PlayerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerProvider);
    final track = state.currentTrack;

    if (track == null) {
      return const Scaffold(
        body: Center(child: Text('Ничего не играет')),
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_down, size: 32),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Сейчас играет',
          style: TextStyle(fontSize: 14, color: Colors.white60),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.download_outlined),
            tooltip: 'Скачать трек',
            onPressed: () => downloadTrack(context, ref, track),
          ),
          Consumer(
            builder: (ctx, tRef, _) {
              final videoId = track.youtubeId ?? track.id;
              final isSending = tRef.watch(telegramSendingIdsProvider).contains(videoId);
              final isSent = tRef.watch(telegramSentIdsProvider).contains(videoId);
              return IconButton(
                icon: isSending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF29B6F6),
                        ),
                      )
                    : Icon(
                        isSent ? Icons.check_circle_rounded : Icons.telegram,
                        color: isSent
                            ? const Color(0xFF10B981)
                            : const Color(0xFF29B6F6),
                      ),
                tooltip: 'Отправить в Telegram',
                onPressed: isSending
                    ? null
                    : () => tRef
                        .read(telegramServiceProvider)
                        .sendTrackToTelegram(context, tRef, track),
              );
            },
          ),
          Consumer(
            builder: (ctx, dRef, _) {
              final videoId = DiscordService.trackKey(track);
              final isSending =
                  dRef.watch(discordSendingIdsProvider).contains(videoId);
              final isSent =
                  dRef.watch(discordSentIdsProvider).contains(videoId);
              return IconButton(
                visualDensity: VisualDensity.compact,
                icon: isSending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: kDiscordBlurple,
                        ),
                      )
                    : Icon(
                        isSent
                            ? Icons.check_circle_rounded
                            : Icons.headset_mic_rounded,
                        color: isSent
                            ? const Color(0xFF10B981)
                            : kDiscordBlurple,
                        size: 22,
                      ),
                tooltip: 'Включить в Discord',
                onPressed: isSending
                    ? null
                    : () => dRef
                        .read(discordServiceProvider)
                        .playTrackWithUi(context, dRef, track),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.share_rounded),
            tooltip: 'Поделиться треком',
            onPressed: () => showShareTrackSheet(context, ref, track),
          ),
          IconButton(
            icon: const Icon(Icons.more_vert),
            onPressed: () => showTrackOptionsSheet(context, ref, track),
          ),
        ],
      ),
      body: LiquidBackground(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Обложка трека в виде реалистичного вращающегося винилового диска
                  Hero(
                    tag: 'track_cover_${track.id}',
                    child: VinylDiscWidget(
                      imageUrl: track.thumbnailUrl,
                      isPlaying: state.isPlaying,
                      size: 230,
                    ),
                  ),

                  const SizedBox(height: 18),

                  // Название и исполнитель
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              track.title,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                if (track.source == 'soundcloud') ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    margin: const EdgeInsets.only(right: 6),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFF5500).withValues(alpha: 0.25),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: const Color(0xFFFF5500).withValues(alpha: 0.6), width: 0.8),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        StreamingLogo(source: 'soundcloud', size: 12),
                                        SizedBox(width: 5),
                                        Text(
                                          'SoundCloud',
                                          style: TextStyle(
                                            color: Color(0xFFFF7733),
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ] else if (track.source == 'spotify') ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    margin: const EdgeInsets.only(right: 6),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF1DB954).withValues(alpha: 0.25),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: const Color(0xFF1DB954).withValues(alpha: 0.6), width: 0.8),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        StreamingLogo(source: 'spotify', size: 12),
                                        SizedBox(width: 5),
                                        Text(
                                          'Spotify',
                                          style: TextStyle(
                                            color: Color(0xFF1ED760),
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ] else if (track.source == 'anime') ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    margin: const EdgeInsets.only(right: 6),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFF4D9D).withValues(alpha: 0.25),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: const Color(0xFFFF4D9D).withValues(alpha: 0.6), width: 0.8),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        StreamingLogo(source: 'anime', size: 12),
                                        SizedBox(width: 5),
                                        Text(
                                          'Аниме OP',
                                          style: TextStyle(
                                            color: Color(0xFFFF66B2),
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ] else ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    margin: const EdgeInsets.only(right: 6),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFF0000).withValues(alpha: 0.2),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: const Color(0xFFFF3333).withValues(alpha: 0.5), width: 0.8),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        StreamingLogo(source: 'youtube', size: 12),
                                        SizedBox(width: 5),
                                        Text(
                                          'YouTube Music',
                                          style: TextStyle(
                                            color: Color(0xFFFF5555),
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                Expanded(
                                  child: Text(
                                    track.artist,
                                    style: const TextStyle(
                                      color: Colors.white60,
                                      fontSize: 13,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Consumer(
                        builder: (ctx, cRef, _) {
                          final isLiked = cRef.watch(
                            likedTracksProvider.select((s) => s.isTrackLiked(track)),
                          );
                          return AnimatedLikeButton(
                            isLiked: isLiked,
                            iconSize: 24,
                            onPressed: () => cRef
                                .read(likedTracksProvider.notifier)
                                .toggleLike(track),
                          );
                        },
                      ),
                    ],
                  ),

                  const SizedBox(height: 12),

                  // Прогресс-бар
                  SliderTheme(
                    data: SliderThemeData(
                      trackHeight: 3,
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                      thumbColor: Colors.white,
                      activeTrackColor: const Color(0xFF7C4DFF),
                      inactiveTrackColor: Colors.white24,
                      overlayColor: const Color(0xFF7C4DFF).withOpacity(0.2),
                    ),
                    child: Slider(
                      value: state.progress.clamp(0.0, 1.0),
                      onChanged: (value) {
                        final newPosition = Duration(
                          milliseconds:
                              (state.duration.inMilliseconds * value).round(),
                        );
                        ref.read(playerProvider.notifier).seek(newPosition);
                      },
                    ),
                  ),

                  // Время
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _formatDuration(state.position),
                        style: const TextStyle(color: Colors.white54, fontSize: 11),
                      ),
                      Text(
                        _formatDuration(state.duration),
                        style: const TextStyle(color: Colors.white54, fontSize: 11),
                      ),
                    ],
                  ),

                  const SizedBox(height: 14),

                  // Управление воспроизведением
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      // Перемешать
                      IconButton(
                        icon: Icon(
                          Icons.shuffle,
                          color: state.isShuffled
                              ? const Color(0xFF00E5FF)
                              : Colors.white54,
                          size: 20,
                        ),
                        onPressed: () =>
                            ref.read(playerProvider.notifier).toggleShuffle(),
                      ),

                      // Назад
                      IconButton(
                        icon: const Icon(
                          Icons.skip_previous_rounded,
                          color: Colors.white,
                          size: 32,
                        ),
                        onPressed: () =>
                            ref.read(playerProvider.notifier).skipPrevious(),
                      ),

                      // Play/Pause (Светящийся жидкий диск)
                      GestureDetector(
                        onTap: () =>
                            ref.read(playerProvider.notifier).togglePlayPause(),
                        child: Container(
                          width: 58,
                          height: 58,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF7C4DFF), Color(0xFF00E5FF)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF7C4DFF).withOpacity(0.45),
                                blurRadius: 18,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                          child: state.isLoading
                              ? const Padding(
                                  padding: EdgeInsets.all(16),
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(
                                  state.isPlaying ? Icons.pause : Icons.play_arrow,
                                  color: Colors.white,
                                  size: 32,
                                ),
                        ),
                      ),

                      // Вперёд
                      IconButton(
                        icon: const Icon(
                          Icons.skip_next_rounded,
                          color: Colors.white,
                          size: 32,
                        ),
                        onPressed: () =>
                            ref.read(playerProvider.notifier).skipNext(),
                      ),

                      // Повтор
                      IconButton(
                        icon: Icon(
                          state.loopMode == LoopMode.one
                              ? Icons.repeat_one
                              : Icons.repeat,
                          color: state.loopMode != LoopMode.off
                              ? const Color(0xFF00E5FF)
                              : Colors.white54,
                          size: 20,
                        ),
                        onPressed: () =>
                            ref.read(playerProvider.notifier).cycleLoopMode(),
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),

                  // Регулятор громкости (Liquid Glass)
                  LiquidGlassContainer(
                    borderRadius: 16,
                    blur: 16,
                    opacity: 0.55,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    child: Row(
                      children: [
                        IconButton(
                          icon: Icon(
                            state.volume == 0
                                ? Icons.volume_off
                                : state.volume < 0.5
                                    ? Icons.volume_down
                                    : Icons.volume_up,
                            color: state.volume == 0 ? Colors.white38 : const Color(0xFF00E5FF),
                            size: 22,
                          ),
                          tooltip: state.volume == 0 ? 'Включить звук' : 'Выключить звук',
                          onPressed: () => ref.read(playerProvider.notifier).toggleMute(),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderThemeData(
                              trackHeight: 3,
                              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                              thumbColor: Colors.white,
                              activeTrackColor: const Color(0xFF00E5FF),
                              inactiveTrackColor: Colors.white12,
                              overlayColor: const Color(0xFF00E5FF).withOpacity(0.2),
                            ),
                            child: Slider(
                              value: state.volume.clamp(0.0, 1.0),
                              onChanged: (val) {
                                ref.read(playerProvider.notifier).setVolume(val);
                              },
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 38,
                          child: Text(
                            '${(state.volume * 100).round()}%',
                            style: const TextStyle(color: Colors.white54, fontSize: 11),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // Жанры трека (Liquid Glass Chips)
                  if (track.genres.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      children: track.genres
                          .take(3)
                          .map(
                            (g) => Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.08),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.white.withOpacity(0.12)),
                              ),
                              child: Text(
                                g,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}
