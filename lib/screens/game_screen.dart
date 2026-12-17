import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/game_state.dart';
import '../models/media_item.dart';
import '../models/player.dart';
import '../services/game_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/confetti_overlay.dart';
import '../widgets/countdown_ring.dart';
import '../widgets/emoji_reaction_overlay.dart';
import '../widgets/player_avatar.dart';
import '../widgets/scoring_info_sheet.dart';
import '../widgets/video_stage.dart';
import 'lobby_screen.dart';

class GameScreen extends StatefulWidget {
  const GameScreen({super.key, required this.controller});

  static const String routeName = '/game';

  final GameController controller;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  Timer? _tickTimer;
  bool _poppedBackToLobby = false;
  String? _shownError;

  @override
  void initState() {
    super.initState();
    _tickTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (mounted) setState(() {});
    });
    widget.controller.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onStateChanged);
    _tickTimer?.cancel();
    super.dispose();
  }

  void _onStateChanged() {
    if (!mounted) return;
    final ctrl = widget.controller;
    final err = ctrl.lastError;
    if (err != null && err != _shownError) {
      _shownError = err;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err)),
      );
      ctrl.clearError();
      _shownError = null;
    }

    if (ctrl.snapshot.phase == GamePhase.lobby &&
        !ctrl.connectionLost &&
        !_poppedBackToLobby) {
      _poppedBackToLobby = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _returnToLobbyRoute();
        }
      });
    }
  }

  void _returnToLobbyRoute() {
    if (!mounted) return;
    final ctrl = widget.controller;
    var foundLobbyRoute = false;
    Navigator.of(context).popUntil((route) {
      if (route.settings.name == LobbyScreen.routeName) {
        foundLobbyRoute = true;
        return true;
      }
      return route.isFirst;
    });
    if (!foundLobbyRoute && mounted && ctrl.isConnected) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: LobbyScreen.routeName),
          builder: (_) => LobbyScreen(controller: ctrl),
        ),
      );
    }
  }

  Future<void> _confirmQuit() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Spiel verlassen?'),
        content: const Text('Du kehrst zum Startbildschirm zurück.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Verlassen'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) {
      await widget.controller.leaveLobby();
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final snap = ctrl.snapshot;

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _confirmQuit();
          },
          child: Scaffold(
            body: AppBackdrop(
              child: SafeArea(
                child: ctrl.connectionLost
                    ? _ConnectionLostView(
                        onExit: () async {
                          await ctrl.leaveLobby();
                          if (context.mounted) {
                            Navigator.of(context)
                                .popUntil((route) => route.isFirst);
                          }
                        },
                      )
                    : switch (snap.phase) {
                        GamePhase.lobby => _ReturningToLobbyView(
                            onReturn: _returnToLobbyRoute,
                          ),
                        GamePhase.roundPrepare => _RoundPrepareView(
                            round: snap.activeRound,
                            onQuit: _confirmQuit,
                          ),
                        GamePhase.roundActive => snap.activeRound == null
                            ? _RoundPrepareView(
                                round: snap.activeRound,
                                onQuit: _confirmQuit,
                              )
                            : _RoundActiveView(
                                controller: ctrl,
                                onQuit: _confirmQuit,
                              ),
                        GamePhase.roundReveal => snap.lastRoundSummary == null
                            ? _RoundPrepareView(
                                round: snap.activeRound,
                                onQuit: _confirmQuit,
                              )
                            : _RoundRevealView(
                                controller: ctrl,
                                onQuit: _confirmQuit,
                              ),
                        GamePhase.gameOver => _GameOverView(
                            controller: ctrl,
                            onQuit: _confirmQuit,
                          ),
                      },
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RoundPrepareView extends StatelessWidget {
  const _RoundPrepareView({required this.round, required this.onQuit});

  final ActiveRoundInfo? round;
  final VoidCallback onQuit;

  @override
  Widget build(BuildContext context) {
    final idx = (round?.roundIndex ?? 0) + 1;
    final total = round?.totalRounds ?? 10;

    return ResponsiveContainer(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Align(
            alignment: Alignment.topRight,
            child: IconButton(
              onPressed: onQuit,
              icon: const Icon(Icons.close_rounded),
            ),
          ),
          const Spacer(),
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.16),
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.primary, width: 2),
            ),
            child: const Icon(
              Icons.auto_awesome_motion_rounded,
              size: 40,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Runde $idx von $total',
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Nächstes Foto oder Video wird geladen...',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 15),
          ),
          const SizedBox(height: 22),
          const SizedBox(
            width: 140,
            child: LinearProgressIndicator(
              color: AppColors.primary,
              backgroundColor: AppColors.surfaceElevated,
            ),
          ),
          const Spacer(),
        ],
      ),
    );
  }
}

