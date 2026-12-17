import '../models/game_state.dart';
import '../models/media_item.dart';
import '../models/player.dart';

/// Mathematically fair scoring engine for Photo Roulette.
///
/// Key invariants:
/// 1. A sole correct non-owner guesser earns strictly more than when multiple/all
///    non-owners guess correctly (rarity bonus scales from 500 down to 0).
/// 2. Speed is only a subtle tiebreaker (max 50 pts) and can never beat rarity.
/// 3. Guessing your own photo awards strictly fewer points (250..400) than
///    correctly guessing someone else's photo (500..1050).
class ScoringEngine {
  static const int nonOwnerBasePoints = 500;
  static const int maxRarityBonus = 500;
  static const int twoPlayerRarityBonus = 250;
  static const int maxSpeedBonus = 50;

  static const int ownerBasePoints = 250;
  static const int maxCamouflageBonus = 150;

  static RoundSummary evaluateRound({
    required int roundIndex,
    required int totalRounds,
    required String mediaId,
    required MediaType mediaType,
    int videoDurationMs = 0,
    String? mediaUrl,
    required String ownerPlayerId,
    required List<Player> players,
    required Map<String, VoteRecord> votesByVoterId,
    required int roundStartedAtMs,
    required int effectiveRoundMs,
  }) {
    final nonOwners = players.where((p) => p.id != ownerPlayerId).toList();
    final totalNonOwners = nonOwners.length;

    var correctNonOwners = 0;
    for (final player in nonOwners) {
      final vote = votesByVoterId[player.id];
      if (vote != null && vote.targetPlayerId == ownerPlayerId) {
        correctNonOwners++;
      }
    }

    final scores = <PlayerRoundScore>[];

    for (final player in players) {
      final vote = votesByVoterId[player.id];
      final guessedId = vote?.targetPlayerId;
      final isOwnMedia = player.id == ownerPlayerId;
      final isCorrect = guessedId == ownerPlayerId;

      if (!isCorrect || vote == null) {
        scores.add(
          PlayerRoundScore(
            playerId: player.id,
            guessedPlayerId: guessedId,
            isCorrect: false,
            isOwnMedia: isOwnMedia,
            basePoints: 0,
            rarityBonus: 0,
            camouflageBonus: 0,
            speedBonus: 0,
            totalDelta: 0,
            newTotalScore: player.totalScore,
          ),
        );
        continue;
      }

      if (isOwnMedia) {
        final camouflageBonus = totalNonOwners == 0
            ? 0
            : (maxCamouflageBonus * (1.0 - (correctNonOwners / totalNonOwners)))
                .round();
        final delta = ownerBasePoints + camouflageBonus;
        scores.add(
          PlayerRoundScore(
            playerId: player.id,
            guessedPlayerId: guessedId,
            isCorrect: true,
            isOwnMedia: true,
            basePoints: ownerBasePoints,
            rarityBonus: 0,
            camouflageBonus: camouflageBonus,
            speedBonus: 0,
            totalDelta: delta,
            newTotalScore: player.totalScore + delta,
          ),
        );
      } else {
        final int rarityBonus;
        if (totalNonOwners <= 1) {
          rarityBonus = twoPlayerRarityBonus;
        } else {
          final ratio = (totalNonOwners - correctNonOwners) /
              (totalNonOwners - 1);
          rarityBonus = (maxRarityBonus * ratio).round();
        }

        final elapsedMs =
            (vote.lastVotedAtMs - roundStartedAtMs).clamp(0, effectiveRoundMs);
        final speedFraction = effectiveRoundMs <= 0
            ? 0.0
            : (1.0 - (elapsedMs / effectiveRoundMs)).clamp(0.0, 1.0);
        final speedBonus = (maxSpeedBonus * speedFraction).round();

        final delta = nonOwnerBasePoints + rarityBonus + speedBonus;
        scores.add(
          PlayerRoundScore(
            playerId: player.id,
            guessedPlayerId: guessedId,
            isCorrect: true,
            isOwnMedia: false,
            basePoints: nonOwnerBasePoints,
            rarityBonus: rarityBonus,
            camouflageBonus: 0,
            speedBonus: speedBonus,
            totalDelta: delta,
            newTotalScore: player.totalScore + delta,
          ),
        );
      }
    }

    return RoundSummary(
      roundIndex: roundIndex,
      totalRounds: totalRounds,
      mediaId: mediaId,
      mediaType: mediaType,
      videoDurationMs: videoDurationMs,
      mediaUrl: mediaUrl,
      ownerPlayerId: ownerPlayerId,
      effectiveRoundMs: effectiveRoundMs,
      scores: scores,
      correctNonOwnerCount: correctNonOwners,
      totalNonOwnerCount: totalNonOwners,
    );
  }

