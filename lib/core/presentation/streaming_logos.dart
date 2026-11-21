import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Векторные логотипы стриминговых сервисов и категорий на базе CustomPaint.
/// Чётко рендерятся при любом DPI без внешних URL-запросов.
class StreamingLogo extends StatelessWidget {
  final String source;
  final double size;

  const StreamingLogo({
    super.key,
    required this.source,
    this.size = 18,
  });

  @override
  Widget build(BuildContext context) {
    switch (source) {
      case 'vk':
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(painter: _VKMusicLogoPainter()),
        );
      case 'spotify':
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(painter: _SpotifyLogoPainter()),
        );
      case 'soundcloud':
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(painter: _SoundCloudLogoPainter()),
        );
      case 'youtube':
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(painter: _YouTubeMusicLogoPainter()),
        );
      case 'liked':
        return Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFF2E63), Color(0xFFFF6B8B)],
            ),
          ),
          child: Icon(
            Icons.favorite_rounded,
            color: Colors.white,
            size: size * 0.62,
          ),
        );
      case 'anime':
        return Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFF4D9D), Color(0xFF9B5DE5)],
            ),
          ),
          child: Icon(
            Icons.auto_awesome_rounded,
            color: Colors.white,
            size: size * 0.62,
          ),
        );
      case 'all':
      default:
        return Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF7C4DFF), Color(0xFF00E5FF)],
            ),
          ),
          child: Icon(
            Icons.graphic_eq_rounded,
            color: Colors.white,
            size: size * 0.64,
          ),
        );
    }
  }
}

class _SpotifyLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = s / 2;

    // Фирменный зелёный круг Spotify
    final bgPaint = Paint()
      ..color = const Color(0xFF1DB954)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius, bgPaint);

    // 3 белые звуковые дуги с лёгким наклоном
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.14);

    final wavePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // Верхняя (самая широкая) дуга
    wavePaint.strokeWidth = s * 0.095;
    final topArc = Path()
      ..moveTo(-s * 0.27, -s * 0.09)
      ..quadraticBezierTo(0, -s * 0.21, s * 0.27, -s * 0.06);
    canvas.drawPath(topArc, wavePaint);

    // Средняя дуга
    wavePaint.strokeWidth = s * 0.082;
    final midArc = Path()
      ..moveTo(-s * 0.22, s * 0.04)
      ..quadraticBezierTo(0, -s * 0.06, s * 0.22, s * 0.07);
    canvas.drawPath(midArc, wavePaint);

    // Нижняя дуга
    wavePaint.strokeWidth = s * 0.070;
    final botArc = Path()
      ..moveTo(-s * 0.17, s * 0.16)
      ..quadraticBezierTo(0, s * 0.08, s * 0.17, s * 0.18);
    canvas.drawPath(botArc, wavePaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _SoundCloudLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = s / 2;

    // Фирменный оранжевый фон SoundCloud
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFFF7700), Color(0xFFFF3300)],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, bgPaint);

    final whitePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    // Эквалайзер слева (3 вертикальных столбика)
    final barWidth = s * 0.065;
    final baseY = s * 0.63;
    final barSpecs = [
      (s * 0.19, s * 0.14),
      (s * 0.28, s * 0.23),
      (s * 0.37, s * 0.28),
    ];
    for (final spec in barSpecs) {
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(spec.$1, baseY - spec.$2, barWidth, spec.$2),
        Radius.circular(barWidth / 2),
      );
      canvas.drawRRect(rect, whitePaint);
    }

    // Облако справа
    final cloudPath = Path();
    final cx = s * 0.46;
    cloudPath.moveTo(cx, baseY);
    cloudPath.lineTo(s * 0.76, baseY);
    cloudPath.arcToPoint(
      Offset(s * 0.75, s * 0.45),
      radius: Radius.circular(s * 0.095),
      clockwise: false,
    );
    cloudPath.arcToPoint(
      Offset(s * 0.56, s * 0.35),
      radius: Radius.circular(s * 0.14),
      clockwise: false,
    );
    cloudPath.arcToPoint(
      Offset(cx, s * 0.42),
      radius: Radius.circular(s * 0.10),
      clockwise: false,
    );
    cloudPath.close();
    canvas.drawPath(cloudPath, whitePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _YouTubeMusicLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = s / 2;

    // Фирменный красный круг YouTube Music
    final bgPaint = Paint()
      ..color = const Color(0xFFFF0000)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius, bgPaint);

    // Внутреннее тонкое белое кольцо
    final ringPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, s * 0.068);
    canvas.drawCircle(center, radius * 0.62, ringPaint);

    // Белый треугольник Play внутри кольца (оптически чуть сдвинут вправо)
    final playPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final triR = s * 0.21;
    final ox = center.dx + s * 0.03;
    final oy = center.dy;
    final playPath = Path()
      ..moveTo(ox - triR * 0.65, oy - triR * 0.85)
      ..lineTo(ox + triR * 0.95, oy)
      ..lineTo(ox - triR * 0.65, oy + triR * 0.85)
      ..close();
    canvas.drawPath(playPath, playPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _VKMusicLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = s / 2;

    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0077FF), Color(0xFF5B5CE6)],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, bgPaint);

    final fillPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    // Две связанные восьмые ноты (иконка VK Музыки)
    final strokePaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.2, s * 0.088)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final leftNoteX = s * 0.34;
    final leftNoteY = s * 0.65;
    final rightNoteX = s * 0.64;
    final rightNoteY = s * 0.59;
    final headRx = s * 0.105;
    final headRy = s * 0.082;

    canvas.drawOval(
      Rect.fromCenter(center: Offset(leftNoteX, leftNoteY), width: headRx * 2, height: headRy * 2),
      fillPaint,
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset(rightNoteX, rightNoteY), width: headRx * 2, height: headRy * 2),
      fillPaint,
    );

    final stemLeftX = leftNoteX + headRx * 0.65;
    final stemRightX = rightNoteX + headRx * 0.65;
    final beamLeftY = s * 0.33;
    final beamRightY = s * 0.27;

    final notesPath = Path()
      ..moveTo(stemLeftX, leftNoteY)
      ..lineTo(stemLeftX, beamLeftY)
      ..lineTo(stemRightX, beamRightY)
      ..lineTo(stemRightX, rightNoteY);
    canvas.drawPath(notesPath, strokePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
