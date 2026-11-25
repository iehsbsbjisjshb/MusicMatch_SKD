import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/services/auth_service.dart';

/// Нативная анимированная заставка для мобильного APK:
/// 1) Появление иконки MusicMatch с расходящимися звуковыми кольцами и названием
/// 2) Сборка в светящуюся точку в центре
/// 3) Плавное переливание точки в экран регистрации / главную.
class MobileSplashScreen extends ConsumerStatefulWidget {
  const MobileSplashScreen({super.key});

  @override
  ConsumerState<MobileSplashScreen> createState() => _MobileSplashScreenState();
}

class _MobileSplashScreenState extends ConsumerState<MobileSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _goNext();
        }
      });
    _ctrl.forward();
  }

  void _goNext() {
    if (_navigated || !mounted) return;
    _navigated = true;
    final isLoggedIn = ref.read(authUserProvider) != null;
    if (isLoggedIn) {
      context.go('/home');
    } else {
      context.go('/login?mode=register');
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final maxRadius =
        math.sqrt(screenSize.width * screenSize.width + screenSize.height * screenSize.height);

    return Scaffold(
      backgroundColor: const Color(0xFF09090D),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _goNext,
        child: SafeArea(
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (context, _) {
              final t = _ctrl.value;

              // Фаза 1 (0.00 -> 0.34): появление иконки с упругим пружинным откликом
              final iconIn = Curves.easeOutBack
                  .transform((t / 0.34).clamp(0.0, 1.0));

              // Фаза 1b (0.16 -> 0.46): плавное появление текста MusicMatch
              final textIn = Curves.easeOutCubic
                  .transform(((t - 0.16) / 0.30).clamp(0.0, 1.0));

              // Кольца-волны (0.10 -> 0.62)
              final ringProgress = ((t - 0.10) / 0.52).clamp(0.0, 1.0);

              // Фаза 2 (0.56 -> 0.74): сжатие логотипа и текста в светящуюся точку
              final collapse = Curves.easeInOutCubic
                  .transform(((t - 0.56) / 0.18).clamp(0.0, 1.0));

              // Фаза 3 (0.72 -> 1.00): точка переливается и раскрывается в экран регистрации
              final dotExpand = Curves.easeInOutQuart
                  .transform(((t - 0.72) / 0.28).clamp(0.0, 1.0));

              final brandOpacity = (1.0 - collapse * 1.15).clamp(0.0, 1.0);
              final brandScale = (iconIn * (1.0 - collapse * 0.65)).clamp(0.0, 1.5);

              // Размер центральной точки: проявляется в момент collapse и раскрывается на весь экран
              final dotAppear = Curves.easeOutCubic
                  .transform(((t - 0.54) / 0.16).clamp(0.0, 1.0));
              final dotDiameter = dotAppear * 18.0 + dotExpand * (maxRadius * 1.15);

              // В конце раскрытия цвет точки плавно переливается в фон экрана регистрации (#09090D)
              final fadeToTargetBg = Curves.easeInCubic
                  .transform(((dotExpand - 0.55) / 0.45).clamp(0.0, 1.0));

              return Stack(
                fit: StackFit.expand,
                alignment: Alignment.center,
                children: [
                  // Тонкое фоновое свечение
                  CustomPaint(
                    painter: _SplashBackdropPainter(
                      glowProgress: (1.0 - collapse * 0.5).clamp(0.0, 1.0),
                    ),
                    size: Size.infinite,
                  ),

                  // Расходящиеся звуковые кольца вокруг иконки
                  if (ringProgress > 0 && ringProgress < 1 && brandOpacity > 0.02)
                    ...List.generate(2, (idx) {
                      final local =
                          ((ringProgress - idx * 0.22) / 0.78).clamp(0.0, 1.0);
                      if (local <= 0 || local >= 1) {
                        return const SizedBox.shrink();
                      }
                      final scale = 1.0 + local * 1.55;
                      final alpha = (1.0 - local) * 0.35 * brandOpacity;
                      return Transform.scale(
                        scale: scale,
                        child: Container(
                          width: 96,
                          height: 96,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: (idx == 0
                                      ? const Color(0xFF00E5FF)
                                      : const Color(0xFF7C4DFF))
                                  .withValues(alpha: alpha),
                              width: 1.5,
                            ),
                          ),
                        ),
                      );
                    }),

                  // Центральная композиция: Иконка + MusicMatch
                  if (brandOpacity > 0.01)
                    Opacity(
                      opacity: brandOpacity,
                      child: Transform.scale(
                        scale: brandScale,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 88,
                              height: 88,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(26),
                                gradient: const LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    Color(0xFF7C4DFF),
                                    Color(0xFF00D4FF),
                                    Color(0xFF1ED760),
                                  ],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF00D4FF)
                                        .withValues(alpha: 0.35),
                                    blurRadius: 28,
                                    offset: const Offset(0, 8),
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.graphic_eq_rounded,
                                color: Colors.white,
                                size: 46,
                              ),
                            ),
                            const SizedBox(height: 20),
                            Opacity(
                              opacity: textIn,
                              child: Transform.translate(
                                offset: Offset(0, (1.0 - textIn) * 14),
                                child: Column(
                                  children: [
                                    const Text(
                                      'MusicMatch',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 30,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: -0.8,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'ТВОЯ МУЗЫКА И ВОЛНА',
                                      style: TextStyle(
                                        color: const Color(0xFF00E5FF)
                                            .withValues(alpha: 0.85),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 2.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                  // Переливающаяся точка → плавное раскрытие в регистрацию
                  if (dotAppear > 0)
                    IgnorePointer(
                      child: OverflowBox(
                        maxWidth: double.infinity,
                        maxHeight: double.infinity,
                        child: Container(
                          width: dotDiameter,
                          height: dotDiameter,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [
                                Color.lerp(
                                  const Color(0xFF00E5FF),
                                  const Color(0xFF09090D),
                                  fadeToTargetBg,
                                )!,
                                Color.lerp(
                                  const Color(0xFF7C4DFF),
                                  const Color(0xFF09090D),
                                  fadeToTargetBg,
                                )!,
                                Color.lerp(
                                  const Color(0xFF141626),
                                  const Color(0xFF09090D),
                                  fadeToTargetBg,
                                )!,
                              ],
                              stops: const [0.0, 0.52, 1.0],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SplashBackdropPainter extends CustomPainter {
  final double glowProgress;

  const _SplashBackdropPainter({required this.glowProgress});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.46);
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFF7C4DFF).withValues(alpha: 0.16 * glowProgress),
          const Color(0xFF00E5FF).withValues(alpha: 0.06 * glowProgress),
          Colors.transparent,
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(
        Rect.fromCircle(center: center, radius: size.shortestSide * 0.65),
      );
    canvas.drawCircle(center, size.shortestSide * 0.65, paint);
  }

  @override
  bool shouldRepaint(covariant _SplashBackdropPainter oldDelegate) =>
      oldDelegate.glowProgress != glowProgress;
}
