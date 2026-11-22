import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:musicmatch/core/services/auth_service.dart';
import 'package:musicmatch/core/services/discord_service.dart';
import 'package:musicmatch/core/services/telegram_service.dart';
import 'package:musicmatch/features/profile/presentation/profile_screen.dart';

late Directory _tempHiveDir;

Widget _buildProfileTestApp() {
  return ProviderScope(
    overrides: [
      authUserProvider.overrideWith(
        (ref) => const AuthUser(
          userId: 'u_test_1',
          username: 'meloman',
          email: 'meloman@example.com',
          token: 'tok',
          displayName: 'Alex Vibe',
          bio: 'Слушаю синтвейв и инди',
        ),
      ),
      telegramStatusProvider.overrideWith(
        (ref) async => const TelegramStatus(
          enabled: true,
          linked: false,
          botUsername: 'mm_bot',
          tgUsername: '',
        ),
      ),
      discordStatusProvider.overrideWith(
        (ref) async => const DiscordStatus(
          configured: true,
          linked: false,
          botUsername: 'MusicMatch Bot',
        ),
      ),
    ],
    child: const MaterialApp(
      home: ProfileScreen(),
    ),
  );
}

void main() {
  setUpAll(() async {
    _tempHiveDir = Directory.systemTemp.createTempSync('hive_profile_test_');
    Hive.init(_tempHiveDir.path);
    await Hive.openBox('user_prefs');
  });

  tearDownAll(() async {
    await Hive.close();
    if (_tempHiveDir.existsSync()) {
      _tempHiveDir.deleteSync(recursive: true);
    }
  });

  testWidgets(
      'Bento ProfileScreen renders on desktop without AI E2E labels and opens Settings',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(_buildProfileTestApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Alex Vibe'), findsOneWidget);
    expect(find.text('Любимые'), findsOneWidget);
    expect(find.text('Плейлисты'), findsOneWidget);
    expect(find.text('Вкусы'), findsOneWidget);
    expect(find.text('Мои музыкальные вкусы'), findsOneWidget);

    // Ensure noisy AI-style security banners are gone from main Profile
    expect(find.textContaining('X25519'), findsNothing);
    expect(find.textContaining('Для опытных'), findsNothing);
    expect(tester.takeException(), isNull);

    // Open Settings via gear icon
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Настройки'), findsOneWidget);
    expect(find.text('МУЗЫКА И ПЛЕЕР'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Выйти из аккаунта'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Выйти из аккаунта'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Bento ProfileScreen renders cleanly on mobile 375x812 without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(_buildProfileTestApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Alex Vibe'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('ПОДКЛЮЧЕНИЯ'), 200);
    expect(find.text('ПОДКЛЮЧЕНИЯ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
