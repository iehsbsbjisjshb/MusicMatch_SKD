import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

/// Виджет вращающейся виниловой пластинки с обложкой трека в центре
class VinylDiscWidget extends StatefulWidget {
  final String? imageUrl;
  final bool isPlaying;
  final double size;
  final VoidCallback? onTap;

  const VinylDiscWidget({
    super.key,
    required this.imageUrl,
    required this.isPlaying,
    this.size = 230,
    this.onTap,
  });

  @override
  State<VinylDiscWidget> createState() => _VinylDiscWidgetState();
}

class _VinylDiscWidgetState extends State<VinylDiscWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    if (widget.isPlaying) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant VinylDiscWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying != oldWidget.isPlaying) {
      if (widget.isPlaying) {
        if (!_controller.isAnimating) {
          _controller.repeat();
        }
      } else {
        if (_controller.isAnimating) {
          _controller.stop(canceled: false);
        }
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final isCompact = size < 80;

    return GestureDetector(
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic,
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.6),
              blurRadius: isCompact ? 8 : 28,
              spreadRadius: isCompact ? 1 : 4,
              offset: Offset(0, isCompact ? 2 : 10),
            ),
            if (!isCompact)
              BoxShadow(
                color: const Color(0xFF7C4DFF).withOpacity(widget.isPlaying ? 0.35 : 0.12),
                blurRadius: widget.isPlaying ? 36 : 16,
                spreadRadius: widget.isPlaying ? 6 : 2,
              ),
          ],
        ),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            return Transform.rotate(
              angle: _controller.value * 2 * math.pi,
              child: child,
            );
          },
          child: Stack(
            alignment: Alignment.center,
            children: [
              // 1. Основа виниловой пластинки с бороздками
              CustomPaint(
                size: Size(size, size),
                painter: _VinylDiscPainter(isCompact: isCompact),
              ),

              // 2. Круглая обложка в центре (лейбл пластинки)
              ClipOval(
                child: SizedBox(
                  width: size * (isCompact ? 0.65 : 0.54),
                  height: size * (isCompact ? 0.65 : 0.54),
                  child: (widget.imageUrl != null &&
                          (widget.imageUrl!.startsWith('https://') ||
                              widget.imageUrl!.startsWith('http://')))
                      ? CachedNetworkImage(
                          imageUrl: widget.imageUrl!,
                          fit: BoxFit.cover,
                          placeholder: (_, __) => Container(
                            color: const Color(0xFF1E1E2E),
                            child: const Center(
                              child: SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFF7C4DFF),
                                ),
                              ),
                            ),
                          ),
                          errorWidget: (_, __, ___) => Container(
                            color: const Color(0xFF1E1E2E),
                            child: Icon(
                              Icons.music_note,
                              size: size * 0.25,
                              color: Colors.white30,
                            ),
                          ),
                        )
                      : Container(
                          color: const Color(0xFF1E1E2E),
                          child: Icon(
                            Icons.music_note,
                            size: size * 0.25,
                            color: Colors.white30,
                          ),
                        ),
                ),
              ),

              // 3. Кольцо вокруг обложки (шов лейбла)
              Container(
                width: size * (isCompact ? 0.65 : 0.54),
                height: size * (isCompact ? 0.65 : 0.54),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withOpacity(0.18),
                    width: isCompact ? 1 : 2,
                  ),
                ),
              ),

              // 4. Центральное отверстие пластинки (шпиндель)
              Container(
                width: size * (isCompact ? 0.18 : 0.12),
                height: size * (isCompact ? 0.18 : 0.12),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF0A0A0F),
                  border: Border.all(
                    color: const Color(0xFFCCCCCC).withOpacity(0.4),
                    width: isCompact ? 1.0 : 2.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.7),
                      blurRadius: 4,
                      spreadRadius: 1,
                    ),
                  ],
                ),
              ),

              // 5. Блик света на виниле (реалистичный глянец дорожек)
              if (!isCompact)
                IgnorePointer(
                  child: Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: SweepGradient(
                        colors: [
                          Colors.white.withOpacity(0.0),
                          Colors.white.withOpacity(0.07),
                          Colors.white.withOpacity(0.0),
                          Colors.white.withOpacity(0.07),
                          Colors.white.withOpacity(0.0),
                        ],
                        stops: const [0.0, 0.25, 0.5, 0.75, 1.0],
                        transform: const GradientRotation(math.pi / 4),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VinylDiscPainter extends CustomPainter {
  final bool isCompact;

  _VinylDiscPainter({required this.isCompact});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    // Фоновый глубокий цвет винила
    final basePaint = Paint()
      ..shader = const RadialGradient(
        colors: [
          Color(0xFF1C1C26),
          Color(0xFF101016),
          Color(0xFF09090C),
        ],
        stops: [0.0, 0.7, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));

    canvas.drawCircle(center, radius, basePaint);

    // Внешняя кромка
    final rimPaint = Paint()
      ..color = Colors.white.withOpacity(0.12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = isCompact ? 1 : 1.5;
    canvas.drawCircle(center, radius - 1, rimPaint);

    // Концентрические дорожки пластинки (звуковые бороздки)
    final grooveCount = isCompact ? 3 : 8;
    final minR = radius * (isCompact ? 0.65 : 0.54);
    final maxR = radius - (isCompact ? 2 : 4);
    final step = (maxR - minR) / (grooveCount + 1);

    final groovePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (int i = 1; i <= grooveCount; i++) {
      final r = minR + step * i;
      final opacity = (i % 2 == 0) ? 0.08 : 0.04;
      groovePaint.color = Colors.white.withOpacity(opacity);
      canvas.drawCircle(center, r, groovePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _VinylDiscPainter oldDelegate) =>
      oldDelegate.isCompact != isCompact;
}
