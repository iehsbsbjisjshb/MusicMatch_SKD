// ============================================================
// ЭКРАН ГЛАВНОЙ СТРАНИЦЫ (КОМПАКТНЫЙ РЕЖИМ)
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';

import '../../../core/models/track.dart';
import '../../../core/services/music_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/widgets/server_settings_dialog.dart';
import '../providers/player_provider.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late Future<List<Track>> _trendingFuture;
  late Future<List<Track>> _recommendedFuture;

  @override
  void initState() {
    super.initState();
    final musicService = ref.read(musicServiceProvider);
    _trendingFuture = musicService.getTrending();
    _recommendedFuture = musicService.getRecommendations();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 46,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF7C4DFF), Color(0xFF03DAC6)],
                ),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.music_note, size: 14, color: Colors.white),
            ),
            const SizedBox(width: 8),
            const Text('MusicMatch', style: TextStyle(fontSize: 16)),
          ],
        ),
        actions: [
          Consumer(builder: (context, ref, _) {
            final user = ref.watch(authUserProvider);
            return PopupMenuButton<String>(
              tooltip: 'Профиль',
              icon: CircleAvatar(
                radius: 14,
                backgroundColor: const Color(0xFF7C4DFF),
                child: Text(
                  user != null && user.username.isNotEmpty ? user.username[0].toUpperCase() : '?',
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
              itemBuilder: (_) => <PopupMenuEntry<String>>[
                PopupMenuItem<String>(
                  enabled: false,
                  child: Text(
                    user?.username ?? '',
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem<String>(
                  value: 'server',
                  child: Row(children: [
                    Icon(Icons.dns_outlined, size: 16),
                    SizedBox(width: 8),
                    Text('Сервер API', style: TextStyle(fontSize: 13)),
                  ]),
                ),
                const PopupMenuItem<String>(
                  value: 'logout',
                  child: Row(children: [
                    Icon(Icons.logout, size: 16),
                    SizedBox(width: 8),
                    Text('Выйти', style: TextStyle(fontSize: 13)),
                  ]),
                ),
              ],
              onSelected: (v) {
                if (v == 'server') {
                  showServerSettingsDialog(context, ref);
                } else if (v == 'logout') {
                  ref.read(authServiceProvider).logout();
                  ref.read(authUserProvider.notifier).state = null;
                  context.go('/login');
                }
              },
            );
          }),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          final musicService = ref.read(musicServiceProvider);
          setState(() {
            _trendingFuture = musicService.getTrending();
            _recommendedFuture = musicService.getRecommendations();
          });
        },
        child: CustomScrollView(
          slivers: [
            // Компактный заголовок
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Добро пожаловать 👋',
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Что слушаем сегодня?',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Компактный селектор настроения
            SliverToBoxAdapter(child: _MoodSelector()),

            // Тренды
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Text(
                  '🔥 Тренды',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: FutureBuilder<List<Track>>(
                future: _trendingFuture,
                builder: (context, snap) {
                  if (snap.hasData) {
                    return _HorizontalTrackList(tracks: snap.data!);
                  }
                  if (snap.hasError) {
                    return _ErrorWidget(message: snap.error.toString());
                  }
                  return const SizedBox(
                    height: 140,
                    child: Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  );
                },
              ),
            ),

            // Рекомендации
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Text(
                  '⭐ Для тебя',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            FutureBuilder<List<Track>>(
              future: _recommendedFuture,
              builder: (context, snap) {
                if (snap.hasData) {
                  return SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _TrackTile(track: snap.data![index]),
                      childCount: snap.data!.length,
                    ),
                  );
                }
                if (snap.hasError) {
                  return SliverToBoxAdapter(
                    child: _ErrorWidget(message: snap.error.toString()),
                  );
                }
                return const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                );
              },
            ),

            const SliverToBoxAdapter(child: SizedBox(height: 60)),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------
// Компактный горизонтальный список треков
// -----------------------------------------------------------
class _HorizontalTrackList extends ConsumerWidget {
  final List<Track> tracks;

  const _HorizontalTrackList({required this.tracks});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      height: 148,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: tracks.length,
        itemBuilder: (context, index) {
          final track = tracks[index];
          return GestureDetector(
            onTap: () => ref
                .read(playerProvider.notifier)
                .play(track, queue: tracks),
            child: Container(
              width: 105,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: CachedNetworkImage(
                      imageUrl: track.thumbnailUrl ?? '',
                      width: 105,
                      height: 105,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => Container(
                        width: 105,
                        height: 105,
                        color: const Color(0xFF1E1E2E),
                        child: const Icon(Icons.music_note, color: Colors.white38, size: 24),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    track.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    track.artist,
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// -----------------------------------------------------------
// Компактная строка трека в списке
// -----------------------------------------------------------
class _TrackTile extends ConsumerWidget {
  final Track track;

  const _TrackTile({required this.track});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playerState = ref.watch(playerProvider);
    final isCurrentTrack = playerState.currentTrack?.id == track.id;

    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 1),
      tileColor: isCurrentTrack ? const Color(0xFF7C4DFF).withOpacity(0.14) : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: isCurrentTrack
            ? BorderSide(color: const Color(0xFF7C4DFF).withOpacity(0.35))
            : BorderSide.none,
      ),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: CachedNetworkImage(
          imageUrl: track.thumbnailUrl ?? '',
          width: 40,
          height: 40,
          fit: BoxFit.cover,
          errorWidget: (_, __, ___) => Container(
            width: 40,
            height: 40,
            color: Colors.white.withOpacity(0.08),
            child: const Icon(Icons.music_note, color: Colors.white38, size: 18),
          ),
        ),
      ),
      title: Text(
        track.title,
        style: TextStyle(
          color: isCurrentTrack ? const Color(0xFF00E5FF) : Colors.white,
          fontWeight: isCurrentTrack ? FontWeight.bold : FontWeight.w500,
          fontSize: 13,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Row(
        children: [
          if (track.source == 'soundcloud') ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              margin: const EdgeInsets.only(right: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFFF5500).withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: const Color(0xFFFF5500).withValues(alpha: 0.6), width: 0.8),
              ),
              child: const Text(
                'SoundCloud',
                style: TextStyle(
                  color: Color(0xFFFF7733),
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              margin: const EdgeInsets.only(right: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFFF0000).withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: const Color(0xFFFF3333).withValues(alpha: 0.5), width: 0.8),
              ),
              child: const Text(
                'YouTube',
                style: TextStyle(
                  color: Color(0xFFFF5555),
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          Expanded(
            child: Text(
              track.artist,
              style: const TextStyle(color: Colors.white54, fontSize: 11),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isCurrentTrack && playerState.isPlaying)
            const Icon(Icons.equalizer, color: Color(0xFF7C4DFF), size: 16),
          const SizedBox(width: 6),
          Text(
            _formatDuration(track.duration),
            style: const TextStyle(color: Colors.white38, fontSize: 11),
          ),
          IconButton(
            iconSize: 18,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: const Icon(Icons.more_vert, color: Colors.white38),
            onPressed: () => _showOptions(context, track),
          ),
        ],
      ),
      onTap: () => ref.read(playerProvider.notifier).play(track),
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  void _showOptions(BuildContext context, Track track) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xEE161426),
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        side: BorderSide(color: Colors.white.withOpacity(0.15)),
      ),
      builder: (_) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              dense: true,
              leading: const Icon(Icons.download_outlined, color: Colors.white, size: 20),
              title: const Text('Скачать', style: TextStyle(color: Colors.white, fontSize: 13)),
              onTap: () => Navigator.pop(context),
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.queue_music, color: Colors.white, size: 20),
              title: const Text('Добавить в очередь', style: TextStyle(color: Colors.white, fontSize: 13)),
              onTap: () => Navigator.pop(context),
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.share_outlined, color: Colors.white, size: 20),
              title: const Text('Поделиться', style: TextStyle(color: Colors.white, fontSize: 13)),
              onTap: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------
// Компактный выбор настроения
// -----------------------------------------------------------
class _MoodSelector extends StatefulWidget {
  @override
  State<_MoodSelector> createState() => _MoodSelectorState();
}

class _MoodSelectorState extends State<_MoodSelector> {
  int _selectedMood = -1;
  final _moods = [
    ('😊', 'Весёлое'),
    ('😌', 'Спокойное'),
    ('🎉', 'Вечеринка'),
    ('💪', 'Энергия'),
    ('😢', 'Грустное'),
    ('🌙', 'Ночное'),
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 38,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: _moods.length,
        itemBuilder: (context, index) {
          final isSelected = _selectedMood == index;
          return GestureDetector(
            onTap: () => setState(() => _selectedMood = index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFF7C4DFF)
                    : Colors.white.withOpacity(0.06),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isSelected
                      ? const Color(0xFF00E5FF)
                      : Colors.white.withOpacity(0.12),
                  width: isSelected ? 1.4 : 1.0,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: const Color(0xFF7C4DFF).withOpacity(0.4),
                          blurRadius: 10,
                          offset: const Offset(0, 2),
                        )
                      ]
                    : null,
              ),
              child: Row(
                children: [
                  Text(_moods[index].$1, style: const TextStyle(fontSize: 13)),
                  const SizedBox(width: 4),
                  Text(
                    _moods[index].$2,
                    style: TextStyle(
                      color: isSelected ? Colors.white : Colors.white60,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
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
}

class _ErrorWidget extends StatelessWidget {
  final String message;
  const _ErrorWidget({required this.message});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: Text(
          'Не удалось загрузить треки',
          style: TextStyle(color: Colors.red.shade300, fontSize: 12),
        ),
      ),
    );
  }
}
