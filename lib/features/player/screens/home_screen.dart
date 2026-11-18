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
import '../../../core/widgets/liquid_glass.dart';
import '../providers/player_provider.dart';
import '../providers/playlists_provider.dart';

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

  final TextEditingController _searchController = TextEditingController();
  List<Track>? _searchResults;
  bool _isSearching = false;
  String? _searchError;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _performSearch(String query) async {
    final q = query.trim();
    if (q.isEmpty) {
      _clearSearch();
      return;
    }
    setState(() {
      _isSearching = true;
      _searchError = null;
    });

    try {
      final results = await ref.read(musicServiceProvider).search(q);
      setState(() {
        _searchResults = results;
        _isSearching = false;
      });
    } catch (e) {
      setState(() {
        _searchError = 'Ошибка поиска: $e';
        _isSearching = false;
      });
    }
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() {
      _searchResults = null;
      _isSearching = false;
      _searchError = null;
    });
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
                padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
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

            // Верхняя строка поиска (Liquid Glass Search)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: _TopSearchBar(
                  controller: _searchController,
                  isLoading: _isSearching,
                  onSubmitted: _performSearch,
                  onClear: _clearSearch,
                ),
              ),
            ),

            // Если выполняется поиск или есть результаты поиска
            if (_searchResults != null) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '🔎 Результаты (${_searchResults!.length})',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF00E5FF),
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.close, size: 14),
                        label: const Text('Сбросить поиск', style: TextStyle(fontSize: 12)),
                        onPressed: _clearSearch,
                      ),
                    ],
                  ),
                ),
              ),
              if (_searchError != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Text(_searchError!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
                  ),
                ),
              if (_searchResults!.isEmpty && !_isSearching)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Text('Ничего не найдено. Попробуйте другой запрос.', style: TextStyle(color: Colors.white54)),
                    ),
                  ),
                )
              else
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => _TrackTile(track: _searchResults![index]),
                    childCount: _searchResults!.length,
                  ),
                ),
            ] else ...[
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
                  if (snap.hasData) {
                    return _HorizontalTrackList(tracks: snap.data!);
                  }
                  if (snap.hasError) {
                    return _ErrorWidget(message: snap.error.toString());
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
            ],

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
                        // Кнопка сердечка прямо на карточке трека
                        Positioned(
                          top: 2,
                          right: 2,
                          child: Consumer(
                            builder: (context, ref, _) {
                              final isLiked = ref.watch(likedTracksProvider).contains(track.id);
                              return GestureDetector(
                                onTap: () => ref.read(likedTracksProvider.notifier).toggleLike(track),
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.55),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    isLiked ? Icons.favorite : Icons.favorite_border,
                                    size: 13,
                                    color: isLiked ? const Color(0xFFFF2D55) : Colors.white70,
                                  ),
                                ),
                              );
                            },
                          ),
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
          const SizedBox(width: 4),
          Text(
            _formatDuration(track.duration),
            style: const TextStyle(color: Colors.white38, fontSize: 11),
          ),
          IconButton(
            iconSize: 18,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: Icon(
              ref.watch(likedTracksProvider).contains(track.id)
                  ? Icons.favorite
                  : Icons.favorite_border,
              color: ref.watch(likedTracksProvider).contains(track.id)
                  ? const Color(0xFFFF2D55)
                  : Colors.white38,
            ),
            tooltip: ref.watch(likedTracksProvider).contains(track.id)
                ? 'Убрать из понравившихся'
                : 'В понравившиеся',
            onPressed: () => ref.read(likedTracksProvider.notifier).toggleLike(track),
          ),
          IconButton(
            iconSize: 18,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: const Icon(Icons.more_vert, color: Colors.white38),
            onPressed: () => _showOptions(context, ref, track),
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

  void _showOptions(BuildContext context, WidgetRef ref, Track track) {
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
              leading: const Icon(Icons.playlist_add, color: Color(0xFF00E5FF), size: 20),
              title: const Text('Добавить в плейлист', style: TextStyle(color: Colors.white, fontSize: 13)),
              onTap: () {
                Navigator.pop(context);
                _showAddToPlaylistSheet(context, ref, track);
              },
            ),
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

  void _showAddToPlaylistSheet(BuildContext context, WidgetRef ref, Track track) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF16132A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        final playlistsAsync = ref.watch(playlistsProvider);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Добавить в плейлист',
                  style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                playlistsAsync.when(
                  loading: () => const Center(child: Padding(
                    padding: EdgeInsets.all(20.0),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )),
                  error: (e, _) => Text('Ошибка: $e', style: const TextStyle(color: Colors.redAccent)),
                  data: (playlists) {
                    final userCustom = playlists.where((p) => !p.isSystem).toList();
                    if (userCustom.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Center(
                          child: Column(
                            children: [
                              const Text(
                                'У вас пока нет пользовательских плейлистов.\nСоздайте новый в разделе «Плейлисты».',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.white54, fontSize: 12),
                              ),
                              const SizedBox(height: 10),
                              ElevatedButton(
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  context.go('/playlists');
                                },
                                child: const Text('Перейти в плейлисты'),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    return ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 260),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: userCustom.length,
                        itemBuilder: (_, idx) {
                          final p = userCustom[idx];
                          return ListTile(
                            dense: true,
                            leading: const Icon(Icons.queue_music, color: Color(0xFF7C4DFF)),
                            title: Text(p.title, style: const TextStyle(color: Colors.white)),
                            subtitle: Text('${p.trackCount} треков', style: const TextStyle(color: Colors.white38, fontSize: 11)),
                            trailing: const Icon(Icons.add, color: Colors.white54, size: 18),
                            onTap: () async {
                              Navigator.pop(ctx);
                              try {
                                await ref.read(musicServiceProvider).addTrackToPlaylist(p.id, track);
                                ref.read(playlistsProvider.notifier).refresh();
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Добавлено в плейлист «${p.title}»'),
                                      backgroundColor: const Color(0xFF221E3B),
                                    ),
                                  );
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('Ошибка: $e'), backgroundColor: Colors.red.shade900),
                                  );
                                }
                              }
                            },
                          );
                        },
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// -----------------------------------------------------------
// Верхняя строка поиска (Liquid Glass Search)
// -----------------------------------------------------------
class _TopSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final bool isLoading;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  const _TopSearchBar({
    required this.controller,
    required this.isLoading,
    required this.onSubmitted,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.12)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          const Icon(Icons.search, size: 18, color: Color(0xFF00E5FF)),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: const InputDecoration(
                hintText: 'Поиск: трек, артист, SoundCloud...',
                hintStyle: TextStyle(color: Colors.white38, fontSize: 13),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              textInputAction: TextInputAction.search,
              onSubmitted: onSubmitted,
            ),
          ),
          if (isLoading)
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF00E5FF)),
            )
          else if (controller.text.isNotEmpty)
            IconButton(
              iconSize: 18,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              icon: const Icon(Icons.clear, color: Colors.white54),
              onPressed: onClear,
            )
          else
            IconButton(
              iconSize: 18,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              icon: const Icon(Icons.arrow_forward_rounded, color: Colors.white38),
              onPressed: () => onSubmitted(controller.text),
            ),
        ],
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