class _RoundActiveView extends StatelessWidget {
  const _RoundActiveView({
    required this.controller,
    required this.onQuit,
  });

  final GameController controller;
  final VoidCallback onQuit;

  @override
  Widget build(BuildContext context) {
    final snap = controller.snapshot;
    final round = snap.activeRound!;
    final players = snap.players;
    final nowServerMs = controller.estimatedServerNowMs;
    final endsAt = round.endsAtServerMs ?? (nowServerMs + round.effectiveRoundMs);
    final remainingMs = (endsAt - nowServerMs).clamp(0, round.effectiveRoundMs);

    return ResponsiveContainer(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
      child: Column(
        children: [
          // Top HUD
          Row(
            children: [
              IconButton(
                onPressed: onQuit,
                icon: const Icon(Icons.close_rounded),
                tooltip: 'Spiel verlassen',
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  'Runde ${round.roundIndex + 1}/${round.totalRounds}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: round.lockCountdownActive
                      ? Container(
                          key: const ValueKey('all_voted_pill'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.amber.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.amber),
                          ),
                          child: const Text(
                            'Alle abgestimmt! 2s',
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppColors.amber,
                            ),
                          ),
                        )
                      : const Text(
                          'Geheime Abstimmung',
                          key: ValueKey('secret_vote_label'),
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 8),
              CountdownRing(
                remainingMs: remainingMs,
                totalMs: round.effectiveRoundMs,
                lockCountdownActive: round.lockCountdownActive,
                size: 50,
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Media Stage
          Expanded(
            flex: 6,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Colors.black,
                  border: Border.all(color: AppColors.border),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: _buildMediaStage(round),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.swap_horiz_rounded,
                size: 16,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  round.myVoteTargetId == null
                      ? 'Wem gehört das? Du kannst dich bis zum Schluss umentscheiden.'
                      : 'Tipp gespeichert – tippe einen anderen Namen zum Ändern.',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Voting Grid
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: GridView.builder(
              shrinkWrap: true,
              itemCount: players.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: players.length <= 2 ? 2 : (players.length <= 6 ? 2 : 3),
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                mainAxisExtent: 58,
              ),
              itemBuilder: (context, i) {
                final p = players[i];
                final isSelected = round.myVoteTargetId == p.id;
                final playerColor = Color(p.colorValue);

                return Material(
                  color: isSelected
                      ? playerColor.withValues(alpha: 0.25)
                      : AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    key: Key('vote_player_${p.id}'),
                    borderRadius: BorderRadius.circular(16),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      controller.castVote(p.id);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isSelected ? playerColor : AppColors.border,
                          width: isSelected ? 2 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          PlayerAvatar.fromPlayer(
                            p,
                            size: 36,
                            isHighlighted: isSelected,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              p.name,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: isSelected
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          if (isSelected)
                            Icon(
                              Icons.check_circle_rounded,
                              color: playerColor,
                              size: 18,
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMediaStage(ActiveRoundInfo round) {
    final path = round.localMediaPath;
    final hasFile = path != null && path.isNotEmpty && File(path).existsSync();
    final netUrl = round.fallbackNetworkUrl;

    if (!hasFile && (netUrl == null || netUrl.isEmpty)) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }

    if (round.mediaType == MediaType.video) {
      return VideoStage(
        key: ValueKey('active_video_${round.roundIndex}_${round.mediaId}'),
        filePath: hasFile ? path : null,
        networkUrl: netUrl,
        durationMs: round.videoDurationMs,
      );
    }

    return InteractiveViewer(
      minScale: 1.0,
      maxScale: 3.5,
      child: hasFile
          ? Image.file(
              File(path),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => netUrl != null
                  ? Image.network(
                      netUrl,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Center(
                        child: Icon(Icons.broken_image_rounded, size: 48),
                      ),
                    )
                  : const Center(
                      child: Icon(Icons.broken_image_rounded, size: 48),
                    ),
            )
          : Image.network(
              netUrl!,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Center(
                child: Icon(Icons.broken_image_rounded, size: 48),
              ),
            ),
    );
  }
}

class _RoundRevealView extends StatelessWidget {
  const _RoundRevealView({
    required this.controller,
    required this.onQuit,
  });

  final GameController controller;
  final VoidCallback onQuit;

  Widget _buildRevealMediaPreview(
    GameStateSnapshot snap,
    RoundSummary summary,
  ) {
    final activeRound = snap.activeRound;
    final localPath = (activeRound != null &&
            activeRound.roundIndex == summary.roundIndex)
        ? activeRound.localMediaPath
        : null;
    final hasFile =
        localPath != null && localPath.isNotEmpty && File(localPath).existsSync();
    final networkUrl = (activeRound?.fallbackNetworkUrl?.isNotEmpty ?? false)
        ? activeRound!.fallbackNetworkUrl
        : (snap.hostIp != null &&
                snap.hostPort != null &&
                summary.mediaUrl != null)
            ? 'http://${snap.hostIp}:${snap.hostPort}${summary.mediaUrl}'
            : null;

    if (!hasFile && (networkUrl == null || networkUrl.isEmpty)) {
      return const Center(
        child: Icon(Icons.photo_outlined, size: 44, color: AppColors.textSecondary),
      );
    }

    if (summary.mediaType == MediaType.video) {
      return VideoStage(
        key: ValueKey('reveal_video_${summary.roundIndex}_${summary.mediaId}'),
        filePath: hasFile ? localPath : null,
        networkUrl: networkUrl,
        durationMs: summary.videoDurationMs > 0
            ? summary.videoDurationMs
            : (activeRound?.videoDurationMs ?? 0),
      );
    }

    return InteractiveViewer(
      minScale: 1.0,
      maxScale: 3.0,
      child: hasFile
          ? Image.file(
              File(localPath),
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => networkUrl != null
                  ? Image.network(
                      networkUrl,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Center(
                        child: Icon(Icons.broken_image_rounded, size: 42),
                      ),
                    )
                  : const Center(
                      child: Icon(Icons.broken_image_rounded, size: 42),
                    ),
            )
          : Image.network(
              networkUrl!,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Center(
                child: Icon(Icons.broken_image_rounded, size: 42),
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final snap = controller.snapshot;
    final summary = snap.lastRoundSummary!;
    final playersById = {for (final p in snap.players) p.id: p};
    final owner = playersById[summary.ownerPlayerId];
    final sortedScores = List<PlayerRoundScore>.from(summary.scores)
      ..sort((a, b) => b.newTotalScore.compareTo(a.newTotalScore));

    final nowMs = controller.estimatedServerNowMs;
    final autoEndsAt = snap.revealAutoAdvanceEndsAtServerMs;
    final autoSecondsLeft = (autoEndsAt != null && !snap.revealAutoAdvancePaused)
        ? ((autoEndsAt - nowMs) / 1000).ceil().clamp(0, 999)
        : null;
    final showPreview = snap.settings.enableRevealPreviewAndReactions;

    return ResponsiveContainer(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(onPressed: onQuit, icon: const Icon(Icons.close_rounded)),
              Expanded(
                child: Text(
                  'Auflösung · Runde ${summary.roundIndex + 1}/${summary.totalRounds}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => showScoringInfoSheet(context),
                icon: const Icon(Icons.balance_rounded),
                tooltip: 'Punkteformel',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(
              children: [
                if (owner != null)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Color(owner.colorValue).withValues(alpha: 0.28),
                          AppColors.surface,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Color(owner.colorValue),
                        width: 1.8,
                      ),
                    ),
                    child: Row(
                      children: [
                        PlayerAvatar.fromPlayer(
                          owner,
                          size: 48,
                          isHighlighted: true,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                summary.mediaType == MediaType.video
                                    ? 'Dieses Video gehört:'
                                    : 'Dieses Foto gehört:',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                owner.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${summary.correctNonOwnerCount}/${summary.totalNonOwnerCount} richtig',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (showPreview) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    key: const Key('reveal_media_preview_card'),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      height: 220,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _buildRevealMediaPreview(snap, summary),
                          EmojiReactionOverlay(
                            reactionStream: controller.reactionStream,
                            roundIndex: summary.roundIndex,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: GameController.reactionEmojis.map((emoji) {
                        return Material(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            key: Key('react_emoji_$emoji'),
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              HapticFeedback.lightImpact();
                              controller.sendReaction(emoji);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 7,
                              ),
                              child: Text(
                                emoji,
                                style: const TextStyle(fontSize: 21),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                ...sortedScores.asMap().entries.map((entry) {
                  final i = entry.key;
                  final rs = entry.value;
                  final player = playersById[rs.playerId];
                  if (player == null) return const SizedBox.shrink();
                  final guessed = rs.guessedPlayerId != null
                      ? playersById[rs.guessedPlayerId]
                      : null;

                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: rs.isCorrect
                            ? AppColors.success.withValues(alpha: 0.6)
                            : AppColors.border,
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 24,
                          child: Text(
                            '#${i + 1}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                        PlayerAvatar.fromPlayer(player, size: 40),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                player.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                guessed == null
                                    ? 'Nicht abgestimmt'
                                    : (rs.isOwnMedia && rs.isCorrect
                                        ? 'Eigenes Foto/Video (+${rs.basePoints} Basis, +${rs.camouflageBonus} Tarnung)'
                                        : (rs.isCorrect
                                            ? 'Richtig! (+${rs.basePoints} Basis, +${rs.rarityBonus} Seltenheit, +${rs.speedBonus} Tempo)'
                                            : 'Hat auf ${guessed.emoji} ${guessed.name} getippt')),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: rs.isCorrect
                                      ? AppColors.success
                                      : AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '+${rs.totalDelta}',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                                color: rs.totalDelta > 0
                                    ? AppColors.success
                                    : AppColors.textSecondary,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            Text(
                              '${rs.newTotalScore} Pkt.',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (controller.isHost)
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: controller.togglePauseReveal,
                  icon: Icon(
                    snap.revealAutoAdvancePaused
                        ? Icons.play_arrow_rounded
                        : Icons.pause_rounded,
                  ),
                  label: Text(
                    snap.revealAutoAdvancePaused
                        ? 'Weiter'
                        : (autoSecondsLeft != null ? '${autoSecondsLeft}s' : 'Pause'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    key: const Key('next_round_btn'),
                    onPressed: controller.nextRound,
                    icon: const Icon(Icons.arrow_forward_rounded),
                    label: Text(
                      summary.roundIndex + 1 >= summary.totalRounds
                          ? 'Endergebnis zeigen'
                          : 'Nächste Runde',
                    ),
                  ),
                ),
              ],
            )
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                snap.revealAutoAdvancePaused
                    ? 'Der Host hat pausiert...'
                    : (autoSecondsLeft != null
                        ? 'Nächste Runde in ${autoSecondsLeft}s...'
                        : 'Warte auf nächste Runde...'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
        ],
      ),
    );
  }
}

class _GameOverView extends StatelessWidget {
  const _GameOverView({
    required this.controller,
    required this.onQuit,
  });

  final GameController controller;
  final VoidCallback onQuit;

  @override
  Widget build(BuildContext context) {
    final snap = controller.snapshot;
    final players = List<Player>.from(snap.players)
      ..sort((a, b) => b.totalScore.compareTo(a.totalScore));
    final playersById = {for (final p in players) p.id: p};
    final winner = players.isNotEmpty ? players.first : null;

    return Stack(
      children: [
        const Positioned.fill(child: ConfettiOverlay()),
        ResponsiveContainer(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Endergebnis',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
                  ),
                  IconButton(
                    onPressed: () => showScoringInfoSheet(context),
                    icon: const Icon(Icons.balance_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (winner != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        AppColors.amber.withValues(alpha: 0.25),
                        AppColors.primary.withValues(alpha: 0.18),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: AppColors.amber, width: 1.8),
                  ),
                  child: Column(
                    children: [
                      const Text('🏆', style: TextStyle(fontSize: 36)),
                      const SizedBox(height: 6),
                      PlayerAvatar.fromPlayer(
                        winner,
                        size: 64,
                        isHighlighted: true,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        winner.name,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        '${winner.totalScore} Punkte',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.amber,
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 14),
              Expanded(
                child: ListView(
                  children: [
                    ...players.asMap().entries.map((entry) {
                      final rank = entry.key + 1;
                      final p = entry.value;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            Text(
                              '#$rank',
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 12),
                            PlayerAvatar.fromPlayer(p, size: 38),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                p.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            Text(
                              '${p.totalScore} Pkt.',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AppColors.sky,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    if (snap.awards.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'Auszeichnungen',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ...snap.awards.map((award) {
                        final player = playersById[award.playerId];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: [
                              Text(
                                award.emoji,
                                style: const TextStyle(fontSize: 28),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      award.title,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    Text(
                                      '${player?.name ?? ''} · ${award.subtitle}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                award.valueLabel,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.amber,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onQuit,
                      child: const Text('Beenden'),
                    ),
                  ),
                  if (controller.isHost) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: controller.returnToLobby,
                        icon: const Icon(Icons.replay_rounded),
                        label: const Text('Nochmal spielen'),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReturningToLobbyView extends StatelessWidget {
  const _ReturningToLobbyView({required this.onReturn});

  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) {
    return ResponsiveContainer(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(color: AppColors.primary),
                const SizedBox(height: 16),
                const Text(
                  'Zurück zur Lobby...',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Deine nächste Zufallsauswahl wird vorbereitet.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: onReturn,
                  child: const Text('Zur Lobby'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConnectionLostView extends StatelessWidget {
  const _ConnectionLostView({required this.onExit});

  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    return ResponsiveContainer(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.wifi_off_rounded,
                  size: 48,
                  color: AppColors.amber,
                ),
                const SizedBox(height: 14),
                const Text(
                  'Verbindung getrennt',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Die Verbindung zur Host-Lobby wurde unterbrochen.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: onExit,
                  child: const Text('Zum Startbildschirm'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