  static List<GameAward> computeAwards({
    required List<Player> players,
    required List<RoundSummary> history,
  }) {
    if (players.isEmpty || history.isEmpty) return const [];

    final correctOthersCount = <String, int>{};
    final soleSniperCount = <String, int>{};
    final ownerFooledCount = <String, int>{};

    for (final p in players) {
      correctOthersCount[p.id] = 0;
      soleSniperCount[p.id] = 0;
      ownerFooledCount[p.id] = 0;
    }

    for (final round in history) {
      if (round.correctNonOwnerCount == 0 && round.totalNonOwnerCount > 0) {
        ownerFooledCount[round.ownerPlayerId] =
            (ownerFooledCount[round.ownerPlayerId] ?? 0) + 1;
      }
      for (final score in round.scores) {
        if (score.isCorrect && !score.isOwnMedia) {
          correctOthersCount[score.playerId] =
              (correctOthersCount[score.playerId] ?? 0) + 1;
          if (round.correctNonOwnerCount == 1 && round.totalNonOwnerCount > 1) {
            soleSniperCount[score.playerId] =
                (soleSniperCount[score.playerId] ?? 0) + 1;
          }
        }
      }
    }

    final awards = <GameAward>[];

    final bestDetective = _topPlayerBy(players, correctOthersCount);
    if (bestDetective != null && (correctOthersCount[bestDetective.id] ?? 0) > 0) {
      final hits = correctOthersCount[bestDetective.id]!;
      awards.add(
        GameAward(
          title: 'Spürnase',
          subtitle: 'Meiste fremde Fotos & Videos erkannt',
          emoji: '🕵️',
          playerId: bestDetective.id,
          valueLabel: '$hits Treffer',
        ),
      );
    }

    final bestSniper = _topPlayerBy(players, soleSniperCount);
    if (bestSniper != null && (soleSniperCount[bestSniper.id] ?? 0) > 0) {
      final hits = soleSniperCount[bestSniper.id]!;
      awards.add(
        GameAward(
          title: 'Volltreffer',
          subtitle: 'Als Einziger richtig getippt',
          emoji: '🎯',
          playerId: bestSniper.id,
          valueLabel: '${hits}x',
        ),
      );
    }

    final bestStealth = _topPlayerBy(players, ownerFooledCount);
    if (bestStealth != null && (ownerFooledCount[bestStealth.id] ?? 0) > 0) {
      final fooled = ownerFooledCount[bestStealth.id]!;
      awards.add(
        GameAward(
          title: 'Phantom der Galerie',
          subtitle: 'Niemand hat dich erkannt',
          emoji: '👻',
          playerId: bestStealth.id,
          valueLabel: '${fooled}x getarnt',
        ),
      );
    }

    return awards;
  }

  static Player? _topPlayerBy(List<Player> players, Map<String, int> metric) {
    Player? best;
    var bestVal = -1;
    for (final p in players) {
      final v = metric[p.id] ?? 0;
      if (v > bestVal) {
        bestVal = v;
        best = p;
      }
    }
    return best;
  }
}
