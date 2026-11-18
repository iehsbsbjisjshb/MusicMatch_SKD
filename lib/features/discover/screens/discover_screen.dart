// ============================================================
// ЭКРАН ЗНАКОМСТВ — Tinder-свайп по музыкальному вкусу
// ============================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_card_swiper/flutter_card_swiper.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';
import 'package:dio/dio.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../core/models/user.dart';
import '../../../core/providers/user_provider.dart';
import '../../../core/services/api_config.dart';

// Резервные демонстрационные профили (если нет сети)
final _mockProfiles = [
  MatchProfile(
    user: const UserProfile(
      id: 'demo_1',
      username: 'Алёна К.',
      displayName: 'Алёна К.',
      avatarUrl: 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?w=500&auto=format&fit=crop&q=80',
      age: 23,
      city: 'Москва',
      bio: 'Люблю инди-рок, кофе и виниловые пластинки ☔',
      favoriteGenres: ['Инди-рок', 'Джаз', 'Альтернатива'],
    ),
    commonGenres: ['Инди-рок', 'Альтернатива'],
    commonArtists: ['Arctic Monkeys', 'Radiohead'],
    score: 0.88,
  ),
  MatchProfile(
    user: const UserProfile(
      id: 'demo_2',
      username: 'Дмитрий В.',
      displayName: 'Дмитрий В.',
      avatarUrl: 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?w=500&auto=format&fit=crop&q=80',
      age: 25,
      city: 'Санкт-Петербург',
      bio: 'Электронная музыка и ночные поездки под synthwave 🎛️',
      favoriteGenres: ['Техно', 'Электроника', 'Synthwave'],
    ),
    commonGenres: ['Электроника', 'Synthwave'],
    commonArtists: ['Daft Punk', 'Kavinsky'],
    score: 0.79,
  ),
  MatchProfile(
    user: const UserProfile(
      id: 'demo_3',
      username: 'Мария Л.',
      displayName: 'Мария Л.',
      avatarUrl: 'https://images.unsplash.com/photo-1517841905240-472988babdf9?w=500&auto=format&fit=crop&q=80',
      age: 21,
      city: 'Казань',
      bio: 'K-pop, фонк и аниме OST — признаю, не стесняюсь 🎌',
      favoriteGenres: ['K-pop', 'J-pop', 'Фонк'],
    ),
    commonGenres: ['Фонк'],
    commonArtists: ['Ghostface Playa'],
    score: 0.65,
  ),
];

class DiscoverScreen extends ConsumerStatefulWidget {
  const DiscoverScreen({super.key});

