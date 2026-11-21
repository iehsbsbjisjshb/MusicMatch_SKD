import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../features/player/presentation/home_screen.dart';
import '../../features/player/presentation/player_screen.dart';
import '../../features/playlists/presentation/playlists_screen.dart';
import '../../features/discover/presentation/discover_screen.dart';
import '../../features/chat/presentation/chats_list_screen.dart';
import '../../features/chat/presentation/chat_screen.dart';
import '../../features/profile/presentation/profile_screen.dart';
import '../../features/admin/presentation/admin_screen.dart';
import '../../features/auth/screens/login_screen.dart';
import '../../features/auth/screens/music_preferences_screen.dart';
import '../services/auth_service.dart';
import '../services/music_preferences_service.dart';
import '../presentation/main_scaffold.dart';
import '../utils/web_actions.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  // ValueNotifier — простой способ уведомить GoRouter об изменении авторизации
  final authListenable = ValueNotifier<int>(0);
  ref.listen(authUserProvider, (_, __) => authListenable.value++);
  ref.listen(needsTasteOnboardingProvider, (_, __) => authListenable.value++);
  ref.onDispose(authListenable.dispose);

  late final GoRouter router;
  router = GoRouter(
    initialLocation: '/home',
    redirect: (context, state) {
      final isLoggedIn = ref.read(authUserProvider) != null;
      final isLoginPage = state.matchedLocation == '/login';
      final isOnboardingPage = state.matchedLocation == '/taste-onboarding';
      final needsOnboarding = ref.read(needsTasteOnboardingProvider);
      if (!isLoggedIn && !isLoginPage) return '/login';
      if (isLoggedIn && needsOnboarding && !isOnboardingPage) {
        return '/taste-onboarding';
      }
      if (isLoggedIn && isLoginPage) return '/home';
      return null;
    },
    refreshListenable: authListenable,
    routes: [
      GoRoute(
        path: '/',
        redirect: (_, __) => '/home',
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/taste-onboarding',
        builder: (context, state) => const MusicPreferencesScreen(isOnboarding: true),
      ),
      ShellRoute(
        builder: (context, state, child) => MainScaffold(child: child),
        routes: [
          GoRoute(
            path: '/home',
            pageBuilder: (context, state) => const NoTransitionPage(child: HomeScreen()),
          ),
          GoRoute(
            path: '/playlists',
            pageBuilder: (context, state) => const NoTransitionPage(child: PlaylistsScreen()),
          ),
          GoRoute(
            path: '/search',
            redirect: (_, __) => '/home',
          ),
          GoRoute(
            path: '/discover',
            pageBuilder: (context, state) => const NoTransitionPage(child: DiscoverScreen()),
          ),
          GoRoute(
            path: '/chats',
            pageBuilder: (context, state) => const NoTransitionPage(child: ChatsListScreen()),
          ),
          GoRoute(
            path: '/profile',
            pageBuilder: (context, state) => const NoTransitionPage(child: ProfileScreen()),
          ),
          GoRoute(
            path: '/chat/:userId',
            builder: (context, state) {
              final userId = state.pathParameters['userId']!;
              final userName = state.uri.queryParameters['name'] ?? 'Unknown';
              return ChatScreen(userId: userId, userName: userName);
            },
          ),
        ],
      ),
      GoRoute(
        path: '/admin',
        builder: (context, state) => const AdminScreen(),
      ),
      GoRoute(
        path: '/player',
        pageBuilder: (context, state) => CustomTransitionPage(
          child: const PlayerScreen(),
          transitionsBuilder: (context, animation, secondary, child) {
            return SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
                  .animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
              child: child,
            );
          },
        ),
      ),
    ],
  );

  registerOwnerConsoleCommand((key) {
    final trimmed = key?.trim() ?? '';
    if (trimmed.isNotEmpty && Hive.isBoxOpen('user_prefs')) {
      Hive.box('user_prefs').put('admin_access_key', trimmed);
    }
    router.push('/admin');
  });

  return router;
});
