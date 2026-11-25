import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:musicmatch/core/services/auth_service.dart';
import 'package:musicmatch/features/auth/screens/mobile_splash_screen.dart';

void main() {
  testWidgets(
      'MobileSplashScreen animates icon, collapses into dot, and transitions to register',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    String? navigatedTo;
    final router = GoRouter(
      initialLocation: '/splash',
      routes: [
        GoRoute(
          path: '/splash',
          builder: (_, __) => const MobileSplashScreen(),
        ),
        GoRoute(
          path: '/login',
          builder: (_, state) {
            navigatedTo = state.uri.toString();
            return const Scaffold(body: Center(child: Text('REGISTER_TARGET')));
          },
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [authUserProvider.overrideWith((ref) => null)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );

    // Mid-animation: MusicMatch brand is visible cleanly on 375x812
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.text('MusicMatch'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Complete 2.4s animation -> morphing dot transitions to /login?mode=register
    await tester.pump(const Duration(milliseconds: 1700));
    await tester.pumpAndSettle();

    expect(navigatedTo, '/login?mode=register&fromSplash=1');
    expect(find.text('REGISTER_TARGET'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
