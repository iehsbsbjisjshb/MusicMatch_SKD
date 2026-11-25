import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/presentation/music_animations.dart';
import '../../../../core/services/auth_service.dart';
import '../../../playlists/presentation/playlists_provider.dart';
import '../../../playlists/presentation/widgets/ai_playlist_sheet.dart';
import '../liked_tracks_provider.dart';
import '../player_provider.dart';

/// Флагманский Hero-блок «Моя Волна» + сетка быстрого доступа 2×3 в стиле
/// Obsidian Wave (Apple Music + Spotify + Яндекс Музыка).
class HomeWaveHeroSection extends ConsumerWidget {
  final VoidCallback onStartWave;
  final ValueChanged<String> onMoodTap;
  final VoidCallback onOpenLiked;
  final VoidCallback onOpenTastes;

  const HomeWaveHeroSection({
    super.key,
    required this.onStartWave,
    required this.onMoodTap,
    required this.onOpenLiked,
    required this.onOpenTastes,
  });

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 12) return 'Доброе утро';
    if (hour >= 12 && hour < 18) return 'Добрый день';
    if (hour >= 18 && hour < 23) return 'Добрый вечер';
    return 'Ночной эфир';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authUserProvider);
    final playlists = ref.watch(playlistsProvider.select((s) => s.playlists));
    final likedCount =
        ref.watch(likedTracksProvider.select((s) => s.tracks.length));
    final isPlaying = ref.watch(playerProvider.select((s) => s.isPlaying));
    final isWide = MediaQuery.sizeOf(context).width >= 720;

    final name = user?.effectiveName ?? '';
    final greetingText = name.isNotEmpty ? '${_greeting()}, $name' : _greeting();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Hero-карточка «Моя Волна»
        Container(
          width: double.infinity,
          padding: EdgeInsets.all(isWide ? 22 : 16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF17142B),
                Color(0xFF11121B),
                Color(0xFF0E1420),
              ],
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.08),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF7C4DFF).withValues(alpha: 0.14),
                blurRadius: 28,
                offset: const Offset(-6, -4),
              ),
              BoxShadow(
                color: const Color(0xFF00E5FF).withValues(alpha: 0.08),
                blurRadius: 28,
                offset: const Offset(8, 10),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isPlaying
                                    ? const Color(0xFF1ED760)
                                    : const Color(0xFF00E5FF),
                                boxShadow: [
                                  BoxShadow(
                                    color: (isPlaying
                                            ? const Color(0xFF1ED760)
                                            : const Color(0xFF00E5FF))
                                        .withValues(alpha: 0.6),
                                    blurRadius: 8,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 7),
                            Text(
                              'ПЕРСОНАЛЬНЫЙ ПОТОК',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.55),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          greetingText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: isWide ? 24 : 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Бесконечная волна треков под твоё настроение и вкусы',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.62),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  _WavePlayButton(
                    isPlaying: isPlaying,
                    onTap: onStartWave,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _MoodChip(
                    emoji: '🔥',
                    label: 'Бодрое',
                    onTap: () => onMoodTap('энергичная музыка драйв'),
                  ),
                  _MoodChip(
                    emoji: '🌙',
                    label: 'Ночной вайб',
                    onTap: () => onMoodTap('ночной синтвейв атмосфера'),
                  ),
                  _MoodChip(
                    emoji: '🎧',
                    label: 'Фокус',
                    onTap: () => onMoodTap('lo-fi chill beats'),
                  ),
                  _MoodChip(
                    emoji: '✨',
                    label: 'Собрать с ИИ',
                    accent: true,
                    onTap: () => showAiPlaylistGeneratorSheet(context),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 2. Сетка быстрого доступа 2×3 (Spotify-style)
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 680 ? 3 : 2;
            const spacing = 8.0;
            final tileWidth =
                (constraints.maxWidth - spacing * (cols - 1)) / cols;

            final tiles = <Widget>[
              _QuickAccessTile(
                width: tileWidth,
                title: 'Любимые треки',
                subtitle: likedCount > 0 ? '$likedCount треков' : 'Твоя коллекция',
                icon: Icons.favorite_rounded,
                gradient: const [Color(0xFFFF3D7F), Color(0xFF7C4DFF)],
                onTap: onOpenLiked,
              ),
              _QuickAccessTile(
                width: tileWidth,
                title: 'ИИ-плейлист',
                subtitle: 'Под настроение',
                icon: Icons.auto_awesome_rounded,
                gradient: const [Color(0xFF7C4DFF), Color(0xFF00E5FF)],
                onTap: () => showAiPlaylistGeneratorSheet(context),
              ),
              if (playlists.isNotEmpty)
                for (final pl in playlists.take(cols == 3 ? 4 : 2))
                  _QuickAccessTile(
                    width: tileWidth,
                    title: pl.name,
                    subtitle: '${pl.tracks.length} треков',
                    icon: Icons.queue_music_rounded,
                    gradient: const [Color(0xFF1F2438), Color(0xFF2B234A)],
                    onTap: () {
                      if (pl.tracks.isNotEmpty) {
                        ref
                            .read(playerProvider.notifier)
                            .play(pl.tracks.first, queue: pl.tracks);
                      } else {
                        context.go('/playlists');
                      }
                    },
                  )
              else ...[
                _QuickAccessTile(
                  width: tileWidth,
                  title: 'Мои вкусы',
                  subtitle: 'Настроить ленту',
                  icon: Icons.tune_rounded,
                  gradient: const [Color(0xFF0EA5E9), Color(0xFF1ED760)],
                  onTap: onOpenTastes,
                ),
                if (cols == 3)
                  _QuickAccessTile(
                    width: tileWidth,
                    title: 'Плейлисты',
                    subtitle: 'Создать или VK',
                    icon: Icons.library_music_rounded,
                    gradient: const [Color(0xFF3B82F6), Color(0xFF7C4DFF)],
                    onTap: () => context.go('/playlists'),
                  ),
              ],
            ];

            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (var i = 0; i < tiles.length; i++)
                  StaggeredReveal(
                    index: i,
                    stepMs: 42,
                    offsetY: 10,
                    child: tiles[i],
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _WavePlayButton extends StatefulWidget {
  final bool isPlaying;
  final VoidCallback onTap;

  const _WavePlayButton({
    required this.isPlaying,
    required this.onTap,
  });

  @override
  State<_WavePlayButton> createState() => _WavePlayButtonState();
}

class _WavePlayButtonState extends State<_WavePlayButton>
    with SingleTickerProviderStateMixin {
  bool _pressed = false;
  bool _hovered = false;
  late final AnimationController _breathCtrl;

  @override
  void initState() {
    super.initState();
    _breathCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
    if (widget.isPlaying) {
      _breathCtrl.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant _WavePlayButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_breathCtrl.isAnimating) {
      _breathCtrl.repeat(reverse: true);
    } else if (!widget.isPlaying && _breathCtrl.isAnimating) {
      _breathCtrl.animateTo(
        0.0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void dispose() {
    _breathCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedBuilder(
          animation: _breathCtrl,
          builder: (_, child) {
            final pulse = Curves.easeInOut.transform(_breathCtrl.value);
            return AnimatedScale(
              scale: _pressed
                  ? 0.92
                  : (_hovered ? 1.04 : (1.0 + pulse * 0.025)),
              duration: const Duration(milliseconds: 150),
              curve: Curves.easeOutBack,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF7C4DFF), Color(0xFF00D4FF)],
                  ),
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF00D4FF)
                          .withValues(alpha: 0.28 + pulse * 0.22),
                      blurRadius: 16 + pulse * 10,
                      offset: const Offset(0, 5),
                    ),
                  ],
                ),
                child: child,
              ),
            );
          },
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.play_arrow_rounded, color: Colors.white, size: 22),
              SizedBox(width: 4),
              Text(
                'Волна',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MoodChip extends StatelessWidget {
  final String emoji;
  final String label;
  final bool accent;
  final VoidCallback onTap;

  const _MoodChip({
    required this.emoji,
    required this.label,
    this.accent = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: accent
                ? const Color(0xFF00E5FF).withValues(alpha: 0.14)
                : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: accent
                  ? const Color(0xFF00E5FF).withValues(alpha: 0.38)
                  : Colors.white.withValues(alpha: 0.09),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(emoji, style: const TextStyle(fontSize: 12.5)),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  color: accent ? const Color(0xFF8EF4FF) : Colors.white.withValues(alpha: 0.88),
                  fontSize: 12,
                  fontWeight: accent ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickAccessTile extends StatefulWidget {
  final double width;
  final String title;
  final String subtitle;
  final IconData icon;
  final List<Color> gradient;
  final VoidCallback onTap;

  const _QuickAccessTile({
    required this.width,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.gradient,
    required this.onTap,
  });

  @override
  State<_QuickAccessTile> createState() => _QuickAccessTileState();
}

class _QuickAccessTileState extends State<_QuickAccessTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.width,
      height: 58,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            decoration: BoxDecoration(
              color: _hovered
                  ? const Color(0xFF1A1C28)
                  : const Color(0xFF11121A),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Colors.white.withValues(alpha: _hovered ? 0.14 : 0.07),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 58,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: widget.gradient,
                    ),
                    borderRadius: const BorderRadius.horizontal(
                      left: Radius.circular(13),
                    ),
                  ),
                  child: Icon(widget.icon, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          widget.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.48),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
