// ============================================================
// ЭКРАН ГЛАВНОЙ СТРАНИЦЫ (КОМПАКТНЫЙ РЕЖИМ)
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/domain/track.dart';
import '../../../core/presentation/music_animations.dart';
import '../../../core/presentation/streaming_logos.dart';
import '../../../core/services/music_service.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/presentation/server_settings_dialog.dart';
import 'liked_tracks_provider.dart';
import 'player_provider.dart';
import 'track_actions_sheet.dart';

part 'widgets/home_source_selector.dart';
part 'widgets/home_track_carousel.dart';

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

  // Встроенный поиск на главном экране
  final _searchCtrl = TextEditingController();
  List<Track>? _rawSearchResults;
  List<Track>? _searchResults;
  bool _searchLoading = false;
  String? _searchError;
  String _filterSource = 'all';
  String _filterMood = '';
  String _filterDuration = 'any';
  String _filterSort = 'relevance';

  static const _moodOptions = [
    '',
    'Рок',
    'Поп',
    'Хип-хоп',
    'Электроника',
    'Фонк',
    'Джаз',
    'Lo-Fi',
  ];

  @override
  void initState() {
    super.initState();
    if (Hive.isBoxOpen('user_prefs')) {
      final savedSrc = Hive.box('user_prefs').get('pref_default_source') as String?;
      if (savedSrc != null &&
          const {'all', 'liked', 'spotify', 'soundcloud', 'youtube'}.contains(savedSrc)) {
        _selectedSource = savedSrc;
      }
    }
    _loadData();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  int get _activeFilterCount {
    int count = 0;
    if (_filterSource != 'all') count++;
    if (_filterMood.isNotEmpty) count++;
    if (_filterDuration != 'any') count++;
    if (_filterSort != 'relevance') count++;
    return count;
  }

  bool get _isSearchMode =>
      _searchLoading || _searchResults != null || _searchError != null;

  (int?, int?) get _durationBounds => switch (_filterDuration) {
        'short' => (null, 180),
        'medium' => (180, 300),
        'long' => (300, null),
        _ => (null, null),
      };

  List<Track> _applyLocalSearchFilters(List<Track> input) {
    final (minDur, maxDur) = _durationBounds;
    final filtered = input.where((t) {
      if (_filterSource != 'all' && t.source != _filterSource) return false;
      final sec = t.duration.inSeconds;
      if (minDur != null && sec < minDur) return false;
      if (maxDur != null && sec > maxDur) return false;
      return true;
    }).toList();

    switch (_filterSort) {
      case 'duration_asc':
        filtered.sort((a, b) => a.duration.inSeconds.compareTo(b.duration.inSeconds));
      case 'duration_desc':
        filtered.sort((a, b) => b.duration.inSeconds.compareTo(a.duration.inSeconds));
      case 'title':
        filtered.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    }
    return filtered;
  }

  Future<void> _runSearch(String query) async {
    final trimmed = query.trim();
    final effectiveQuery = [trimmed, if (_filterMood.isNotEmpty) _filterMood]
        .where((s) => s.isNotEmpty)
        .join(' ');
    if (effectiveQuery.isEmpty) {
      _clearSearch();
      return;
    }

    setState(() {
      _searchLoading = true;
      _searchError = null;
    });
    final (minDur, maxDur) = _durationBounds;
    try {
      final list = await ref.read(musicServiceProvider).search(
            effectiveQuery,
            source: _filterSource,
            minDurationSeconds: minDur,
            maxDurationSeconds: maxDur,
            sort: _filterSort,
          );
      if (mounted) {
        setState(() {
          _rawSearchResults = list;
          _searchResults = _applyLocalSearchFilters(list);
          _searchLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _searchError = e.toString();
          _searchLoading = false;
        });
      }
    }
  }

  void _clearSearch() {
    _searchCtrl.clear();
    setState(() {
      _rawSearchResults = null;
      _searchResults = null;
      _searchError = null;
      _searchLoading = false;
      _filterSource = 'all';
      _filterMood = '';
      _filterDuration = 'any';
      _filterSort = 'relevance';
    });
  }

  void _openSearchFilterSheet() {
    String tmpSource = _filterSource;
    String tmpMood = _filterMood;
    String tmpDuration = _filterDuration;
    String tmpSort = _filterSort;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141322),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Фильтр поиска',
                      style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                    TextButton(
                      onPressed: () {
                        setModalState(() {
                          tmpSource = 'all';
                          tmpMood = '';
                          tmpDuration = 'any';
                          tmpSort = 'relevance';
                        });
                      },
                      child: const Text('Сбросить', style: TextStyle(color: Color(0xFF00E5FF))),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text('Источник', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final item in const [('all', 'Все'), ('youtube', 'YouTube Music'), ('soundcloud', 'SoundCloud')])
                      ChoiceChip(
                        label: Text(item.$2, style: const TextStyle(fontSize: 12)),
                        selected: tmpSource == item.$1,
                        selectedColor: const Color(0xFF7C4DFF),
                        backgroundColor: Colors.white.withValues(alpha: 0.06),
                        labelStyle: TextStyle(color: tmpSource == item.$1 ? Colors.white : Colors.white70),
                        onSelected: (_) => setModalState(() => tmpSource = item.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Жанр / Настроение', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final m in _moodOptions)
                      ChoiceChip(
                        label: Text(m.isEmpty ? 'Любой' : m, style: const TextStyle(fontSize: 12)),
                        selected: tmpMood == m,
                        selectedColor: const Color(0xFF7C4DFF),
                        backgroundColor: Colors.white.withValues(alpha: 0.06),
                        labelStyle: TextStyle(color: tmpMood == m ? Colors.white : Colors.white70),
                        onSelected: (_) => setModalState(() => tmpMood = m),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Длительность', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final item in const [
                      ('any', 'Любая'),
                      ('short', '< 3 мин'),
                      ('medium', '3–5 мин'),
                      ('long', '> 5 мин'),
                    ])
                      ChoiceChip(
                        label: Text(item.$2, style: const TextStyle(fontSize: 12)),
                        selected: tmpDuration == item.$1,
                        selectedColor: const Color(0xFF00E5FF).withValues(alpha: 0.3),
                        backgroundColor: Colors.white.withValues(alpha: 0.06),
                        labelStyle: TextStyle(color: tmpDuration == item.$1 ? Colors.white : Colors.white70),
                        onSelected: (_) => setModalState(() => tmpDuration = item.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('Сортировка', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final item in const [
                      ('relevance', 'По релевантности'),
                      ('duration_asc', 'Короче сначала'),
                      ('duration_desc', 'Длиннее сначала'),
                      ('title', 'По названию (А–Я)'),
                    ])
                      ChoiceChip(
                        label: Text(item.$2, style: const TextStyle(fontSize: 12)),
                        selected: tmpSort == item.$1,
                        selectedColor: const Color(0xFF7C4DFF),
                        backgroundColor: Colors.white.withValues(alpha: 0.06),
                        labelStyle: TextStyle(color: tmpSort == item.$1 ? Colors.white : Colors.white70),
                        onSelected: (_) => setModalState(() => tmpSort = item.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF7C4DFF),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () {
                      final sourceOrMoodChanged = tmpSource != _filterSource || tmpMood != _filterMood;
                      setState(() {
                        _filterSource = tmpSource;
                        _filterMood = tmpMood;
                        _filterDuration = tmpDuration;
                        _filterSort = tmpSort;
                        if (_rawSearchResults != null && !sourceOrMoodChanged) {
                          _searchResults = _applyLocalSearchFilters(_rawSearchResults!);
                        }
                      });
                      Navigator.pop(ctx);
                      if (sourceOrMoodChanged || (_rawSearchResults == null && tmpMood.isNotEmpty)) {
                        _runSearch(_searchCtrl.text);
                      }
                    },
                    child: const Text('Применить фильтр', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _loadData() {
    final musicService = ref.read(musicServiceProvider);
    final feedSrc = _selectedSource == 'liked' ? 'all' : _selectedSource;
    _trendingFuture = musicService.getTrending(source: feedSrc);
    _recommendedFuture = musicService.getRecommendations(source: feedSrc);
    _soundCloudViralFuture = musicService.getSoundCloudViral();
  }

  void _onSourceChanged(String source) {
    if (_selectedSource == source) return;
    setState(() {
      _selectedSource = source;
      if (source == 'liked') {
        ref.read(likedTracksProvider.notifier).refresh();
        return;
      }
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
            // Заголовок и встроенная строка поиска музыки
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Что слушаем сегодня?',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 42,
                            child: TextField(
                              controller: _searchCtrl,
                              style: const TextStyle(color: Colors.white, fontSize: 13),
                              textInputAction: TextInputAction.search,
                              onSubmitted: _runSearch,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                hintText: 'Поиск треков, исполнителей...',
                                hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                                prefixIcon: const Icon(Icons.search, size: 19, color: Colors.white54),
                                suffixIcon: _searchLoading
                                    ? const Padding(
                                        padding: EdgeInsets.all(11),
                                        child: SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        ),
                                      )
                                    : (_searchCtrl.text.isNotEmpty || _isSearchMode)
                                        ? IconButton(
                                            icon: const Icon(Icons.clear, size: 18, color: Colors.white54),
                                            tooltip: 'Очистить поиск',
                                            onPressed: _clearSearch,
                                          )
                                        : null,
                                filled: true,
                                isDense: true,
                                fillColor: Colors.white.withValues(alpha: 0.08),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: const BorderSide(color: Color(0xFF00E5FF), width: 1.2),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              height: 42,
                              width: 42,
                              decoration: BoxDecoration(
                                color: _activeFilterCount > 0
                                    ? const Color(0xFF7C4DFF).withValues(alpha: 0.3)
                                    : Colors.white.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _activeFilterCount > 0
                                      ? const Color(0xFF00E5FF)
                                      : Colors.white.withValues(alpha: 0.14),
                                ),
                              ),
                              child: IconButton(
                                icon: Icon(
                                  Icons.tune,
                                  size: 19,
                                  color: _activeFilterCount > 0
                                      ? const Color(0xFF00E5FF)
                                      : Colors.white70,
                                ),
                                tooltip: 'Фильтр поиска',
                                onPressed: _openSearchFilterSheet,
                              ),
                            ),
                            if (_activeFilterCount > 0)
                              Positioned(
                                right: -3,
                                top: -3,
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: const BoxDecoration(
                                    color: Color(0xFF7C4DFF),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Text(
                                    '$_activeFilterCount',
                                    style: const TextStyle(
                                      fontSize: 9,
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            if (_isSearchMode) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _searchLoading
                            ? 'Ищем треки...'
                            : 'Результаты поиска (${_searchResults?.length ?? 0})',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _clearSearch,
                        icon: const Icon(Icons.arrow_back, size: 15, color: Color(0xFF00E5FF)),
                        label: const Text(
                          'К ленте',
                          style: TextStyle(color: Color(0xFF00E5FF), fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_searchLoading)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: HomeVerticalFeedSkeleton(count: 6),
                  ),
                )
              else if (_searchError != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Column(
                        children: [
                          Text(
                            _searchError!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.redAccent, fontSize: 13),
                          ),
                          const SizedBox(height: 10),
                          ElevatedButton(
                            onPressed: () => _runSearch(_searchCtrl.text),
                            child: const Text('Повторить'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else if (_searchResults != null && _searchResults!.isEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 44, horizontal: 24),
                    child: Center(
                      child: Text(
                        'Ничего не найдено. Попробуйте другой запрос или сбросьте фильтры.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54, fontSize: 13),
                      ),
                    ),
                  ),
                )
              else if (_searchResults != null)
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => _TrackTile(
                      track: _searchResults![index],
                      queue: _searchResults!,
                    ),
                    childCount: _searchResults!.length,
                  ),
                ),
            ] else ...[
            // Селектор стримингов (Все стриминги, Любимые, Spotify, SoundCloud, YouTube Music)
            SliverToBoxAdapter(
              child: _StreamingSourceSelector(
                selectedSource: _selectedSource,
                onSourceChanged: _onSourceChanged,
              ),
            ),

            if (_selectedSource == 'liked') ...[
              SliverToBoxAdapter(
                child: Consumer(
                  builder: (ctx, cRef, _) {
                    final likedState = cRef.watch(likedTracksProvider);
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '❤️ Любимые треки (${likedState.tracks.length})',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (likedState.isLoading)
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              Consumer(
                builder: (ctx, cRef, _) {
                  final likedTracks = cRef.watch(likedTracksProvider).tracks;
                  if (likedTracks.isEmpty) {
                    return SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
                        child: Column(
                          children: const [
                            Icon(Icons.favorite_border, color: Colors.white30, size: 48),
                            SizedBox(height: 12),
                            Text(
                              'Пока нет любимых треков',
                              style: TextStyle(color: Colors.white70, fontSize: 15, fontWeight: FontWeight.w600),
                            ),
                            SizedBox(height: 6),
                            Text(
                              'Нажмите ❤️ на любом треке в ленте, поиске или плеере',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white38, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  return SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => _TrackTile(
                        track: likedTracks[index],
                        queue: likedTracks,
                      ),
                      childCount: likedTracks.length,
                    ),
                  );
                },
              ),
            ] else ...[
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
                  return const HomeHorizontalFeedSkeleton();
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
                      StreamingLogo(source: 'soundcloud', size: 18),
                      SizedBox(width: 8),
                      Text(
                        'SoundCloud: Phonk & Underground',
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
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        StreamingLogo(source: _selectedSource, size: 18),
                        const SizedBox(width: 8),
                        Text(
                          _selectedSource == 'all'
                              ? 'Смешанные рекомендации'
                              : _selectedSource == 'spotify'
                                  ? 'Spotify: Топ чарты'
                                  : _selectedSource == 'soundcloud'
                                      ? 'SoundCloud: Трендовое'
                                      : 'YouTube Music: Хиты',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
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
                      (context, index) => _TrackTile(
                        track: snap.data![index],
                        queue: snap.data!,
                      ),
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
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: HomeVerticalFeedSkeleton(count: 6),
                  ),
                );
              },
            ),
            ],
            ],

            const SliverToBoxAdapter(child: SizedBox(height: 60)),
          ],
        ),
      ),
    );
  }
}
