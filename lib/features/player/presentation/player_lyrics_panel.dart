// ============================================================
// ТЕКСТ ПЕСНИ (Apple Music Synced Karaoke Lyrics + Plain)
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/domain/track.dart';
import '../../../core/services/music_service.dart';
import 'player_provider.dart';

/// Открывает шторку текста песни на мобильных экранах.
void showPlayerLyricsSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final maxHeight = MediaQuery.sizeOf(ctx).height * 0.78;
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
              const Expanded(child: PlayerLyricsPanel(showHeader: true)),
            ],
          ),
        ),
      );
    },
  );
}

/// Панель текста песни с синхронизированной караоке-прокруткой и кликом для перемотки.
class PlayerLyricsPanel extends ConsumerStatefulWidget {
  final bool showHeader;

  const PlayerLyricsPanel({super.key, this.showHeader = false});

  @override
  ConsumerState<PlayerLyricsPanel> createState() => _PlayerLyricsPanelState();
}

class _PlayerLyricsPanelState extends ConsumerState<PlayerLyricsPanel> {
  static final Map<String, TrackLyrics> _cache = {};

  String? _loadedTrackId;
  bool _isLoading = false;
  TrackLyrics? _lyrics;
  int _lastScrolledIndex = -1;
  DateTime _userScrolledUntil = DateTime.fromMillisecondsSinceEpoch(0);
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _lineKeys = {};

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadLyrics(Track track, {bool forceRefresh = false}) async {
    if (!forceRefresh && _cache.containsKey(track.id)) {
      if (mounted) {
        setState(() {
          _loadedTrackId = track.id;
          _lyrics = _cache[track.id];
          _isLoading = false;
          _lastScrolledIndex = -1;
          _lineKeys.clear();
        });
      }
      return;
    }

    setState(() {
      _loadedTrackId = track.id;
      _isLoading = true;
      _lyrics = null;
      _lastScrolledIndex = -1;
      _lineKeys.clear();
    });

    final result = await ref.read(musicServiceProvider).getLyrics(track);
    _cache[track.id] = result;
    if (!mounted || _loadedTrackId != track.id) return;
    setState(() {
      _lyrics = result;
      _isLoading = false;
    });
  }

