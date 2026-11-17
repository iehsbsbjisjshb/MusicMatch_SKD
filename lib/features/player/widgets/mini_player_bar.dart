// ============================================================
// КОМПАКТНЫЙ МИНИ-ПЛЕЕР
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';

import '../providers/player_provider.dart';

class MiniPlayerBar extends ConsumerWidget {
  const MiniPlayerBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playerState = ref.watch(playerProvider);

    if (!playerState.hasTrack) return const SizedBox.shrink();

    final track = playerState.currentTrack!;

    return GestureDetector(
      onTap: () => context.push('/player'),
      child: Container(
        height: 52,
        decoration: BoxDecoration(
          color: const Color(0xFF1E1E2E),
          border: const Border(
            top: BorderSide(color: Colors.white10, width: 0.5),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.2),
              blurRadius: 10,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: Column(
          children: [
            // Тонкая полоска прогресса
            LinearProgressIndicator(
              value: playerState.progress,
              backgroundColor: Colors.white10,
              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF7C4DFF)),
              minHeight: 2,
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        // Обложка трека
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: CachedNetworkImage(
                            imageUrl: track.thumbnailUrl ?? '',
                            width: 36,
                            height: 36,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => Container(
                              width: 36,
                              height: 36,
                              color: const Color(0xFF2D2D42),
                              child: const Icon(
                                Icons.music_note,
                                color: Colors.white38,
                                size: 18,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),

                        // Название и артист
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                track.title,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                track.artist,
                                style: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 11,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),

                        // Кнопки управления
                        IconButton(
                          iconSize: 20,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                          icon: const Icon(Icons.skip_previous, color: Colors.white70),
                          onPressed: () =>
                              ref.read(playerProvider.notifier).skipPrevious(),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          iconSize: 30,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                          icon: playerState.isLoading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  playerState.isPlaying
                                      ? Icons.pause_circle_filled
                                      : Icons.play_circle_filled,
                                  color: const Color(0xFF7C4DFF),
                                ),
                          onPressed: () =>
                              ref.read(playerProvider.notifier).togglePlayPause(),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          iconSize: 20,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                          icon: const Icon(Icons.skip_next, color: Colors.white70),
                          onPressed: () =>
                              ref.read(playerProvider.notifier).skipNext(),
                        ),
                        const SizedBox(width: 2),
                        IconButton(
                          iconSize: 18,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                          icon: Icon(
                            playerState.volume == 0
                                ? Icons.volume_off
                                : playerState.volume < 0.5
                                    ? Icons.volume_down
                                    : Icons.volume_up,
                            color: playerState.volume == 0 ? Colors.white38 : Colors.white70,
                          ),
                          tooltip: 'Громкость (${(playerState.volume * 100).round()}%)',
                          onPressed: () => _showVolumeSheet(context, ref),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showVolumeSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E2E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return Consumer(builder: (context, ref, _) {
          final state = ref.watch(playerProvider);
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Громкость музыки',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${(state.volume * 100).round()}%',
                      style: const TextStyle(
                        color: Color(0xFF7C4DFF),
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    IconButton(
                      icon: Icon(
                        state.volume == 0
                            ? Icons.volume_off
                            : state.volume < 0.5
                                ? Icons.volume_down
                                : Icons.volume_up,
                        color: state.volume == 0
                            ? Colors.white38
                            : const Color(0xFF7C4DFF),
                      ),
                      onPressed: () =>
                          ref.read(playerProvider.notifier).toggleMute(),
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: const SliderThemeData(
                          trackHeight: 3,
                          thumbShape:
                              RoundSliderThumbShape(enabledThumbRadius: 7),
                          thumbColor: Colors.white,
                          activeTrackColor: Color(0xFF7C4DFF),
                          inactiveTrackColor: Colors.white12,
                        ),
                        child: Slider(
                          value: state.volume.clamp(0.0, 1.0),
                          onChanged: (v) =>
                              ref.read(playerProvider.notifier).setVolume(v),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        });
      },
    );
  }
}
