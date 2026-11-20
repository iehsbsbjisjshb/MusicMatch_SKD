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

    if (source == 'soundcloud') {
      color = const Color(0xFFFF5500);
      label = 'SoundCloud';
    } else if (source == 'spotify') {
      color = const Color(0xFF1ED760);
      label = 'Spotify';
    } else {
      color = const Color(0xFFFF4444);
      label = 'YouTube';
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
            StreamingLogo(source: source, size: 10),
            const SizedBox(width: 4),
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
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          StreamingLogo(source: source, size: 10),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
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
    ('Все стриминги (Микс)', 'all'),
    ('Любимые', 'liked'),
    ('Spotify Hits', 'spotify'),
    ('SoundCloud', 'soundcloud'),
    ('YouTube Music', 'youtube'),
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 38,
      child: _HorizontalScrollControls(
        arrowTop: 5,
        arrowSize: 28,
        builder: (controller) => ListView.builder(
          controller: controller,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          itemCount: _sources.length,
          itemBuilder: (context, index) {
            final item = _sources[index];
            final isSelected = selectedSource == item.$2;

            return GestureDetector(
              onTap: () => onSourceChanged(item.$2),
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
                    StreamingLogo(source: item.$2, size: 17),
                    const SizedBox(width: 7),
                    Text(
                      item.$1,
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
      ),
    );
  }
}

// -----------------------------------------------------------
// Обёртка для горизонтальных списков: добавляет кнопки < и > при переполнении
// -----------------------------------------------------------
class _HorizontalScrollControls extends StatefulWidget {
  final Widget Function(ScrollController controller) builder;
  final double arrowTop;
  final double arrowSize;

  const _HorizontalScrollControls({
    required this.builder,
    this.arrowTop = 38,
    this.arrowSize = 32,
  });

  @override
  State<_HorizontalScrollControls> createState() =>
      _HorizontalScrollControlsState();
}

class _HorizontalScrollControlsState extends State<_HorizontalScrollControls> {
  final ScrollController _controller = ScrollController();
  bool _canScrollLeft = false;
  bool _canScrollRight = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_updateArrows);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateArrows());
  }

  @override
  void dispose() {
    _controller.removeListener(_updateArrows);
    _controller.dispose();
    super.dispose();
  }

  void _updateArrows() {
    if (!mounted || !_controller.hasClients) return;
    final pos = _controller.position;
    final left = pos.pixels > 4;
    final right = pos.pixels < pos.maxScrollExtent - 4;
    if (left != _canScrollLeft || right != _canScrollRight) {
      setState(() {
        _canScrollLeft = left;
        _canScrollRight = right;
      });
    }
  }

  void _scrollBy(double delta) {
    if (!_controller.hasClients) return;
    final pos = _controller.position;
    final target = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _updateArrows());
        return false;
      },
      child: Stack(
        children: [
          widget.builder(_controller),
          if (_canScrollLeft)
            Positioned(
              left: 6,
              top: widget.arrowTop,
              child: _ScrollArrowButton(
                icon: Icons.chevron_left_rounded,
                size: widget.arrowSize,
                onTap: () => _scrollBy(-260),
              ),
            ),
          if (_canScrollRight)
            Positioned(
              right: 6,
              top: widget.arrowTop,
              child: _ScrollArrowButton(
                icon: Icons.chevron_right_rounded,
                size: widget.arrowSize,
                onTap: () => _scrollBy(260),
              ),
            ),
        ],
      ),
    );
  }
}

class _ScrollArrowButton extends StatelessWidget {
  final IconData icon;
  final double size;
  final VoidCallback onTap;

  const _ScrollArrowButton({
    required this.icon,
    required this.size,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(size),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xD916142A),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.22),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Icon(
            icon,
            color: Colors.white,
            size: size * 0.68,
          ),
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
      height: 152,
      child: _HorizontalScrollControls(
        arrowTop: 38,
        arrowSize: 32,
        builder: (controller) => ListView.builder(
          controller: controller,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          itemCount: tracks.length,
        itemBuilder: (context, index) {
          final track = tracks[index];
          return GestureDetector(
            onTap: () => ref
                .read(playerProvider.notifier)
                .play(track, queue: tracks),
            onLongPress: () => showTrackOptionsSheet(context, ref, track),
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
                        Positioned(
                          top: 4,
                          right: 4,
                          child: Consumer(
                            builder: (ctx, cRef, _) {
                              final isLiked = cRef.watch(
                                likedTracksProvider.select((s) => s.isTrackLiked(track)),
                              );
                              return GestureDetector(
                                onTap: () => cRef
                                    .read(likedTracksProvider.notifier)
                                    .toggleLike(track),
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.55),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    isLiked ? Icons.favorite : Icons.favorite_border,
                                    size: 14,
                                    color: isLiked ? Colors.pinkAccent : Colors.white70,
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
      ),
    );
  }
}

// -----------------------------------------------------------
// Компактная строка трека в списке
// -----------------------------------------------------------
class _TrackTile extends ConsumerWidget {
  final Track track;
  final List<Track>? queue;

  const _TrackTile({required this.track, this.queue});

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
          if (isCurrentTrack)
            MiniEqualizerBars(isPlaying: playerState.isPlaying, size: 15),
          const SizedBox(width: 6),
          Text(
            _formatDuration(track.duration),
            style: const TextStyle(color: Colors.white38, fontSize: 11),
          ),
          Consumer(
            builder: (ctx, cRef, _) {
              final isLiked = cRef.watch(
                likedTracksProvider.select((s) => s.isTrackLiked(track)),
              );
              return AnimatedLikeButton(
                isLiked: isLiked,
                iconSize: 18,
                onPressed: () =>
                    cRef.read(likedTracksProvider.notifier).toggleLike(track),
              );
            },
          ),
          IconButton(
            iconSize: 17,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            tooltip: 'Поделиться',
            icon: const Icon(Icons.send_rounded, color: Color(0xFF00E5FF)),
            onPressed: () => showShareTrackSheet(context, ref, track),
          ),
          IconButton(
            iconSize: 18,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: const Icon(Icons.more_vert, color: Colors.white54),
            onPressed: () => showTrackOptionsSheet(context, ref, track),
          ),
        ],
      ),
      onLongPress: () => showTrackOptionsSheet(context, ref, track),
      onTap: () => ref.read(playerProvider.notifier).play(track, queue: queue),
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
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
