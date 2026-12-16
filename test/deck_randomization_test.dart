import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_roulette/models/media_item.dart';
import 'package:photo_roulette/services/host_server.dart';

List<RemoteMediaMeta> _makePlayerMedia(String ownerId, int count) {
  return List.generate(
    count,
    (i) => RemoteMediaMeta(
      mediaId: '${ownerId}_m$i',
      ownerPlayerId: ownerId,
      type: MediaType.image,
      durationMs: 0,
      ext: 'png',
      filePath: '/tmp/${ownerId}_m$i.png',
    ),
  );
}

void main() {
  group('HostServer.buildRandomizedFairDeck', () {
    test('2 players do not strictly alternate A, B, A, B across rounds', () {
      final media = [
        ..._makePlayerMedia('A', 10),
        ..._makePlayerMedia('B', 10),
      ];

      var sawConsecutiveSameOwner = false;
      for (var seed = 0; seed < 10; seed++) {
        final deck = HostServer.buildRandomizedFairDeck(
          eligibleMedia: media,
          desiredRounds: 10,
          random: Random(seed),
        );
        expect(deck.length, 10);

        final countA = deck.where((m) => m.ownerPlayerId == 'A').length;
        final countB = deck.where((m) => m.ownerPlayerId == 'B').length;
        expect(countA, 5);
        expect(countB, 5);

        for (var i = 0; i < deck.length - 1; i++) {
          if (deck[i].ownerPlayerId == deck[i + 1].ownerPlayerId) {
            sawConsecutiveSameOwner = true;
          }
        }
      }

      expect(sawConsecutiveSameOwner, isTrue);
    });

    test('multi-cycle decks remain fair and avoid back-to-back duplicate mediaId',
        () {
      final media = [
        ..._makePlayerMedia('A', 2),
        ..._makePlayerMedia('B', 2),
        ..._makePlayerMedia('C', 2),
      ];

      for (var seed = 0; seed < 20; seed++) {
        final deck = HostServer.buildRandomizedFairDeck(
          eligibleMedia: media,
          desiredRounds: 12,
          random: Random(seed),
        );
        expect(deck.length, 12);
        expect(deck.where((m) => m.ownerPlayerId == 'A').length, 4);
        expect(deck.where((m) => m.ownerPlayerId == 'B').length, 4);
        expect(deck.where((m) => m.ownerPlayerId == 'C').length, 4);

        for (var i = 0; i < deck.length - 1; i++) {
          expect(
            deck[i].mediaId,
            isNot(deck[i + 1].mediaId),
            reason: 'Seed $seed repeated ${deck[i].mediaId} back-to-back',
          );
        }
      }
    });
  });
}
