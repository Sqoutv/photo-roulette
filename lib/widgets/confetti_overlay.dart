import 'dart:math';

import 'package:flutter/material.dart';

class ConfettiOverlay extends StatefulWidget {
  const ConfettiOverlay({super.key});

  @override
  State<ConfettiOverlay> createState() => _ConfettiOverlayState();
}

class _ConfettiOverlayState extends State<ConfettiOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<_Particle> _particles;

  @override
  void initState() {
    super.initState();
    final rng = Random(42);
    const palette = [
      Color(0xFFFF4D6D),
      Color(0xFFFFB703),
      Color(0xFF38BDF8),
      Color(0xFF22C55E),
      Color(0xFFA855F7),
    ];
    _particles = List.generate(42, (i) {
      return _Particle(
        x: rng.nextDouble(),
        yOffset: rng.nextDouble(),
        speed: 0.35 + rng.nextDouble() * 0.65,
        size: 6 + rng.nextDouble() * 6,
        sway: (rng.nextDouble() - 0.5) * 0.14,
        color: palette[i % palette.length],
        rotationSpeed: (rng.nextDouble() - 0.5) * 8,
      );
    });
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            painter: _ConfettiPainter(
              particles: _particles,
              t: _controller.value,
            ),
            size: Size.infinite,
          );
        },
      ),
    );
  }
}

class _Particle {
  const _Particle({
    required this.x,
    required this.yOffset,
    required this.speed,
    required this.size,
    required this.sway,
    required this.color,
    required this.rotationSpeed,
  });

  final double x;
  final double yOffset;
  final double speed;
  final double size;
  final double sway;
  final Color color;
  final double rotationSpeed;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter({required this.particles, required this.t});

  final List<_Particle> particles;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in particles) {
      final yNorm = (p.yOffset + t * p.speed) % 1.0;
      final px = (p.x + sin((t + p.yOffset) * pi * 2) * p.sway) * size.width;
      final py = yNorm * size.height;

      canvas.save();
      canvas.translate(px, py);
      canvas.rotate((t + p.yOffset) * p.rotationSpeed);
      final paint = Paint()..color = p.color.withValues(alpha: 0.85);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: p.size,
            height: p.size * 0.55,
          ),
          const Radius.circular(2),
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter oldDelegate) => oldDelegate.t != t;
}
