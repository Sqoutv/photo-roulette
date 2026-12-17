import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../models/game_state.dart';
import '../theme/app_theme.dart';

class _FloatingReaction {
  _FloatingReaction({
    required this.reaction,
    required this.controller,
    required this.horizontalFraction,
    required this.swayAmplitude,
    required this.swayPhase,
  });

  final EmojiReaction reaction;
  final AnimationController controller;
  final double horizontalFraction;
  final double swayAmplitude;
  final double swayPhase;
}

/// Renders live floating emoji reactions over the post-round media preview.
class EmojiReactionOverlay extends StatefulWidget {
  const EmojiReactionOverlay({
    super.key,
    required this.reactionStream,
    required this.roundIndex,
  });

  final Stream<EmojiReaction> reactionStream;
  final int roundIndex;

  @override
  State<EmojiReactionOverlay> createState() => _EmojiReactionOverlayState();
}

class _EmojiReactionOverlayState extends State<EmojiReactionOverlay>
    with TickerProviderStateMixin {
  static const int _maxConcurrentParticles = 24;
  final Random _random = Random();
  final List<_FloatingReaction> _particles = [];
  StreamSubscription<EmojiReaction>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.reactionStream.listen(_handleReaction);
  }

  @override
  void didUpdateWidget(EmojiReactionOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reactionStream != widget.reactionStream ||
        oldWidget.roundIndex != widget.roundIndex) {
      if (oldWidget.roundIndex != widget.roundIndex) {
        _clearParticles();
      }
      if (oldWidget.reactionStream != widget.reactionStream) {
        unawaited(_sub?.cancel());
        _sub = widget.reactionStream.listen(_handleReaction);
      }
    }
  }

  void _handleReaction(EmojiReaction reaction) {
    if (!mounted || reaction.roundIndex != widget.roundIndex) return;

    while (_particles.length >= _maxConcurrentParticles) {
      final oldest = _particles.removeAt(0);
      oldest.controller.dispose();
    }

    final anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    final entry = _FloatingReaction(
      reaction: reaction,
      controller: anim,
      horizontalFraction: 0.14 + _random.nextDouble() * 0.72,
      swayAmplitude: 10 + _random.nextDouble() * 14,
      swayPhase: _random.nextDouble() * pi * 2,
    );

    anim.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        if (mounted) {
          setState(() {
            _particles.remove(entry);
          });
        }
        anim.dispose();
      }
    });

    setState(() {
      _particles.add(entry);
    });
    unawaited(anim.forward());
  }

  void _clearParticles() {
    for (final p in _particles) {
      p.controller.dispose();
    }
    _particles.clear();
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    _clearParticles();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          return Stack(
            clipBehavior: Clip.none,
            children: _particles.map((p) {
              return AnimatedBuilder(
                animation: p.controller,
                builder: (context, child) {
                  final t = p.controller.value;
                  final y = height - 28 - (t * (height * 0.82));
                  final sway =
                      sin(t * pi * 2.5 + p.swayPhase) * p.swayAmplitude;
                  final x = (width * p.horizontalFraction + sway)
                      .clamp(8.0, max(8.0, width - 92.0))
                      .toDouble();
                  final top = y.clamp(4.0, max(4.0, height - 34.0)).toDouble();
                  final opacity = t < 0.12
                      ? (t / 0.12)
                      : (t > 0.72 ? ((1 - t) / 0.28).clamp(0.0, 1.0) : 1.0);
                  final scale = t < 0.15 ? 0.7 + (t / 0.15) * 0.35 : 1.05;

                  return Positioned(
                    left: x,
                    top: top,
                    child: Opacity(
                      opacity: opacity,
                      child: Transform.scale(
                        scale: scale,
                        child: child,
                      ),
                    ),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface.withValues(alpha: 0.86),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.22),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        p.reaction.emoji,
                        style: const TextStyle(fontSize: 20),
                      ),
                      const SizedBox(width: 5),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 74),
                        child: Text(
                          p.reaction.senderName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          );
        },
      ),
    );
  }
}
