// ============================================================
// ЭКРАН ГЛАВНОЙ СТРАНИЦЫ (КОМПАКТНЫЙ РЕЖИМ)
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';

import '../../../core/domain/track.dart';
import '../../../core/services/music_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/presentation/server_settings_dialog.dart';
import 'player_provider.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  String _selectedSource = 'all';
  late Future<List<Track>> _trendingFuture;
  late Future<List<Track>> _recommendedFuture;
  late Future<List<Track>> _soundCloudViralFuture;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  void _loadData() {
    final musicService = ref.read(musicServiceProvider);
    _trendingFuture = musicService.getTrending(source: _selectedSource);
    _recommendedFuture = musicService.getRecommendations(source: _selectedSource);
    _soundCloudViralFuture = musicService.getSoundCloudViral();
  }

  void _onSourceChanged(String source) {
    if (_selectedSource == source) return;
    setState(() {
      _selectedSource = source;
      final musicService = ref.read(musicServiceProvider);
      _trendingFuture = musicService.getTrending(source: _selectedSource);
      _recommendedFuture = musicService.getRecommendations(source: _selectedSource);
    });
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
            _trendingFuture = musicService.getTrending(source: _selectedSource);
            _recommendedFuture = musicService.getRecommendations(source: _selectedSource);
            _soundCloudViralFuture = musicService.getSoundCloudViral();
          });
        },
        child: CustomScrollView(
          slivers: [
            // Заголовок
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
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

            // Селектор стримингов (Все стриминги, Spotify, SoundCloud, YouTube Music)
            SliverToBoxAdapter(
              child: _StreamingSourceSelector(
                selectedSource: _selectedSource,
                onSourceChanged: _onSourceChanged,
              ),
            ),

            // Тренды
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Row(
                  children: [
                    const Text(
                      '🔥 В тренде',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        _selectedSource == 'all'
                            ? 'Микс стримингов'
                            : _selectedSource == 'spotify'
                                ? 'Spotify Top'
                                : _selectedSource == 'soundcloud'
                                    ? 'SoundCloud Viral'
                                    : 'YouTube Music',
                        style: const TextStyle(color: Colors.white70, fontSize: 10),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: FutureBuilder<List<Track>>(
                future: _trendingFuture,
                builder: (context, snap) {
                  if (snap.hasData && snap.data!.isNotEmpty) {
                    return _HorizontalTrackList(tracks: snap.data!);
                  }
                  if (snap.hasError || (snap.hasData && snap.data!.isEmpty)) {
                    return _RetryTracksWidget(onRetry: () => setState(_loadData));
                  }
                  return const SizedBox(
                    height: 148,
                    child: Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  );
                },
              ),
            ),

            // SoundCloud эксклюзивы и фонк (при выборе "Все стриминги")
            if (_selectedSource == 'all') ...[
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Row(
                    children: [
                      Text(
                        '☁️ SoundCloud: Phonk & Underground',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: FutureBuilder<List<Track>>(
                  future: _soundCloudViralFuture,
                  builder: (context, snap) {
                    if (snap.hasData && snap.data!.isNotEmpty) {
                      return _HorizontalTrackList(tracks: snap.data!);
                    }
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ],

            // Смешанные рекомендации
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _selectedSource == 'all'
                          ? '✨ Смешанные рекомендации'
                          : _selectedSource == 'spotify'
                              ? '🟢 Spotify: Топ чарты'
                              : _selectedSource == 'soundcloud'
                                  ? '🟠 SoundCloud: Трендовое'
                                  : '🔴 YouTube Music: Хиты',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Text(
                      'Все треки',
                      style: TextStyle(color: Colors.white38, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ),
            FutureBuilder<List<Track>>(
              future: _recommendedFuture,
              builder: (context, snap) {
                if (snap.hasData && snap.data!.isNotEmpty) {
                  return SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _TrackTile(track: snap.data![index]),
                      childCount: snap.data!.length,
                    ),
                  );
                }
                if (snap.hasError || (snap.hasData && snap.data!.isEmpty)) {
                  return SliverToBoxAdapter(
                    child: _RetryTracksWidget(onRetry: () => setState(_loadData)),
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
// Фирменный бейдж стриминг-платформы (Spotify, SoundCloud, YouTube Music)
// -----------------------------------------------------------
class _PlatformBadge extends StatelessWidget {
  final String source;
  final bool isMini;

  const _PlatformBadge({required this.source, this.isMini = false});

  @override
  Widget build(BuildContext context) {
    Color color;
    String label;
    IconData icon;

    if (source == 'soundcloud') {
      color = const Color(0xFFFF5500);
      label = 'SoundCloud';
      icon = Icons.cloud_outlined;
    } else if (source == 'spotify') {
      color = const Color(0xFF1ED760);
      label = 'Spotify';
      icon = Icons.graphic_eq;
    } else {
      color = const Color(0xFFFF4444);
      label = 'YouTube';
      icon = Icons.play_circle_outline;
    }

    if (isMini) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.8), width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 9),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 8.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      margin: const EdgeInsets.only(right: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.55), width: 0.8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 9.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

// -----------------------------------------------------------
// Селектор стримингов (Все стриминги, Spotify, SoundCloud, YouTube Music)
// -----------------------------------------------------------
class _StreamingSourceSelector extends StatelessWidget {
  final String selectedSource;
  final ValueChanged<String> onSourceChanged;

  const _StreamingSourceSelector({
    required this.selectedSource,
    required this.onSourceChanged,
  });

  static const _sources = [
    ('⚡', 'Все стриминги (Микс)', 'all'),
    ('🟢', 'Spotify Hits', 'spotify'),
    ('🟠', 'SoundCloud', 'soundcloud'),
    ('🔴', 'YouTube Music', 'youtube'),
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 38,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: _sources.length,
        itemBuilder: (context, index) {
          final item = _sources[index];
          final isSelected = selectedSource == item.$3;

          return GestureDetector(
            onTap: () => onSourceChanged(item.$3),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFF7C4DFF).withValues(alpha: 0.32)
                    : Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isSelected
                      ? const Color(0xFF00E5FF)
                      : Colors.white.withValues(alpha: 0.12),
                  width: isSelected ? 1.5 : 1.0,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: const Color(0xFF7C4DFF).withValues(alpha: 0.35),
                          blurRadius: 10,
                          offset: const Offset(0, 2),
                        )
                      ]
                    : null,
              ),
              child: Row(
                children: [
                  Text(item.$1, style: const TextStyle(fontSize: 12)),
                  const SizedBox(width: 6),
                  Text(
                    item.$2,
                    style: TextStyle(
                      color: isSelected ? Colors.white : Colors.white70,
                      fontSize: 12,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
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

// -----------------------------------------------------------
// Компактный горизонтальный список треков
// -----------------------------------------------------------
class _HorizontalTrackList extends ConsumerWidget {
  final List<Track> tracks;

  const _HorizontalTrackList({required this.tracks});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      height: 152,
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
              width: 108,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Stack(
                      children: [
                        CachedNetworkImage(
                          imageUrl: track.thumbnailUrl ?? '',
                          width: 108,
                          height: 108,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => Container(
                            width: 108,
                            height: 108,
                            color: const Color(0xFF1E1E2E),
                            child: const Icon(Icons.music_note, color: Colors.white38, size: 24),
                          ),
                        ),
                        Positioned(
                          top: 4,
                          left: 4,
                          child: _PlatformBadge(source: track.source, isMini: true),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 5),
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
          _PlatformBadge(source: track.source),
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

class _RetryTracksWidget extends StatefulWidget {
  final VoidCallback onRetry;
  const _RetryTracksWidget({required this.onRetry});

  @override
  State<_RetryTracksWidget> createState() => _RetryTracksWidgetState();
}

class _RetryTracksWidgetState extends State<_RetryTracksWidget> {
  static DateTime? _lastAutoRetry;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    // Автоматически повторяем попытку не чаще раза в 15 секунд, чтобы избежать бесконечного цикла
    if (_lastAutoRetry == null || now.difference(_lastAutoRetry!).inSeconds >= 15) {
      _lastAutoRetry = now;
      Future.delayed(const Duration(milliseconds: 2500), () {
        if (mounted) widget.onRetry();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
      child: Center(
        child: OutlinedButton.icon(
          onPressed: widget.onRetry,
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white70,
            side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          icon: const Icon(Icons.refresh, size: 16, color: Color(0xFF00E5FF)),
          label: const Text('Подключение к каталогу… Обновить', style: TextStyle(fontSize: 12)),
        ),
      ),
    );
  }
}
