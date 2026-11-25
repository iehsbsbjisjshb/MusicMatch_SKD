part of '../home_screen.dart';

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
      height: 192,
      child: _HorizontalScrollControls(
        arrowTop: 52,
        arrowSize: 32,
        builder: (controller) => ListView.builder(
          controller: controller,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: tracks.length,
        itemBuilder: (context, index) {
          final track = tracks[index];
          return _HoverTrackCard(
            track: track,
            queue: tracks,
          );
        },
        ),
      ),
    );
  }
}

class _HoverTrackCard extends ConsumerStatefulWidget {
  final Track track;
  final List<Track> queue;

  const _HoverTrackCard({
    required this.track,
    required this.queue,
  });

  @override
  ConsumerState<_HoverTrackCard> createState() => _HoverTrackCardState();
}

class _HoverTrackCardState extends ConsumerState<_HoverTrackCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final isCurrent = ref.watch(
      playerProvider.select((s) => s.currentTrack?.id == track.id),
    );
    final isPlayingCurrent = isCurrent &&
        ref.watch(playerProvider.select((s) => s.isPlaying));
    final showPlayPill = _hovered || isCurrent;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: () => ref
            .read(playerProvider.notifier)
            .play(track, queue: widget.queue),
        onLongPress: () => showTrackOptionsSheet(context, ref, track),
        child: AnimatedSlide(
          offset: _hovered ? const Offset(0, -0.025) : Offset.zero,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: AnimatedScale(
            scale: _pressed ? 0.96 : 1.0,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            child: Container(
              width: 136,
              margin: const EdgeInsets.only(right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: isCurrent
                            ? const Color(0xFF00E5FF).withValues(alpha: 0.65)
                            : Colors.white.withValues(
                                alpha: _hovered ? 0.20 : 0.06,
                              ),
                        width: isCurrent ? 1.3 : 1,
                      ),
                      boxShadow: _hovered || isCurrent
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.48),
                                blurRadius: 16,
                                offset: const Offset(0, 8),
                              ),
                            ]
                          : const [],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Stack(
                        children: [
                          (track.thumbnailUrl != null &&
                                  (track.thumbnailUrl!.startsWith('https://') ||
                                      track.thumbnailUrl!
                                          .startsWith('http://')))
                              ? CachedNetworkImage(
                                  imageUrl: track.thumbnailUrl!,
                                  width: 136,
                                  height: 136,
                                  memCacheWidth: 272,
                                  memCacheHeight: 272,
                                  fit: BoxFit.cover,
                                  errorWidget: (_, __, ___) => Container(
                                    width: 136,
                                    height: 136,
                                    color: const Color(0xFF1A1B26),
                                    child: const Icon(
                                      Icons.music_note,
                                      color: Colors.white38,
                                      size: 28,
                                    ),
                                  ),
                                )
                              : Container(
                                  width: 136,
                                  height: 136,
                                  color: const Color(0xFF1A1B26),
                                  child: const Icon(
                                    Icons.music_note,
                                    color: Colors.white38,
                                    size: 28,
                                  ),
                                ),
                          if (track.isPreview)
                            Positioned(
                              left: 5,
                              bottom: 5,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.78),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: const Color(0xFFFFB74D)
                                        .withValues(alpha: 0.7),
                                    width: 0.7,
                                  ),
                                ),
                                child: const Text(
                                  '30с превью',
                                  style: TextStyle(
                                    color: Color(0xFFFFCA6A),
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          Positioned(
                            top: 5,
                            left: 5,
                            child: _PlatformBadge(
                              source: track.source,
                              isMini: true,
                            ),
                          ),
                          Positioned(
                            top: 2,
                            right: 2,
                            child: Consumer(
                              builder: (ctx, cRef, _) {
                                final isLiked = cRef.watch(
                                  likedTracksProvider
                                      .select((s) => s.isTrackLiked(track)),
                                );
                                return DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.52),
                                    shape: BoxShape.circle,
                                  ),
                                  child: AnimatedLikeButton(
                                    isLiked: isLiked,
                                    iconSize: 15,
                                    inactiveColor: Colors.white70,
                                    onPressed: () => cRef
                                        .read(likedTracksProvider.notifier)
                                        .toggleLike(track),
                                  ),
                                );
                              },
                            ),
                          ),
                          // Spotify-style выезжающая кнопка Play / эквалайзер
                          Positioned(
                            right: 7,
                            bottom: 7,
                            child: AnimatedSlide(
                              offset: showPlayPill
                                  ? Offset.zero
                                  : const Offset(0, 0.35),
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeOutCubic,
                              child: AnimatedOpacity(
                                opacity: showPlayPill ? 1.0 : 0.0,
                                duration: const Duration(milliseconds: 180),
                                child: Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: const LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        Color(0xFF7C4DFF),
                                        Color(0xFF00D4FF),
                                      ],
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(0xFF00D4FF)
                                            .withValues(alpha: 0.38),
                                        blurRadius: 10,
                                        offset: const Offset(0, 3),
                                      ),
                                    ],
                                  ),
                                  child: Center(
                                    child: isPlayingCurrent
                                        ? const MiniEqualizerBars(
                                            isPlaying: true,
                                            size: 14,
                                          )
                                        : const Icon(
                                            Icons.play_arrow_rounded,
                                            color: Colors.white,
                                            size: 20,
                                          ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    track.title,
                    style: TextStyle(
                      color:
                          isCurrent ? const Color(0xFF00E5FF) : Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    track.artist,
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 11.5,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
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
    final isCurrentTrack = ref.watch(
      playerProvider.select((s) => s.currentTrack?.id == track.id),
    );
    final isPlayingCurrent = isCurrentTrack &&
        ref.watch(playerProvider.select((s) => s.isPlaying));

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        hoverColor: Colors.white.withValues(alpha: 0.05),
        tileColor: isCurrentTrack
            ? const Color(0xFF7C4DFF).withValues(alpha: 0.14)
            : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: isCurrentTrack
              ? BorderSide(color: const Color(0xFF7C4DFF).withValues(alpha: 0.36))
              : BorderSide.none,
        ),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: (track.thumbnailUrl != null &&
                  (track.thumbnailUrl!.startsWith('https://') ||
                      track.thumbnailUrl!.startsWith('http://')))
              ? CachedNetworkImage(
                  imageUrl: track.thumbnailUrl!,
                  width: 48,
                  height: 48,
                  memCacheWidth: 96,
                  memCacheHeight: 96,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => Container(
                    width: 48,
                    height: 48,
                    color: Colors.white.withValues(alpha: 0.08),
                    child: const Icon(Icons.music_note, color: Colors.white38, size: 20),
                  ),
                )
              : Container(
                  width: 48,
                  height: 48,
                  color: Colors.white.withValues(alpha: 0.08),
                  child: const Icon(Icons.music_note, color: Colors.white38, size: 20),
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
            MiniEqualizerBars(isPlaying: isPlayingCurrent, size: 15),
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
      ),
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
