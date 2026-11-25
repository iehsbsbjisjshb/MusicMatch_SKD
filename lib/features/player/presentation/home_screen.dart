// ============================================================
// ЭКРАН ГЛАВНОЙ СТРАНИЦЫ (КОМПАКТНЫЙ РЕЖИМ)
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/domain/track.dart';
import '../../../core/presentation/app_toast.dart';
import '../../../core/presentation/home_launch_gate.dart';
import '../../../core/presentation/music_animations.dart';
import '../../../core/presentation/streaming_logos.dart';
import '../../../core/services/music_service.dart';
import '../../../core/services/music_preferences_service.dart';
import '../../../core/services/auth_service.dart';
import '../../auth/screens/music_preferences_screen.dart';
import '../../profile/presentation/widgets/profile_settings_page.dart';
import 'liked_tracks_provider.dart';
import 'player_provider.dart';
import 'search_history_provider.dart';
import 'track_actions_sheet.dart';
import 'widgets/home_wave_hero.dart';
import 'widgets/search_filter_sheet.dart';
import 'widgets/search_history_section.dart';

part 'widgets/home_source_selector.dart';
part 'widgets/home_track_carousel.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  static const int _feedPageSize = 30;
  int _visibleFeedCount = _feedPageSize;
  String _selectedSource = 'all';
  late Future<List<Track>> _trendingFuture;
  late Future<List<Track>> _recommendedFuture;
  late Future<List<Track>> _soundCloudViralFuture;
  late Future<List<Track>> _vkHitsFuture;
  late Future<List<Track>> _forYouFuture;
  UserMusicPreferences _userPrefs = const UserMusicPreferences();

  // Встроенный поиск на главном экране
  final _searchCtrl = TextEditingController();
  List<Track>? _rawSearchResults;
  List<Track>? _searchResults;
  bool _searchLoading = false;
  String? _searchError;
  SearchFilters _filters = const SearchFilters();

  @override
  void initState() {
    super.initState();
    if (Hive.isBoxOpen('user_prefs')) {
      final savedSrc = Hive.box('user_prefs').get('pref_default_source') as String?;
      if (savedSrc != null &&
          const {'all', 'liked', 'vk', 'spotify', 'soundcloud', 'youtube'}.contains(savedSrc)) {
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

  bool get _isSearchMode =>
      _searchLoading || _searchResults != null || _searchError != null;

  Future<void> _runSearch(String query) async {
    if (query.trim().isEmpty && _filters.activeCount == 0) {
      _clearSearch();
      return;
    }
    if (query.trim().isNotEmpty) {
      ref.read(searchHistoryProvider.notifier).addQuery(query);
    }

    setState(() {
      _searchLoading = true;
      _searchError = null;
    });
    try {
      final list = await fetchFilteredSearchRaw(
        ref.read(musicServiceProvider),
        query,
        _filters,
      );
      if (mounted) {
        setState(() {
          _rawSearchResults = list;
          _searchResults = _filters.applyTo(list, query: query);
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
      _filters = const SearchFilters();
    });
  }

  void _openSearchFilterSheet() {
    showSearchFilterSheet(
      context: context,
      initial: _filters,
      title: 'Фильтр поиска',
      onApply: (next) {
        final sourceOrMoodChanged =
            next.source != _filters.source || next.mood != _filters.mood;
        if (next.activeCount == 0 && _searchCtrl.text.trim().isEmpty) {
          _clearSearch();
          return;
        }
        setState(() {
          _filters = next;
          if (_rawSearchResults != null && !sourceOrMoodChanged) {
            _searchResults = _filters.applyTo(_rawSearchResults!, query: _searchCtrl.text);
          }
        });
        if (sourceOrMoodChanged ||
            (_rawSearchResults == null && next.activeCount > 0)) {
          _runSearch(_searchCtrl.text);
        }
      },
    );
  }

  Future<List<Track>> _fetchForYou() async {
    final user = ref.read(authUserProvider);
    final prefsSvc = ref.read(musicPreferencesServiceProvider);
    var prefs = user != null
        ? prefsSvc.loadLocal(user.userId)
        : const UserMusicPreferences();
    if (user != null && prefs.isEmpty) {
      prefs = await prefsSvc.fetchPreferences(
        userId: user.userId,
        token: user.token,
      );
    }
    if (mounted) {
      setState(() => _userPrefs = prefs);
    } else {
      _userPrefs = prefs;
    }
    return ref.read(musicServiceProvider).getForYouRecommendations(
          userId: user?.userId ?? '',
          token: user?.token,
          genres: prefs.genres,
          artists: prefs.artists,
        );
  }

  Future<void> _startWave() async {
    try {
      final forYou = await _forYouFuture;
      if (forYou.isNotEmpty) {
        ref.read(playerProvider.notifier).playShuffled(forYou);
        return;
      }
      final trending = await _trendingFuture;
      if (trending.isNotEmpty) {
        ref.read(playerProvider.notifier).playShuffled(trending);
      }
    } catch (_) {}
  }

  Future<void> _openPreferencesEditor() async {
    final updated = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        builder: (_) => const MusicPreferencesScreen(isOnboarding: false),
      ),
    );
    if (updated == true && mounted) {
      setState(() {
        _forYouFuture = _fetchForYou();
      });
    }
  }

  Future<List<Track>> _staggered(int delayMs, Future<List<Track>> Function() run) async {
    if (delayMs > 0) {
      await Future<void>.delayed(Duration(milliseconds: delayMs));
      if (!mounted) return const <Track>[];
    }
    return run();
  }

  void _loadData() {
    final musicService = ref.read(musicServiceProvider);
    final feedSrc = _selectedSource == 'liked' ? 'all' : _selectedSource;
    final gate = ref.read(homeLaunchGateProvider);
    final stagger = gate.gateActive && !gate.dismissed;

    _trendingFuture = musicService.getTrending(source: feedSrc);
    _recommendedFuture = _staggered(
      stagger ? 90 : 0,
      () => musicService.getRecommendations(source: feedSrc),
    );
    _soundCloudViralFuture = _staggered(
      stagger ? 180 : 0,
      () => musicService.getSoundCloudViral(),
    );
    _vkHitsFuture = _staggered(
      stagger ? 270 : 0,
      () => musicService.getVKHits(),
    );
    _forYouFuture = _staggered(
      stagger ? 360 : 0,
      _fetchForYou,
    );
    _trackInitialMenuReadiness([
      _trendingFuture,
      _recommendedFuture,
      _soundCloudViralFuture,
      _vkHitsFuture,
      _forYouFuture,
    ]);
  }

  void _trackInitialMenuReadiness(List<Future<dynamic>> sectionFutures) {
    final gate = ref.read(homeLaunchGateProvider);
    if (!gate.gateActive || gate.menuReportedReady || gate.dismissed) return;

    Future.wait(
      sectionFutures.map((f) => f.then<void>((_) {}, onError: (_, __) {})),
    ).then((_) {
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(homeLaunchGateProvider.notifier).markMenuReady();
      });
    });
  }

  void _onSourceChanged(String source) {
    if (_selectedSource == source) return;
    setState(() {
      _selectedSource = source;
      _visibleFeedCount = _feedPageSize;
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
    ref.listen<bool>(needsTasteOnboardingProvider, (prev, next) {
      if (prev == true && next == false && mounted) {
        setState(() {
          _forYouFuture = _fetchForYou();
        });
      }
    });
    ref.listen<int>(musicPreferencesRevisionProvider, (prev, next) {
      if (prev != next && mounted) {
        setState(() {
          _forYouFuture = _fetchForYou();
        });
      }
    });
    final searchHistory = ref.watch(searchHistoryProvider);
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
            final display = (user?.displayName.isNotEmpty == true)
                ? user!.displayName
                : (user?.username ?? 'Пользователь');
            final initial =
                display.isNotEmpty ? display[0].toUpperCase() : '?';

            return PopupMenuButton<String>(
              tooltip: 'Аккаунт',
              offset: const Offset(0, 44),
              color: const Color(0xFF171529),
              elevation: 14,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: Colors.white.withValues(alpha: 0.12),
                ),
              ),
              icon: CircleAvatar(
                radius: 15,
                backgroundColor: const Color(0xFF7C4DFF),
                child: Text(
                  initial,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              itemBuilder: (_) => <PopupMenuEntry<String>>[
                PopupMenuItem<String>(
                  enabled: false,
                  height: 52,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        display,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (user?.email.isNotEmpty == true)
                        Text(
                          user!.email,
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
                const PopupMenuDivider(height: 8),
                const PopupMenuItem<String>(
                  value: 'profile',
                  child: Row(
                    children: [
                      Icon(Icons.person_outline_rounded,
                          size: 18, color: Colors.white70),
                      SizedBox(width: 10),
                      Text('Мой профиль',
                          style: TextStyle(color: Colors.white, fontSize: 13)),
                    ],
                  ),
                ),
                const PopupMenuItem<String>(
                  value: 'liked',
                  child: Row(
                    children: [
                      Icon(Icons.favorite_outline_rounded,
                          size: 18, color: Color(0xFFFF4D9D)),
                      SizedBox(width: 10),
                      Text('Любимые треки',
                          style: TextStyle(color: Colors.white, fontSize: 13)),
                    ],
                  ),
                ),
                const PopupMenuItem<String>(
                  value: 'tastes',
                  child: Row(
                    children: [
                      Icon(Icons.auto_awesome_outlined,
                          size: 18, color: Color(0xFF00E5FF)),
                      SizedBox(width: 10),
                      Text('Музыкальные вкусы',
                          style: TextStyle(color: Colors.white, fontSize: 13)),
                    ],
                  ),
                ),
                const PopupMenuItem<String>(
                  value: 'settings',
                  child: Row(
                    children: [
                      Icon(Icons.settings_outlined,
                          size: 18, color: Colors.white70),
                      SizedBox(width: 10),
                      Text('Настройки',
                          style: TextStyle(color: Colors.white, fontSize: 13)),
                    ],
                  ),
                ),
                const PopupMenuDivider(height: 8),
                const PopupMenuItem<String>(
                  value: 'logout',
                  child: Row(
                    children: [
                      Icon(Icons.logout_rounded,
                          size: 18, color: Colors.redAccent),
                      SizedBox(width: 10),
                      Text('Выйти',
                          style:
                              TextStyle(color: Colors.redAccent, fontSize: 13)),
                    ],
                  ),
                ),
              ],
              onSelected: (v) {
                if (v == 'profile') {
                  context.go('/profile');
                } else if (v == 'liked') {
                  _onSourceChanged('liked');
                } else if (v == 'tastes') {
                  _openPreferencesEditor();
                } else if (v == 'settings') {
                  Navigator.of(context, rootNavigator: true).push(
                    MaterialPageRoute(
                      builder: (_) => const ProfileSettingsPage(),
                    ),
                  );
                } else if (v == 'logout') {
                  ref.read(authServiceProvider).logout();
                  ref.read(needsTasteOnboardingProvider.notifier).state = false;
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
          setState(_loadData);
        },
        child: CustomScrollView(
          slivers: [
            // Заголовок и встроенная строка поиска музыки
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 46,
                            child: TextField(
                              controller: _searchCtrl,
                              style: const TextStyle(color: Colors.white, fontSize: 13.5),
                              textInputAction: TextInputAction.search,
                              onSubmitted: _runSearch,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                hintText: 'Поиск треков, артистов или ссылки VK...',
                                hintStyle: const TextStyle(color: Colors.white38, fontSize: 13),
                                prefixIcon: const Icon(Icons.search_rounded, size: 19, color: Colors.white54),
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
                                fillColor: const Color(0xFF11121A),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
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
                              height: 46,
                              width: 46,
                              decoration: BoxDecoration(
                                color: _filters.activeCount > 0
                                    ? const Color(0xFF7C4DFF).withValues(alpha: 0.25)
                                    : const Color(0xFF11121A),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _filters.activeCount > 0
                                      ? const Color(0xFF00E5FF)
                                      : Colors.white.withValues(alpha: 0.08),
                                ),
                              ),
                              child: IconButton(
                                icon: Icon(
                                  Icons.tune,
                                  size: 19,
                                  color: _filters.activeCount > 0
                                      ? const Color(0xFF00E5FF)
                                      : Colors.white70,
                                ),
                                tooltip: 'Фильтр поиска',
                                onPressed: _openSearchFilterSheet,
                              ),
                            ),
                            if (_filters.activeCount > 0)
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
                                    '${_filters.activeCount}',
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
                    if (!_isSearchMode && searchHistory.isNotEmpty)
                      SearchHistorySection(
                        history: searchHistory,
                        compact: true,
                        onSelect: (q) {
                          _searchCtrl.text = q;
                          _runSearch(q);
                        },
                        onRemove: (q) =>
                            ref.read(searchHistoryProvider.notifier).removeQuery(q),
                        onClearAll: () {
                          ref.read(searchHistoryProvider.notifier).clearAll();
                          AppToast.show(context, 'История поиска очищена');
                        },
                      ),
                    if (!_isSearchMode) ...[
                      const SizedBox(height: 14),
                      HomeWaveHeroSection(
                        onStartWave: _startWave,
                        onMoodTap: (q) {
                          _searchCtrl.text = q;
                          _runSearch(q);
                        },
                        onOpenLiked: () => _onSourceChanged('liked'),
                        onOpenTastes: _openPreferencesEditor,
                      ),
                    ],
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
            if (_selectedSource == 'all') ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.auto_awesome, color: Color(0xFF00E5FF), size: 17),
                          SizedBox(width: 6),
                          Text(
                            'Рекомендации для вас',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      TextButton.icon(
                        onPressed: _openPreferencesEditor,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.tune, size: 14, color: Color(0xFF00E5FF)),
                        label: Text(
                          _userPrefs.isEmpty ? 'Выбрать вкусы' : 'Мои вкусы',
                          style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_userPrefs.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final tag in [
                          ..._userPrefs.artists,
                          ..._userPrefs.genres,
                        ].take(5))
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF7C4DFF).withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFF00E5FF).withValues(alpha: 0.35),
                              ),
                            ),
                            child: Text(
                              tag,
                              style: const TextStyle(color: Colors.white70, fontSize: 11),
                            ),
                          ),
                      ],
                    ),
                  ),
                )
              else
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: InkWell(
                      onTap: _openPreferencesEditor,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF7C4DFF).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFF00E5FF).withValues(alpha: 0.3),
                          ),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.music_note, color: Color(0xFF00E5FF), size: 18),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Укажите любимые жанры и артистов для точных рекомендаций',
                                style: TextStyle(color: Colors.white70, fontSize: 12),
                              ),
                            ),
                            Icon(Icons.chevron_right, color: Colors.white54, size: 18),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              SliverToBoxAdapter(
                child: FutureBuilder<List<Track>>(
                  future: _forYouFuture,
                  builder: (context, snap) {
                    if (snap.connectionState == ConnectionState.waiting) {
                      return const HomeHorizontalFeedSkeleton();
                    }
                    if (snap.hasData && snap.data!.isNotEmpty) {
                      return _HorizontalTrackList(tracks: snap.data!);
                    }
                    if (snap.hasError) {
                      return const SizedBox.shrink();
                    }
                    return const HomeHorizontalFeedSkeleton();
                  },
                ),
              ),
            ],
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
                            : _selectedSource == 'vk'
                                    ? 'VK Музыка'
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

            // VK Музыка (при выборе "Все стриминги")
            if (_selectedSource == 'all') ...[
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Row(
                    children: [
                      StreamingLogo(source: 'vk', size: 18),
                      SizedBox(width: 8),
                      Text(
                        'VK Музыка: Чарт и новинки',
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
                  future: _vkHitsFuture,
                  builder: (context, snap) {
                    if (snap.hasData && snap.data!.isNotEmpty) {
                      return _HorizontalTrackList(tracks: snap.data!);
                    }
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ],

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
                              : _selectedSource == 'vk'
                                      ? 'VK Музыка: Топ чарт'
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
                  final allTracks = snap.data!;
                  final visibleCount = allTracks.length < _visibleFeedCount
                      ? allTracks.length
                      : _visibleFeedCount;
                  final remaining = allTracks.length - visibleCount;

                  return SliverMainAxisGroup(
                    slivers: [
                      SliverFixedExtentList(
                        itemExtent: 74.0,
                        delegate: SliverChildBuilderDelegate(
                          (context, index) => RepaintBoundary(
                            child: _TrackTile(
                              track: allTracks[index],
                              queue: allTracks,
                            ),
                          ),
                          childCount: visibleCount,
                        ),
                      ),
                      if (remaining > 0)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                            child: Center(
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  setState(() {
                                    _visibleFeedCount += _feedPageSize;
                                  });
                                },
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  backgroundColor:
                                      Colors.white.withValues(alpha: 0.06),
                                  side: BorderSide(
                                    color: const Color(0xFF7C4DFF)
                                        .withValues(alpha: 0.55),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 22,
                                    vertical: 12,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.expand_more_rounded,
                                  color: Color(0xFF00E5FF),
                                  size: 20,
                                ),
                                label: Text(
                                  'Загрузить ещё (осталось $remaining)',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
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
