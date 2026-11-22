// ============================================================
// ВСТУПИТЕЛЬНЫЙ ЭКРАН (WELCOME / LANDING PAGE ДЛЯ ГОСТЕЙ)
// Минималистичный тёмный Apple/Spotify-стиль с появлением
// карточек слева при скролле и блоком политики сайта внизу.
// ============================================================

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen>
    with TickerProviderStateMixin {
  final ScrollController _scrollCtrl = ScrollController();
  final GlobalKey _featuresKey = GlobalKey();
  final GlobalKey _musicKey = GlobalKey();
  final GlobalKey _downloadKey = GlobalKey();
  final GlobalKey _policyKey = GlobalKey();

  late final AnimationController _heroCtrl;
  late final AnimationController _waveCtrl;

  static const String _releasesUrl =
      'https://github.com/gribocek/MusicMatch/releases/latest';
  static const String _tgBotUrl = 'https://t.me/Tich23123_bot';

  @override
  void initState() {
    super.initState();
    _heroCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 950),
    )..forward();

    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _heroCtrl.dispose();
    _waveCtrl.dispose();
    super.dispose();
  }

  void _scrollToSection(GlobalKey key) {
    final ctx = key.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 650),
      curve: Curves.easeOutCubic,
      alignment: 0.08,
    );
  }

  Future<void> _openExternalUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 920;
    final horizontalPad = isDesktop ? 40.0 : 20.0;

    return Scaffold(
      backgroundColor: const Color(0xFF060609),
      body: Stack(
        children: [
          // Мягкое фоновое свечение в стиле Apple / Spotify
          Positioned(
            top: -180,
            left: isDesktop ? -120 : -180,
            child: _AmbientOrb(
              size: 460,
              color: const Color(0xFF7C4DFF).withValues(alpha: 0.14),
            ),
          ),
          Positioned(
            top: 120,
            right: -160,
            child: _AmbientOrb(
              size: 420,
              color: const Color(0xFF1ED760).withValues(alpha: 0.09),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                _buildTopBar(context, isDesktop),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _scrollCtrl,
                    physics: const BouncingScrollPhysics(),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1120),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: horizontalPad,
                            vertical: isDesktop ? 42 : 24,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildHeroSection(context, isDesktop),
                              SizedBox(height: isDesktop ? 96 : 64),

                              // Окошечки слева: возможности сайта
                              Container(key: _featuresKey),
                              _buildSectionHeader(
                                eyebrow: 'ЧТО ЕСТЬ НА САЙТЕ',
                                title: 'Музыка, знакомства и приватный чат — в одном ритме',
                                subtitle:
                                    'Пролистайте ниже — каждая карточка показывает ключевую часть экосистемы MusicMatch.',
                              ),
                              const SizedBox(height: 28),
                              _buildSlideCardsList(isDesktop),

                              SizedBox(height: isDesktop ? 88 : 56),

                              // Блок «Своя музыка» (витрина подборок и источников)
                              Container(key: _musicKey),
                              _buildSectionHeader(
                                eyebrow: 'СВОЯ МУЗЫКА И КОЛЛЕКЦИИ',
                                title: 'Слушай то, что любишь. Собирай свою библиотеку.',
                                subtitle:
                                    'Единый поиск по YouTube Music, SoundCloud, VK и Spotify, персональные миксы и личные плейлисты без границ.',
                              ),
                              const SizedBox(height: 24),
                              _buildMusicShowcaseGrid(isDesktop),

                              SizedBox(height: isDesktop ? 88 : 56),

                              // Приложения (Android / iOS / Web / Telegram)
                              Container(key: _downloadKey),
                              _buildSectionHeader(
                                eyebrow: 'НА ВСЕХ УСТРОЙСТВАХ',
                                title: 'Сайт, Android, iPhone и Telegram-бот',
                                subtitle:
                                    'Один аккаунт синхронизирует плейлисты, лайки, совпадения и чаты на любом устройстве.',
                              ),
                              const SizedBox(height: 24),
                              _buildPlatformsGrid(isDesktop),

                              SizedBox(height: isDesktop ? 88 : 56),

                              // Нижний призыв к действию
                              _buildBottomCta(context, isDesktop),

                              SizedBox(height: isDesktop ? 64 : 44),

                              // Политика сайта в самом конце
                              Container(key: _policyKey),
                              _buildFooterAndPolicy(context, isDesktop),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(BuildContext context, bool isDesktop) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isDesktop ? 40 : 16,
        vertical: 14,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFF060609).withValues(alpha: 0.85),
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.07)),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Row(
            children: [
              // Логотип
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: [Color(0xFF1ED760), Color(0xFF00E5FF)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF1ED760).withValues(alpha: 0.28),
                      blurRadius: 12,
                    ),
                  ],
                ),
                child: const Icon(Icons.graphic_eq_rounded, color: Colors.black, size: 20),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'MusicMatch',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              if (isDesktop) ...[
                _NavTextButton(label: 'О сайте', onTap: () => _scrollToSection(_featuresKey)),
                _NavTextButton(label: 'Своя музыка', onTap: () => _scrollToSection(_musicKey)),
                _NavTextButton(label: 'Приложения', onTap: () => _scrollToSection(_downloadKey)),
                _NavTextButton(label: 'Политика', onTap: () => _scrollToSection(_policyKey)),
                const SizedBox(width: 12),
              ],
              TextButton(
                onPressed: () => context.go('/login'),
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white70,
                  padding: EdgeInsets.symmetric(horizontal: isDesktop ? 14 : 8, vertical: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'Войти',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
              const SizedBox(width: 6),
              ElevatedButton(
                onPressed: () => context.go('/login?mode=register'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  elevation: 0,
                  padding: EdgeInsets.symmetric(horizontal: isDesktop ? 18 : 12, vertical: 10),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: const StadiumBorder(),
                ),
                child: const Text(
                  'Регистрация',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeroSection(BuildContext context, bool isDesktop) {
    final fadeHero = CurvedAnimation(
      parent: _heroCtrl,
      curve: const Interval(0.0, 0.75, curve: Curves.easeOutCubic),
    );
    final slideHero = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(fadeHero);

    final fadeMockup = CurvedAnimation(
      parent: _heroCtrl,
      curve: const Interval(0.22, 1.0, curve: Curves.easeOutCubic),
    );
    final slideMockup = Tween<Offset>(
      begin: const Offset(0.06, 0.05),
      end: Offset.zero,
    ).animate(fadeMockup);

    final leftContent = FadeTransition(
      opacity: fadeHero,
      child: SlideTransition(
        position: slideHero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.auto_awesome_rounded, color: Color(0xFF1ED760), size: 14),
                  SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Web • Android • iOS • Telegram Bot',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Text(
              'Твоя музыка.\nТвои люди.',
              style: TextStyle(
                color: Colors.white,
                fontSize: isDesktop ? 56 : 38,
                fontWeight: FontWeight.w800,
                height: 1.06,
                letterSpacing: -1.4,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Минималистичный музыкальный стриминг, подбор близких по вкусу людей, сквозное шифрование чата и выгрузка треков прямо в Telegram.',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.68),
                fontSize: isDesktop ? 17 : 15,
                height: 1.55,
              ),
            ),
            const SizedBox(height: 28),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                ElevatedButton.icon(
                  onPressed: () => context.go('/login?mode=register'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1ED760),
                    foregroundColor: Colors.black,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  label: const Text(
                    'Начать бесплатно',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                  ),
                ),
                OutlinedButton(
                  onPressed: () => context.go('/login'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.22)),
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    'Войти в аккаунт',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            InkWell(
              onTap: () => _openExternalUrl(_releasesUrl),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.download_for_offline_outlined,
                        color: Colors.white.withValues(alpha: 0.65), size: 17),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        'Скачать приложение для Android и iPhone →',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final rightShowcase = FadeTransition(
      opacity: fadeMockup,
      child: SlideTransition(
        position: slideMockup,
        child: _buildInterfaceShowcaseMockup(),
      ),
    );

    if (isDesktop) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(flex: 6, child: leftContent),
          const SizedBox(width: 48),
          Expanded(flex: 5, child: rightShowcase),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        leftContent,
        const SizedBox(height: 34),
        rightShowcase,
      ],
    );
  }

  /// Неинтерактивный демонстрационный макет интерфейса для показа того, что есть внутри.
  Widget _buildInterfaceShowcaseMockup() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF101016),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 40,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Верхняя плашка витрины
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: Color(0xFF1ED760),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'ПРЕВЬЮ ИНТЕРФЕЙСА',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Только обзор',
                  style: TextStyle(color: Colors.white54, fontSize: 10.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Карточка демо-плеера (не кликабельна, просто витрина)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF171720),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        gradient: const LinearGradient(
                          colors: [Color(0xFF7C4DFF), Color(0xFF00E5FF)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: const Icon(Icons.music_note_rounded, color: Colors.white, size: 24),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Midnight Resonance',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          SizedBox(height: 3),
                          Text(
                            'Ваша лента • Потоковый кэш M4A',
                            style: TextStyle(color: Colors.white54, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    // Живая мини-волна эквалайзера
                    AnimatedBuilder(
                      animation: _waveCtrl,
                      builder: (_, __) {
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: List.generate(4, (i) {
                            final t = (_waveCtrl.value * 2 * math.pi) + (i * 1.1);
                            final h = 7.0 + (math.sin(t).abs() * 14.0);
                            return Container(
                              width: 3,
                              height: h,
                              margin: const EdgeInsets.symmetric(horizontal: 1.5),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1ED760),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            );
                          }),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: 0.62,
                    minHeight: 3,
                    backgroundColor: Colors.white.withValues(alpha: 0.1),
                    valueColor: const AlwaysStoppedAnimation(Color(0xFF1ED760)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Карточка мэтча + чата (витрина)
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: const Color(0xFF171720),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.favorite_rounded, color: Color(0xFFFF4D9D), size: 15),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '94% мэтч',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Indie • Anime OST • Phonk',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white54, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: const Color(0xFF171720),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.lock_rounded, color: Color(0xFF00E5FF), size: 15),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'E2E Чат',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Обмен треками без слежки',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white54, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader({
    required String eyebrow,
    required String title,
    required String subtitle,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          eyebrow,
          style: const TextStyle(
            color: Color(0xFF1ED760),
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 28,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.7,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 660),
          child: Text(
            subtitle,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.62),
              fontSize: 14.5,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }

  /// Выскакивающие слева окошечки при скролле страницы вниз.
  Widget _buildSlideCardsList(bool isDesktop) {
    final cards = [
      (
        icon: Icons.queue_music_rounded,
        accent: const Color(0xFF1ED760),
        tag: '01 • СТРИМИНГ И СВОЯ МУЗЫКА',
        title: 'Единый музыкальный плеер из 5 источников',
        desc:
            'YouTube Music, SoundCloud, VK, Spotify и аниме-подборки объединены в одном интерфейсе. Собирайте свои плейлисты, ставьте лайки и слушайте с локального серверного кэша без рекламы.',
        delayMs: 0,
      ),
      (
        icon: Icons.people_alt_rounded,
        accent: const Color(0xFFFF4D9D),
        tag: '02 • МУЗЫКАЛЬНЫЙ МЭТЧ',
        title: 'Знакомства по настоящему вкусу в музыке',
        desc:
            'Никаких сухих анкет ради галочки: система рассчитывает процент совпадения по вашим любимым жанрам, артистам и трекам, показывая людей с общим вайбом.',
        delayMs: 90,
      ),
      (
        icon: Icons.verified_user_rounded,
        accent: const Color(0xFF00E5FF),
        tag: '03 • ПРИВАТНОСТЬ И E2E-ЧАТ',
        title: 'Сквозное шифрование сообщений и медиа',
        desc:
            'Ключи X25519 + AES-GCM создаются на вашем устройстве. Отправляйте сообщения, треки, плейлисты и файлы напрямую собеседнику — сервер передаёт только зашифрованный поток.',
        delayMs: 140,
      ),
      (
        icon: Icons.send_rounded,
        accent: const Color(0xFF7C4DFF),
        tag: '04 • TELEGRAM-БОТ И ЭКСПОРТ',
        title: 'Треки и целые плейлисты одним ZIP в Telegram',
        desc:
            'Привяжите аккаунт к @Tich23123_bot: отправляйте любимые треки и плейлисты в Telegram поштучно или одним ZIP-архивом прямо со статусом скачивания каждого файла.',
        delayMs: 180,
      ),
    ];

    return Column(
      children: cards.map((c) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: _ScrollRevealLeftCard(
            scrollController: _scrollCtrl,
            delay: Duration(milliseconds: c.delayMs),
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.all(isDesktop ? 26 : 20),
              decoration: BoxDecoration(
                color: const Color(0xFF0E0E14),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: isDesktop
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: c.accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: c.accent.withValues(alpha: 0.35)),
                          ),
                          child: Icon(c.icon, color: c.accent, size: 28),
                        ),
                        const SizedBox(width: 22),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.tag,
                                style: TextStyle(
                                  color: c.accent,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.1,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                c.title,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                c.desc,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.65),
                                  fontSize: 14,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: c.accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: c.accent.withValues(alpha: 0.35)),
                              ),
                              child: Icon(c.icon, color: c.accent, size: 22),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                c.tag,
                                style: TextStyle(
                                  color: c.accent,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.0,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          c.title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          c.desc,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 13.5,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildMusicShowcaseGrid(bool isDesktop) {
    const collections = [
      ('Чарты и новинки', '350+ треков из YouTube, Spotify и VK', Icons.trending_up_rounded, Color(0xFF1ED760)),
      ('Anime & OST', 'Опенинги и культовые саундтреки', Icons.movie_filter_rounded, Color(0xFFFF4D9D)),
      ('Мои плейлисты', 'Личные коллекции и избранное с синхронизацией', Icons.playlist_play_rounded, Color(0xFF7C4DFF)),
      ('SoundCloud Underground', 'Редкие ремиксы, фонк и лоу-фай', Icons.waves_rounded, Color(0xFFFF9800)),
    ];

    return _ScrollRevealLeftCard(
      scrollController: _scrollCtrl,
      delay: const Duration(milliseconds: 80),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: isDesktop ? 4 : 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          mainAxisExtent: isDesktop ? 162 : 182,
        ),
        itemCount: collections.length,
        itemBuilder: (_, idx) {
          final item = collections[idx];
          return Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF101016),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: item.$4.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(item.$3, color: item.$4, size: 22),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.$2,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.56),
                        fontSize: 11.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildPlatformsGrid(bool isDesktop) {
    final platforms = [
      (
        title: 'Android (.apk)',
        subtitle: 'Нативное приложение с фоновым плеером и уведомлениями.',
        icon: Icons.android_rounded,
        btnLabel: 'Скачать APK',
        onTap: () => _openExternalUrl(_releasesUrl),
      ),
      (
        title: 'iPhone / iOS (.ipa)',
        subtitle: 'IPA для AltStore / SideStore или веб-приложение в Safari.',
        icon: Icons.phone_iphone_rounded,
        btnLabel: 'Скачать IPA',
        onTap: () => _openExternalUrl(_releasesUrl),
      ),
      (
        title: 'Telegram-бот',
        subtitle: 'Поиск треков и выгрузка ваших плейлистов в MP3/M4A или ZIP.',
        icon: Icons.telegram_rounded,
        btnLabel: 'Открыть @Tich23123_bot',
        onTap: () => _openExternalUrl(_tgBotUrl),
      ),
    ];

    return _ScrollRevealLeftCard(
      scrollController: _scrollCtrl,
      delay: const Duration(milliseconds: 90),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: isDesktop ? 3 : 1,
          mainAxisSpacing: 14,
          crossAxisSpacing: 14,
          mainAxisExtent: 192,
        ),
        itemCount: platforms.length,
        itemBuilder: (_, idx) {
          final p = platforms[idx];
          return Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF0E0E14),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(p.icon, color: Colors.white, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            p.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      p.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
                OutlinedButton(
                  onPressed: p.onTap,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                  child: Text(p.btnLabel, style: const TextStyle(fontSize: 12.5)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildBottomCta(BuildContext context, bool isDesktop) {
    return _ScrollRevealLeftCard(
      scrollController: _scrollCtrl,
      delay: const Duration(milliseconds: 60),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: isDesktop ? 40 : 22,
          vertical: isDesktop ? 36 : 26,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(
            colors: [
              const Color(0xFF1ED760).withValues(alpha: 0.14),
              const Color(0xFF7C4DFF).withValues(alpha: 0.14),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 20,
          runSpacing: 18,
          children: [
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Готовы открыть свою музыку?',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 23,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Создайте профиль за 30 секунд — бесплатно и без назойливой рекламы.',
                  style: TextStyle(color: Colors.white70, fontSize: 13.5),
                ),
              ],
            ),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                ElevatedButton(
                  onPressed: () => context.go('/login?mode=register'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text(
                    'Создать аккаунт',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                OutlinedButton(
                  onPressed: () => context.go('/login'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.28)),
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Войти'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFooterAndPolicy(BuildContext context, bool isDesktop) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.only(top: 28, bottom: 20),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 12,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Политика и правовая информация MusicMatch',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Данные профиля защищены, переписка шифруется на клиенте (E2E), медиапотоки агрегируются из открытых источников.',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _showLegalDialog(
                      context,
                      title: 'Политика конфиденциальности',
                      sections: _privacySections,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.privacy_tip_outlined, size: 16),
                    label: const Text('Политика конфиденциальности', style: TextStyle(fontSize: 12.5)),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _showLegalDialog(
                      context,
                      title: 'Условия использования и DMCA',
                      sections: _termsSections,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.description_outlined, size: 16),
                    label: const Text('Условия использования', style: TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  '© 2026 MusicMatch. Все права соблюдены.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.38), fontSize: 12),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'v1.0.0',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.35), fontSize: 12),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showLegalDialog(
    BuildContext context, {
    required String title,
    required List<(String, String)> sections,
  }) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF101017),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620, maxHeight: 580),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded, color: Colors.white60),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Divider(color: Colors.white12),
                const SizedBox(height: 8),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: sections.map((s) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.$1,
                                style: const TextStyle(
                                  color: Color(0xFF1ED760),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                s.$2,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 13,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(ctx),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      shape: const StadiumBorder(),
                    ),
                    child: const Text('Понятно', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const List<(String, String)> _privacySections = [
    (
      '1. Какие данные мы собираем',
      'Для работы аккаунта сохраняются указанный при регистрации email, логин (username), отображаемое имя, музыкальные предпочтения и созданные вами плейлисты. Мы не запрашиваем паспортные данные, геолокацию и контакты телефона.',
    ),
    (
      '2. Сквозное шифрование чатов (E2E)',
      'Личные сообщения шифруются на стороне клиента по схеме X25519 + AES-GCM. На сервере передаётся только зашифрованный payload и публичный ключ профиля для обмена.',
    ),
    (
      '3. Локальное хранилище и сессии',
      'Приложение сохраняет токен авторизации (JWT), историю поиска и локальные ключи в хранилище браузера/устройства. При выходе из аккаунта или принудительном завершении сессии локальные данные сессии очищаются.',
    ),
    (
      '4. Интеграция с Telegram',
      'При привязке Telegram-бота сохраняется идентификатор чата Telegram исключительно для доставки выбранных вами треков, плейлистов и системных уведомлений. Вы можете отвязать бота в любой момент в настройках профиля.',
    ),
    (
      '5. Передача данных третьим лицам',
      'Мы не продаём персональные данные рекламодателям и не передаём их сторонним трекерам. Удаление аккаунта полностью стирает профиль, лайки, плейлисты и связанные данные.',
    ),
  ];

  static const List<(String, String)> _termsSections = [
    (
      '1. Назначение сервиса',
      'MusicMatch является персональной медиа- и социальной платформой для поиска общедоступных музыкальных материалов, формирования плейлистов и общения пользователей с похожими вкусами.',
    ),
    (
      '2. Сторонние аудиопотоки и авторские права (DMCA)',
      'Все треки в поиске и лентах индексируются из открытых сторонних платформ (YouTube Music, SoundCloud, VK, Spotify). Сервер может использовать кратковременное техническое кэширование потоков для снижения нагрузки и ускорения воспроизведения. Правообладатели могут направить запрос на удаление конкретной ссылки из кэша.',
    ),
    (
      '3. Правила поведения и модерация',
      'Запрещены спам, рассылка вредоносных файлов, обход ограничений сервиса, попытки взлома и оскорбительное поведение в чатах или профилях. Администрация оставляет за собой право временно ограничить доступ, заблокировать или удалить аккаунт при нарушении правил.',
    ),
    (
      '4. Ограничение ответственности',
      'Сервис предоставляется по принципу «как есть» (AS IS). Доступность отдельных внешних аудиоисточников зависит от политик и технических ограничений третьих сторон.',
    ),
  ];
}

class _NavTextButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _NavTextButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: Colors.white60,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      child: Text(label, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500)),
    );
  }
}

class _AmbientOrb extends StatelessWidget {
  final double size;
  final Color color;

  const _AmbientOrb({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, Colors.transparent],
          ),
        ),
      ),
    );
  }
}

/// Карточка, которая плавно выезжает слева при попадании в область видимости при скролле.
class _ScrollRevealLeftCard extends StatefulWidget {
  final ScrollController scrollController;
  final Widget child;
  final Duration delay;

  const _ScrollRevealLeftCard({
    required this.scrollController,
    required this.child,
    this.delay = Duration.zero,
  });

  @override
  State<_ScrollRevealLeftCard> createState() => _ScrollRevealLeftCardState();
}

class _ScrollRevealLeftCardState extends State<_ScrollRevealLeftCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;
  bool _revealed = false;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    );
    final curved = CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic);
    _opacity = Tween<double>(begin: 0.0, end: 1.0).animate(curved);
    _slide = Tween<Offset>(
      begin: const Offset(-0.18, 0.0),
      end: Offset.zero,
    ).animate(curved);

    widget.scrollController.addListener(_checkVisibility);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkVisibility());
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    widget.scrollController.removeListener(_checkVisibility);
    _anim.dispose();
    super.dispose();
  }

  void _checkVisibility() {
    if (_revealed || !mounted) return;
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return;
    final topLeft = renderObject.localToGlobal(Offset.zero);
    final viewportHeight = MediaQuery.sizeOf(context).height;

    if (topLeft.dy <= viewportHeight * 0.94) {
      _revealed = true;
      widget.scrollController.removeListener(_checkVisibility);
      if (widget.delay == Duration.zero) {
        _anim.forward();
      } else {
        _delayTimer = Timer(widget.delay, () {
          if (mounted) _anim.forward();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(
        position: _slide,
        child: widget.child,
      ),
    );
  }
}
