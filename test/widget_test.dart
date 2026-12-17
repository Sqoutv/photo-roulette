import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_roulette/main.dart';
import 'package:photo_roulette/models/game_state.dart';
import 'package:photo_roulette/models/lobby_settings.dart';
import 'package:photo_roulette/models/media_item.dart';
import 'package:photo_roulette/models/player.dart';
import 'package:photo_roulette/screens/game_screen.dart';
import 'package:photo_roulette/screens/join_lobby_screen.dart';
import 'package:photo_roulette/services/game_controller.dart';
import 'package:photo_roulette/services/media_source_service.dart';
import 'package:photo_roulette/widgets/scoring_info_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeMediaSource implements MediaSourceService {
  int _counter = 0;
  MediaMode? lastMediaMode;
  Set<String> lastExcludeAssetIds = const {};

  static final Uint8List _png1x1 = Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
    0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
  ]);

  LocalMediaItem _makeItem({MediaType type = MediaType.image}) {
    _counter++;
    return LocalMediaItem(
      id: 'fake_$_counter',
      type: type,
      durationMs: type == MediaType.video ? 4000 : 0,
      thumbnailBytes: _png1x1,
      assetId: 'asset_$_counter',
    );
  }

  @override
  Future<List<LocalMediaItem>> pickRandomDeck({
    required int count,
    required MediaMode mediaMode,
    Set<String> excludeAssetIds = const {},
  }) async {
    lastMediaMode = mediaMode;
    lastExcludeAssetIds = Set<String>.from(excludeAssetIds);
    return List.generate(
      count,
      (i) => _makeItem(
        type: mediaMode == MediaMode.videosOnly
            ? MediaType.video
            : (mediaMode == MediaMode.mixed && i == 0
                ? MediaType.video
                : MediaType.image),
      ),
    );
  }

  @override
  Future<LocalMediaItem?> pickSingleReplacement({
    required MediaMode mediaMode,
    Set<String> excludeAssetIds = const {},
  }) async =>
      _makeItem(
        type: mediaMode == MediaMode.videosOnly
            ? MediaType.video
            : MediaType.image,
      );

  @override
  Future<PreparedMediaPayload> prepareUploadPayload(LocalMediaItem item) async =>
      PreparedMediaPayload(
        mediaId: item.id,
        type: MediaType.image,
        durationMs: 0,
        ext: 'png',
        bytes: _png1x1,
      );

  @override
  Future<MediaPermissionResult> requestPermission() async =>
      MediaPermissionResult.authorized;
}

class _TestGameController extends GameController {
  _TestGameController({
    required super.gallerySource,
    required super.demoSource,
    required this.tempMediaPath,
  });

  final String tempMediaPath;
  final StreamController<EmojiReaction> _testReactionController =
      StreamController<EmojiReaction>.broadcast();

  @override
  Stream<EmojiReaction> get reactionStream => _testReactionController.stream;

