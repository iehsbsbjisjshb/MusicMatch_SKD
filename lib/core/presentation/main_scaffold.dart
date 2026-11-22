import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/screens/music_preferences_screen.dart';
import '../../features/player/presentation/mini_player_bar.dart';
import '../../features/chat/presentation/chat_provider.dart';
import '../services/music_preferences_service.dart';
import 'home_launch_gate.dart';
import 'liquid_glass.dart';

class MainScaffold extends ConsumerWidget {
  final Widget child;

  const MainScaffold({super.key, required this.child});

  int _locationToIndex(String location) {
    if (location.startsWith('/home') || location.startsWith('/search')) return 0;
    if (location.startsWith('/playlists')) return 1;
    if (location.startsWith('/discover')) return 2;
    if (location.startsWith('/chats') || location.startsWith('/chat/')) return 3;
    if (location.startsWith('/profile')) return 4;
    return 0;
  }

  void _onNavigate(BuildContext context, int index) {
    switch (index) {
      case 0:
        context.go('/home');
      case 1:
        context.go('/playlists');
      case 2:
        context.go('/discover');
      case 3:
        context.go('/chats');
      case 4:
        context.go('/profile');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final launchState = ref.watch(homeLaunchGateProvider);
    final needsOnboarding = ref.watch(needsTasteOnboardingProvider);
    final location = GoRouterState.of(context).uri.toString();
    final currentIndex = _locationToIndex(location);

    if (launchState.gateActive && !launchState.dismissed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        final notifier = ref.read(homeLaunchGateProvider.notifier);
        if (location.startsWith('/home')) {
          notifier.startVerificationWindow();
        } else {
          notifier.skipGate();
        }
      });
    }

    final menuVisible =
        !launchState.gateActive || launchState.revealStarted || launchState.dismissed;

    // Запускаем WebSocket чата после показа меню, чтобы не конкурировать с анимацией старта
    int totalUnread = 0;
    if (menuVisible) {
      totalUnread = ref.watch(chatProvider.select((s) => s.totalUnread));
    }

    return Scaffold(
      backgroundColor: const Color(0xFF080712),
      body: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            ignoring: !menuVisible,
            child: TickerMode(
              enabled: menuVisible,
              child: RepaintBoundary(
                child: AnimatedOpacity(
                  opacity: menuVisible ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 420),
                  curve: Curves.easeOutCubic,
                  child: AnimatedScale(
                    scale: menuVisible ? 1.0 : 0.975,
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeOutCubic,
                    child: LiquidBackground(
                    child: Column(
                      children: [
                        Expanded(child: child),
                        const RepaintBoundary(child: MiniPlayerBar()),
                        SafeArea(
                          top: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 480),
                                child: LiquidGlassContainer(
                                  height: 56,
                                  borderRadius: 24,
                                  blur: 24,
                                  opacity: 0.82,
                                  tintColor: const Color(0xFF131124),
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                                  child: Row(
                                    children: [
                                      _NavItem(
                                        icon: Icons.home_outlined,
                                        selectedIcon: Icons.home,
                                        label: 'Главная',
                                        isSelected: currentIndex == 0,
                                        onTap: () => _onNavigate(context, 0),
                                      ),
                                      _NavItem(
                                        icon: Icons.library_music_outlined,
                                        selectedIcon: Icons.library_music,
                                        label: 'Плейлисты',
                                        isSelected: currentIndex == 1,
                                        onTap: () => _onNavigate(context, 1),
                                      ),
                                      _NavItem(
                                        icon: Icons.favorite_outline,
                                        selectedIcon: Icons.favorite,
                                        label: 'Знакомства',
                                        isSelected: currentIndex == 2,
                                        onTap: () => _onNavigate(context, 2),
                                      ),
                                      _NavItem(
                                        icon: Icons.chat_bubble_outline,
                                        selectedIcon: Icons.chat_bubble,
                                        label: 'Чаты',
                                        isSelected: currentIndex == 3,
                                        badgeCount: totalUnread,
                                        onTap: () => _onNavigate(context, 3),
                                      ),
                                      _NavItem(
                                        icon: Icons.person_outline,
                                        selectedIcon: Icons.person,
                                        label: 'Профиль',
                                        isSelected: currentIndex == 4,
                                        onTap: () => _onNavigate(context, 4),
                                      ),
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
                ),
              ),
            ),
            ),
          ),
          if (launchState.gateActive && !launchState.dismissed)
            HomeLaunchOverlay(
              revealStarted: launchState.revealStarted,
              onExitComplete: () {
                ref.read(homeLaunchGateProvider.notifier).markDismissed();
              },
            ),
          if (launchState.dismissed &&
              needsOnboarding &&
              location.startsWith('/home'))
            const MusicPreferencesScreen(
              key: ValueKey('post-home-taste-onboarding'),
              isOnboarding: true,
              asOverlayCard: true,
            ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool isSelected;
  final int badgeCount;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.isSelected,
    this.badgeCount = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        splashColor: const Color(0xFF7C4DFF).withOpacity(0.2),
        highlightColor: const Color(0xFF7C4DFF).withOpacity(0.1),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                decoration: BoxDecoration(
                  gradient: isSelected
                      ? LinearGradient(
                          colors: [
                            const Color(0xFF7C4DFF).withOpacity(0.40),
                            const Color(0xFF00E5FF).withOpacity(0.20),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        )
                      : null,
                  borderRadius: BorderRadius.circular(12),
                  border: isSelected
                      ? Border.all(color: Colors.white.withOpacity(0.25), width: 1.0)
                      : null,
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                            color: const Color(0xFF7C4DFF).withOpacity(0.35),
                            blurRadius: 12,
                            spreadRadius: 1,
                          ),
                        ]
                      : null,
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      isSelected ? selectedIcon : icon,
                      size: 18,
                      color: isSelected ? Colors.white : Colors.white60,
                    ),
                    if (badgeCount > 0)
                      Positioned(
                        right: -9,
                        top: -5,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4.5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFF4D9D),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: const Color(0xFF131124),
                              width: 1.2,
                            ),
                          ),
                          child: Text(
                            badgeCount > 9 ? '9+' : '$badgeCount',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                  color: isSelected ? Colors.white : Colors.white54,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
