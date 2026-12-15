import 'package:flutter_test/flutter_test.dart';
import 'package:photo_roulette/models/game_state.dart';
import 'package:photo_roulette/models/media_item.dart';
import 'package:photo_roulette/models/player.dart';
import 'package:photo_roulette/services/scoring_engine.dart';

List<Player> _makePlayers(int count) {
  return List.generate(
    count,
    (i) => Player(
      id: 'p$i',
      name: 'Spieler $i',
      emoji: '📸',
      colorValue: 0xFFFF4D6D,
      isHost: i == 0,
    ),
  );
}

void main() {
  group('ScoringEngine', () {
    test('sole correct non-owner beats everyone correct across N=3..20', () {
      for (var n = 3; n <= 20; n++) {
        final players = _makePlayers(n);
        const ownerId = 'p0';

        // Scenario A: only p1 guesses right (slowly)
        final soleVotes = <String, VoteRecord>{
          'p1': const VoteRecord(
            voterId: 'p1',
            targetPlayerId: ownerId,
            firstVotedAtMs: 9500,
            lastVotedAtMs: 9500,
          ),
          for (var i = 2; i < n; i++)
            'p$i': const VoteRecord(
              voterId: 'pX',
              targetPlayerId: 'p1', // wrong guess
              firstVotedAtMs: 1000,
              lastVotedAtMs: 1000,
            ),
        };

        final soleSummary = ScoringEngine.evaluateRound(
          roundIndex: 0,
          totalRounds: 5,
          mediaId: 'm1',
          mediaType: MediaType.image,
          ownerPlayerId: ownerId,
          players: players,
          votesByVoterId: soleVotes,
          roundStartedAtMs: 0,
          effectiveRoundMs: 10000,
        );

        // Scenario B: all non-owners guess right (instantly!)
        final allVotes = <String, VoteRecord>{
          for (var i = 1; i < n; i++)
            'p$i': const VoteRecord(
              voterId: 'pX',
              targetPlayerId: ownerId,
              firstVotedAtMs: 100,
              lastVotedAtMs: 100,
            ),
        };

        final allSummary = ScoringEngine.evaluateRound(
          roundIndex: 0,
          totalRounds: 5,
          mediaId: 'm1',
          mediaType: MediaType.image,
          ownerPlayerId: ownerId,
          players: players,
          votesByVoterId: allVotes,
          roundStartedAtMs: 0,
          effectiveRoundMs: 10000,
        );

        final soleScore =
            soleSummary.scores.firstWhere((s) => s.playerId == 'p1').totalDelta;
        final allScore =
            allSummary.scores.firstWhere((s) => s.playerId == 'p1').totalDelta;

        expect(
          soleScore,
          greaterThan(allScore),
          reason: 'N=$n: sole ($soleScore) must exceed all ($allScore)',
        );
        expect(soleScore, greaterThanOrEqualTo(1000));
        expect(allScore, lessThanOrEqualTo(550));
      }
    });

    test('own media always gives strictly fewer points than any other correct guess', () {
      for (var n = 2; n <= 12; n++) {
        final players = _makePlayers(n);
        const ownerId = 'p0';

        // Case 1: owner fools everyone (max camouflage = 400 pts)
        final stealthVotes = <String, VoteRecord>{
          'p0': const VoteRecord(
            voterId: 'p0',
            targetPlayerId: ownerId,
            firstVotedAtMs: 500,
            lastVotedAtMs: 500,
          ),
        };
        final stealthSummary = ScoringEngine.evaluateRound(
          roundIndex: 0,
          totalRounds: 5,
          mediaId: 'm1',
          mediaType: MediaType.image,
          ownerPlayerId: ownerId,
          players: players,
          votesByVoterId: stealthVotes,
          roundStartedAtMs: 0,
          effectiveRoundMs: 10000,
        );
        final maxOwnerScore = stealthSummary.scores
            .firstWhere((s) => s.playerId == ownerId)
            .totalDelta;

        // Case 2: everyone guesses p0 right at last millisecond (min non-owner score = 500)
        final allCorrectVotes = <String, VoteRecord>{
          for (var i = 0; i < n; i++)
            'p$i': const VoteRecord(
              voterId: 'pX',
              targetPlayerId: ownerId,
              firstVotedAtMs: 10000,
              lastVotedAtMs: 10000,
            ),
        };
        final allCorrectSummary = ScoringEngine.evaluateRound(
          roundIndex: 0,
          totalRounds: 5,
          mediaId: 'm1',
          mediaType: MediaType.image,
          ownerPlayerId: ownerId,
          players: players,
          votesByVoterId: allCorrectVotes,
          roundStartedAtMs: 0,
          effectiveRoundMs: 10000,
        );
        final minNonOwnerScore = allCorrectSummary.scores
            .firstWhere((s) => s.playerId == 'p1')
            .totalDelta;

        expect(maxOwnerScore, lessThanOrEqualTo(400));
        expect(minNonOwnerScore, greaterThanOrEqualTo(500));
        expect(maxOwnerScore, lessThan(minNonOwnerScore));
      }
    });

    test('wrong guesses and missing votes award 0 points', () {
      final players = _makePlayers(4);
      final summary = ScoringEngine.evaluateRound(
        roundIndex: 0,
        totalRounds: 3,
        mediaId: 'm1',
        mediaType: MediaType.video,
        ownerPlayerId: 'p0',
        players: players,
        votesByVoterId: const {
          'p1': VoteRecord(
            voterId: 'p1',
            targetPlayerId: 'p2',
            firstVotedAtMs: 1000,
            lastVotedAtMs: 1000,
          ),
        },
        roundStartedAtMs: 0,
        effectiveRoundMs: 12000,
      );

      for (final s in summary.scores) {
        expect(s.totalDelta, 0);
        expect(s.isCorrect, isFalse);
      }
    });

    test('rarity strictly decreases as more non-owners guess correctly', () {
      final players = _makePlayers(5); // 4 non-owners
      final scoresByK = <int>[];

      for (var k = 1; k <= 4; k++) {
        final votes = <String, VoteRecord>{
          for (var i = 1; i <= k; i++)
            'p$i': const VoteRecord(
              voterId: 'pX',
              targetPlayerId: 'p0',
              firstVotedAtMs: 5000,
              lastVotedAtMs: 5000,
            ),
        };
        final summary = ScoringEngine.evaluateRound(
          roundIndex: 0,
          totalRounds: 5,
          mediaId: 'm1',
          mediaType: MediaType.image,
          ownerPlayerId: 'p0',
          players: players,
          votesByVoterId: votes,
          roundStartedAtMs: 0,
          effectiveRoundMs: 10000,
        );
        scoresByK.add(
          summary.scores.firstWhere((s) => s.playerId == 'p1').totalDelta,
        );
      }

      for (var i = 0; i < scoresByK.length - 1; i++) {
        expect(scoresByK[i], greaterThan(scoresByK[i + 1]));
      }
    });

    test('awards detect detective, sniper, and phantom correctly', () {
      final players = _makePlayers(3);
      final round1 = RoundSummary(
        roundIndex: 0,
        totalRounds: 2,
        mediaId: 'm1',
        mediaType: MediaType.image,
        ownerPlayerId: 'p0',
        effectiveRoundMs: 10000,
        correctNonOwnerCount: 1,
        totalNonOwnerCount: 2,
        scores: const [
          PlayerRoundScore(
            playerId: 'p0',
            guessedPlayerId: 'p1',
            isCorrect: false,
            isOwnMedia: true,
            basePoints: 0,
            rarityBonus: 0,
            camouflageBonus: 0,
            speedBonus: 0,
            totalDelta: 0,
            newTotalScore: 0,
          ),
          PlayerRoundScore(
            playerId: 'p1',
            guessedPlayerId: 'p0',
            isCorrect: true,
            isOwnMedia: false,
            basePoints: 500,
            rarityBonus: 500,
            camouflageBonus: 0,
            speedBonus: 20,
            totalDelta: 1020,
            newTotalScore: 1020,
          ),
          PlayerRoundScore(
            playerId: 'p2',
            guessedPlayerId: 'p1',
            isCorrect: false,
            isOwnMedia: false,
            basePoints: 0,
            rarityBonus: 0,
            camouflageBonus: 0,
            speedBonus: 0,
            totalDelta: 0,
            newTotalScore: 0,
          ),
        ],
      );

      final round2 = RoundSummary(
        roundIndex: 1,
        totalRounds: 2,
        mediaId: 'm2',
        mediaType: MediaType.image,
        ownerPlayerId: 'p2',
        effectiveRoundMs: 10000,
        correctNonOwnerCount: 0,
        totalNonOwnerCount: 2,
        scores: const [
          PlayerRoundScore(
            playerId: 'p0',
            guessedPlayerId: 'p1',
            isCorrect: false,
            isOwnMedia: false,
            basePoints: 0,
            rarityBonus: 0,
            camouflageBonus: 0,
            speedBonus: 0,
            totalDelta: 0,
            newTotalScore: 0,
          ),
          PlayerRoundScore(
            playerId: 'p1',
            guessedPlayerId: 'p0',
            isCorrect: false,
            isOwnMedia: false,
            basePoints: 0,
            rarityBonus: 0,
            camouflageBonus: 0,
            speedBonus: 0,
            totalDelta: 0,
            newTotalScore: 1020,
          ),
          PlayerRoundScore(
            playerId: 'p2',
            guessedPlayerId: 'p2',
            isCorrect: true,
            isOwnMedia: true,
            basePoints: 250,
            rarityBonus: 0,
            camouflageBonus: 150,
            speedBonus: 0,
            totalDelta: 400,
            newTotalScore: 400,
          ),
        ],
      );

      final awards = ScoringEngine.computeAwards(
        players: players,
        history: [round1, round2],
      );
      expect(awards.any((a) => a.title == 'Meisterdetektiv' && a.playerId == 'p1'), isTrue);
      expect(awards.any((a) => a.title == 'Alleiniger Treffer' && a.playerId == 'p1'), isTrue);
      expect(awards.any((a) => a.title == 'Phantom der Galerie' && a.playerId == 'p2'), isTrue);
    });
  });
}