  int _findActiveLineIndex(List<LyricsLine> lines, int positionMs) {
    if (lines.isEmpty) return -1;
    // Небольшой опережающий сдвиг 250мс делает подсветку визуально точнее
    final effectiveMs = positionMs + 250;
    var active = -1;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].timeMs <= effectiveMs) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  void _scrollToActiveLine(int index) {
    if (index < 0 || index == _lastScrolledIndex) return;
    if (DateTime.now().isBefore(_userScrolledUntil)) return;
    _lastScrolledIndex = index;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _lineKeys[index]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.36,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(playerProvider);
    final track = state.currentTrack;

    if (track == null) {
      return const Center(
        child: Text(
          'Выберите трек, чтобы увидеть текст',
          style: TextStyle(color: Colors.white54, fontSize: 13),
        ),
      );
    }

    if (_loadedTrackId != track.id && !_isLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadLyrics(track);
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showHeader) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 16, 10),
            child: Row(
              children: [
                const Icon(
                  Icons.lyrics_rounded,
                  color: Color(0xFF00E5FF),
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Текст песни',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (_lyrics?.synced == true)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF00E5FF).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'Синхр.',
                      style: TextStyle(
                        color: Color(0xFF00E5FF),
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: Colors.white.withValues(alpha: 0.07)),
        ],
        Expanded(
          child: _buildBody(track, state),
        ),
      ],
    );
  }

  Widget _buildBody(Track track, PlayerState state) {
    if (_isLoading || _lyrics == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: Color(0xFF00E5FF),
              ),
            ),
            SizedBox(height: 12),
            Text(
              'Ищем текст песни…',
              style: TextStyle(color: Colors.white54, fontSize: 13),
            ),
          ],
        ),
      );
    }

    final lyrics = _lyrics!;
    if (!lyrics.found) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.music_off_rounded,
                size: 36,
                color: Colors.white.withValues(alpha: 0.24),
              ),
              const SizedBox(height: 12),
              const Text(
                'Текст не найден',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Возможно, это инструментал, кавер или редкий ремикс.',
                style: TextStyle(color: Colors.white54, fontSize: 12),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: () => _loadLyrics(track, forceRefresh: true),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Повторить'),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF00E5FF),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      final q = Uri.encodeQueryComponent(
                        '${track.artist} ${track.title}',
                      );
                      final uri = Uri.tryParse('https://genius.com/search?q=$q');
                      if (uri != null) {
                        launchUrl(uri, mode: LaunchMode.externalApplication);
                      }
                    },
                    icon: const Icon(Icons.auto_stories_rounded, size: 15),
                    label: const Text('Найти на Genius'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFFFFF64),
                      side: BorderSide(
                        color: const Color(0xFFFFFF64).withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      final fallbackUrl = lyrics.searchUrl.isNotEmpty
                          ? lyrics.searchUrl
                          : 'https://duckduckgo.com/?q=${Uri.encodeQueryComponent('${track.artist} ${track.title} текст песни lyrics')}';
                      final uri = Uri.tryParse(fallbackUrl);
                      if (uri != null) {
                        launchUrl(uri, mode: LaunchMode.externalApplication);
                      }
                    },
                    icon: const Icon(Icons.travel_explore_rounded, size: 15),
                    label: const Text('DuckDuckGo'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.18),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    // Синхронизированный режим (Apple Music karaoke style)
    if (lyrics.synced && lyrics.lines.isNotEmpty) {
      final activeIndex =
          _findActiveLineIndex(lyrics.lines, state.position.inMilliseconds);
      if (state.isPlaying) {
        _scrollToActiveLine(activeIndex);
      }

      return NotificationListener<UserScrollNotification>(
        onNotification: (_) {
          _userScrolledUntil = DateTime.now().add(const Duration(seconds: 4));
          return false;
        },
        child: ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 48),
          itemCount: lyrics.lines.length,
          itemBuilder: (context, i) {
            final line = lyrics.lines[i];
            final isActive = i == activeIndex;
            final isPast = activeIndex >= 0 && i < activeIndex;
            final key = _lineKeys.putIfAbsent(i, () => GlobalKey());

            return GestureDetector(
              key: key,
              behavior: HitTestBehavior.opaque,
              onTap: () {
                _userScrolledUntil = DateTime.fromMillisecondsSinceEpoch(0);
                ref
                    .read(playerProvider.notifier)
                    .seek(Duration(milliseconds: line.timeMs));
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  style: TextStyle(
                    color: isActive
                        ? Colors.white
                        : isPast
                            ? Colors.white.withValues(alpha: 0.34)
                            : Colors.white.withValues(alpha: 0.56),
                    fontSize: isActive ? 20 : 16.5,
                    fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                    height: 1.38,
                    shadows: isActive
                        ? [
                            Shadow(
                              color: const Color(0xFF7C4DFF)
                                  .withValues(alpha: 0.55),
                              blurRadius: 16,
                            ),
                          ]
                        : null,
                  ),
                  child: Text(line.text),
                ),
              ),
            );
          },
        ),
      );
    }

    // Обычный текст без таймкодов
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            lyrics.plain,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.86),
              fontSize: 15.5,
              fontWeight: FontWeight.w500,
              height: 1.65,
            ),
          ),
          if (lyrics.source.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              'Источник: ${_formatLyricsSource(lyrics.source)}',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.35),
                fontSize: 11,
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _formatLyricsSource(String src) {
    return switch (src.toLowerCase()) {
      'lrclib' => 'LRCLIB',
      'netease' => 'NetEase Music',
      'genius' => 'Genius',
      'lyrist' => 'Lyrist',
      'lyrics.ovh' => 'Lyrics.ovh',
      'duckduckgo' => 'DuckDuckGo',
      'gemini' => 'Gemini AI',
      _ => src,
    };
  }
}
