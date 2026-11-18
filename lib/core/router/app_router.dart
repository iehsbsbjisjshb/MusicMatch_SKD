import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/player/screens/home_screen.dart';
import '../../features/player/screens/playlists_screen.dart';
import '../../features/player/screens/playlist_detail_screen.dart';
import '../../features/player/screens/player_screen.dart';
import '../../features/discover/screens/discover_screen.dart';
import '../../features/chat/screens/chats_list_screen.dart';
import '../../features/chat/screens/chat_screen.dart';
import '../../features/profile/screens/profile_screen.dart';
import '../../features/auth/screens/login_screen.dart';
import '../services/auth_service.dart';
import '../widgets/main_scaffold.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  // ValueNotifier — простой способ уведомить GoRouter об изменении авторизации
  final authListenable = ValueNotifier<int>(0);
  ref.listen(authUserProvider, (_, __) => authListenable.value++);
  ref.onDispose(authListenable.dispose);

  return GoRouter(
    initialLocation: '/home',
    redirect: (context, state) {
      final isLoggedIn = ref.read(authUserProvider) != null;
      final isLoginPage = state.matchedLocation == '/login';
      if (!isLoggedIn && !isLoginPage) return '/login';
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
            path: '/playlists/:id',
            pageBuilder: (context, state) {
              final playlistId = state.pathParameters['id']!;
              final title = state.uri.queryParameters['title'] ?? 'Плейлист';
              final isSystem = state.uri.queryParameters['system'] == 'true';
              return NoTransitionPage(
                child: PlaylistDetailScreen(
                  playlistId: playlistId,
                  title: title,
                  isSystem: isSystem,
                ),
              );
            },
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
              final userHandle = state.uri.queryParameters['username'];
              final avatarUrl = state.uri.queryParameters['avatar'];
              final bio = state.uri.queryParameters['bio'];
              return ChatScreen(
                userId: userId,
                userName: userName,
                userHandle: userHandle,
                avatarUrl: avatarUrl,
                bio: bio,
              );
            },
          ),
        ],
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
});
