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
import '../../../core/services/api_config.dart';
import '../../../core/services/auth_service.dart';
import 'likes_received_sheet.dart';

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
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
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
              child: const Icon(Icons.local_fire_department, size: 16, color: Colors.white),
            ),
            const SizedBox(width: 8),
            const Text(
              'Знакомства',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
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
                  icon: const Icon(Icons.favorite, size: 15, color: Color(0xFFFF4081)),
                  label: const Text(
                    'Кто лайкнул',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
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
            onPressed: () {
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
                    ? const Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CircularProgressIndicator(color: Color(0xFF7C4DFF), strokeWidth: 2.5),
                            SizedBox(height: 16),
                            Text('Ищем анкеты со схожим музыкальным вкусом...',
                                style: TextStyle(color: Colors.white60, fontSize: 13)),
                          ],
                        ),
                      )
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

// -----------------------------------------------------------
// Карточка анкеты в стиле Tinder
// -----------------------------------------------------------
class _TinderProfileCard extends StatelessWidget {
  final MatchProfile profile;

  const _TinderProfileCard({required this.profile});

  @override
  Widget build(BuildContext context) {
    final user = profile.user;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 25,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Фото профиля
            if (user.avatarUrl != null && user.avatarUrl!.isNotEmpty)
              CachedNetworkImage(
                imageUrl: user.avatarUrl!,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => _buildPlaceholder(user.effectiveName),
              )
            else
              _buildPlaceholder(user.effectiveName),

            // Верхний градиент для читаемости бейджей
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 100,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.65),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),

            // Бейджи сверху (Совпадение вкуса и Цель знакомства)
            Positioned(
              top: 14,
              left: 14,
              right: 14,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Процент совместимости вкусов
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFFF4081), Color(0xFF7C4DFF)],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF7C4DFF).withValues(alpha: 0.5),
                          blurRadius: 10,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.music_note, size: 14, color: Colors.white),
                        const SizedBox(width: 4),
                        Text(
                          '${profile.scorePercent} совпадение',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Цель знакомства
                  if (user.goal != null && user.goal!.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
                      ),
                      child: Text(
                        user.goal!,
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w500),
                      ),
                    ),
                ],
              ),
            ),

            // Нижний затемняющий градиент
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0.4, 0.75, 1.0],
                    colors: [
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.75),
                      Colors.black.withValues(alpha: 0.95),
                    ],
                  ),
                ),
              ),
            ),

            // Информация об анкете
            Positioned(
              bottom: 18,
              left: 18,
              right: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Имя, возраст и город
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(
                        child: Text(
                          user.effectiveName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            letterSpacing: -0.3,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${user.age}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 20,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 4),

                  // Никнейм @username и город
                  Row(
                    children: [
                      Text(
                        '@${user.username}',
                        style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 12),
                      ),
                      if (user.city != null && user.city!.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        const Icon(Icons.location_on, size: 12, color: Colors.white54),
                        const SizedBox(width: 2),
                        Text(
                          user.city!,
                          style: const TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                      ],
                      if (user.gender != null && user.gender!.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Text(
                          '•  ${user.gender}',
                          style: const TextStyle(color: Colors.white54, fontSize: 12),
                        ),
                      ],
                    ],
                  ),

                  // О себе (Bio)
                  if (user.bio != null && user.bio!.trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      user.bio!.trim(),
                      style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.3),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],

                  const SizedBox(height: 10),

                  // Любимые жанры
                  if (user.favoriteGenres.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: user.favoriteGenres
                          .take(4)
                          .map(
                            (g) => Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
                              ),
                              child: Text(
                                g,
                                style: const TextStyle(color: Colors.white, fontSize: 11),
                              ),
                            ),
                          )
                          .toList(),
                    ),

                  // Общие исполнители
                  if (profile.commonArtists.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(Icons.headphones, size: 13, color: Color(0xFF00E5FF)),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Оба слушаете: ${profile.commonArtists.join(', ')}',
                            style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 11),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlaceholder(String name) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF282046), Color(0xFF151525)],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 90,
              height: 90,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [Color(0xFFFF4081), Color(0xFF7C4DFF)],
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF7C4DFF).withValues(alpha: 0.4),
                    blurRadius: 20,
                  ),
                ],
              ),
              child: Center(
                child: Text(
                  name.isNotEmpty ? name.substring(0, 1).toUpperCase() : '?',
                  style: const TextStyle(fontSize: 40, fontWeight: FontWeight.bold, color: Colors.white),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'MusicMatch Анкета',
              style: TextStyle(color: Colors.white38, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------
// Кнопка действия в стиле Tinder
// -----------------------------------------------------------
class _TinderActionButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  final String tooltip;
  final VoidCallback onTap;

  const _TinderActionButton({
    required this.icon,
    required this.color,
    required this.size,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            gradient: RadialGradient(
              colors: [
                Colors.white.withValues(alpha: 0.15),
                Colors.white.withValues(alpha: 0.04),
              ],
              stops: const [0.0, 1.0],
            ),
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.20),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.35),
                blurRadius: 16,
                spreadRadius: 1,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Icon(icon, color: color, size: size * 0.52),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------
// Редактор анкеты Tinder (Модальный лист Liquid Glass)
// -----------------------------------------------------------
class _TinderProfileEditorSheet extends ConsumerStatefulWidget {
  final Map<String, dynamic> initialData;
  final AuthUser? user;

  const _TinderProfileEditorSheet({
    required this.initialData,
    required this.user,
  });

  @override
  ConsumerState<_TinderProfileEditorSheet> createState() => _TinderProfileEditorSheetState();
}

class _TinderProfileEditorSheetState extends ConsumerState<_TinderProfileEditorSheet> {
  late final TextEditingController _displayNameCtrl;
  late final TextEditingController _cityCtrl;
  late final TextEditingController _bioCtrl;
  late final TextEditingController _customAvatarCtrl;
  late final TextEditingController _artistsCtrl;

  int _age = 22;
  String _gender = 'Не указан';
  String _targetGender = 'Все';
  String _goal = 'Слушать музыку вместе 🎧';
  String _selectedAvatar = '';
  final Set<String> _selectedGenres = {};
  bool _isActive = true;
  bool _isSaving = false;

  static const _availableGenres = [
    '🔥 Фонк',
    '🎸 Инди-рок',
    '⚡ Электроника',
    '🎤 Хип-хоп',
    '🖤 Пост-панк',
    '🎷 Джаз',
    '✨ K-Pop',
    '🤘 Метал',
    '🌊 Lo-Fi',
    '🎧 Техно',
    '🎹 Классика',
    '🌸 Поп',
    '💿 R&B',
    '🌌 Synthwave',
    '🥁 Drum & Bass',
  ];

  static const _goals = [
    'Слушать музыку вместе 🎧',
    'Ходить на концерты 🎟️',
    'Собрать группу / джемить 🎸',
    'Романтические отношения ❤️',
    'Общение и обмен треками 💬',
  ];

  static const _presetAvatars = [
    {'name': 'Рокер', 'icon': '🎸', 'url': 'https://images.unsplash.com/photo-1511671782779-c97d3d27a1d4?w=500&q=80'},
    {'name': 'Меломан', 'icon': '🎧', 'url': 'https://images.unsplash.com/photo-1514525253161-7a46d19cd819?w=500&q=80'},
    {'name': 'DJ', 'icon': '🎛️', 'url': 'https://images.unsplash.com/photo-1516450360452-9312f5e86fc7?w=500&q=80'},
    {'name': 'Вокал', 'icon': '🎤', 'url': 'https://images.unsplash.com/photo-1493225457124-a3eb161ffa5f?w=500&q=80'},
    {'name': 'Неон', 'icon': '✨', 'url': 'https://images.unsplash.com/photo-1508700115892-45ecd05ae2ad?w=500&q=80'},
    {'name': 'Кибер', 'icon': '⚡', 'url': 'https://images.unsplash.com/photo-1470225620780-dba8ba36b745?w=500&q=80'},
  ];

  @override
  void initState() {
    super.initState();
    final d = widget.initialData;
    final initialName = d['display_name']?.toString().isNotEmpty == true
        ? d['display_name'].toString()
        : (widget.user?.displayName.isNotEmpty == true ? widget.user!.displayName : widget.user?.username ?? '');

    _displayNameCtrl = TextEditingController(text: initialName);
    _cityCtrl = TextEditingController(text: d['city']?.toString() ?? '');
    _bioCtrl = TextEditingController(text: d['bio']?.toString() ?? (widget.user?.bio ?? ''));
    _selectedAvatar = d['avatar_url']?.toString().isNotEmpty == true
        ? d['avatar_url'].toString()
        : (widget.user?.avatarUrl ?? '');
    _customAvatarCtrl = TextEditingController(text: _selectedAvatar);

    _age = (d['age'] as num?)?.toInt() ?? 22;
    if (d['gender'] != null && d['gender'].toString().isNotEmpty) {
      _gender = d['gender'].toString();
    }
    if (d['target_gender'] != null && d['target_gender'].toString().isNotEmpty) {
      _targetGender = d['target_gender'].toString();
    }
    if (d['goal'] != null && d['goal'].toString().isNotEmpty) {
      _goal = d['goal'].toString();
    }
    _isActive = d['is_active'] as bool? ?? true;

    final rawGenres = (d['genres'] as List?)?.map((e) => e.toString()).toList() ?? [];
    _selectedGenres.addAll(rawGenres);

    final rawArtists = (d['artists'] as List?)?.map((e) => e.toString()).toList() ?? [];
    _artistsCtrl = TextEditingController(text: rawArtists.join(', '));
  }

  @override
  void dispose() {
    _displayNameCtrl.dispose();
    _cityCtrl.dispose();
    _bioCtrl.dispose();
    _customAvatarCtrl.dispose();
    _artistsCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final baseUrl = ref.read(apiBaseUrlProvider);
    final user = ref.read(authUserProvider) ?? ref.read(authServiceProvider).getSaved();
    final token = user?.token ?? '';
    if (token.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Для сохранения необходимо войти в аккаунт')),
      );
      return;
    }

    setState(() => _isSaving = true);

    final avatarToSave = _customAvatarCtrl.text.trim().isNotEmpty
        ? _customAvatarCtrl.text.trim()
        : _selectedAvatar;

    final parsedArtists = _artistsCtrl.text
        .split(',')
        .map((a) => a.trim())
        .where((a) => a.isNotEmpty)
        .toList();

    try {
      final resp = await Dio(BaseOptions(connectTimeout: const Duration(seconds: 8))).post(
        '$baseUrl/matching/profile',
        data: {
          'display_name': _displayNameCtrl.text.trim(),
          'age': _age,
          'city': _cityCtrl.text.trim(),
          'gender': _gender,
          'target_gender': _targetGender,
          'goal': _goal,
          'bio': _bioCtrl.text.trim(),
          'avatar_url': avatarToSave,
          'genres': _selectedGenres.toList(),
          'artists': parsedArtists,
          'is_active': _isActive,
        },
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      if (resp.statusCode == 200 && mounted) {
        // Обновляем локальное состояние пользователя в Hive и Riverpod
        if (user != null) {
          final updatedUser = user.copyWith(
            displayName: _displayNameCtrl.text.trim(),
            avatarUrl: avatarToSave,
            bio: _bioCtrl.text.trim(),
          );
          ref.read(authUserProvider.notifier).state = updatedUser;
        }

        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF7C4DFF),
            content: Text('Анкета знакомств успешно сохранена! 🎉'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text('Ошибка сохранения: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      height: MediaQuery.of(context).size.height * 0.88,
      margin: EdgeInsets.only(bottom: bottomInset),
      decoration: const BoxDecoration(
        color: Color(0xFF141324),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          // Полоса захвата модального окна
          const SizedBox(height: 12),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 12),

          // Заголовок
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFFF4081), Color(0xFF7C4DFF)],
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.favorite, size: 16, color: Colors.white),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'Анкета знакомств',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white60),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          const Divider(color: Colors.white12),

          // Форма
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              children: [
                // 1. Аватар и фото
                const Text(
                  '1. Фото / Аватарка анкеты',
                  style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),

                // Пресеты аватарок
                SizedBox(
                  height: 72,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _presetAvatars.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, idx) {
                      final p = _presetAvatars[idx];
                      final isSelected = _selectedAvatar == p['url'];
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedAvatar = p['url']!;
                            _customAvatarCtrl.text = p['url']!;
                          });
                        },
                        child: Container(
                          width: 64,
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isSelected ? const Color(0xFF00E5FF) : Colors.white12,
                              width: isSelected ? 2 : 1,
                            ),
                            color: isSelected
                                ? const Color(0xFF7C4DFF).withValues(alpha: 0.3)
                                : Colors.white.withValues(alpha: 0.04),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(p['icon']!, style: const TextStyle(fontSize: 22)),
                              const SizedBox(height: 2),
                              Text(
                                p['name']!,
                                style: TextStyle(
                                  color: isSelected ? Colors.white : Colors.white60,
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),

                // Своя ссылка на фото
                TextField(
                  controller: _customAvatarCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Или ссылка на своё фото (HTTPS)',
                    labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                    prefixIcon: const Icon(Icons.link, color: Colors.white38, size: 18),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                  onChanged: (val) {
                    setState(() => _selectedAvatar = val.trim());
                  },
                ),

                const SizedBox(height: 18),

                // 2. Имя и Возраст
                const Text(
                  '2. Основная информация',
                  style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _displayNameCtrl,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: 'Имя в анкете',
                          labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                          prefixIcon: const Icon(Icons.badge_outlined, color: Colors.white38, size: 18),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.05),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Возраст: $_age', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                            Slider(
                              value: _age.toDouble(),
                              min: 16,
                              max: 70,
                              divisions: 54,
                              activeColor: const Color(0xFF7C4DFF),
                              onChanged: (val) => setState(() => _age = val.round()),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // Город
                TextField(
                  controller: _cityCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Город (напр. Москва, Алматы, Санкт-Петербург)',
                    labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                    prefixIcon: const Icon(Icons.location_on_outlined, color: Colors.white38, size: 18),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),

                const SizedBox(height: 10),

                // Пол и кого ищу
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _gender,
                        dropdownColor: const Color(0xFF1B1A2C),
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: 'Мой пол',
                          labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.05),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'Парень', child: Text('Парень 🙋‍♂️')),
                          DropdownMenuItem(value: 'Девушка', child: Text('Девушка 🙋‍♀️')),
                          DropdownMenuItem(value: 'Не указан', child: Text('Не указан 👤')),
                        ],
                        onChanged: (v) => setState(() => _gender = v ?? _gender),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _targetGender,
                        dropdownColor: const Color(0xFF1B1A2C),
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        decoration: InputDecoration(
                          labelText: 'Кого ищу',
                          labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.05),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'Все', child: Text('Всех 👥')),
                          DropdownMenuItem(value: 'Девушку', child: Text('Девушек 👩')),
                          DropdownMenuItem(value: 'Парня', child: Text('Парней 👨')),
                        ],
                        onChanged: (v) => setState(() => _targetGender = v ?? _targetGender),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // 3. Цель знакомства (Tinder Goal)
                const Text(
                  '3. Цель знакомства',
                  style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _goals.map((g) {
                    final isSelected = _goal == g;
                    return ChoiceChip(
                      label: Text(g, style: TextStyle(fontSize: 12, color: isSelected ? Colors.white : Colors.white70)),
                      selected: isSelected,
                      selectedColor: const Color(0xFF7C4DFF).withValues(alpha: 0.5),
                      backgroundColor: Colors.white.withValues(alpha: 0.05),
                      side: BorderSide(color: isSelected ? const Color(0xFF00E5FF) : Colors.white12),
                      onSelected: (val) {
                        if (val) setState(() => _goal = g);
                      },
                    );
                  }).toList(),
                ),

                const SizedBox(height: 18),

                // 4. Музыкальные жанры
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      '4. Любимые жанры музыки',
                      style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    Text(
                      '${_selectedGenres.length} выбрано',
                      style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 11),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _availableGenres.map((genre) {
                    final isSelected = _selectedGenres.contains(genre);
                    return FilterChip(
                      label: Text(genre, style: TextStyle(fontSize: 11, color: isSelected ? Colors.white : Colors.white70)),
                      selected: isSelected,
                      selectedColor: const Color(0xFF7C4DFF).withValues(alpha: 0.6),
                      backgroundColor: Colors.white.withValues(alpha: 0.04),
                      checkmarkColor: Colors.white,
                      side: BorderSide(color: isSelected ? const Color(0xFF7C4DFF) : Colors.white10),
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            _selectedGenres.add(genre);
                          } else {
                            _selectedGenres.remove(genre);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),

                const SizedBox(height: 16),

                // Любимые артисты
                TextField(
                  controller: _artistsCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'Любимые исполнители (через запятую)',
                    labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                    hintText: 'The Weeknd, Daft Punk, Miyagi, Arctic Monkeys...',
                    hintStyle: const TextStyle(color: Colors.white24, fontSize: 12),
                    prefixIcon: const Icon(Icons.music_note, color: Colors.white38, size: 18),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),

                const SizedBox(height: 16),

                // 5. О себе
                const Text(
                  '5. О себе (Bio)',
                  style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _bioCtrl,
                  maxLines: 3,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Какую музыку слушаешь в 3 часа ночи? На какие концерты хочешь сходить?',
                    hintStyle: const TextStyle(color: Colors.white24, fontSize: 12),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),

                const SizedBox(height: 14),

                // Переключатель видимости в поиске
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _isActive,
                  activeColor: const Color(0xFF7C4DFF),
                  title: const Text('Показывать анкету в поиске', style: TextStyle(color: Colors.white, fontSize: 13)),
                  subtitle: const Text('Если выключить, другие пользователи не увидят вашу анкету', style: TextStyle(color: Colors.white54, fontSize: 11)),
                  onChanged: (val) => setState(() => _isActive = val),
                ),

                const SizedBox(height: 20),

                // Кнопка сохранения
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF7C4DFF),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: _isSaving ? null : _save,
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text(
                          'Сохранить анкету ✨',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