  @override
  ConsumerState<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends ConsumerState<DiscoverScreen> {
  final _swiperController = CardSwiperController();
  List<MatchProfile> _profiles = [];
  bool _isLoading = true;
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadCandidates());
  }

  Future<void> _loadCandidates() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final myUserId = ref.read(myUserIdProvider);
      final baseUrl = ref.read(apiBaseUrlProvider);
      final token = Hive.isBoxOpen('user_prefs')
          ? (Hive.box('user_prefs').get('token') as String? ?? '')
          : '';

      final dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 6),
          headers: token.isNotEmpty ? {'Authorization': 'Bearer $token'} : null,
        ),
      );

      final resp = await dio.get('/matching/candidates/${myUserId.isNotEmpty ? myUserId : "guest"}');
      final raw = resp.data;
      if (raw is Map && raw['candidates'] is List) {
        final list = (raw['candidates'] as List)
            .map((c) => MatchProfile.fromJson(Map<String, dynamic>.from(c as Map)))
            .toList();
        if (mounted && list.isNotEmpty) {
          setState(() {
            _profiles = list;
            _isLoading = false;
          });
          return;
        }
      }
    } catch (_) {
      // Игнорируем сетевые сбои
    }

    if (mounted) {
      setState(() {
        _profiles = List.from(_mockProfiles);
        _isLoading = false;
      });
    }
  }

  void _onLike() {
    _swiperController.swipe(CardSwiperDirection.right);
  }

  void _onPass() {
    _swiperController.swipe(CardSwiperDirection.left);
  }

  bool _onSwipe(
    int previousIndex,
    int? currentIndex,
    CardSwiperDirection direction,
  ) {
    if (previousIndex < _profiles.length) {
      final profile = _profiles[previousIndex];
      if (direction == CardSwiperDirection.right) {
        _showMatchDialog(profile);
      }
    }
    setState(() => _currentIndex = currentIndex ?? _currentIndex);
    return true;
  }

  void _showMatchDialog(MatchProfile profile) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xEE161426),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: Colors.white.withOpacity(0.15)),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('🎵 Совпадение!', style: TextStyle(fontSize: 28)),
            const SizedBox(height: 12),
            Text(
              'Ты и ${profile.user.effectiveName} слушаете похожую музыку',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: profile.commonGenres
                  .map((g) => Chip(
                        label: Text(g,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.white)),
                        backgroundColor: const Color(0xFF7C4DFF),
                        padding: EdgeInsets.zero,
                        side: BorderSide.none,
                      ))
                  .toList(),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Позже'),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Знакомства'),
        actions: [
          IconButton(
            icon: _isLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70),
                  )
                : const Icon(Icons.refresh, size: 20),
            tooltip: 'Обновить анкеты',
            onPressed: _loadCandidates,
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            children: [
              // Карточки для свайпа
              Expanded(
                child: _isLoading
                    ? const Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF00E5FF)),
                            SizedBox(height: 12),
                            Text('Поиск музыкальных анкет...', style: TextStyle(color: Colors.white54, fontSize: 13)),
                          ],
                        ),
                      )
                    : _profiles.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Text('🎵', style: TextStyle(fontSize: 48)),
                                const SizedBox(height: 12),
                                const Text(
                                  'Все анкеты просмотрены!\nЗагляни позже или обнови список',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Colors.white60, fontSize: 14),
                                ),
                                const SizedBox(height: 14),
                                ElevatedButton.icon(
                                  onPressed: _loadCandidates,
                                  icon: const Icon(Icons.refresh, size: 16),
                                  label: const Text('Обновить'),
                                ),
                              ],
                            ),
                          )
                        : CardSwiper(
                            controller: _swiperController,
                            cardsCount: _profiles.length,
                            onSwipe: _onSwipe,
                            numberOfCardsDisplayed: _profiles.length > 1 ? 2 : 1,
                            backCardOffset: const Offset(0, 30),
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                            cardBuilder: (context, index, _, __) =>
                                _ProfileCard(profile: _profiles[index]),
                          ),
              ),

              // Кнопки действий
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    // Пропустить
                    _ActionButton(
                      icon: Icons.close,
                      color: Colors.red.shade300,
                      size: 46,
                      onTap: _onPass,
                    ),

                    // Суперлайк
                    _ActionButton(
                      icon: Icons.star,
                      color: Colors.amber,
                      size: 38,
                      onTap: () => _swiperController.swipe(CardSwiperDirection.top),
                    ),

                    // Лайк
                    _ActionButton(
                      icon: Icons.favorite,
                      color: const Color(0xFF7C4DFF),
                      size: 46,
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
// Карточка профиля
// -----------------------------------------------------------
class _ProfileCard extends StatelessWidget {
  final MatchProfile profile;

  const _ProfileCard({required this.profile});

  @override
  Widget build(BuildContext context) {
    final user = profile.user;
    final hasAvatar = user.avatarUrl != null && user.avatarUrl!.trim().isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.4),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Фото профиля или стильный неоновый градиент с первой буквой
            if (hasAvatar)
              CachedNetworkImage(
                imageUrl: user.avatarUrl!,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => _buildFallbackAvatar(user),
              )
            else
              _buildFallbackAvatar(user),

            // Градиент снизу
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.45, 1.0],
                  colors: [Colors.transparent, Colors.black],
                ),
              ),
            ),

            // Информация
            Positioned(
              bottom: 24,
              left: 20,
              right: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Совпадение
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF7C4DFF).withOpacity(0.85),
                      borderRadius: BorderRadius.circular(20),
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

                  const SizedBox(height: 10),

                  // Отображаемое имя и возраст
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${user.effectiveName}, ${user.age}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),

                  // Системный никнейм @username
                  Container(
                    margin: const EdgeInsets.only(top: 2, bottom: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '@${user.username}',
                      style: const TextStyle(color: Color(0xFF00E5FF), fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ),

                  if (user.city != null)
                    Text(
                      '📍 ${user.city}',
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),

                  const SizedBox(height: 6),

                  // Жанры
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: user.favoriteGenres
                        .take(3)
                        .map(
                          (g) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: Text(
                              g,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),

                  // Описание профиля / Bio
                  if (user.bio != null && user.bio!.trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.35),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.white.withOpacity(0.1)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('“ ', style: TextStyle(color: Color(0xFF00E5FF), fontSize: 14, fontWeight: FontWeight.bold)),
                          Expanded(
                            child: Text(
                              user.bio!,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                                fontStyle: FontStyle.italic,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Общие исполнители
                  if (profile.commonArtists.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      '🎤 Оба слушаете: ${profile.commonArtists.join(', ')}',
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 12,
                      ),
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

  Widget _buildFallbackAvatar(UserProfile user) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF1E1035),
            Color(0xFF0D0B1A),
            Color(0xFF051B2C),
          ],
        ),
      ),
      child: Center(
        child: Container(
          width: 100,
          height: 100,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              colors: [Color(0xFF00E5FF), Color(0xFF7C4DFF)],
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF7C4DFF).withOpacity(0.5),
                blurRadius: 30,
                spreadRadius: 4,
              ),
            ],
          ),
          child: Center(
            child: Text(
              user.effectiveName.isNotEmpty ? user.effectiveName[0].toUpperCase() : '?',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 48,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.color,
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
            color: Colors.white.withOpacity(0.08),
            border: Border.all(color: color.withOpacity(0.5), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: color.withOpacity(0.2),
                blurRadius: 12,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Icon(icon, color: color, size: size * 0.5),
        ),
      ),
    );
  }
}
