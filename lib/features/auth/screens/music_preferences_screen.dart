import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/presentation/app_toast.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/music_preferences_service.dart';

/// Экран / оверлей выбора предпочтительных жанров и исполнителей
/// (при первой регистрации поверх загруженной главной страницы и в настройках).
class MusicPreferencesScreen extends ConsumerStatefulWidget {
  final bool isOnboarding;
  final bool asOverlayCard;
  final VoidCallback? onCompleted;

  const MusicPreferencesScreen({
    super.key,
    this.isOnboarding = true,
    this.asOverlayCard = false,
    this.onCompleted,
  });

  @override
  ConsumerState<MusicPreferencesScreen> createState() =>
      _MusicPreferencesScreenState();
}

class _MusicPreferencesScreenState
    extends ConsumerState<MusicPreferencesScreen>
    with SingleTickerProviderStateMixin {
  final _customArtistCtrl = TextEditingController();
  final Set<String> _selectedGenres = {};
  final Set<String> _selectedArtists = {};
  bool _loadingRemote = false;
  bool _userModified = false;
  bool _saving = false;
  bool _exiting = false;

  late final AnimationController _entryCtrl;

  @override
  void initState() {
    super.initState();
    _entryCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
      reverseDuration: const Duration(milliseconds: 260),
    )..forward();
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    final user = ref.read(authUserProvider);
    if (user == null) return;
    final svc = ref.read(musicPreferencesServiceProvider);
    final local = svc.loadLocal(user.userId);
    if (local.isNotEmpty) {
      setState(() {
        _selectedGenres.addAll(local.genres);
        _selectedArtists.addAll(local.artists);
      });
    } else if (mounted) {
      setState(() => _loadingRemote = true);
    }

    try {
      final remote = await svc.fetchPreferences(
        userId: user.userId,
        token: user.token,
      );
      if (!mounted || _userModified) return;
      if (remote.isNotEmpty) {
        setState(() {
          _selectedGenres
            ..clear()
            ..addAll(remote.genres);
          _selectedArtists
            ..clear()
            ..addAll(remote.artists);
        });
      }
    } finally {
      if (mounted && _loadingRemote) {
        setState(() => _loadingRemote = false);
      }
    }
  }

  @override
  void dispose() {
    _entryCtrl.dispose();
    _customArtistCtrl.dispose();
    super.dispose();
  }

  String? _findSuggestionIgnoreCase(String value) {
    final lower = value.toLowerCase();
    for (final suggestion in preferredArtistSuggestions) {
      if (suggestion.toLowerCase() == lower) return suggestion;
    }
    return null;
  }

  bool _containsIgnoreCase(Iterable<String> items, String value) {
    final lower = value.toLowerCase();
    return items.any((item) => item.toLowerCase() == lower);
  }

  void _toggleGenre(String genre) {
    setState(() {
      _userModified = true;
      if (_selectedGenres.contains(genre)) {
        _selectedGenres.remove(genre);
      } else {
        if (_selectedGenres.length >= maxPreferredGenres) {
          AppToast.show(
            context,
            'Можно выбрать до $maxPreferredGenres жанров',
            type: AppToastType.info,
          );
          return;
        }
        _selectedGenres.add(genre);
      }
    });
  }

  void _toggleArtist(String artist) {
    setState(() {
      _userModified = true;
      final existing = _selectedArtists.cast<String?>().firstWhere(
            (a) => a != null && a.toLowerCase() == artist.toLowerCase(),
            orElse: () => null,
          );
      if (existing != null) {
        _selectedArtists.remove(existing);
      } else {
        if (_selectedArtists.length >= maxPreferredArtists) {
          AppToast.show(
            context,
            'Можно выбрать до $maxPreferredArtists исполнителей',
            type: AppToastType.info,
          );
          return;
        }
        _selectedArtists.add(artist);
      }
    });
  }

  bool _addCustomArtist({bool showFeedback = true}) {
    final raw = _customArtistCtrl.text.trim();
    if (raw.isEmpty) return false;

    final canonical = _findSuggestionIgnoreCase(raw) ?? raw;
    if (_containsIgnoreCase(_selectedArtists, canonical)) {
      _customArtistCtrl.clear();
      if (showFeedback) {
        AppToast.show(
          context,
          '«$canonical» уже добавлен',
          type: AppToastType.info,
        );
      }
      return false;
    }

    if (_selectedArtists.length >= maxPreferredArtists) {
      if (showFeedback) {
        AppToast.show(
          context,
          'Можно выбрать до $maxPreferredArtists исполнителей',
          type: AppToastType.info,
        );
      }
      return false;
    }

    setState(() {
      _userModified = true;
      _selectedArtists.add(canonical);
      _customArtistCtrl.clear();
    });
    return true;
  }

  void _clearAll() {
    setState(() {
      _userModified = true;
      _selectedGenres.clear();
      _selectedArtists.clear();
      _customArtistCtrl.clear();
    });
  }

  Future<void> _finishOnboardingSmoothly({required bool saved}) async {
    if (!mounted) return;
    if (widget.asOverlayCard) {
      setState(() => _exiting = true);
      await _entryCtrl.reverse();
      if (!mounted) return;
      ref.read(needsTasteOnboardingProvider.notifier).state = false;
      widget.onCompleted?.call();
      return;
    }

    if (widget.isOnboarding) {
      ref.read(needsTasteOnboardingProvider.notifier).state = false;
      context.go('/home');
    } else {
      Navigator.of(context).pop(saved);
    }
  }

  Future<void> _save() async {
    if (_saving || _exiting) return;
    // Автоматически добавляем введённого, но не подтверждённого кнопкой исполнителя.
    if (_customArtistCtrl.text.trim().isNotEmpty) {
      _addCustomArtist(showFeedback: false);
    }

    if (widget.isOnboarding &&
        _selectedGenres.isEmpty &&
        _selectedArtists.isEmpty) {
      AppToast.show(
        context,
        'Выберите хотя бы один жанр или исполнителя',
        type: AppToastType.info,
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final user = ref.read(authUserProvider);
      UserMusicPreferences? savedPrefs;
      if (user != null) {
        savedPrefs =
            await ref.read(musicPreferencesServiceProvider).savePreferences(
                  userId: user.userId,
                  token: user.token,
                  genres: _selectedGenres.toList(),
                  artists: _selectedArtists.toList(),
                );
        ref.read(musicPreferencesRevisionProvider.notifier).state++;
      }
      if (!mounted) return;
      if (_selectedGenres.isEmpty && _selectedArtists.isEmpty) {
        AppToast.show(
          context,
          'Предпочтения сброшены',
          type: AppToastType.info,
        );
      } else if (savedPrefs != null && !savedPrefs.syncedWithServer) {
        AppToast.show(
          context,
          'Сохранено на устройстве (нет связи с сервером)',
          type: AppToastType.info,
        );
      } else {
        AppToast.success(context, 'Предпочтения сохранены! Подбираем музыку');
      }
      await _finishOnboardingSmoothly(saved: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _skip() async {
    if (_saving || _exiting) return;
    final user = ref.read(authUserProvider);
    if (user != null) {
      ref.read(musicPreferencesServiceProvider).markSkipped(user.userId);
    }
    await _finishOnboardingSmoothly(saved: false);
  }

  @override
  Widget build(BuildContext context) {
    final customArtists = _selectedArtists
        .where((a) => _findSuggestionIgnoreCase(a) == null)
        .toList();
    final hasSelection =
        _selectedGenres.isNotEmpty || _selectedArtists.isNotEmpty;

    final cardContent = _buildAnimatedCard(customArtists);

    if (widget.asOverlayCard) {
      return IgnorePointer(
        ignoring: _exiting,
        child: AnimatedBuilder(
          animation: _entryCtrl,
          builder: (context, child) {
            final t = Curves.easeOutCubic.transform(_entryCtrl.value);
            return Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {},
                  child: Container(
                    color: Colors.black.withValues(alpha: 0.72 * t),
                  ),
                ),
                SafeArea(
                  child: Center(
                    child: SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(
                        16,
                        20,
                        16,
                        20 + MediaQuery.viewInsetsOf(context).bottom,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: Opacity(
                          opacity: t.clamp(0.0, 1.0),
                          child: Transform.translate(
                            offset: Offset(0, (1 - t) * 28),
                            child: Transform.scale(
                              scale: 0.94 + 0.06 * t,
                              child: child,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
          child: cardContent,
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF070811),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: !widget.isOnboarding,
        title: Text(
          widget.isOnboarding ? 'Музыкальные вкусы' : 'Мои предпочтения',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        actions: [
          if (widget.isOnboarding)
            TextButton(
              onPressed: _saving ? null : _skip,
              child: const Text(
                'Пропустить',
                style: TextStyle(color: Colors.white60, fontSize: 13),
              ),
            )
          else if (hasSelection)
            TextButton(
              onPressed: _saving ? null : _clearAll,
              child: const Text(
                'Сбросить',
                style: TextStyle(color: Colors.white54, fontSize: 13),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: AnimatedBuilder(
                animation: _entryCtrl,
                builder: (_, child) {
                  final t = Curves.easeOutCubic.transform(_entryCtrl.value);
                  return Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(0, (1 - t) * 24),
                      child: Transform.scale(
                        scale: 0.95 + 0.05 * t,
                        child: child,
                      ),
                    ),
                  );
                },
                child: cardContent,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _staggerSection({
    required double begin,
    required double end,
    required Widget child,
  }) {
    final curve = CurvedAnimation(
      parent: _entryCtrl,
      curve: Interval(begin, end, curve: Curves.easeOutCubic),
      reverseCurve: const Interval(0.0, 1.0, curve: Curves.easeInCubic),
    );
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.05),
          end: Offset.zero,
        ).animate(curve),
        child: child,
      ),
    );
  }

  Widget _buildAnimatedCard(List<String> customArtists) {
    final isWide = MediaQuery.sizeOf(context).width >= 600;
    return Container(
      padding: EdgeInsets.all(isWide ? 26 : 20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF151829), Color(0xFF0E101C)],
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.14),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF7C4DFF).withValues(alpha: 0.22),
            blurRadius: 44,
            offset: const Offset(-10, -8),
          ),
          BoxShadow(
            color: const Color(0xFF00E5FF).withValues(alpha: 0.14),
            blurRadius: 44,
            offset: const Offset(12, 16),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.6),
            blurRadius: 32,
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _staggerSection(
            begin: 0.05,
            end: 0.50,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFF7C4DFF),
                        Color(0xFF00E5FF),
                        Color(0xFF1ED760),
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF00E5FF).withValues(alpha: 0.32),
                        blurRadius: 18,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.auto_awesome_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.isOnboarding
                            ? 'Какая музыка вам по душе?'
                            : 'Настройте рекомендации',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Подберём персональные треки и радио в ленте «Для вас»',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.62),
                          fontSize: 12.5,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_loadingRemote)
                  const Padding(
                    padding: EdgeInsets.only(top: 10, left: 6),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF00E5FF),
                      ),
                    ),
                  )
                else if (widget.asOverlayCard && widget.isOnboarding)
                  IconButton(
                    tooltip: 'Пропустить',
                    onPressed: _saving ? null : _skip,
                    icon: Icon(
                      Icons.close_rounded,
                      color: Colors.white.withValues(alpha: 0.55),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _staggerSection(
            begin: 0.18,
            end: 0.68,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SectionHeaderRow(
                  title: 'Любимые жанры',
                  count: _selectedGenres.length,
                  accent: const Color(0xFF00E5FF),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final genre in {
                      ...preferredGenreOptions,
                      ..._selectedGenres,
                    })
                      _AnimatedTasteChip(
                        label: genre,
                        selected: _selectedGenres.contains(genre),
                        accentGradient: const [
                          Color(0xFF7C4DFF),
                          Color(0xFF00C2FF),
                        ],
                        onTap: () => _toggleGenre(genre),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _staggerSection(
            begin: 0.30,
            end: 0.84,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SectionHeaderRow(
                  title: 'Любимые исполнители',
                  count: _selectedArtists.length,
                  accent: const Color(0xFF1ED760),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final artist in preferredArtistSuggestions)
                      _AnimatedTasteChip(
                        label: artist,
                        selected: _containsIgnoreCase(_selectedArtists, artist),
                        accentGradient: const [
                          Color(0xFF00C2FF),
                          Color(0xFF1ED760),
                        ],
                        onTap: () => _toggleArtist(artist),
                      ),
                    for (final artist in customArtists)
                      _AnimatedTasteChip(
                        label: artist,
                        selected: true,
                        removable: true,
                        accentGradient: const [
                          Color(0xFF7C4DFF),
                          Color(0xFF00E5FF),
                        ],
                        onTap: () => _toggleArtist(artist),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _customArtistCtrl,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                        ),
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _addCustomArtist(),
                        decoration: InputDecoration(
                          hintText: 'Добавить своего исполнителя...',
                          hintStyle: const TextStyle(
                            color: Colors.white38,
                            fontSize: 13,
                          ),
                          isDense: true,
                          filled: true,
                          fillColor: const Color(0xFF0A0C15),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 12,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: Color(0xFF00E5FF),
                              width: 1.3,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 42,
                      child: OutlinedButton(
                        onPressed: _addCustomArtist,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF00E5FF),
                          side: const BorderSide(
                            color: Color(0xFF00E5FF),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text('Добавить'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          _staggerSection(
            begin: 0.44,
            end: 1.0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 48,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF7C4DFF), Color(0xFF00C2FF)],
                      ),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF00C2FF).withValues(alpha: 0.26),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: ElevatedButton(
                      onPressed: _saving ? null : _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              widget.isOnboarding
                                  ? 'Сохранить и слушать'
                                  : 'Сохранить предпочтения',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                    ),
                  ),
                ),
                if (widget.isOnboarding) ...[
                  const SizedBox(height: 8),
                  Center(
                    child: TextButton(
                      onPressed: _saving ? null : _skip,
                      child: const Text(
                        'Пропустить пока — настрою позже',
                        style: TextStyle(
                          color: Colors.white54,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeaderRow extends StatelessWidget {
  final String title;
  final int count;
  final Color accent;

  const _SectionHeaderRow({
    required this.title,
    required this.count,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: ScaleTransition(scale: anim, child: child),
          ),
          child: Text(
            'Выбрано: $count',
            key: ValueKey(count),
            style: TextStyle(
              color: accent,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _AnimatedTasteChip extends StatefulWidget {
  final String label;
  final bool selected;
  final bool removable;
  final List<Color> accentGradient;
  final VoidCallback onTap;

  const _AnimatedTasteChip({
    required this.label,
    required this.selected,
    this.removable = false,
    required this.accentGradient,
    required this.onTap,
  });

  @override
  State<_AnimatedTasteChip> createState() => _AnimatedTasteChipState();
}

class _AnimatedTasteChipState extends State<_AnimatedTasteChip> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.selected;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.94 : (s ? 1.02 : 1.0),
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            gradient: s ? LinearGradient(colors: widget.accentGradient) : null,
            color: s ? null : const Color(0xFF0A0C15).withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: s
                  ? Colors.white.withValues(alpha: 0.35)
                  : Colors.white.withValues(alpha: 0.13),
            ),
            boxShadow: s
                ? [
                    BoxShadow(
                      color: widget.accentGradient.first.withValues(alpha: 0.28),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : const [],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: s
                    ? const Padding(
                        padding: EdgeInsets.only(right: 5),
                        child: Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: Colors.white,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              Text(
                widget.label,
                style: TextStyle(
                  color: s
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.78),
                  fontSize: 12.5,
                  fontWeight: s ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              if (widget.removable) ...[
                const SizedBox(width: 5),
                Icon(
                  Icons.close_rounded,
                  size: 14,
                  color: Colors.white.withValues(alpha: 0.85),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
