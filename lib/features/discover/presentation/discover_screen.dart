// ============================================================
// ЭКРАН ЗНАКОМСТВ (TINDER-МУЗЫКА)
// Поиск и свайп реальных анкет пользователей по схожести музыкального вкуса
// ============================================================

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_card_swiper/flutter_card_swiper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/domain/user.dart';
import '../../../core/presentation/liquid_glass.dart';
import '../../../core/presentation/music_animations.dart';
import '../../../core/services/api_config.dart';
import '../../../core/services/auth_service.dart';
import 'likes_received_sheet.dart';

part 'widgets/tinder_profile_card.dart';
part 'widgets/tinder_profile_editor_sheet.dart';

class DiscoverScreen extends ConsumerStatefulWidget {
  const DiscoverScreen({super.key});

  @override
  ConsumerState<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends ConsumerState<DiscoverScreen> {
  final _swiperController = CardSwiperController();
  final List<MatchProfile> _profiles = [];
  final Set<String> _swipedIdsSession = {};
  DateTime? _lastSwipeButtonAt;
  bool _isLoading = true;
  bool _isOpeningProfileEditor = false;
  bool _hasMyProfile = false;
  int _pendingLikesCount = 0;
  String? _errorMessage;
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      _loadCandidatesFromServer();
      _loadPendingLikesCount();
    });
  }

  Future<void> _loadPendingLikesCount() async {
    try {
      final baseUrl = ref.read(apiBaseUrlProvider);
      final user = ref.read(authUserProvider) ?? ref.read(authServiceProvider).getSaved();
      final token = user?.token;
      if (token == null || token.isEmpty) return;

      final resp = await Dio(
        BaseOptions(connectTimeout: const Duration(seconds: 6)),
      ).get(
        '$baseUrl/matching/likes-received',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      if (resp.statusCode == 200 && resp.data is Map && mounted) {
        final count = (resp.data['pending_count'] as num?)?.toInt() ?? 0;
        setState(() => _pendingLikesCount = count);
      }
    } catch (_) {}
  }

  Future<void> _loadCandidatesFromServer() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final baseUrl = ref.read(apiBaseUrlProvider);
      final user = ref.read(authUserProvider) ?? ref.read(authServiceProvider).getSaved();
      final token = user?.token;
      final userId = (user?.userId != null && user!.userId.isNotEmpty) ? user.userId : 'me';

      final resp = await Dio(
        BaseOptions(connectTimeout: const Duration(seconds: 8)),
      ).get(
        '$baseUrl/matching/candidates/$userId',
        options: token != null && token.isNotEmpty
            ? Options(headers: {'Authorization': 'Bearer $token'})
            : null,
      );

      if (resp.statusCode == 200 && resp.data is Map) {
        final data = Map<String, dynamic>.from(resp.data as Map);
        final hasProfile = data['has_profile'] as bool? ?? false;
        final rawList = data['candidates'];
        final loaded = <MatchProfile>[];

        if (rawList is List) {
          for (final item in rawList) {
            if (item is Map) {
              loaded.add(MatchProfile.fromJson(Map<String, dynamic>.from(item)));
            }
          }
        }

        if (mounted) {
          setState(() {
            _hasMyProfile = hasProfile;
            _profiles
              ..clear()
              ..addAll(loaded);
            _currentIndex = 0;
            _isLoading = false;
          });
        }
        return;
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Не удалось загрузить анкеты. Проверьте соединение с сервером.';
          _isLoading = false;
        });
      }
      return;
    }

    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  bool _canTriggerSwipeButton() {
    final now = DateTime.now();
    if (_lastSwipeButtonAt != null &&
        now.difference(_lastSwipeButtonAt!) < const Duration(milliseconds: 500)) {
      return false;
    }
    _lastSwipeButtonAt = now;
    return true;
  }

  void _onLike() {
    if (_profiles.isNotEmpty && _canTriggerSwipeButton()) {
      _swiperController.swipe(CardSwiperDirection.right);
    }
  }

  void _onPass() {
    if (_profiles.isNotEmpty && _canTriggerSwipeButton()) {
      _swiperController.swipe(CardSwiperDirection.left);
    }
  }

  bool _onSwipe(
    int previousIndex,
    int? currentIndex,
    CardSwiperDirection direction,
  ) {
    if (previousIndex < 0 || previousIndex >= _profiles.length) return false;
    final profile = _profiles[previousIndex];
    final action = switch (direction) {
      CardSwiperDirection.right => 'like',
      CardSwiperDirection.top => 'superlike',
      _ => 'pass',
    };
    _sendSwipeToServer(profile, action);
    setState(() => _currentIndex = currentIndex ?? _currentIndex);
    return true;
  }

  Future<void> _sendSwipeToServer(MatchProfile profile, String action) async {
    if (_swipedIdsSession.contains(profile.user.id)) return;
    _swipedIdsSession.add(profile.user.id);
    try {
      final baseUrl = ref.read(apiBaseUrlProvider);
      final user = ref.read(authUserProvider) ?? ref.read(authServiceProvider).getSaved();
      final token = user?.token;
      if (token == null || token.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Colors.redAccent,
              content: Text('Войдите в аккаунт, чтобы ставить лайки'),
            ),
          );
        }
        return;
      }

      final resp = await Dio(
        BaseOptions(connectTimeout: const Duration(seconds: 6)),
      ).post(
        '$baseUrl/matching/swipe',
        data: {'target_id': profile.user.id, 'action': action},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      if (resp.statusCode == 200 && resp.data is Map) {
        if (resp.data['matched'] == true) {
          if (mounted) {
            _showMatchDialog(profile);
          }
          _loadPendingLikesCount();
        } else if (action == 'like' || action == 'superlike') {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                backgroundColor: action == 'superlike'
                    ? const Color(0xFFFFB300)
                    : const Color(0xFF7C4DFF),
                duration: const Duration(seconds: 2),
                content: Text(
                  action == 'superlike'
                      ? '⭐ Суперлайк отправлен: ${profile.user.effectiveName}'
                      : '❤️ Лайк отправлен: ${profile.user.effectiveName}',
                ),
              ),
            );
          }
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text('Не удалось отправить реакцию. Проверьте соединение.'),
          ),
        );
      }
    }
  }

  void _showMatchDialog(MatchProfile profile) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: const Color(0xEE161426),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.15)),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('🔥 Совпадение!', style: TextStyle(fontSize: 28)),
            const SizedBox(height: 12),
            Text(
              'Ты и ${profile.user.effectiveName} понравились друг другу!',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 6),
            Text(
              'Совпадение музыкальных вкусов: ${profile.scorePercent}',
              style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 13),
            ),
            const SizedBox(height: 12),
            if (profile.commonGenres.isNotEmpty)
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: profile.commonGenres
                    .map((g) => Chip(
                          label: Text(g, style: const TextStyle(fontSize: 11, color: Colors.white)),
                          backgroundColor: const Color(0xFF7C4DFF).withValues(alpha: 0.4),
                          side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                          padding: EdgeInsets.zero,
                        ))
                    .toList(),
              ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Позже', style: TextStyle(color: Colors.white54)),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF7C4DFF),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                  onPressed: () {
                    Navigator.of(dialogCtx).pop();
                    context.push(
                      '/chat/${profile.user.id}?name=${Uri.encodeComponent(profile.user.effectiveName)}',
                    );
                  },
                  icon: const Icon(Icons.chat_bubble_outline, size: 16),
                  label: const Text('Написать'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Открытие модального окна создания/редактирования анкеты в стиле Tinder
  Future<void> _openDatingProfileEditor() async {
    final baseUrl = ref.read(apiBaseUrlProvider);
    final user = ref.read(authUserProvider) ?? ref.read(authServiceProvider).getSaved();
    final token = user?.token ?? '';

    if (_isOpeningProfileEditor) return;
    _isOpeningProfileEditor = true;
    try {
      // Загружаем текущий профиль пользователя
      Map<String, dynamic> existingData = {};
      try {
        final resp = await Dio(BaseOptions(connectTimeout: const Duration(seconds: 4))).get(
          '$baseUrl/matching/profile',
          options: Options(headers: {'Authorization': 'Bearer $token'}),
        );
        if (resp.statusCode == 200 && resp.data is Map) {
          existingData = Map<String, dynamic>.from(resp.data as Map);
        }
      } catch (_) {}

      if (!mounted) return;

      final updated = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => _TinderProfileEditorSheet(
          initialData: existingData,
          user: user,
        ),
      );

      if (updated == true && mounted) {
        _loadCandidatesFromServer();
      }
    } finally {
      _isOpeningProfileEditor = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        titleSpacing: 12,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFF4081), Color(0xFF7C4DFF)],
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.local_fire_department, size: 15, color: Colors.white),
            ),
            const SizedBox(width: 7),
            const Flexible(
              child: Text(
                'Знакомства',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
            ),
          ],
        ),
        actions: [
          // Кнопка просмотра входящих лайков ("Кто меня лайкнул")
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                TextButton.icon(
                  style: TextButton.styleFrom(
                    backgroundColor: const Color(0xFFFF4081).withValues(alpha: 0.18),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(
                        color: const Color(0xFFFF4081).withValues(alpha: 0.55),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  ),
                  icon: const Icon(Icons.favorite, size: 14, color: Color(0xFFFF4081)),
                  label: Text(
                    MediaQuery.of(context).size.width < 430
                        ? 'Лайки'
                        : 'Кто лайкнул',
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                  onPressed: () => showLikesReceivedSheet(
                    context,
                    ref,
                    onUpdated: () {
                      _loadPendingLikesCount();
                      _loadCandidatesFromServer();
                    },
                  ),
                ),
                if (_pendingLikesCount > 0)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF4081),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$_pendingLikesCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // Кнопка перехода к анкете
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: _hasMyProfile
                    ? Colors.white.withValues(alpha: 0.08)
                    : const Color(0xFF7C4DFF).withValues(alpha: 0.25),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(
                    color: _hasMyProfile
                        ? Colors.white.withValues(alpha: 0.15)
                        : const Color(0xFF7C4DFF),
                  ),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              ),
              icon: Icon(
                _hasMyProfile ? Icons.person_outline : Icons.add_circle_outline,
                size: 16,
                color: _hasMyProfile ? const Color(0xFF00E5FF) : const Color(0xFFFF4081),
              ),
              label: Text(
                _hasMyProfile ? 'Анкета' : 'Создать',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              onPressed: _openDatingProfileEditor,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh, size: 20),
            tooltip: 'Обновить анкеты',
            onPressed: _isLoading
                ? null
                : () {
                    _loadCandidatesFromServer();
                    _loadPendingLikesCount();
                  },
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            children: [
              if (!_hasMyProfile && !_isLoading)
                // Баннер с предложением создать анкету
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: LiquidGlassContainer(
                    borderRadius: 18,
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFFFF4081), Color(0xFF7C4DFF)],
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.favorite, color: Colors.white, size: 24),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Создай свою анкету',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Чтобы другие пользователи могли найти тебя по музыке!',
                                style: TextStyle(color: Colors.white60, fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF7C4DFF),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: _openDatingProfileEditor,
                          child: const Text('Создать'),
                        ),
                      ],
                    ),
                  ),
                ),

              // Карточки для свайпа
              Expanded(
                child: _isLoading
                    ? const Center(child: DiscoverRadarLoader())
                    : _errorMessage != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.wifi_off_rounded, size: 48, color: Colors.white38),
                                  const SizedBox(height: 12),
                                  Text(_errorMessage!,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(color: Colors.white70, fontSize: 13)),
                                  const SizedBox(height: 16),
                                  ElevatedButton(
                                    onPressed: _loadCandidatesFromServer,
                                    child: const Text('Повторить'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : _profiles.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(28),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(20),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Colors.white.withValues(alpha: 0.05),
                                          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                                        ),
                                        child: const Icon(Icons.album_outlined, size: 54, color: Color(0xFF00E5FF)),
                                      ),
                                      const SizedBox(height: 18),
                                      const Text(
                                        'Пока нет новых анкет',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 18,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      const Text(
                                        'Все доступные анкеты просмотрены, либо другие пользователи ещё заполняют свои профили.\nСоздай свою анкету, чтобы быть первым!',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(color: Colors.white60, fontSize: 13, height: 1.4),
                                      ),
                                      const SizedBox(height: 20),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          OutlinedButton.icon(
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: Colors.white,
                                              side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                            ),
                                            icon: const Icon(Icons.refresh, size: 16),
                                            label: const Text('Обновить'),
                                            onPressed: _loadCandidatesFromServer,
                                          ),
                                          const SizedBox(width: 12),
                                          ElevatedButton.icon(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(0xFF7C4DFF),
                                              foregroundColor: Colors.white,
                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                            ),
                                            icon: const Icon(Icons.edit_note, size: 18),
                                            label: Text(_hasMyProfile ? 'Моя анкета' : 'Создать анкету'),
                                            onPressed: _openDatingProfileEditor,
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : CardSwiper(
                                key: ValueKey(_profiles.map((p) => p.user.id).join(',')),
                                controller: _swiperController,
                                cardsCount: _profiles.length,
                                isLoop: false,
                                onSwipe: _onSwipe,
                                onEnd: () {
                                  if (mounted) {
                                    setState(() => _profiles.clear());
                                  }
                                },
                                numberOfCardsDisplayed: _profiles.length > 1 ? 2 : 1,
                                backCardOffset: const Offset(0, 24),
                                padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                                cardBuilder: (context, index, _, __) =>
                                    _TinderProfileCard(profile: _profiles[index]),
                              ),
              ),

              // Кнопки действий (Tinder Action Buttons)
              if (!_isLoading && _profiles.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      // Пропустить (Pass)
                      _TinderActionButton(
                        icon: Icons.close_rounded,
                        color: const Color(0xFFFF5252),
                        size: 52,
                        tooltip: 'Пропустить',
                        onTap: _onPass,
                      ),

                      // Суперлайк (Superlike)
                      _TinderActionButton(
                        icon: Icons.star_rounded,
                        color: const Color(0xFFFFD700),
                        size: 44,
                        tooltip: 'Суперлайк',
                        onTap: () {
                          if (_profiles.isNotEmpty && _canTriggerSwipeButton()) {
                            _swiperController.swipe(CardSwiperDirection.top);
                          }
                        },
                      ),

                      // Лайк (Like)
                      _TinderActionButton(
                        icon: Icons.favorite_rounded,
                        color: const Color(0xFF00E676),
                        size: 52,
                        tooltip: 'Нравится',
                        onTap: _onLike,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
