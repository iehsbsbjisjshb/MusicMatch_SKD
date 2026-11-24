// ============================================================
// ОЧЕРЕДЬ ВОСПРОИЗВЕДЕНИЯ (Bottom Sheet + Desktop Panel)
// ============================================================

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;

import '../../../core/domain/track.dart';
import 'player_provider.dart';

/// Открывает шторку очереди воспроизведения поверх навигации.
void showPlayerQueueSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final maxHeight = MediaQuery.sizeOf(ctx).height * 0.72;
      return Container(
        constraints: BoxConstraints(maxHeight: maxHeight, maxWidth: 600),
        decoration: BoxDecoration(
          color: const Color(0xFF141225),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.12),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.6),
              blurRadius: 32,
              offset: const Offset(0, -8),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 8),
              const Expanded(
                child: PlayerQueuePanel(isSheet: true),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Панель очереди воспроизведения (используется и в шторке, и в desktop-плеере).
class PlayerQueuePanel extends ConsumerWidget {
  final bool isSheet;

  const PlayerQueuePanel({super.key, this.isSheet = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerProvider);
    final currentTrack = state.currentTrack;
    final queue = state.queue;

    final currentIdx = currentTrack == null
        ? -1
        : queue.indexWhere((t) => t.id == currentTrack.id);

    final upNextIndices = <int>[];
    if (currentIdx >= 0) {
      for (var i = currentIdx + 1; i < queue.length; i++) {
        upNextIndices.add(i);
      }
    } else {
      for (var i = 0; i < queue.length; i++) {
        upNextIndices.add(i);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Заголовок + быстрые кнопки
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 12, 10),
          child: Row(
            children: [
              const Icon(
                Icons.queue_music_rounded,
                color: Color(0xFF00E5FF),
                size: 20,
              ),
              const SizedBox(width: 8),
              const Text(
                'Очередь',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${queue.length}',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Перемешать',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.shuffle_rounded,
                  size: 19,
                  color: state.isShuffled
                      ? const Color(0xFF00E5FF)
                      : Colors.white54,
                ),
                onPressed: () =>
                    ref.read(playerProvider.notifier).toggleShuffle(),
              ),
              IconButton(
                tooltip: 'Повтор',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  state.loopMode == LoopMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  size: 19,
                  color: state.loopMode != LoopMode.off
                      ? const Color(0xFF00E5FF)
                      : Colors.white54,
                ),
                onPressed: () =>
                    ref.read(playerProvider.notifier).cycleLoopMode(),
              ),
              if (upNextIndices.isNotEmpty)
                TextButton(
                  onPressed: () =>
                      ref.read(playerProvider.notifier).clearUpNext(),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white54,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 32),
                  ),
                  child: const Text(
                    'Очистить',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
            ],
          ),
        ),

        Divider(height: 1, color: Colors.white.withValues(alpha: 0.07)),

        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
            children: [
              if (currentTrack != null) ...[
                const Padding(
                  padding: EdgeInsets.only(left: 6, bottom: 8),
                  child: Text(
                    'СЕЙЧАС ИГРАЕТ',
                    style: TextStyle(
                      color: Colors.white38,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
                _QueueTrackTile(
                  track: currentTrack,
                  isCurrent: true,
                  isPlaying: state.isPlaying,
                  onTap: () =>
                      ref.read(playerProvider.notifier).togglePlayPause(),
                ),
                const SizedBox(height: 16),
              ],

              Padding(
                padding: const EdgeInsets.only(left: 6, bottom: 8),
                child: Text(
                  upNextIndices.isEmpty
                      ? 'ДАЛЕЕ В ОЧЕРЕДИ'
                      : 'ДАЛЕЕ В ОЧЕРЕДИ (${upNextIndices.length})',
                  style: const TextStyle(
                    color: Colors.white38,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.1,
                  ),
                ),
              ),

              if (upNextIndices.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 28,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.03),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.06),
                    ),
                  ),
                  child: const Column(
                    children: [
                      Icon(
                        Icons.playlist_play_rounded,
                        color: Colors.white24,
                        size: 32,
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Дальше в очереди пусто',
                        style: TextStyle(
                          color: Colors.white60,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Добавляйте треки через меню «⋮» → «В очередь»',
                        style: TextStyle(color: Colors.white38, fontSize: 11),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                )
              else
                ...upNextIndices.map((idx) {
                  final track = queue[idx];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: _QueueTrackTile(
                      track: track,
                      isCurrent: false,
                      isPlaying: false,
                      onTap: () =>
                          ref.read(playerProvider.notifier).playFromQueue(idx),
                      onRemove: () =>
                          ref.read(playerProvider.notifier).removeFromQueue(idx),
                    ),
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }
}

class _QueueTrackTile extends StatelessWidget {
  final Track track;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  const _QueueTrackTile({
    required this.track,
    required this.isCurrent,
    required this.isPlaying,
    required this.onTap,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isCurrent
          ? const Color(0xFF7C4DFF).withValues(alpha: 0.16)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        hoverColor: Colors.white.withValues(alpha: 0.06),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: isCurrent
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0xFF7C4DFF).withValues(alpha: 0.45),
                  ),
                )
              : null,
          child: Row(
            children: [
              // Обложка
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: SizedBox(
                  width: 42,
                  height: 42,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (track.thumbnailUrl != null &&
                          track.thumbnailUrl!.isNotEmpty)
                        CachedNetworkImage(
                          imageUrl: track.thumbnailUrl!,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => _coverFallback(),
                        )
                      else
                        _coverFallback(),
                      if (isCurrent)
                        Container(
                          color: Colors.black.withValues(alpha: 0.42),
                          child: Icon(
                            isPlaying
                                ? Icons.graphic_eq_rounded
                                : Icons.pause_rounded,
                            color: const Color(0xFF00E5FF),
                            size: 20,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // Название и артист
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      style: TextStyle(
                        color: isCurrent
                            ? const Color(0xFF00E5FF)
                            : Colors.white,
                        fontSize: 13.5,
                        fontWeight:
                            isCurrent ? FontWeight.w700 : FontWeight.w500,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      track.artist,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 11.5,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),

              if (onRemove != null)
                IconButton(
                  icon: const Icon(
                    Icons.close_rounded,
                    color: Colors.white38,
                    size: 18,
                  ),
                  tooltip: 'Убрать из очереди',
                  visualDensity: VisualDensity.compact,
                  onPressed: onRemove,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _coverFallback() {
    return Container(
      color: const Color(0xFF1F1D36),
      child: const Icon(Icons.music_note_rounded, color: Colors.white30, size: 20),
    );
  }
}
