import 'dart:math';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class CountdownRing extends StatelessWidget {
  const CountdownRing({
    super.key,
    required this.remainingMs,
    required this.totalMs,
    required this.lockCountdownActive,
    this.size = 56,
  });

  final int remainingMs;
  final int totalMs;
  final bool lockCountdownActive;
  final double size;

  @override
  Widget build(BuildContext context) {
    final safeTotal = lockCountdownActive ? 2000 : max(1, totalMs);
    final progress = (remainingMs / safeTotal).clamp(0.0, 1.0);
    final seconds = (remainingMs / 1000).ceil().clamp(0, 999);
    final color = lockCountdownActive
        ? AppColors.amber
        : (seconds <= 3 ? AppColors.primary : AppColors.sky);

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(size, size),
            painter: _RingPainter(
              progress: progress,
              color: color,
              trackColor: AppColors.border,
            ),
          ),
          Text(
            '${seconds}s',
            style: TextStyle(
              fontSize: size * 0.3,
              fontWeight: FontWeight.w800,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
  });

  final double progress;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = 4.5;
    final rect = Offset(stroke / 2, stroke / 2) &
        Size(size.width - stroke, size.height - stroke);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, pi * 2, false, trackPaint);

    final activePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    canvas.drawArc(rect, -pi / 2, pi * 2 * progress, false, activePaint);
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
