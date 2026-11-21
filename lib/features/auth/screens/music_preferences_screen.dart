import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/presentation/app_toast.dart';
import '../../../core/presentation/liquid_glass.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/music_preferences_service.dart';

/// Экран выбора предпочтительных жанров и исполнителей (при входе и в настройках).
class MusicPreferencesScreen extends ConsumerStatefulWidget {
  final bool isOnboarding;

  const MusicPreferencesScreen({super.key, this.isOnboarding = true});

  @override
  ConsumerState<MusicPreferencesScreen> createState() =>
      _MusicPreferencesScreenState();
}

class _MusicPreferencesScreenState
    extends ConsumerState<MusicPreferencesScreen> {
  final _customArtistCtrl = TextEditingController();
  final Set<String> _selectedGenres = {};
  final Set<String> _selectedArtists = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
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
    }
    final remote = await svc.fetchPreferences(
      userId: user.userId,
      token: user.token,
    );
    if (mounted && remote.isNotEmpty) {
      setState(() {
        _selectedGenres
          ..clear()
          ..addAll(remote.genres);
        _selectedArtists
          ..clear()
          ..addAll(remote.artists);
      });
    }
  }

  @override
  void dispose() {
    _customArtistCtrl.dispose();
    super.dispose();
  }

  void _addCustomArtist() {
    final name = _customArtistCtrl.text.trim();
    if (name.isEmpty) return;
    setState(() {
      _selectedArtists.add(name);
      _customArtistCtrl.clear();
    });
  }

  Future<void> _save() async {
    if (_selectedGenres.isEmpty && _selectedArtists.isEmpty) {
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
      if (user != null) {
        await ref.read(musicPreferencesServiceProvider).savePreferences(
              userId: user.userId,
              token: user.token,
              genres: _selectedGenres.toList(),
              artists: _selectedArtists.toList(),
            );
      }
      if (!mounted) return;
      AppToast.success(context, 'Предпочтения сохранены! Подбираем музыку');
      if (widget.isOnboarding) {
        ref.read(needsTasteOnboardingProvider.notifier).state = false;
        context.go('/home');
      } else {
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _skip() {
    final user = ref.read(authUserProvider);
    if (user != null) {
      ref.read(musicPreferencesServiceProvider).markSkipped(user.userId);
    }
    ref.read(needsTasteOnboardingProvider.notifier).state = false;
    if (widget.isOnboarding) {
      context.go('/home');
    } else {
      Navigator.of(context).pop(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final customArtists = _selectedArtists
        .where((a) => !preferredArtistSuggestions.contains(a))
        .toList();

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: !widget.isOnboarding,
        title: Text(
          widget.isOnboarding ? 'Музыкальные вкусы' : 'Мои предпочтения',
          style: const TextStyle(fontSize: 16),
        ),
        actions: [
          if (widget.isOnboarding)
            TextButton(
              onPressed: _saving ? null : _skip,
              child: const Text(
                'Пропустить',
                style: TextStyle(color: Colors.white60, fontSize: 13),
              ),
            ),
        ],
      ),
      body: LiquidBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: LiquidGlassContainer(
                  borderRadius: 24,
                  blur: 22,
                  opacity: 0.72,
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: [Color(0xFF7C4DFF), Color(0xFF00E5FF)],
                              ),
                            ),
                            child: const Icon(
                              Icons.auto_awesome,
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
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                const Text(
                                  'Подберём персональные треки в ленте «Для вас» и подходящих собеседников',
                                  style: TextStyle(
                                    color: Colors.white60,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Любимые жанры',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            'Выбрано: ${_selectedGenres.length}',
                            style: const TextStyle(
                              color: Color(0xFF00E5FF),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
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
                            FilterChip(
                              label: Text(
                                genre,
                                style: const TextStyle(fontSize: 12),
                              ),
                              selected: _selectedGenres.contains(genre),
                              selectedColor:
                                  const Color(0xFF7C4DFF).withValues(alpha: 0.85),
                              checkmarkColor: Colors.white,
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.06),
                              side: BorderSide(
                                color: _selectedGenres.contains(genre)
                                    ? const Color(0xFF00E5FF)
                                    : Colors.white.withValues(alpha: 0.14),
                              ),
                              labelStyle: TextStyle(
                                color: _selectedGenres.contains(genre)
                                    ? Colors.white
                                    : Colors.white70,
                              ),
                              onSelected: (selected) {
                                setState(() {
                                  if (selected) {
                                    _selectedGenres.add(genre);
                                  } else {
                                    _selectedGenres.remove(genre);
                                  }
                                });
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Любимые исполнители',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            'Выбрано: ${_selectedArtists.length}',
                            style: const TextStyle(
                              color: Color(0xFF00E5FF),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final artist in preferredArtistSuggestions)
                            FilterChip(
                              label: Text(
                                artist,
                                style: const TextStyle(fontSize: 12),
                              ),
                              selected: _selectedArtists.contains(artist),
                              selectedColor:
                                  const Color(0xFF00E5FF).withValues(alpha: 0.28),
                              checkmarkColor: Colors.white,
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.06),
                              side: BorderSide(
                                color: _selectedArtists.contains(artist)
                                    ? const Color(0xFF00E5FF)
                                    : Colors.white.withValues(alpha: 0.14),
                              ),
                              labelStyle: TextStyle(
                                color: _selectedArtists.contains(artist)
                                    ? Colors.white
                                    : Colors.white70,
                              ),
                              onSelected: (selected) {
                                setState(() {
                                  if (selected) {
                                    _selectedArtists.add(artist);
                                  } else {
                                    _selectedArtists.remove(artist);
                                  }
                                });
                              },
                            ),
                          for (final artist in customArtists)
                            InputChip(
                              label: Text(
                                artist,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.white,
                                ),
                              ),
                              backgroundColor:
                                  const Color(0xFF7C4DFF).withValues(alpha: 0.45),
                              deleteIconColor: Colors.white70,
                              onDeleted: () =>
                                  setState(() => _selectedArtists.remove(artist)),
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
                                fillColor:
                                    Colors.white.withValues(alpha: 0.06),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 11,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.14),
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.14),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            height: 40,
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
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF7C4DFF), Color(0xFF00E5FF)],
                            ),
                            borderRadius: BorderRadius.circular(14),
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
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
