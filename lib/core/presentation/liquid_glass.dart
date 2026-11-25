import 'dart:ui';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

/// Универсальный контейнер в стиле «Жидкого стекла» (Glassmorphism & Liquid Glow)
class LiquidGlassContainer extends StatelessWidget {
  final Widget child;
  final double? width;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;
  final double blur;
  final Color? tintColor;
  final double opacity;
  final Border? border;
  final List<BoxShadow>? shadows;
  final VoidCallback? onTap;
  /// По умолчанию отключено для плавных 60-120 FPS при скролле на Android и Web:
  /// многослойные BackdropFilter в списках вызывают микрофризы GPU.
  final bool enableRealBlur;

  const LiquidGlassContainer({
    super.key,
    required this.child,
    this.width,
    this.height,
    this.padding,
    this.margin,
    this.borderRadius = 20,
    this.blur = 16,
    this.tintColor,
    this.opacity = 0.65,
    this.border,
    this.shadows,
    this.onTap,
    this.enableRealBlur = false,
  });

  @override
  Widget build(BuildContext context) {
    final defaultTint = tintColor ?? const Color(0xFF161528);
    final effectiveBorder = border ??
        Border.all(
          color: Colors.white.withOpacity(0.14),
          width: 1.0,
        );

    final effectiveShadows = shadows ??
        [
          BoxShadow(
            color: Colors.black.withOpacity(0.35),
            blurRadius: 24,
            spreadRadius: 2,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: const Color(0xFF7C4DFF).withOpacity(0.08),
            blurRadius: 20,
            spreadRadius: 0,
          ),
        ];

    final useBlur = enableRealBlur && !kIsWeb && blur > 0;
    final innerBox = Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: !useBlur
              ? [
                  Colors.white.withValues(alpha: 0.10),
                  defaultTint.withValues(alpha: (opacity + 0.14).clamp(0.0, 0.96)),
                  defaultTint.withValues(alpha: (opacity + 0.08).clamp(0.0, 0.94)),
                  Colors.white.withValues(alpha: 0.04),
                ]
              : [
                  Colors.white.withValues(alpha: 0.12),
                  defaultTint.withValues(alpha: opacity),
                  defaultTint.withValues(alpha: opacity * 0.9),
                  Colors.white.withValues(alpha: 0.03),
                ],
          stops: const [0.0, 0.25, 0.85, 1.0],
        ),
        borderRadius: BorderRadius.circular(borderRadius),
        border: effectiveBorder,
      ),
      child: child,
    );

    final safeSigma = blur.clamp(0.0, 12.0);
    Widget content = RepaintBoundary(
      child: Container(
        width: width,
        height: height,
        margin: margin,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          boxShadow: effectiveShadows,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: !useBlur
              ? innerBox
              : BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: safeSigma, sigmaY: safeSigma),
                  child: innerBox,
                ),
        ),
      ),
    );

    if (onTap != null) {
      return GestureDetector(
        onTap: onTap,
        child: content,
      );
    }
    return content;
  }
}

/// Органический фон с «жидкими» светящимися сферами (Fluid Ambient Orbs)
class LiquidBackground extends StatelessWidget {
  final Widget child;

  const LiquidBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // 1. Глубокий темный космический градиент и сферы изолированы в RepaintBoundary,
        // чтобы GPU растеризовал фон один раз и не перерисовывал при скролле.
        Positioned.fill(
          child: RepaintBoundary(
            child: Stack(
              children: [
                Positioned.fill(
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFF090714),
                          Color(0xFF0C0A19),
                          Color(0xFF080710),
                        ],
                      ),
                    ),
                  ),
                ),

                // 2. Верхняя фиолетовая «жидкая» сфера свечения
                Positioned(
                  top: -100,
                  right: -80,
                  child: IgnorePointer(
                    child: Container(
                      width: 380,
                      height: 380,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            const Color(0xFF7C4DFF).withOpacity(0.22),
                            const Color(0xFF651FFF).withOpacity(0.10),
                            Colors.transparent,
                          ],
                          stops: const [0.0, 0.45, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),

                // 3. Левая нижняя бирюзово-циановая сфера свечения
                Positioned(
                  bottom: 40,
                  left: -120,
                  child: IgnorePointer(
                    child: Container(
                      width: 420,
              height: 420,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFF00E5FF).withOpacity(0.14),
                    const Color(0xFF00B0FF).withOpacity(0.06),
                    Colors.transparent,
                  ],
                  stops: const [0.0, 0.5, 1.0],
                ),
              ),
            ),
          ),
        ),

        // 4. Центральная акцентная сфера цвета мадженты
        Positioned(
          top: 260,
          left: 60,
          child: IgnorePointer(
            child: Container(
              width: 280,
              height: 280,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFFE040FB).withOpacity(0.10),
                    Colors.transparent,
                  ],
                  stops: const [0.0, 0.8],
                ),
              ),
            ),
          ),
        ),
              ],
            ),
          ),
        ),

        // 5. Контент поверх жидкого фона
        child,
      ],
    );
  }
}
