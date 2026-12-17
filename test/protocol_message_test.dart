import 'package:flutter_test/flutter_test.dart';
import 'package:photo_roulette/models/game_state.dart';
import 'package:photo_roulette/models/lobby_settings.dart';
import 'package:photo_roulette/models/media_item.dart';
import 'package:photo_roulette/models/player.dart';
import 'package:photo_roulette/models/protocol_message.dart';
import 'package:photo_roulette/utils/german_text.dart';

void main() {
  group('Protocol & Models serialization', () {
    test('LobbySettings clamps ranges and computes video round duration', () {
      const settings = LobbySettings(roundDurationSeconds: 10, totalRounds: 8);
      expect(
        settings.effectiveRoundDurationMs(isVideo: false, videoDurationMs: 0),
        10000,
      );
      expect(
        settings.effectiveRoundDurationMs(isVideo: true, videoDurationMs: 4000),
        10000,
      );
      expect(
        settings.effectiveRoundDurationMs(isVideo: true, videoDurationMs: 18500),
        18500,
      );

      final clamped = LobbySettings.fromJson(const {
        'roundDurationSeconds': 999,
        'totalRounds': 1,
        'includeVideos': false,
      });
      expect(clamped.roundDurationSeconds, LobbySettings.maxRoundDurationSeconds);
      expect(clamped.totalRounds, LobbySettings.minTotalRounds);
      expect(clamped.mediaMode, MediaMode.photosOnly);
      expect(clamped.includeVideos, isFalse);

      final videosOnly = LobbySettings.fromJson(
        const LobbySettings(
          mediaMode: MediaMode.videosOnly,
          enableRevealPreviewAndReactions: false,
        ).toJson(),
      );
      expect(videosOnly.mediaMode, MediaMode.videosOnly);
      expect(videosOnly.mediaMode.allowsPhotos, isFalse);
      expect(videosOnly.mediaMode.allowsVideos, isTrue);
      expect(videosOnly.enableRevealPreviewAndReactions, isFalse);

      // Reveal duration respects 10s minimum or video length when preview is enabled,
      // and 6s compact reveal when disabled.
      expect(
        settings.effectiveRevealDurationMs(isVideo: false, videoDurationMs: 0),
        10000,
      );
      expect(
        settings.effectiveRevealDurationMs(isVideo: true, videoDurationMs: 4000),
        10000,
      );
      expect(
        settings.effectiveRevealDurationMs(isVideo: true, videoDurationMs: 18500),
        18500,
      );
      expect(
        videosOnly.effectiveRevealDurationMs(isVideo: true, videoDurationMs: 18500),
        6000,
      );
    });

    test('germanLobbyName formats German possessives naturally', () {
      expect(germanLobbyName('Sophia'), 'Sophias Lobby');
      expect(germanLobbyName('Lena'), 'Lenas Lobby');
      expect(germanLobbyName('Max'), 'Max’ Lobby');
      expect(germanLobbyName('Lukas'), 'Lukas’ Lobby');
      expect(germanLobbyName('Moritz'), 'Moritz’ Lobby');
      expect(germanLobbyName('   '), 'Photo-Roulette-Lobby');
    });

    test('EmojiReaction round-trip JSON', () {
      const reaction = EmojiReaction(
        id: 'r1',
        roundIndex: 3,
        senderPlayerId: 'p2',
        senderName: 'Lena',
        emoji: '🔥',
        createdAtMs: 123456,
      );
      final parsed = EmojiReaction.fromJson(reaction.toJson());
      expect(parsed.id, 'r1');
      expect(parsed.roundIndex, 3);
      expect(parsed.senderName, 'Lena');
      expect(parsed.emoji, '🔥');
    });

    test('DiscoveredLobby beacon round-trip works', () {
      const lobby = DiscoveredLobby(
        lobbyId: 'abc',
        lobbyName: 'Max Lobby',
        hostName: 'Max',
        hostIp: '192.168.1.44',
        port: 8765,
        playerCount: 3,
        roundCount: 10,
        roundDurationSeconds: 12,
        inGame: false,
        lastSeenMs: 1000,
      );

      final parsed = DiscoveredLobby.tryFromBeaconJson(
        lobby.toBeaconJson(),
        fallbackIp: '10.0.0.2',
        nowMs: 2000,
      );
      expect(parsed, isNotNull);
      expect(parsed!.hostIp, '192.168.1.44');
      expect(parsed.playerCount, 3);
      expect(parsed.roundDurationSeconds, 12);
    });

    test('Player and RoundSummary round-trip JSON', () {
      const player = Player(
        id: 'p1',
        name: 'Anna',
        emoji: '🦊',
        colorValue: 0xFF38BDF8,
        isHost: false,
        isReady: true,
        uploadedMediaCount: 5,
        totalMediaCount: 10,
        totalScore: 1200,
      );
      final roundTripPlayer = Player.fromJson(player.toJson());
      expect(roundTripPlayer.id, 'p1');
      expect(roundTripPlayer.emoji, '🦊');
      expect(roundTripPlayer.totalScore, 1200);

      const summary = RoundSummary(
        roundIndex: 2,
        totalRounds: 10,
        mediaId: 'med_1',
        mediaType: MediaType.video,
        ownerPlayerId: 'p1',
        effectiveRoundMs: 15000,
        scores: [
          PlayerRoundScore(
            playerId: 'p1',
            guessedPlayerId: 'p1',
            isCorrect: true,
            isOwnMedia: true,
            basePoints: 250,
            rarityBonus: 0,
            camouflageBonus: 150,
            speedBonus: 0,
            totalDelta: 400,
            newTotalScore: 1600,
          ),
        ],
        correctNonOwnerCount: 0,
        totalNonOwnerCount: 2,
      );
      final rtSummary = RoundSummary.fromJson(summary.toJson());
      expect(rtSummary.mediaType, MediaType.video);
      expect(rtSummary.effectiveRoundMs, 15000);
      expect(rtSummary.scores.single.totalDelta, 400);
    });
  });
}
