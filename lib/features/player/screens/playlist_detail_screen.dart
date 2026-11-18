// ============================================================
// ЭКРАН СОДЕРЖИМОГО ПЛЕЙЛИСТА
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../../core/models/playlist.dart';
import '../../../core/models/track.dart';
import '../../../core/services/music_service.dart';
import '../../../core/widgets/liquid_glass.dart';
import '../providers/player_provider.dart';
import '../providers/playlists_provider.dart';

class PlaylistDetailScreen extends ConsumerStatefulWidget {
  final String playlistId;
  final String title;
  final bool isSystem;

  const PlaylistDetailScreen({
    super.key,
    required this.playlistId,
    required this.title,
    this.isSystem = false,
  });

  @override
  ConsumerState<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends ConsumerState<PlaylistDetailScreen> {
  late Future<PlaylistDetail> _detailFuture;

  @override
  void initState() {
    super.initState();
    _loadDetails();
  }

  void _loadDetails() {
    _detailFuture = ref.read(musicServiceProvider).getPlaylistDetails(widget.playlistId);
  }

  Future<void> _removeTrack(String trackId) async {
    try {
      await ref.read(musicServiceProvider).removeTrackFromPlaylist(widget.playlistId, trackId);
      setState(() {
        _loadDetails();
      });
      ref.read(playlistsProvider.notifier).refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Трек удален из плейлиста'),
            duration: Duration(seconds: 2),
            backgroundColor: Color(0xFF1E1A34),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка: $e'), backgroundColor: Colors.red.shade900),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final likedSet = ref.watch(likedTracksProvider);

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          widget.title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
      ),
      body: LiquidBackground(
        child: FutureBuilder<PlaylistDetail>(
          future: _detailFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator(strokeWidth: 2));
            }

            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline, size: 48, color: Colors.redAccent),
                      const SizedBox(height: 12),
                      Text(
                        'Не удалось загрузить плейлист:\n${snapshot.error}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: () => setState(() => _loadDetails()),
                        child: const Text('Повторить'),
                      ),
                    ],
                  ),
                ),
              );
            }

            final detail = snapshot.data!;
            final tracks = detail.tracks;

            return CustomScrollView(
              slivers: [
                // Шапка плейлиста
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                    child: Column(
                      children: [
                        // Обложка плейлиста
                        _PlaylistCover(
                          isSystem: widget.isSystem,
                          previewThumbnails: detail.playlist.previewThumbnails,
                          size: 140,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          detail.playlist.title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          widget.isSystem
                              ? 'Автоматический плейлист ваших избранных треков'
                              : (detail.playlist.description?.isNotEmpty == true
                                  ? detail.playlist.description!
                                  : 'Пользовательский плейлист'),
                          style: const TextStyle(color: Colors.white54, fontSize: 13),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${tracks.length} ${_tracksDeclension(tracks.length)}',
                          style: const TextStyle(
                            color: Color(0xFF00E5FF),
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Кнопки действий: "Слушать всё" и "Перемешать"
                        if (tracks.isNotEmpty)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF7C4DFF),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                  elevation: 4,
                                ),
                                icon: const Icon(Icons.play_arrow, size: 22),
                                label: const Text('Слушать всё', style: TextStyle(fontWeight: FontWeight.bold)),
                                onPressed: () {
                                  ref.read(playerProvider.notifier).play(tracks.first, queue: tracks);
                                },
                              ),
                              const SizedBox(width: 12),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: BorderSide(color: Colors.white.withOpacity(0.2)),
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                ),
                                icon: const Icon(Icons.shuffle, size: 18),
                                label: const Text('Перемешать'),
                                onPressed: () {
                                  final shuffled = List<Track>.from(tracks)..shuffle();
                                  ref.read(playerProvider.notifier).play(shuffled.first, queue: shuffled);
                                },
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),

                // Разделитель / Заголовок списка треков
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Треки в плейлисте',
                          style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Всего: ${tracks.length}',
                          style: const TextStyle(color: Colors.white38, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),

                // Список треков
                if (tracks.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(40.0),
                      child: Center(
                        child: Column(
                          children: [
                            Icon(
                              widget.isSystem ? Icons.favorite_border : Icons.queue_music,
                              size: 56,
                              color: Colors.white24,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              widget.isSystem
                                  ? 'Вы ещё не добавили треки в понравившиеся.\nНажмите сердечко на любом треке, и он появится здесь!'
                                  : 'В этом плейлисте пока нет треков.\nДобавьте музыку из поиска или рекомендаций.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white54, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final track = tracks[index];
                        final isLiked = likedSet.contains(track.id);

                        return Container(
                          margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.04),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.white.withOpacity(0.06)),
                          ),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                            leading: Stack(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: track.thumbnailUrl != null && track.thumbnailUrl!.isNotEmpty
                                      ? CachedNetworkImage(
                                          imageUrl: track.thumbnailUrl!,
                                          width: 48,
                                          height: 48,
                                          fit: BoxFit.cover,
                                          errorWidget: (_, __, ___) => _defaultThumb(),
                                        )
                                      : _defaultThumb(),
                                ),
                                Positioned(
                                  right: 0,
                                  bottom: 0,
                                  child: Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withOpacity(0.7),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Icon(
                                      track.source == 'soundcloud'
                                          ? Icons.cloud
                                          : (track.source == 'spotify' ? Icons.graphic_eq : Icons.music_note),
                                      size: 10,
                                      color: track.source == 'soundcloud'
                                          ? const Color(0xFFFF5500)
                                          : (track.source == 'spotify' ? const Color(0xFF1DB954) : const Color(0xFFFF3333)),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            title: Text(
                              track.title,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${track.artist}${track.duration.inSeconds > 0 ? " • ${_formatDuration(track.duration)}" : ""}',
                              style: const TextStyle(color: Colors.white54, fontSize: 12),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Кнопка сердечка (лайк)
                                IconButton(
                                  icon: Icon(
                                    isLiked ? Icons.favorite : Icons.favorite_border,
                                    color: isLiked ? const Color(0xFFFF2D55) : Colors.white38,
                                    size: 20,
                                  ),
                                  onPressed: () async {
                                    await ref.read(likedTracksProvider.notifier).toggleLike(track);
                                    if (widget.isSystem) {
                                      // Если убрали лайк внутри самого плейлиста «Понравившиеся треки», обновляем список
                                      setState(() {
                                        _loadDetails();
                                      });
                                    }
                                  },
                                ),
                                // Кнопка удаления из плейлиста
                                if (!widget.isSystem)
                                  IconButton(
                                    icon: const Icon(Icons.close, color: Colors.white38, size: 18),
                                    tooltip: 'Удалить из плейлиста',
                                    onPressed: () => _removeTrack(track.id),
                                  ),
                              ],
                            ),
                            onTap: () {
                              ref.read(playerProvider.notifier).play(track, queue: tracks);
                            },
                          ),
                        );
                      },
                      childCount: tracks.length,
                    ),
                  ),

                const SliverToBoxAdapter(child: SizedBox(height: 100)),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _defaultThumb() {
    return Container(
      width: 48,
      height: 48,
      color: const Color(0xFF201D38),
      child: const Icon(Icons.music_note, color: Colors.white38, size: 24),
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  String _tracksDeclension(int count) {
    final mod10 = count % 10;
    final mod100 = count % 100;
    if (mod100 >= 11 && mod100 <= 19) return 'треков';
    if (mod10 == 1) return 'трек';
    if (mod10 >= 2 && mod10 <= 4) return 'трека';
    return 'треков';
  }
}

class _PlaylistCover extends StatelessWidget {
  final bool isSystem;
  final List<String> previewThumbnails;
  final double size;

  const _PlaylistCover({
    required this.isSystem,
    required this.previewThumbnails,
    this.size = 140,
  });

  @override
  Widget build(BuildContext context) {
    if (isSystem) {
      // Иконка для «Понравившиеся треки»
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF8A2387), Color(0xFFE94057), Color(0xFFF27121)],
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFFE94057).withOpacity(0.4),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Center(
          child: Icon(Icons.favorite, size: size * 0.45, color: Colors.white),
        ),
      );
    }

    if (previewThumbnails.length >= 4) {
      // Мозаика 2x2
      return ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          width: size,
          height: size,
          child: Column(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Expanded(child: CachedNetworkImage(imageUrl: previewThumbnails[0], fit: BoxFit.cover)),
                    Expanded(child: CachedNetworkImage(imageUrl: previewThumbnails[1], fit: BoxFit.cover)),
                  ],
                ),
              ),
              Expanded(
                child: Row(
                  children: [
                    Expanded(child: CachedNetworkImage(imageUrl: previewThumbnails[2], fit: BoxFit.cover)),
                    Expanded(child: CachedNetworkImage(imageUrl: previewThumbnails[3], fit: BoxFit.cover)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (previewThumbnails.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: CachedNetworkImage(
          imageUrl: previewThumbnails[0],
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3A1C71), Color(0xFFD76D77), Color(0xFFFFAF7B)],
        ),
      ),
      child: Center(
        child: Icon(Icons.queue_music, size: size * 0.45, color: Colors.white),
      ),
    );
  }
}
