import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/track.dart';
import '../../../core/presentation/liquid_glass.dart';
import '../../../core/services/discord_service.dart';
import '../../../core/services/music_service.dart';
import '../../../core/services/telegram_service.dart';
import '../../player/presentation/liked_tracks_provider.dart';
import '../../player/presentation/player_provider.dart';
import '../../player/presentation/track_actions_sheet.dart';
import '../domain/playlist.dart';
import 'playlists_provider.dart';

const _playlistColorPalette = [
  '#7C4DFF',
  '#00E5FF',
  '#FF4081',
  '#00E676',
  '#FF9100',
  '#E040FB',
  '#2979FF',
  '#FF5252',
];

Future<void> showAddToPlaylistSheet(
  BuildContext context,
  WidgetRef ref,
  Track track,
) async {
  ref.read(playlistsProvider.notifier).refresh();
  await showModalBottomSheet(
    context: context,
    backgroundColor: const Color(0xFF161426),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) => Consumer(
      builder: (ctx, cRef, _) {
        final plState = cRef.watch(playlistsProvider);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 14),
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Добавить в плейлист',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final created = await showPlaylistEditorDialog(context, cRef);
                        if (created != null) {
                          final ok = await cRef
                              .read(playlistsProvider.notifier)
                              .addTrack(created.id, track);
                          if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  ok
                                      ? 'Добавлено в «${created.name}»'
                                      : 'Не удалось добавить трек',
                                ),
                              ),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.add, size: 18, color: Color(0xFF00E5FF)),
                      label: const Text(
                        'Новый',
                        style: TextStyle(color: Color(0xFF00E5FF)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (plState.playlists.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      'У вас пока нет плейлистов. Нажмите «+ Новый», чтобы создать первый и сразу добавить трек.',
                      style: TextStyle(color: Colors.white54, fontSize: 13),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 300),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: plState.playlists.length,
                      itemBuilder: (_, idx) {
                        final pl = plState.playlists[idx];
                        final alreadyIn = pl.tracks.any((t) => t.id == track.id);
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [pl.colorValue, pl.colorValue.withValues(alpha: 0.45)],
                              ),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.queue_music, color: Colors.white, size: 20),
                          ),
                          title: Text(
                            pl.name,
                            style: const TextStyle(color: Colors.white, fontSize: 14),
                          ),
                          subtitle: Text(
                            '${pl.trackCount} треков',
                            style: const TextStyle(color: Colors.white54, fontSize: 12),
                          ),
                          trailing: alreadyIn
                              ? const Icon(Icons.check_circle, color: Color(0xFF00E676))
                              : const Icon(Icons.add_circle_outline, color: Color(0xFF00E5FF)),
                          onTap: () async {
                            final ok = await cRef
                                .read(playlistsProvider.notifier)
                                .addTrack(pl.id, track);
                            if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    ok
                                        ? 'Трек добавлен в «${pl.name}»'
                                        : 'Не удалось добавить трек',
                                  ),
                                ),
                              );
                            }
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<Playlist?> showPlaylistEditorDialog(
  BuildContext context,
  WidgetRef ref, {
  Playlist? existing,
}) async {
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final descCtrl = TextEditingController(text: existing?.description ?? '');
  String selectedColor = existing?.coverColor ?? _playlistColorPalette.first;

  return showDialog<Playlist?>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AlertDialog(
        backgroundColor: const Color(0xFF18162A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
        ),
        title: Text(
          existing == null ? 'Новый плейлист' : 'Редактировать плейлист',
          style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 300, maxWidth: 400),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameCtrl,
                  autofocus: true,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: const InputDecoration(
                    labelText: 'Название плейлиста',
                    hintText: 'Например: Ночная дорога',
                    labelStyle: TextStyle(color: Colors.white60),
                    hintStyle: TextStyle(color: Colors.white30),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descCtrl,
                  maxLines: 2,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: const InputDecoration(
                    labelText: 'Описание (необязательно)',
                    labelStyle: TextStyle(color: Colors.white60),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Цвет обложки',
                  style: TextStyle(color: Colors.white60, fontSize: 12),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: _playlistColorPalette.map((hex) {
                    final color = Color(int.parse('FF${hex.substring(1)}', radix: 16));
                    final isSelected = selectedColor.toUpperCase() == hex.toUpperCase();
                    return GestureDetector(
                      onTap: () => setDialogState(() => selectedColor = hex),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: isSelected
                              ? Border.all(color: Colors.white, width: 2.5)
                              : null,
                        ),
                        child: isSelected
                            ? const Icon(Icons.check, size: 16, color: Colors.white)
                            : null,
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text('Отмена', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF7C4DFF),
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final name = nameCtrl.text.trim();
              if (name.isEmpty) return;
              if (existing == null) {
                final created = await ref
                    .read(playlistsProvider.notifier)
                    .createPlaylist(
                      name: name,
                      description: descCtrl.text.trim(),
                      coverColor: selectedColor,
                    );
                if (ctx.mounted) Navigator.pop(ctx, created);
              } else {
                final ok = await ref
                    .read(playlistsProvider.notifier)
                    .updatePlaylist(
                      playlistId: existing.id,
                      name: name,
                      description: descCtrl.text.trim(),
                      coverColor: selectedColor,
                    );
                if (ctx.mounted) {
                  Navigator.pop(
                    ctx,
                    ok
                        ? existing.copyWith(
                            name: name,
                            description: descCtrl.text.trim(),
                            coverColor: selectedColor,
                          )
                        : null,
                  );
                }
              }
            },
            child: Text(existing == null ? 'Создать' : 'Сохранить'),
          ),
        ],
      ),
    ),
  );
}

