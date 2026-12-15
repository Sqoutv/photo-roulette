import 'package:flutter/material.dart';

import '../models/player.dart';
import '../theme/app_theme.dart';

class PlayerAvatar extends StatelessWidget {
  const PlayerAvatar({
    super.key,
    required this.emoji,
    required this.colorValue,
    this.size = 44,
    this.isHighlighted = false,
    this.showReadyDot = false,
    this.isReady = false,
  });

  factory PlayerAvatar.fromPlayer(
    Player player, {
    double size = 44,
    bool isHighlighted = false,
    bool showReadyDot = false,
  }) {
    return PlayerAvatar(
      emoji: player.emoji,
      colorValue: player.colorValue,
      size: size,
      isHighlighted: isHighlighted,
      showReadyDot: showReadyDot,
      isReady: player.isReady,
    );
  }

  final String emoji;
  final int colorValue;
  final double size;
  final bool isHighlighted;
  final bool showReadyDot;
  final bool isReady;

  @override
  Widget build(BuildContext context) {
    final ringColor = Color(colorValue);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: ringColor.withValues(alpha: 0.16),
            border: Border.all(
              color: isHighlighted ? Colors.white : ringColor,
              width: isHighlighted ? 2.6 : 2,
            ),
            boxShadow: isHighlighted
                ? [
                    BoxShadow(
                      color: ringColor.withValues(alpha: 0.45),
                      blurRadius: 12,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: Text(
            emoji,
            style: TextStyle(fontSize: size * 0.48),
          ),
        ),
        if (showReadyDot)
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: size * 0.32,
              height: size * 0.32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isReady ? AppColors.success : AppColors.amber,
                border: Border.all(color: AppColors.background, width: 2),
              ),
            ),
          ),
      ],
    );
  }
}
