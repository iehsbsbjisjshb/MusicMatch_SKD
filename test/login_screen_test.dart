import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musicmatch/core/services/auth_service.dart';
import 'package:musicmatch/features/auth/screens/login_screen.dart';

class _FakeAuthService extends AuthService {
  _FakeAuthService() : super(baseUrl: 'http://localhost');

  @override
  Future<void> forgotPassword({required String email}) async {}
}

Widget _buildTestApp({int initialTab = 0}) {
  return ProviderScope(
    overrides: [
      authServiceProvider.overrideWithValue(_FakeAuthService()),
    ],
    child: MaterialApp(
      home: LoginScreen(initialTab: initialTab),
    ),
  );
}

void main() {
  testWidgets('LoginScreen renders on desktop and switches to Register tab',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(_buildTestApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.text('MusicMatch'), findsOneWidget);
    expect(find.text('Войти'), findsWidgets);
    expect(find.text('Забыли пароль?'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Регистрация'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Создать аккаунт'), findsOneWidget);
    expect(find.text('Ввести код подтверждения почты'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('LoginScreen renders on mobile 375x812 without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(_buildTestApp(initialTab: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.text('Создать аккаунт'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Ввести код подтверждения почты'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Подтверждение почты'), findsOneWidget);
    expect(find.text('Подтвердить'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Forgot password modal opens and advances to 6-digit code step',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(_buildTestApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    await tester.tap(find.text('Забыли пароль?'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Восстановление пароля'), findsOneWidget);
    expect(find.text('Отправить код'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Ваш Email'),
      'test@musicmatch.app',
    );
    await tester.tap(find.text('Отправить код'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.text('Сбросить пароль'), findsOneWidget);
    expect(find.text('Новый пароль (мин. 6 символов)'), findsOneWidget);

    // Pasting full 6-digit code into the first OTP box auto-fills all 6 cells
    final otpFields = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(otpFields.first, '482910');
    await tester.pump();
    for (final digit in ['4', '8', '2', '9', '1', '0']) {
      expect(find.text(digit), findsOneWidget);
    }

    expect(tester.takeException(), isNull);
  });
}