class PlaylistsScreen extends ConsumerStatefulWidget {
  const PlaylistsScreen({super.key});

  @override
  ConsumerState<PlaylistsScreen> createState() => _PlaylistsScreenState();
}

class _PlaylistsScreenState extends ConsumerState<PlaylistsScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      ref.read(playlistsProvider.notifier).refresh();
      ref.read(likedTracksProvider.notifier).refresh();
    });
  }

  String _formatTotalDuration(Duration d) {
    if (d.inSeconds <= 0) return '0 мин';
    if (d.inHours > 0) {
      return '${d.inHours} ч ${d.inMinutes % 60} мин';
    }
    return '${d.inMinutes} мин';
  }

  void _openLikedTracksSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141224),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _LikedPlaylistDetailSheet(),
    );
  }

  void _openPlaylistDetail(String playlistId) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141224),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _CustomPlaylistDetailSheet(playlistId: playlistId),
    );
  }

  Future<void> _confirmDelete(Playlist pl) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF18162A),
        title: const Text('Удалить плейлист?', style: TextStyle(color: Colors.white)),
        content: Text(
          'Плейлист «${pl.name}» будет удалён без возможности восстановления.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirm == true && mounted) {
      await ref.read(playlistsProvider.notifier).deletePlaylist(pl.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plState = ref.watch(playlistsProvider);
    final likedState = ref.watch(likedTracksProvider);

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Плейлисты',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, size: 20),
            tooltip: 'Обновить',
            onPressed: () {
              ref.read(playlistsProvider.notifier).refresh();
              ref.read(likedTracksProvider.notifier).refresh();
            },
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: const Color(0xFF7C4DFF).withValues(alpha: 0.25),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: const BorderSide(color: Color(0xFF7C4DFF)),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              ),
              onPressed: () => showPlaylistEditorDialog(context, ref),
              icon: const Icon(Icons.add, size: 17, color: Color(0xFF00E5FF)),
              label: const Text('Создать', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: RefreshIndicator(
            onRefresh: () async {
              await ref.read(playlistsProvider.notifier).refresh();
              await ref.read(likedTracksProvider.notifier).refresh();
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
              children: [
                // 1. Встроенный смарт-плейлист: Любимые треки
                LiquidGlassContainer(
                  borderRadius: 20,
                  padding: const EdgeInsets.all(14),
                  onTap: _openLikedTracksSheet,
                  child: Row(
                    children: [
                      Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFF4081), Color(0xFF7C4DFF)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(Icons.favorite, color: Colors.white, size: 28),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Любимые треки',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${likedState.tracks.length} треков • Ваша коллекция ❤️',
                              style: const TextStyle(color: Colors.white60, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      if (likedState.tracks.isNotEmpty) ...[
                        IconButton(
                          icon: const Icon(Icons.shuffle, color: Colors.white70, size: 20),
                          tooltip: 'Перемешать любимые',
                          onPressed: () => ref
                              .read(playerProvider.notifier)
                              .playShuffled(likedState.tracks),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.play_circle_filled,
                            color: Color(0xFF00E5FF),
                            size: 34,
                          ),
                          tooltip: 'Слушать любимые',
                          onPressed: () => ref.read(playerProvider.notifier).play(
                                likedState.tracks.first,
                                queue: likedState.tracks,
                              ),
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'МОИ ПЛЕЙЛИСТЫ (${plState.playlists.length})',
                      style: const TextStyle(
                        fontSize: 11,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.bold,
                        color: Colors.white54,
                      ),
                    ),
                    if (plState.isLoading)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                const SizedBox(height: 10),

                if (plState.playlists.isEmpty)
                  LiquidGlassContainer(
                    borderRadius: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 34),
                    child: Column(
                      children: [
                        const Icon(Icons.library_music_outlined,
                            color: Color(0xFF00E5FF), size: 46),
                        const SizedBox(height: 12),
                        const Text(
                          'Создайте свой первый плейлист',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Собирайте треки по настроению, меняйте порядок, слушайте вперемешку и делитесь подборками.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white54, fontSize: 13),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF7C4DFF),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: () => showPlaylistEditorDialog(context, ref),
                          icon: const Icon(Icons.add),
                          label: const Text('Создать плейлист'),
                        ),
                      ],
                    ),
                  )
                else
                  ...plState.playlists.map((pl) {
                    final coverThumb = pl.tracks.isNotEmpty
                        ? pl.tracks.first.thumbnailUrl
                        : null;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: LiquidGlassContainer(
                        borderRadius: 18,
                        padding: const EdgeInsets.all(12),
                        onTap: () => _openPlaylistDetail(pl.id),
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: coverThumb != null && coverThumb.isNotEmpty
                                  ? CachedNetworkImage(
                                      imageUrl: coverThumb,
                                      width: 54,
                                      height: 54,
                                      fit: BoxFit.cover,
                                      errorWidget: (_, __, ___) => _colorCover(pl),
                                    )
                                  : _colorCover(pl),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    pl.name,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (pl.description.isNotEmpty)
                                    Text(
                                      pl.description,
                                      style: const TextStyle(
                                        color: Colors.white54,
                                        fontSize: 12,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${pl.trackCount} треков • ${_formatTotalDuration(pl.totalDuration)}',
                                    style: const TextStyle(
                                      color: Colors.white38,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (pl.tracks.isNotEmpty)
                              IconButton(
                                icon: const Icon(
                                  Icons.play_circle_filled,
                                  color: Color(0xFF7C4DFF),
                                  size: 32,
                                ),
                                tooltip: 'Воспроизвести',
                                onPressed: () => ref
                                    .read(playerProvider.notifier)
                                    .play(pl.tracks.first, queue: pl.tracks),
                              ),
                            PopupMenuButton<String>(
                              color: const Color(0xFF1C1930),
                              icon: const Icon(Icons.more_vert, color: Colors.white54),
                              onSelected: (val) async {
                                if (val == 'edit') {
                                  await showPlaylistEditorDialog(context, ref, existing: pl);
                                } else if (val == 'telegram') {
                                  await ref
                                      .read(telegramServiceProvider)
                                      .sendPlaylistToTelegram(
                                        context,
                                        ref,
                                        name: pl.name,
                                        tracks: pl.tracks,
                                      );
                                } else if (val == 'discord') {
                                  await ref
                                      .read(discordServiceProvider)
                                      .playPlaylistWithUi(
                                        context,
                                        ref,
                                        pl.name,
                                        pl.tracks,
                                      );
                                } else if (val == 'copy') {
                                  final text = [
                                    '🎵 Плейлист: ${pl.name}',
                                    for (var i = 0; i < pl.tracks.length; i++)
                                      '${i + 1}. ${pl.tracks[i].artist} — ${pl.tracks[i].title}',
                                  ].join('\n');
                                  await Clipboard.setData(ClipboardData(text: text));
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('Треклист скопирован')),
                                    );
                                  }
                                } else if (val == 'delete') {
                                  await _confirmDelete(pl);
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text('Редактировать', style: TextStyle(color: Colors.white)),
                                ),
                                PopupMenuItem(
                                  value: 'telegram',
                                  child: Row(
                                    children: [
                                      Icon(Icons.telegram, color: Color(0xFF29B6F6), size: 18),
                                      SizedBox(width: 8),
                                      Text('Отправить в Telegram', style: TextStyle(color: Colors.white)),
                                    ],
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'discord',
                                  child: Row(
                                    children: [
                                      Icon(Icons.headset_mic_rounded, color: kDiscordBlurple, size: 18),
                                      SizedBox(width: 8),
                                      Text('Включить в Discord', style: TextStyle(color: Colors.white)),
                                    ],
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'copy',
                                  child: Text('Скопировать список', style: TextStyle(color: Colors.white)),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Удалить', style: TextStyle(color: Colors.redAccent)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _colorCover(Playlist pl) => Container(
        width: 54,
        height: 54,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [pl.colorValue, pl.colorValue.withValues(alpha: 0.45)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: const Icon(Icons.queue_music, color: Colors.white, size: 26),
      );
}

class _LikedPlaylistDetailSheet extends ConsumerWidget {
  const _LikedPlaylistDetailSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final likedTracks = ref.watch(likedTracksProvider).tracks;
    return DraggableScrollableSheet(
      initialChildSize: 0.8,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      expand: false,
      builder: (_, scrollCtrl) => Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
            child: Row(
              children: [
                const Icon(Icons.favorite, color: Colors.pinkAccent, size: 24),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Любимые треки (${likedTracks.length})',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (likedTracks.isNotEmpty) ...[
                  IconButton(
                    icon: const Icon(Icons.telegram, color: Color(0xFF29B6F6)),
                    tooltip: 'Отправить в Telegram (до 10 треков)',
                    onPressed: () => ref
                        .read(telegramServiceProvider)
                        .sendPlaylistToTelegram(
                          context,
                          ref,
                          name: 'Любимые треки',
                          tracks: likedTracks,
                        ),
                  ),
                  Builder(
                    builder: (_) {
                      final key = DiscordService.playlistKey('Любимые треки');
                      final isSending =
                          ref.watch(discordSendingIdsProvider).contains(key);
                      final isSent =
                          ref.watch(discordSentIdsProvider).contains(key);
                      return IconButton(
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
                              ),
                        tooltip: 'Включить в Discord (до 25 треков)',
                        onPressed: isSending
                            ? null
                            : () => ref
                                .read(discordServiceProvider)
                                .playPlaylistWithUi(
                                  context,
                                  ref,
                                  'Любимые треки',
                                  likedTracks,
                                ),
                      );
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.shuffle, color: Color(0xFF00E5FF)),
                    tooltip: 'Перемешать',
                    onPressed: () => ref
                        .read(playerProvider.notifier)
                        .playShuffled(likedTracks),
                  ),
                  IconButton(
                    icon: const Icon(Icons.play_circle_filled,
                        color: Color(0xFF7C4DFF), size: 32),
                    tooltip: 'Слушать всё',
                    onPressed: () => ref
                        .read(playerProvider.notifier)
                        .play(likedTracks.first, queue: likedTracks),
                  ),
                ],
              ],
            ),
          ),
          const Divider(color: Colors.white12, height: 1),
          Expanded(
            child: likedTracks.isEmpty
                ? const Center(
                    child: Text(
                      'Нажмите ❤️ у любого трека, чтобы добавить его сюда',
                      style: TextStyle(color: Colors.white54),
                    ),
                  )
                : ListView.builder(
                    controller: scrollCtrl,
                    itemCount: likedTracks.length,
                    itemBuilder: (_, i) {
                      final track = likedTracks[i];
                      return ListTile(
                        leading: _trackArt(track),
                        title: Text(
                          track.title,
                          style: const TextStyle(color: Colors.white, fontSize: 14),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          track.artist,
                          style: const TextStyle(color: Colors.white54, fontSize: 12),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.favorite,
                                  color: Colors.pinkAccent, size: 18),
                              onPressed: () => ref
                                  .read(likedTracksProvider.notifier)
                                  .toggleLike(track),
                            ),
                            IconButton(
                              icon: const Icon(Icons.more_vert,
                                  color: Colors.white54, size: 18),
                              onPressed: () =>
                                  showTrackOptionsSheet(context, ref, track),
                            ),
                          ],
                        ),
                        onTap: () => ref
                            .read(playerProvider.notifier)
                            .play(track, queue: likedTracks),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _CustomPlaylistDetailSheet extends ConsumerWidget {
  final String playlistId;

  const _CustomPlaylistDetailSheet({required this.playlistId});

  void _openAddTracksPicker(BuildContext context, WidgetRef ref, Playlist pl) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF161426),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _PlaylistTrackAddPicker(playlistId: pl.id),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider).playlists;
    final idx = playlists.indexWhere((p) => p.id == playlistId);
    if (idx == -1) {
      return const SizedBox(
        height: 200,
        child: Center(
          child: Text('Плейлист удалён', style: TextStyle(color: Colors.white54)),
        ),
      );
    }
    final pl = playlists[idx];

    return DraggableScrollableSheet(
      initialChildSize: 0.84,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (_, __) => Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 16, 8),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [pl.colorValue, pl.colorValue.withValues(alpha: 0.45)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.queue_music, color: Colors.white, size: 26),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pl.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (pl.description.isNotEmpty)
                        Text(
                          pl.description,
                          style: const TextStyle(color: Colors.white60, fontSize: 12),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined, color: Colors.white70, size: 20),
                  tooltip: 'Редактировать',
                  onPressed: () =>
                      showPlaylistEditorDialog(context, ref, existing: pl),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF7C4DFF),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: pl.tracks.isEmpty
                      ? null
                      : () => ref
                          .read(playerProvider.notifier)
                          .play(pl.tracks.first, queue: pl.tracks),
                  icon: const Icon(Icons.play_arrow, size: 18),
                  label: const Text('Слушать'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF00E5FF),
                    side: const BorderSide(color: Color(0xFF00E5FF)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: pl.tracks.isEmpty
                      ? null
                      : () => ref
                          .read(playerProvider.notifier)
                          .playShuffled(pl.tracks),
                  icon: const Icon(Icons.shuffle, size: 16),
                  label: const Text('Перемешать'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => _openAddTracksPicker(context, ref, pl),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Добавить треки'),
                ),
                Builder(
                  builder: (_) {
                    final key = DiscordService.playlistKey(pl.name);
                    final isSending =
                        ref.watch(discordSendingIdsProvider).contains(key);
                    final isSent =
                        ref.watch(discordSentIdsProvider).contains(key);
                    return OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: isSent
                            ? const Color(0xFF10B981)
                            : kDiscordBlurpleLight,
                        side: BorderSide(
                          color: (isSent
                                  ? const Color(0xFF10B981)
                                  : kDiscordBlurple)
                              .withValues(alpha: 0.65),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: pl.tracks.isEmpty || isSending
                          ? null
                          : () => ref
                              .read(discordServiceProvider)
                              .playPlaylistWithUi(
                                context,
                                ref,
                                pl.name,
                                pl.tracks,
                              ),
                      icon: isSending
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: kDiscordBlurpleLight,
                              ),
                            )
                          : Icon(
                              isSent
                                  ? Icons.check_circle_rounded
                                  : Icons.headset_mic_rounded,
                              size: 16,
                            ),
                      label: Text(
                        isSending
                            ? 'Отправка...'
                            : isSent
                                ? 'В Discord!'
                                : 'Включить в Discord',
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const Divider(color: Colors.white12, height: 1),
          Expanded(
            child: pl.tracks.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.music_off_outlined, color: Colors.white24, size: 42),
                        const SizedBox(height: 10),
                        const Text(
                          'В плейлисте пока нет треков',
                          style: TextStyle(color: Colors.white54),
                        ),
                        const SizedBox(height: 10),
                        TextButton.icon(
                          onPressed: () => _openAddTracksPicker(context, ref, pl),
                          icon: const Icon(Icons.add, color: Color(0xFF00E5FF)),
                          label: const Text(
                            'Добавить первый трек',
                            style: TextStyle(color: Color(0xFF00E5FF)),
                          ),
                        ),
                      ],
                    ),
                  )
                : ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    itemCount: pl.tracks.length,
                    onReorder: (oldIdx, newIdx) => ref
                        .read(playlistsProvider.notifier)
                        .reorderTracks(pl.id, oldIdx, newIdx),
                    itemBuilder: (_, i) {
                      final track = pl.tracks[i];
                      return ListTile(
                        key: ValueKey('${pl.id}_${track.id}'),
                        leading: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ReorderableDragStartListener(
                              index: i,
                              child: const Padding(
                                padding: EdgeInsets.only(right: 6),
                                child: Icon(Icons.drag_handle, color: Colors.white30, size: 18),
                              ),
                            ),
                            _trackArt(track),
                          ],
                        ),
                        title: Text(
                          track.title,
                          style: const TextStyle(color: Colors.white, fontSize: 13.5),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          track.artist,
                          style: const TextStyle(color: Colors.white54, fontSize: 11.5),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.remove_circle_outline,
                                  color: Colors.redAccent, size: 18),
                              tooltip: 'Убрать из плейлиста',
                              onPressed: () => ref
                                  .read(playlistsProvider.notifier)
                                  .removeTrack(pl.id, track.id),
                            ),
                            IconButton(
                              icon: const Icon(Icons.more_vert,
                                  color: Colors.white54, size: 18),
                              onPressed: () =>
                                  showTrackOptionsSheet(context, ref, track),
                            ),
                          ],
                        ),
                        onTap: () => ref
                            .read(playerProvider.notifier)
                            .play(track, queue: pl.tracks),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _PlaylistTrackAddPicker extends ConsumerStatefulWidget {
  final String playlistId;

  const _PlaylistTrackAddPicker({required this.playlistId});

  @override
  ConsumerState<_PlaylistTrackAddPicker> createState() =>
      _PlaylistTrackAddPickerState();
}

class _PlaylistTrackAddPickerState
    extends ConsumerState<_PlaylistTrackAddPicker> {
  final _ctrl = TextEditingController();
  List<Track> _results = [];
  bool _loading = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _search(String q) async {
    final trimmed = q.trim();
    if (trimmed.isEmpty) {
      setState(() => _results = []);
      return;
    }
    setState(() => _loading = true);
    try {
      final list = await ref.read(musicServiceProvider).search(trimmed);
      if (mounted) setState(() { _results = list; _loading = false; });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final liked = ref.watch(likedTracksProvider).tracks;
    final playlists = ref.watch(playlistsProvider).playlists;
    final currentPl = playlists.where((p) => p.id == widget.playlistId).firstOrNull;
    final existingIds = (currentPl?.tracks ?? []).map((t) => t.id).toSet();
    final shown = _results.isNotEmpty ? _results : liked;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          14,
          16,
          MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.68,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Добавить треки в плейлист',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _ctrl,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Поиск треков по названию или артисту...',
                  hintStyle: const TextStyle(color: Colors.white38),
                  prefixIcon: const Icon(Icons.search, color: Colors.white54),
                  filled: true,
                  isDense: true,
                  fillColor: Colors.white.withValues(alpha: 0.08),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
                textInputAction: TextInputAction.search,
                onSubmitted: _search,
              ),
              const SizedBox(height: 10),
              Text(
                _results.isNotEmpty ? 'Результаты поиска' : 'Из любимых треков',
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : shown.isEmpty
                        ? const Center(
                            child: Text(
                              'Введите запрос в поиск выше, чтобы найти треки',
                              style: TextStyle(color: Colors.white38),
                            ),
                          )
                        : ListView.builder(
                            itemCount: shown.length,
                            itemBuilder: (_, i) {
                              final track = shown[i];
                              final added = existingIds.contains(track.id);
                              return ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: _trackArt(track),
                                title: Text(
                                  track.title,
                                  style: const TextStyle(color: Colors.white, fontSize: 13),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  track.artist,
                                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: IconButton(
                                  icon: Icon(
                                    added ? Icons.check_circle : Icons.add_circle_outline,
                                    color: added
                                        ? const Color(0xFF00E676)
                                        : const Color(0xFF00E5FF),
                                  ),
                                  onPressed: added
                                      ? null
                                      : () => ref
                                          .read(playlistsProvider.notifier)
                                          .addTrack(widget.playlistId, track),
                                ),
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _trackArt(Track track) => ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: track.thumbnailUrl != null && track.thumbnailUrl!.isNotEmpty
          ? CachedNetworkImage(
              imageUrl: track.thumbnailUrl!,
              width: 40,
              height: 40,
              fit: BoxFit.cover,
              errorWidget: (_, __, ___) => Container(
                width: 40,
                height: 40,
                color: Colors.white10,
                child: const Icon(Icons.music_note, color: Color(0xFF7C4DFF), size: 18),
              ),
            )
          : Container(
              width: 40,
              height: 40,
              color: Colors.white10,
              child: const Icon(Icons.music_note, color: Color(0xFF7C4DFF), size: 18),
            ),
    );
