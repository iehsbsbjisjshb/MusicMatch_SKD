import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musicmatch/core/services/auth_service.dart';
import 'package:musicmatch/core/services/music_preferences_service.dart';
import 'package:musicmatch/features/auth/screens/music_preferences_screen.dart';

void main() {
  testWidgets(
      'MusicPreferencesScreen overlay animates in, selects tastes, and skips cleanly on desktop',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    var completed = false;
    final container = ProviderContainer(
      overrides: [authUserProvider.overrideWith((ref) => null)],
    );
    container.read(needsTasteOnboardingProvider.notifier).state = true;
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                MusicPreferencesScreen(
                  isOnboarding: true,
                  asOverlayCard: true,
                  onCompleted: () => completed = true,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // Let staggered entry animation play
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.text('Какая музыка вам по душе?'), findsOneWidget);
    expect(find.text('Выбрано: 0'), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    // Select a genre and an artist
    await tester.tap(find.text(preferredGenreOptions.first));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.tap(find.text(preferredArtistSuggestions.first));
    await tester.pump(const Duration(milliseconds: 220));

    expect(find.text('Выбрано: 1'), findsNWidgets(2));

    // Tap skip to verify smooth reverse animation + completion callback
    await tester.tap(find.text('Пропустить пока — настрою позже'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(completed, isTrue);
    expect(container.read(needsTasteOnboardingProvider), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'MusicPreferencesScreen overlay renders cleanly on mobile 375x812 without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [authUserProvider.overrideWith((ref) => null)],
        child: const MaterialApp(
          home: Scaffold(
            body: MusicPreferencesScreen(
              isOnboarding: true,
              asOverlayCard: true,
            ),
          ),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.text('Какая музыка вам по душе?'), findsOneWidget);
    expect(find.text('Сохранить и слушать'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'MusicPreferencesScreen deduplicates custom artist case-insensitively and removes custom chip',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [authUserProvider.overrideWith((ref) => null)],
        child: const MaterialApp(
          home: MusicPreferencesScreen(isOnboarding: false),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    // Typing "miyagi" should select existing "Miyagi" suggestion without creating a duplicate chip
    await tester.enterText(find.byType(TextField), 'miyagi');
    await tester.tap(find.text('Добавить'));
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.text('Miyagi'), findsOneWidget);
    expect(find.text('Выбрано: 1'), findsOneWidget);

    // Typing a brand-new custom artist adds it and tapping it removes it cleanly
    await tester.enterText(find.byType(TextField), 'Kavinsky');
    await tester.tap(find.text('Добавить'));
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.text('Kavinsky'), findsOneWidget);
    expect(find.text('Выбрано: 2'), findsOneWidget);

    await tester.tap(find.text('Kavinsky'));
    await tester.pump(const Duration(milliseconds: 220));
    expect(find.text('Kavinsky'), findsNothing);
    expect(find.text('Выбрано: 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
