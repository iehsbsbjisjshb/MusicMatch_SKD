// ============================================================
// КОМПАКТНЫЙ МИНИ-ПЛЕЕР
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'liked_tracks_provider.dart';
import 'player_provider.dart';
import 'vinyl_disc_widget.dart';
import '../../../core/presentation/liquid_glass.dart';

class MiniPlayerBar extends ConsumerWidget {
  const MiniPlayerBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playerState = ref.watch(playerProvider);

    if (!playerState.hasTrack) return const SizedBox.shrink();

    final track = playerState.currentTrack!;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: LiquidGlassContainer(
            height: 54,
            borderRadius: 18,
            blur: 20,
            opacity: 0.82,
            tintColor: const Color(0xFF141226),
            padding: EdgeInsets.zero,
            onTap: () => context.push('/player'),
            child: Column(
              children: [
                // Тонкая полоска прогресса
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
                  child: LinearProgressIndicator(
                    value: playerState.progress,
                    backgroundColor: Colors.white.withOpacity(0.06),
                    valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF7C4DFF)),
                    minHeight: 2.5,
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        // Обложка трека в виде вращающегося винилового мини-диска
                        VinylDiscWidget(
                          imageUrl: track.thumbnailUrl,
                          isPlaying: playerState.isPlaying,
                          size: 38,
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
                        Consumer(
                          builder: (ctx, cRef, _) {
                            final isLiked = cRef.watch(
                              likedTracksProvider.select((s) => s.isTrackLiked(track)),
                            );
                            return IconButton(
                              iconSize: 18,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 28, minHeight: 32),
                              tooltip: isLiked ? 'Убрать из любимых' : 'Нравится',
                              icon: Icon(
                                isLiked ? Icons.favorite : Icons.favorite_border,
                                color: isLiked ? Colors.pinkAccent : Colors.white54,
                              ),
                              onPressed: () => cRef
                                  .read(likedTracksProvider.notifier)
                                  .toggleLike(track),
                            );
                          },
                        ),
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
              ],
            ),
          ),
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
