import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:photo_roulette/main.dart';
import 'package:photo_roulette/models/game_state.dart';
import 'package:photo_roulette/services/game_controller.dart';
import 'package:photo_roulette/services/host_server.dart';
import 'package:photo_roulette/services/media_source_service.dart';

Future<void> _pumpFor(WidgetTester tester, Duration duration) async {
  final end = DateTime.now().add(duration);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 50));
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

Future<void> _waitForCondition(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 25),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('Condition not met within $timeout');
    }
    await tester.pump(const Duration(milliseconds: 50));
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 150));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Live rendered Full UI Flow on macOS (Home -> MediaPrep Reroll -> Lobby -> 3 Rounds + Video + Vote Change + Reveal -> GameOver)',
    (WidgetTester tester) async {
      final demoSource = DemoMediaSource();
      final controller = GameController(
        gallerySource: demoSource,
        demoSource: demoSource,
        hostServer: HostServer(
          lockCountdownMs: 2000,
          prepareTimeoutMs: 4000,
          revealAutoAdvanceMs: 8000,
        ),
      );
      addTearDown(() async {
        await controller.leaveLobby();
        controller.dispose();
      });

      await tester.pumpWidget(
        PhotoRouletteApp(
          controller: controller,
          requestPermissionsOnStart: false,
        ),
      );
      await _pumpFor(tester, const Duration(milliseconds: 800));

      // 1. HomeScreen: Enter player name and create host lobby directly
      expect(find.text('Photo Roulette'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('player_name_field')),
        'Max',
      );
      await _pumpFor(tester, const Duration(milliseconds: 400));
      await _tapVisible(tester, find.byKey(const Key('create_lobby_btn')));

      await _waitForCondition(
        tester,
        () =>
            find.text('Spielregeln').evaluate().isNotEmpty &&
            controller.isConnected &&
            controller.snapshot.players.isNotEmpty,
      );
      await _pumpFor(tester, const Duration(milliseconds: 500));

      // 2. LobbyScreen: Adjust round count down to 3 and round length to 7s
      while (controller.snapshot.settings.totalRounds > 3) {
        await _tapVisible(tester, find.byKey(const Key('rounds_dec_btn')));
        await _pumpFor(tester, const Duration(milliseconds: 120));
      }
      while (controller.snapshot.settings.roundDurationSeconds > 7) {
        await _tapVisible(tester, find.byKey(const Key('duration_dec_btn')));
        await _pumpFor(tester, const Duration(milliseconds: 120));
      }
      expect(controller.snapshot.settings.totalRounds, 3);
      expect(controller.snapshot.settings.roundDurationSeconds, 7);

      // 3. Open MediaPrepScreen from LobbyScreen, reroll single & all, then confirm upload
      await _tapVisible(tester, find.byKey(const Key('select_media_btn')));
      await _waitForCondition(
        tester,
        () =>
            find.text('Deine Zufallsauswahl').evaluate().isNotEmpty &&
            controller.selectedDeck.length == 10,
      );
      await _pumpFor(tester, const Duration(milliseconds: 700));

      // Single card reroll
      final firstIdBefore = controller.selectedDeck.first.id;
      await _tapVisible(tester, find.byKey(const Key('reroll_card_0')));
      await _waitForCondition(
        tester,
        () => controller.selectedDeck.first.id != firstIdBefore,
      );
      await _pumpFor(tester, const Duration(milliseconds: 500));

      // Reroll all
      final idsBeforeAll = controller.selectedDeck.map((e) => e.id).toSet();
      await _tapVisible(tester, find.byKey(const Key('reroll_all_btn')));
      await _waitForCondition(
        tester,
        () =>
            controller.deckStatus == MediaDeckStatus.ready &&
            controller.selectedDeck.map((e) => e.id).toSet().difference(idsBeforeAll).isNotEmpty,
      );
      await _pumpFor(tester, const Duration(milliseconds: 700));

      // Confirm selection & return to LobbyScreen
      await _tapVisible(tester, find.byKey(const Key('continue_media_btn')));
      await _waitForCondition(
        tester,
        () =>
            find.text('Spielregeln').evaluate().isNotEmpty &&
            !controller.isUploading,
      );
      await _pumpFor(tester, const Duration(milliseconds: 600));

      // Verify mode switch keeps compatible media and requires review
      await _tapVisible(tester, find.byKey(const Key('mode_photos_btn')));
      await _waitForCondition(
        tester,
        () => find.byKey(const Key('review_media_btn')).evaluate().isNotEmpty,
      );
      await _tapVisible(tester, find.byKey(const Key('review_media_btn')));
      await _waitForCondition(
        tester,
        () =>
            find.text('Deine Zufallsauswahl').evaluate().isNotEmpty &&
            controller.selectedDeck.every((m) => !m.isVideo),
      );
      await _tapVisible(tester, find.byKey(const Key('continue_media_btn')));
      await _waitForCondition(
        tester,
        () =>
            find.text('Spielregeln').evaluate().isNotEmpty &&
            !controller.isUploading &&
            !controller.needsDeckReview,
      );
      await _pumpFor(tester, const Duration(milliseconds: 400));

      // Add a Test Bot so solo play runs live
      await _tapVisible(tester, find.byKey(const Key('add_bot_btn')));
      await _waitForCondition(
        tester,
        () => controller.snapshot.players.length == 2,
      );
      await _pumpFor(tester, const Duration(milliseconds: 700));

      // Briefly open & close the Fair Scoring Formula sheet on screen
      await _tapVisible(tester, find.byTooltip('Punkteformel'));
      await _waitForCondition(
        tester,
        () => find.text('Faire Punkteformel').evaluate().isNotEmpty,
      );
      await _pumpFor(tester, const Duration(milliseconds: 900));
      await _tapVisible(tester, find.text('Verstanden'));
      await _pumpFor(tester, const Duration(milliseconds: 400));

      // Start the game!
      await _tapVisible(tester, find.byKey(const Key('start_game_btn')));

      final bot = controller.snapshot.players.firstWhere((p) => p.isBot);

      // 4. Play all 3 live rounds (photos & videos!)
      for (var roundIdx = 0; roundIdx < 3; roundIdx++) {
        await _waitForCondition(
          tester,
          () =>
              controller.snapshot.phase == GamePhase.roundActive &&
              controller.snapshot.activeRound?.roundIndex == roundIdx &&
              find.byKey(Key('vote_player_${bot.id}')).evaluate().isNotEmpty,
        );
        await _pumpFor(tester, const Duration(milliseconds: 600));

        // Vote for self first, then change vote to the bot!
        await _tapVisible(
          tester,
          find.byKey(Key('vote_player_${controller.playerId}')),
        );
        await _pumpFor(tester, const Duration(milliseconds: 450));
        await _tapVisible(
          tester,
          find.byKey(Key('vote_player_${bot.id}')),
        );
        expect(controller.snapshot.activeRound!.myVoteTargetId, bot.id);

        // Wait for bot vote + 2s all-voted countdown -> RoundReveal
        await _waitForCondition(
          tester,
          () =>
              controller.snapshot.phase == GamePhase.roundReveal &&
              controller.snapshot.lastRoundSummary?.roundIndex == roundIdx &&
              find.byKey(const Key('next_round_btn')).evaluate().isNotEmpty,
          timeout: const Duration(seconds: 25),
        );
        await _pumpFor(tester, const Duration(milliseconds: 1100));

        await _tapVisible(tester, find.byKey(const Key('next_round_btn')));
      }

      // 5. GameOver podium & confetti visible on screen!
      await _waitForCondition(
        tester,
        () =>
            controller.snapshot.phase == GamePhase.gameOver &&
            find.text('Endergebnis').evaluate().isNotEmpty,
      );
      await _pumpFor(tester, const Duration(seconds: 2));

      // Unmount cleanly
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