  @override
  void sendReaction(String emoji) {
    final summary = snapshot.lastRoundSummary;
    if (summary == null) return;
    _testReactionController.add(
      EmojiReaction(
        id: 'test_${DateTime.now().microsecondsSinceEpoch}',
        roundIndex: summary.roundIndex,
        senderPlayerId: playerId,
        senderName: playerName.isEmpty ? 'Max' : playerName,
        emoji: emoji,
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  @override
  Future<bool> createAndJoinHostLobby({bool enableLanBeacon = true}) async {
    final hostPlayer = Player(
      id: playerId,
      name: playerName.isEmpty ? 'Max' : playerName,
      emoji: playerEmoji,
      colorValue: playerColorValue,
      isHost: true,
      isReady: true,
      uploadedMediaCount: selectedDeck.length,
      totalMediaCount: selectedDeck.length,
    );
    setTestState(
      isHost: true,
      isUploading: false,
      snapshot: GameStateSnapshot(
        lobbyName: "${hostPlayer.name}'s Lobby",
        phase: GamePhase.lobby,
        players: [hostPlayer],
        settings: const LobbySettings(),
        hostIp: '127.0.0.1',
        hostPort: 8765,
      ),
    );
    return true;
  }

  @override
  Future<void> uploadSelectedDeck() async {
    final updatedPlayers = snapshot.players.map((p) {
      if (p.id == playerId) {
        return p.copyWith(
          uploadedMediaCount: selectedDeck.length,
          totalMediaCount: selectedDeck.length,
          isReady: selectedDeck.isNotEmpty,
        );
      }
      return p;
    }).toList();
    setTestState(
      isUploading: false,
      snapshot: snapshot.copyWith(players: updatedPlayers),
    );
  }

  @override
  void updateHostSettings(LobbySettings settings) {
    final modeChanged = settings.mediaMode != snapshot.settings.mediaMode;
    setTestState(
      snapshot: snapshot.copyWith(
        settings: settings,
        mediaModeRevision: modeChanged
            ? snapshot.mediaModeRevision + 1
            : snapshot.mediaModeRevision,
      ),
    );
  }

  @override
  void addTestBot() {
    const bot = Player(
      id: 'bot_1',
      name: 'Lena (Bot)',
      emoji: '🦊',
      colorValue: 0xFF38BDF8,
      isHost: false,
      isBot: true,
      isReady: true,
    );
    setTestState(
      snapshot: snapshot.copyWith(players: [...snapshot.players, bot]),
    );
  }

  @override
  void startGame() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final roundMs = snapshot.settings.roundDurationSeconds * 1000;
    setTestState(
      snapshot: snapshot.copyWith(
        phase: GamePhase.roundActive,
        activeRound: ActiveRoundInfo(
          roundIndex: 0,
          totalRounds: snapshot.settings.totalRounds,
          mediaId: 'm1',
          mediaUrl: '/media/m1',
          mediaType: MediaType.image,
          videoDurationMs: 0,
          effectiveRoundMs: roundMs,
          startedAtServerMs: now,
          endsAtServerMs: now + roundMs,
          localMediaPath: tempMediaPath,
        ),
      ),
    );
  }

  @override
  void castVote(String targetPlayerId) {
    final active = snapshot.activeRound;
    if (active == null) return;
    setTestState(
      snapshot: snapshot.copyWith(
        activeRound: active.copyWith(
          myVoteTargetId: targetPlayerId,
          votedPlayerIds: {...active.votedPlayerIds, playerId},
        ),
      ),
    );
  }

  void showRevealForTest() {
    final bot = snapshot.players.firstWhere((p) => p.isBot);
    setTestState(
      snapshot: snapshot.copyWith(
        phase: GamePhase.roundReveal,
        lastRoundSummary: RoundSummary(
          roundIndex: 0,
          totalRounds: snapshot.settings.totalRounds,
          mediaId: 'm1',
          mediaType: MediaType.image,
          ownerPlayerId: bot.id,
          effectiveRoundMs: 11000,
          correctNonOwnerCount: 1,
          totalNonOwnerCount: 1,
          scores: [
            PlayerRoundScore(
              playerId: playerId,
              guessedPlayerId: bot.id,
              isCorrect: true,
              isOwnMedia: false,
              basePoints: 500,
              rarityBonus: 250,
              camouflageBonus: 0,
              speedBonus: 40,
              totalDelta: 790,
              newTotalScore: 790,
            ),
            PlayerRoundScore(
              playerId: bot.id,
              guessedPlayerId: playerId,
              isCorrect: false,
              isOwnMedia: true,
              basePoints: 0,
              rarityBonus: 0,
              camouflageBonus: 0,
              speedBonus: 0,
              totalDelta: 0,
              newTotalScore: 0,
            ),
          ],
        ),
      ),
    );
  }

  @override
  void startDiscovery() {}

  @override
  Future<void> stopDiscovery() async {}

  @override
  Future<void> leaveLobby() async {
    setTestState(
      isHost: false,
      isUploading: false,
      snapshot: const GameStateSnapshot(),
    );
  }

  @override
  void dispose() {
    unawaited(_testReactionController.close());
    super.dispose();
  }
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
}

void main() {
  SharedPreferences.setMockInitialValues({});

  testWidgets(
    'Full UI flow: profile -> media prep reroll single/all -> host lobby settings -> voting & vote change -> reveal',
    (WidgetTester tester) async {
      final tempDir =
          Directory.systemTemp.createTempSync('photo_roulette_widget_');
      final sampleImg = File('${tempDir.path}/sample.png');
      sampleImg.writeAsBytesSync(_FakeMediaSource._png1x1);
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final fakeSource = _FakeMediaSource();
      final controller = _TestGameController(
        gallerySource: fakeSource,
        demoSource: fakeSource,
        tempMediaPath: sampleImg.path,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        PhotoRouletteApp(
          controller: controller,
          requestPermissionsOnStart: false,
        ),
      );
      await tester.pumpAndSettle();

      // HomeScreen: enter name & open host LobbyScreen directly
      expect(find.text('Photo Roulette'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('player_name_field')),
        'Max',
      );
      await _tapVisible(tester, find.byKey(const Key('create_lobby_btn')));
      await tester.pumpAndSettle();

      // LobbyScreen: Host adjusts round count, duration & selects Nur Fotos BEFORE selecting media
      expect(find.text('Spielregeln'), findsOneWidget);
      expect(controller.snapshot.settings.totalRounds, 10);

      await _tapVisible(tester, find.byKey(const Key('rounds_inc_btn')));
      await _tapVisible(tester, find.byKey(const Key('duration_inc_btn')));
      await _tapVisible(tester, find.byKey(const Key('mode_photos_btn')));
      await tester.pumpAndSettle();
      expect(controller.snapshot.settings.totalRounds, 11);
      expect(controller.snapshot.settings.roundDurationSeconds, 11);
      expect(controller.snapshot.settings.mediaMode, MediaMode.photosOnly);

      // Select media from Lobby -> MediaPrepScreen loads photos only!
      await _tapVisible(tester, find.byKey(const Key('select_media_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Deine Zufallsauswahl'), findsOneWidget);
      expect(fakeSource.lastMediaMode, MediaMode.photosOnly);
      expect(controller.selectedDeck.length, 10);
      final firstIdBefore = controller.selectedDeck.first.id;
      final secondIdBefore = controller.selectedDeck[1].id;

      // Single card reroll changes only the first card
      await tester.tap(find.byKey(const Key('reroll_card_0')));
      await tester.pumpAndSettle();
      expect(controller.selectedDeck.first.id, isNot(firstIdBefore));
      expect(controller.selectedDeck[1].id, secondIdBefore);

      // Reroll all replaces all cards
      final idsBeforeAll = controller.selectedDeck.map((e) => e.id).toSet();
      await tester.tap(find.byKey(const Key('reroll_all_btn')));
      await tester.pumpAndSettle();
      final idsAfterAll = controller.selectedDeck.map((e) => e.id).toSet();
      expect(idsAfterAll.intersection(idsBeforeAll), isEmpty);

      // Confirm media & return to LobbyScreen
      final confirmedPhotoIds = controller.selectedDeck.map((e) => e.id).toSet();
      await tester.tap(find.byKey(const Key('continue_media_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Spielregeln'), findsOneWidget);

      // Host switches mode to Mix -> existing photos are preserved and review button appears!
      await _tapVisible(tester, find.byKey(const Key('mode_mixed_btn')));
      await tester.pumpAndSettle();
      expect(controller.snapshot.settings.mediaMode, MediaMode.mixed);
      expect(controller.needsDeckReview, isTrue);
      expect(controller.selectedDeck.map((e) => e.id).toSet(), confirmedPhotoIds);
      expect(find.byKey(const Key('review_media_btn')), findsOneWidget);

      // Review & confirm deck
      await _tapVisible(tester, find.byKey(const Key('review_media_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mode_change_notice_banner')), findsOneWidget);
      await tester.tap(find.byKey(const Key('continue_media_btn')));
      await tester.pumpAndSettle();
      expect(controller.needsDeckReview, isFalse);

      // Add a test bot & verify start is blocked if a human guest has no media
      await _tapVisible(tester, find.byKey(const Key('add_bot_btn')));
      await tester.pumpAndSettle();
      expect(controller.snapshot.players.length, 2);

      const guestWithoutMedia = Player(
        id: 'guest_no_media',
        name: 'OhneBild',
        emoji: '🙈',
        colorValue: 0xFFA855F7,
        isHost: false,
        isBot: false,
        isReady: false,
        uploadedMediaCount: 0,
        totalMediaCount: 0,
      );
      controller.setTestState(
        snapshot: controller.snapshot.copyWith(
          players: [...controller.snapshot.players, guestWithoutMedia],
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.canHostStartGame, isFalse);
      expect(find.byKey(const Key('start_blocked_hint')), findsOneWidget);

      // Once the guest completes their media upload & isReady, Host can start!
      controller.setTestState(
        snapshot: controller.snapshot.copyWith(
          players: controller.snapshot.players
              .map(
                (p) => p.id == 'guest_no_media'
                    ? p.copyWith(
                        uploadedMediaCount: 10,
                        totalMediaCount: 10,
                        isReady: true,
                      )
                    : p,
              )
              .toList(),
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.canHostStartGame, isTrue);

      await _tapVisible(tester, find.byKey(const Key('start_game_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(controller.snapshot.phase, GamePhase.roundActive);

      // Fairness: vote counts and voted indicators must stay hidden mid-round
      expect(find.byKey(const Key('secret_vote_label')), findsOneWidget);
      expect(find.byIcon(Icons.how_to_vote_rounded), findsNothing);

      // Vote for self first, then change vote to bot before round ends!
      final bot = controller.snapshot.players.firstWhere((p) => p.isBot);
      await tester.tap(find.byKey(Key('vote_player_${controller.playerId}')));
      await tester.pump();
      expect(
        controller.snapshot.activeRound!.myVoteTargetId,
        controller.playerId,
      );

      await tester.tap(find.byKey(Key('vote_player_${bot.id}')));
      await tester.pump();
      expect(controller.snapshot.activeRound!.myVoteTargetId, bot.id);
      expect(find.byIcon(Icons.how_to_vote_rounded), findsNothing);

      // Reveal phase shows owner, media preview, live emoji reactions & fair breakdown
      controller.showRevealForTest();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('Auflösung'), findsOneWidget);
      expect(find.byKey(const Key('reveal_media_preview_card')), findsOneWidget);
      expect(find.byKey(const Key('react_emoji_🔥')), findsOneWidget);
      await tester.tap(find.byKey(const Key('react_emoji_🔥')));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.text('+790'), findsOneWidget);
      expect(find.text('790 Pkt.'), findsOneWidget);

      // Cleanly unmount widget tree so GameScreen's periodic ticker is disposed
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets('ScoringInfoSheet opens safely on iPhone size and closes via close or Verstanden button',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showScoringInfoSheet(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Faire Punkteformel'), findsOneWidget);
    expect(find.textContaining('500–1050 Pkt.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('close_scoring_sheet_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Faire Punkteformel'), findsNothing);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('scoring_sheet_ok_btn')));
    await tester.pumpAndSettle();
    expect(find.text('Faire Punkteformel'), findsNothing);
  });

  testWidgets('JoinLobbyScreen exposes QR scanner, manual join button + sheet, and refresh button',
      (WidgetTester tester) async {
    final fakeSource = _FakeMediaSource();
    final ctrl = _TestGameController(
      gallerySource: fakeSource,
      demoSource: fakeSource,
      tempMediaPath: '',
    );
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      MaterialApp(home: JoinLobbyScreen(controller: ctrl)),
    );
    await tester.pump();
    expect(find.byKey(const Key('scan_qr_btn')), findsOneWidget);
    expect(find.byKey(const Key('manual_join_btn')), findsOneWidget);
    expect(find.byKey(const Key('refresh_discovery_btn')), findsOneWidget);
    // Manual IP form is hidden until the user taps the manual join button
    expect(find.byKey(const Key('manual_ip_field')), findsNothing);

    await tester.tap(find.byKey(const Key('manual_join_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const Key('manual_ip_field')), findsOneWidget);
    expect(find.byKey(const Key('manual_connect_submit_btn')), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
      'Post-game deckResetRevision auto-selects fresh media excluding previous assets & GameScreen never renders blank',
      (WidgetTester tester) async {
    final fakeSource = _FakeMediaSource();
    final controller = _TestGameController(
      gallerySource: fakeSource,
      demoSource: fakeSource,
      tempMediaPath: '',
    );
    addTearDown(controller.dispose);

    await controller.loadRandomDeck(forceReload: true);
    final initialAssetIds =
        controller.selectedDeck.map((e) => e.assetId).whereType<String>().toSet();
    expect(initialAssetIds.length, 10);

    // Simulate returning to lobby with bumped deckResetRevision
    controller.setTestState(
      isHost: true,
      snapshot: const GameStateSnapshot(
        phase: GamePhase.lobby,
        deckResetRevision: 1,
      ),
    );
    await tester.pumpAndSettle();

    expect(controller.needsFreshDeckAfterGame, isTrue);
    expect(fakeSource.lastExcludeAssetIds, containsAll(initialAssetIds));
    expect(controller.selectedDeck.length, 10);

    // Verify GameScreen shows a recovery view instead of a blank SizedBox.shrink when phase == lobby
    await tester.pumpWidget(
      MaterialApp(home: GameScreen(controller: controller)),
    );
    await tester.pump();
    expect(find.text('Zurück zur Lobby...'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
