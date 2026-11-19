// ============================================================
// ЭКРАН ЗНАКОМСТВ — Tinder-свайп по музыкальному вкусу
// ============================================================

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_card_swiper/flutter_card_swiper.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:go_router/go_router.dart';

import '../../../core/domain/user.dart';
import '../../../core/services/api_config.dart';
import '../../../core/services/auth_service.dart';

// Мок-данные (будут заменены реальным API)
final _mockProfiles = [
  MatchProfile(
    user: const UserProfile(
      id: '1',
      username: 'Алёна К.',
      age: 23,
      city: 'Москва',
      bio: 'Люблю инди-рок и джаз в хороший дождливый день ☔',
      favoriteGenres: ['Инди-рок', 'Джаз', 'Альтернатива'],
    ),
    commonGenres: ['Инди-рок', 'Альтернатива'],
    commonArtists: ['Arctic Monkeys', 'Radiohead'],
    score: 0.84,
  ),
  MatchProfile(
    user: const UserProfile(
      id: '2',
      username: 'Дмитрий В.',
      age: 26,
      city: 'Санкт-Петербург',
      bio: 'Электронная музыка и техно — моё всё 🎛️',
      favoriteGenres: ['Техно', 'Электро', 'House'],
    ),
    commonGenres: ['Электро'],
    commonArtists: ['Daft Punk'],
    score: 0.62,
  ),
  MatchProfile(
    user: const UserProfile(
      id: '3',
      username: 'Мария Л.',
      age: 21,
      city: 'Казань',
      bio: 'K-pop и аниме OST — признаю, не стесняюсь 🎌',
      favoriteGenres: ['K-pop', 'J-pop', 'Поп'],
    ),
    commonGenres: ['Поп'],
    commonArtists: [],
    score: 0.45,
  ),
];

class DiscoverScreen extends ConsumerStatefulWidget {
  const DiscoverScreen({super.key});

  @override
  ConsumerState<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends ConsumerState<DiscoverScreen> {
  final _swiperController = CardSwiperController();
  final List<MatchProfile> _profiles = List.from(_mockProfiles);
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadCandidatesFromServer);
  }

  Future<void> _loadCandidatesFromServer() async {
    try {
      final baseUrl = ref.read(apiBaseUrlProvider);
      final user = ref.read(authUserProvider) ?? ref.read(authServiceProvider).getSaved();
      final token = user?.token;
      final userId = (user?.userId != null && user!.userId.isNotEmpty) ? user.userId : 'me';

      final resp = await Dio(
        BaseOptions(connectTimeout: const Duration(seconds: 6)),
      ).get(
        '$baseUrl/matching/candidates/$userId',
        options: token != null && token.isNotEmpty
            ? Options(headers: {'Authorization': 'Bearer $token'})
            : null,
      );

      if (resp.statusCode == 200 && resp.data is Map) {
        final rawList = resp.data['candidates'];
        if (rawList is List && rawList.isNotEmpty) {
          final loaded = rawList
              .whereType<Map>()
              .map((m) => MatchProfile.fromJson(Map<String, dynamic>.from(m)))
              .toList();
          if (loaded.isNotEmpty && mounted) {
            setState(() {
              _profiles
                ..clear()
                ..addAll(loaded);
              _currentIndex = 0;
            });
          }
        }
      }
    } catch (_) {
      // Оставляем демо-анкеты, если сервер временно недоступен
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
    try {
      final baseUrl = ref.read(apiBaseUrlProvider);
      final user = ref.read(authUserProvider) ?? ref.read(authServiceProvider).getSaved();
      final token = user?.token;
      if (token == null || token.isEmpty) return;

      final resp = await Dio(
        BaseOptions(connectTimeout: const Duration(seconds: 5)),
      ).post(
        '$baseUrl/matching/swipe',
        data: {'target_id': profile.user.id, 'action': action},
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      if (resp.statusCode == 200 && resp.data is Map && resp.data['matched'] == true) {
        if (mounted) {
          _showMatchDialog(profile);
        }
      }
    } catch (_) {}
  }

  void _showMatchDialog(MatchProfile profile) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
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
              'Ты и ${profile.user.username} слушаете похожую музыку',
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
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Позже'),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.of(dialogCtx).pop();
                    context.push(
                      '/chat/${profile.user.id}?name=${Uri.encodeComponent(profile.user.username)}',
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
            icon: const Icon(Icons.refresh),
            tooltip: 'Обновить анкеты',
            onPressed: _loadCandidatesFromServer,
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
                child: _profiles.isEmpty
                    ? const Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text('🎵', style: TextStyle(fontSize: 48)),
                            SizedBox(height: 12),
                            Text(
                              'Все анкеты просмотрены!\nЗагляни позже',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white60, fontSize: 14),
                            ),
                          ],
                        ),
                      )
                    : CardSwiper(
                        controller: _swiperController,
                        cardsCount: _profiles.length,
                        onSwipe: _onSwipe,
                        numberOfCardsDisplayed: 2,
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
            // Фото профиля (если задан URL, иначе стильный градиентный плейсхолдер без CORS-ошибок)
            if (user.avatarUrl != null && user.avatarUrl!.isNotEmpty)
              CachedNetworkImage(
                imageUrl: user.avatarUrl!,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => Container(
                  color: const Color(0xFF1E1E2E),
                  child: const Icon(Icons.person, size: 80, color: Colors.white24),
                ),
              )
            else
              Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF282046), Color(0xFF151525)],
                  ),
                ),
                child: const Icon(Icons.person, size: 88, color: Colors.white24),
              ),

            // Градиент снизу
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.5, 1.0],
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

                  // Имя и возраст
                  Text(
                    '${user.username}, ${user.age}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),

                  if (user.city != null)
                    Text(
                      '📍 ${user.city}',
                      style: const TextStyle(color: Colors.white70, fontSize: 14),
                    ),

                  const SizedBox(height: 8),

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
                                fontSize: 12,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),

                  if (user.bio != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      user.bio!,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],

                  // Общие исполнители
                  if (profile.commonArtists.isNotEmpty) ...[
                    const SizedBox(height: 8),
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
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: RadialGradient(
            colors: [
              Colors.white.withOpacity(0.18),
              Colors.white.withOpacity(0.04),
            ],
            stops: const [0.0, 1.0],
          ),
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withOpacity(0.20),
            width: 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: color.withOpacity(0.35),
              blurRadius: 18,
              spreadRadius: 1,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Icon(icon, color: color, size: size * 0.48),
      ),
    );
  }
}
