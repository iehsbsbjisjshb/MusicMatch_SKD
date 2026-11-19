// ============================================================
// ЭКРАН ПОИСКА (КОМПАКТНЫЙ)
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../../core/domain/track.dart';
import '../../../core/services/music_service.dart';
import 'liked_tracks_provider.dart';
import 'player_provider.dart';
import 'track_actions_sheet.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  List<Track>? _rawResults;
  List<Track>? _results;
  bool _isLoading = false;
  String? _error;

  String _source = 'all'; // all, youtube, soundcloud
  String _mood = ''; // жанр / настроение
  String _durationFilter = 'any'; // any, short, medium, long
  String _sort = 'relevance'; // relevance, duration_asc, duration_desc, title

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

  int get _activeFilterCount {
    int count = 0;
    if (_source != 'all') count++;
    if (_mood.isNotEmpty) count++;
    if (_durationFilter != 'any') count++;
    if (_sort != 'relevance') count++;
    return count;
  }

  (int?, int?) get _durationBounds => switch (_durationFilter) {
        'short' => (null, 180),
        'medium' => (180, 300),
        'long' => (300, null),
        _ => (null, null),
      };

  List<Track> _applyLocalFilters(List<Track> input) {
    final (minDur, maxDur) = _durationBounds;
    final filtered = input.where((t) {
      if (_source != 'all' && t.source != _source) return false;
      final sec = t.duration.inSeconds;
      if (minDur != null && sec < minDur) return false;
      if (maxDur != null && sec > maxDur) return false;
      return true;
    }).toList();

    switch (_sort) {
      case 'duration_asc':
        filtered.sort((a, b) => a.duration.inSeconds.compareTo(b.duration.inSeconds));
      case 'duration_desc':
        filtered.sort((a, b) => b.duration.inSeconds.compareTo(a.duration.inSeconds));
      case 'title':
        filtered.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    }
    return filtered;
  }

  Future<void> _search(String query) async {
    final trimmed = query.trim();
    final effectiveQuery = [trimmed, if (_mood.isNotEmpty) _mood]
        .where((s) => s.isNotEmpty)
        .join(' ');
    if (effectiveQuery.isEmpty) return;

    setState(() { _isLoading = true; _error = null; });
    final (minDur, maxDur) = _durationBounds;

    try {
      final results = await ref.read(musicServiceProvider).search(
            effectiveQuery,
            source: _source,
            minDurationSeconds: minDur,
            maxDurationSeconds: maxDur,
            sort: _sort,
          );
      setState(() {
        _rawResults = results;
        _results = _applyLocalFilters(results);
        _isLoading = false;
      });
    } catch (e) {
      setState(() { _error = e.toString(); _isLoading = false; });
    }
  }

  void _openFilterSheet() {
    String tmpSource = _source;
    String tmpMood = _mood;
    String tmpDuration = _durationFilter;
    String tmpSort = _sort;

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
                      'Расширенный фильтр',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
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
                      child: const Text(
                        'Сбросить',
                        style: TextStyle(color: Color(0xFF00E5FF), fontSize: 13),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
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
                const SizedBox(height: 14),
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
                const SizedBox(height: 14),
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
                const SizedBox(height: 14),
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
                const SizedBox(height: 18),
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
                      final sourceOrMoodChanged = tmpSource != _source || tmpMood != _mood;
                      setState(() {
                        _source = tmpSource;
                        _mood = tmpMood;
                        _durationFilter = tmpDuration;
                        _sort = tmpSort;
                        if (_rawResults != null && !sourceOrMoodChanged) {
                          _results = _applyLocalFilters(_rawResults!);
                        }
                      });
                      Navigator.of(ctx).pop();
                      if (sourceOrMoodChanged || (_rawResults == null && tmpMood.isNotEmpty)) {
                        _search(_controller.text);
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

  @override
  Widget build(BuildContext context) {
    final activeFilters = _activeFilterCount;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 46,
        title: const Text('Поиск музыки', style: TextStyle(fontSize: 16)),
        actions: [
          Stack(
            alignment: Alignment.center,
            children: [
              IconButton(
                icon: Icon(
                  Icons.tune,
                  color: activeFilters > 0 ? const Color(0xFF00E5FF) : Colors.white70,
                ),
                tooltip: 'Расширенный фильтр',
                onPressed: _openFilterSheet,
              ),
              if (activeFilters > 0)
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      color: Color(0xFF7C4DFF),
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '$activeFilters',
                      style: const TextStyle(fontSize: 9, color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 42,
                    child: SearchBar(
                      controller: _controller,
                      hintText: 'Трек, исполнитель или альбом...',
                      hintStyle: WidgetStateProperty.all(
                        const TextStyle(color: Colors.white38, fontSize: 13),
                      ),
                      textStyle: WidgetStateProperty.all(
                        const TextStyle(color: Colors.white, fontSize: 13),
                      ),
                      padding: WidgetStateProperty.all(
                        const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      elevation: WidgetStateProperty.all(0),
                      backgroundColor: WidgetStateProperty.all(Colors.white.withOpacity(0.07)),
                      side: WidgetStateProperty.all(
                        BorderSide(color: Colors.white.withOpacity(0.14), width: 1),
                      ),
                      shape: WidgetStateProperty.all(
                        RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      leading: const Icon(Icons.search, size: 18, color: Colors.white54),
                      trailing: [
                        if (_isLoading)
                          const Padding(
                            padding: EdgeInsets.only(right: 8),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        else if (_controller.text.isNotEmpty)
                          IconButton(
                            iconSize: 18,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                            icon: const Icon(Icons.clear, color: Colors.white38),
                            onPressed: () {
                              _controller.clear();
                              setState(() {
                                _rawResults = null;
                                _results = null;
                              });
                            },
                          ),
                      ],
                      onSubmitted: _search,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 42,
                  child: OutlinedButton.icon(
                    onPressed: _openFilterSheet,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      side: BorderSide(
                        color: activeFilters > 0 ? const Color(0xFF00E5FF) : Colors.white24,
                      ),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: Icon(
                      Icons.tune,
                      size: 16,
                      color: activeFilters > 0 ? const Color(0xFF00E5FF) : Colors.white70,
                    ),
                    label: Text(
                      activeFilters > 0 ? 'Фильтр ($activeFilters)' : 'Фильтр',
                      style: TextStyle(
                        fontSize: 12,
                        color: activeFilters > 0 ? const Color(0xFF00E5FF) : Colors.white70,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (activeFilters > 0)
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  if (_source != 'all')
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InputChip(
                        label: Text(_source == 'youtube' ? 'YouTube' : 'SoundCloud', style: const TextStyle(fontSize: 11, color: Colors.white)),
                        backgroundColor: const Color(0xFF7C4DFF).withValues(alpha: 0.35),
                        deleteIconColor: Colors.white70,
                        onDeleted: () {
                          setState(() => _source = 'all');
                          _search(_controller.text);
                        },
                      ),
                    ),
                  if (_mood.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InputChip(
                        label: Text(_mood, style: const TextStyle(fontSize: 11, color: Colors.white)),
                        backgroundColor: const Color(0xFF7C4DFF).withValues(alpha: 0.35),
                        deleteIconColor: Colors.white70,
                        onDeleted: () {
                          setState(() => _mood = '');
                          _search(_controller.text);
                        },
                      ),
                    ),
                  if (_durationFilter != 'any')
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InputChip(
                        label: Text(
                          _durationFilter == 'short'
                              ? '< 3 мин'
                              : (_durationFilter == 'medium' ? '3–5 мин' : '> 5 мин'),
                          style: const TextStyle(fontSize: 11, color: Colors.white),
                        ),
                        backgroundColor: const Color(0xFF00E5FF).withValues(alpha: 0.25),
                        deleteIconColor: Colors.white70,
                        onDeleted: () {
                          setState(() {
                            _durationFilter = 'any';
                            if (_rawResults != null) _results = _applyLocalFilters(_rawResults!);
                          });
                        },
                      ),
                    ),
                  if (_sort != 'relevance')
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InputChip(
                        label: Text(
                          _sort == 'duration_asc'
                              ? 'Короче сначала'
                              : (_sort == 'duration_desc' ? 'Длиннее сначала' : 'А–Я'),
                          style: const TextStyle(fontSize: 11, color: Colors.white),
                        ),
                        backgroundColor: const Color(0xFF7C4DFF).withValues(alpha: 0.35),
                        deleteIconColor: Colors.white70,
                        onDeleted: () {
                          setState(() {
                            _sort = 'relevance';
                            if (_rawResults != null) _results = _applyLocalFilters(_rawResults!);
                          });
                        },
                      ),
                    ),
                ],
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                _error!,
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
            ),
          if (_results != null)
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 60),
                itemCount: _results!.length,
                itemBuilder: (context, index) {
                  final track = _results![index];
                  return ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 1,
                    ),
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: CachedNetworkImage(
                        imageUrl: track.thumbnailUrl ?? '',
                        width: 40,
                        height: 40,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => Container(
                          width: 40,
                          height: 40,
                          color: const Color(0xFF1E1E2E),
                          child: const Icon(Icons.music_note, color: Colors.white38, size: 18),
                        ),
                      ),
                    ),
                    title: Text(
                      track.title,
                      style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w500),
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
                        ] else if (track.source == 'spotify') ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1DB954).withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: const Color(0xFF1DB954).withValues(alpha: 0.6), width: 0.8),
                            ),
                            child: const Text(
                              'Spotify',
                              style: TextStyle(
                                color: Color(0xFF1ED760),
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
                    trailing: Consumer(
                      builder: (ctx, cRef, _) {
                        final isLiked = cRef.watch(
                          likedTracksProvider.select((s) => s.isLiked(track.id)),
                        );
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${track.duration.inMinutes}:${(track.duration.inSeconds % 60).toString().padLeft(2, '0')}',
                              style: const TextStyle(color: Colors.white38, fontSize: 11),
                            ),
                            IconButton(
                              icon: Icon(
                                isLiked ? Icons.favorite : Icons.favorite_border,
                                size: 18,
                                color: isLiked ? Colors.pinkAccent : Colors.white54,
                              ),
                              tooltip: 'Нравится',
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                              onPressed: () => cRef
                                  .read(likedTracksProvider.notifier)
                                  .toggleLike(track),
                            ),
                            IconButton(
                              icon: const Icon(Icons.more_vert, size: 18, color: Colors.white54),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 28, minHeight: 32),
                              onPressed: () => showTrackOptionsSheet(context, cRef, track),
                            ),
                          ],
                        );
                      },
                    ),
                    onLongPress: () => showTrackOptionsSheet(context, ref, track),
                    onTap: () => ref
                        .read(playerProvider.notifier)
                        .play(track, queue: _results!),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}
