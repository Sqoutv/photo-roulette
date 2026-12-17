import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_roulette/models/game_state.dart';
import 'package:photo_roulette/models/lobby_settings.dart';
import 'package:photo_roulette/models/media_item.dart';
import 'package:photo_roulette/models/protocol_message.dart';
import 'package:photo_roulette/services/game_client.dart';
import 'package:photo_roulette/services/host_server.dart';
import 'package:photo_roulette/services/media_source_service.dart';

class _TestFileMediaSource implements MediaSourceService {
  _TestFileMediaSource(this.itemsById, this.filesById);

  final Map<String, LocalMediaItem> itemsById;
  final Map<String, File> filesById;

  @override
  Future<List<LocalMediaItem>> pickRandomDeck({
    required int count,
    required MediaMode mediaMode,
    Set<String> excludeAssetIds = const {},
  }) async =>
      itemsById.values.where((e) => mediaMode.accepts(e.type)).take(count).toList();

  @override
  Future<LocalMediaItem?> pickSingleReplacement({
    required MediaMode mediaMode,
    Set<String> excludeAssetIds = const {},
  }) async =>
      null;

  @override
  Future<PreparedMediaPayload> prepareUploadPayload(LocalMediaItem item) async {
    final file = filesById[item.id]!;
    return PreparedMediaPayload(
      mediaId: item.id,
      type: item.type,
      durationMs: item.durationMs,
      ext: item.isVideo ? 'mp4' : 'png',
      filePath: file.path,
    );
  }

  @override
  Future<MediaPermissionResult> requestPermission() async =>
      MediaPermissionResult.authorized;
}

Future<void> _waitUntil(
  bool Function() predicate, {
  String label = '',
  Duration timeout = const Duration(seconds: 6),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!predicate()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('Condition [$label] not met within $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}

void main() {
  test(
    'End-to-end LAN session: HTTP Range, video duration rule, vote changing, 2s all-voted countdown & fair reveal',
    () async {
      final tempDir =
          await Directory.systemTemp.createTemp('photo_roulette_int_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final demoPhoto = File('assets/demo/demo_photo_1.png');
      final demoVideoShort = File('assets/demo/demo_video_short.mp4');
      final demoVideoLong = File('assets/demo/demo_video_long.mp4');
      expect(await demoPhoto.exists(), isTrue);
      expect(await demoVideoShort.exists(), isTrue);
      expect(await demoVideoLong.exists(), isTrue);

      // Use 600ms lockCountdown so the test runs fast while verifying exact shortening behavior!
      final server = HostServer(
        lockCountdownMs: 600,
        prepareTimeoutMs: 2500,
        revealAutoAdvanceMs: 6000,
      );
      await server.start(
        hostPlayerId: 'host_1',
        hostName: 'Host',
        lobbyName: 'Test Lobby',
        preferredPort: 0,
        enableLanBeacon: false,
        storageBaseDir: tempDir,
      );
      addTearDown(server.stop);

      final c1 = GameClient(cacheBaseDir: tempDir);
      final c2 = GameClient(cacheBaseDir: tempDir);
      final c3 = GameClient(cacheBaseDir: tempDir);
      addTearDown(() async {
        await c1.dispose();
        await c2.dispose();
        await c3.dispose();
      });

      await c1.connect(
        hostIp: '127.0.0.1',
        port: server.port,
        playerId: 'host_1',
        name: 'Host',
        emoji: '📸',
        colorValue: 0xFFFF4D6D,
        totalMediaCount: 1,
      );
      await c2.connect(
        hostIp: '127.0.0.1',
        port: server.port,
        playerId: 'guest_2',
        name: 'Lena',
        emoji: '🦊',
        colorValue: 0xFF38BDF8,
        totalMediaCount: 1,
      );
      await c3.connect(
        hostIp: '127.0.0.1',
        port: server.port,
        playerId: 'guest_3',
        name: 'Jonas',
        emoji: '🚀',
        colorValue: 0xFF22C55E,
        totalMediaCount: 1,
      );

      await _waitUntil(() => c1.state.players.length == 3);

      // Upload 1 PNG photo (host_1), 1 short 4s video (guest_2), 1 long 12s video (guest_3)
      final item1 = LocalMediaItem(
        id: 'm_photo',
        type: MediaType.image,
        durationMs: 0,
        thumbnailBytes: Uint8List(0),
      );
      final item1C2 = LocalMediaItem(
        id: 'm_photo_c2',
        type: MediaType.image,
        durationMs: 0,
        thumbnailBytes: Uint8List(0),
      );
      final item1C3 = LocalMediaItem(
        id: 'm_photo_c3',
        type: MediaType.image,
        durationMs: 0,
        thumbnailBytes: Uint8List(0),
      );
      final item2 = LocalMediaItem(
        id: 'm_vid_short',
        type: MediaType.video,
        durationMs: 4000,
        thumbnailBytes: Uint8List(0),
      );
      final item2C1 = LocalMediaItem(
        id: 'm_vid_short_c1',
        type: MediaType.video,
        durationMs: 4000,
        thumbnailBytes: Uint8List(0),
      );
      final item3 = LocalMediaItem(
        id: 'm_vid_long',
        type: MediaType.video,
        durationMs: 12000,
        thumbnailBytes: Uint8List(0),
      );

      final source = _TestFileMediaSource(
        {
          item1.id: item1,
          item1C2.id: item1C2,
          item1C3.id: item1C3,
          item2.id: item2,
          item2C1.id: item2C1,
          item3.id: item3,
        },
        {
          item1.id: demoPhoto,
          item1C2.id: demoPhoto,
          item1C3.id: demoPhoto,
          item2.id: demoVideoShort,
          item2C1.id: demoVideoShort,
          item3.id: demoVideoLong,
        },
      );

      final errors = <String>[];
      final errSub = c1.errorStream.listen(errors.add);
      addTearDown(errSub.cancel);

      await c1.uploadMediaList(items: [item1], source: source);
      await c2.uploadMediaList(items: [item2], source: source);

      // c3 has NOT uploaded any media yet -> starting MUST fail!
      await _waitUntil(() => c1.state.players.firstWhere((p) => p.id == 'guest_2').isReady);
      c1.startGame();
      await _waitUntil(() => errors.isNotEmpty);
      expect(errors.last, contains('Jonas'));
      expect(server.phase, GamePhase.lobby);

      // Even if c3 tries to spoof playerReady with 0 uploaded media, server blocks it!
      c3.setReady(isReady: true, totalMediaCount: 1);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        server.players.firstWhere((p) => p.id == 'guest_3').isReady,
        isFalse,
      );

      await c3.uploadMediaList(items: [item3], source: source);
      await _waitUntil(
        () =>
            server.totalUploadedMediaCount == 3 &&
            server.players.every((p) => p.isReady),
      );

      // Verify HTTP Range (206 Partial Content) on uploaded video
      final httpClient = HttpClient();
      final rangeReq =
          await httpClient.get('127.0.0.1', server.port, '/media/m_vid_short');
      rangeReq.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1023');
      final rangeResp = await rangeReq.close();
      expect(rangeResp.statusCode, HttpStatus.partialContent);
      expect(
        rangeResp.headers.value(HttpHeaders.contentRangeHeader),
        startsWith('bytes 0-1023/'),
      );
      final rangeBytes = await rangeResp.fold<int>(0, (a, b) => a + b.length);
      expect(rangeBytes, 1024);
      httpClient.close(force: true);

      // Verify GET /health returns valid DiscoveredLobby beacon JSON
      final healthHttp = HttpClient();
      final healthReq =
          await healthHttp.get('127.0.0.1', server.port, '/health');
      final healthResp = await healthReq.close();
      expect(healthResp.statusCode, HttpStatus.ok);
      final healthMap =
          jsonDecode(await utf8.decodeStream(healthResp)) as Map<String, dynamic>;
      final parsedHealthLobby = DiscoveredLobby.tryFromBeaconJson(
        healthMap,
        fallbackIp: '127.0.0.1',
        nowMs: DateTime.now().millisecondsSinceEpoch,
      );
      expect(parsedHealthLobby, isNotNull);
      expect(parsedHealthLobby!.lobbyName, 'Test Lobby');
      healthHttp.close(force: true);

      // Host configures 3 rounds with minimum round duration 6s in mixed mode
      c1.updateSettings(
        const LobbySettings(
          totalRounds: 3,
          roundDurationSeconds: 6,
          mediaMode: MediaMode.mixed,
        ),
      );
      await _waitUntil(() => c2.state.settings.totalRounds == 3);
      expect(c2.state.settings.roundDurationSeconds, 6);

      final c1Reactions = <EmojiReaction>[];
      final reactSub = c1.reactionStream.listen(c1Reactions.add);
      addTearDown(reactSub.cancel);

      c1.startGame();

      // Play all 3 rounds and track effective durations, hidden votes, live reactions & scoring
      final observedDurationsByMediaId = <String, int>{};

      for (var roundIdx = 0; roundIdx < 3; roundIdx++) {
        await _waitUntil(
          () =>
              c1.state.phase == GamePhase.roundActive &&
              c1.state.activeRound?.roundIndex == roundIdx &&
              c2.state.phase == GamePhase.roundActive &&
              c3.state.phase == GamePhase.roundActive,
        );

        final active = c1.state.activeRound!;
        observedDurationsByMediaId[active.mediaId] = active.effectiveRoundMs;

        // Verify downloaded local file exists on client
        expect(active.localMediaPath, isNotNull);
        expect(await File(active.localMediaPath!).exists(), isTrue);

        // Players cast votes and c2 changes their vote; clients MUST NOT see who voted!
        c1.castVote(roundIndex: roundIdx, targetPlayerId: 'host_1');
        c2.castVote(roundIndex: roundIdx, targetPlayerId: 'guest_3');
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(c1.state.activeRound!.votedPlayerIds, isEmpty);
        expect(c2.state.activeRound!.votedPlayerIds, isEmpty);
        expect(c3.state.activeRound!.votedPlayerIds, isEmpty);

        // c2 changes vote to host_1 before c3 votes
        c2.castVote(roundIndex: roundIdx, targetPlayerId: 'host_1');
        expect(c1.state.activeRound!.lockCountdownActive, isFalse);

        // c3 votes -> triggers lockCountdownActive (still without leaking votedPlayerIds)!
        final allVotedAt = DateTime.now();
        c3.castVote(roundIndex: roundIdx, targetPlayerId: 'guest_2');

        await _waitUntil(() => c1.state.activeRound?.lockCountdownActive == true);
        expect(c1.state.activeRound!.votedPlayerIds, isEmpty);
        // Even if c3 changes vote during the lock countdown, round ends on schedule!
        c3.castVote(roundIndex: roundIdx, targetPlayerId: 'guest_3');

        await _waitUntil(
          () =>
              c1.state.phase == GamePhase.roundReveal &&
              c1.state.lastRoundSummary?.roundIndex == roundIdx,
        );
        final elapsedAfterAllVoted = DateTime.now().difference(allVotedAt);
        expect(elapsedAfterAllVoted.inMilliseconds, greaterThanOrEqualTo(500));
        expect(elapsedAfterAllVoted.inMilliseconds, lessThan(2500));

        // Send a live emoji reaction during roundReveal and verify broadcast
        final reactionsBefore = c1Reactions.length;
        c2.sendReaction(roundIndex: roundIdx, emoji: '🔥');
        await _waitUntil(() => c1Reactions.length > reactionsBefore);
        expect(c1Reactions.last.emoji, '🔥');
        expect(c1Reactions.last.roundIndex, roundIdx);
        expect(c1Reactions.last.senderName, 'Lena');

        // Verify c2's changed vote (host_1) was recorded
        final summary = c1.state.lastRoundSummary!;
        final c2RoundScore =
            summary.scores.firstWhere((s) => s.playerId == 'guest_2');
        expect(c2RoundScore.guessedPlayerId, 'host_1');

        c1.nextRound();
      }

      // Check video duration minimum rule across all 3 media types:
      expect(observedDurationsByMediaId['m_photo'], 6000);
      expect(observedDurationsByMediaId['m_vid_short'], 6000); // 4s video -> min 6s
      expect(observedDurationsByMediaId['m_vid_long'], 12000); // 12s video -> 12s

      await _waitUntil(() => c1.state.phase == GamePhase.gameOver);
      expect(c1.state.players.length, 3);
      // host_1's round had c2 voting for host_1 (sole non-owner right) -> c2 has >0 score
      final guest2 = c1.state.players.firstWhere((p) => p.id == 'guest_2');
      expect(guest2.totalScore, greaterThanOrEqualTo(1000));

      // Return to lobby: MUST purge all previous media, bump deckResetRevision,
      // and reset all human players so fresh media are selected next round.
      final deckRevBefore = c1.state.deckResetRevision;
      c1.returnToLobby();
      await _waitUntil(() => c1.state.phase == GamePhase.lobby);
      expect(server.totalUploadedMediaCount, 0);
      expect(c1.state.deckResetRevision, greaterThan(deckRevBefore));
      expect(c2.state.deckResetRevision, greaterThan(deckRevBefore));
      expect(c1.state.players.every((p) => !p.isReady && p.uploadedMediaCount == 0), isTrue);

      // Upload mixed media, then verify Host MediaMode.photosOnly purges uploaded videos
      // while keeping uploaded photos, resets human isReady, and bumps mode revision.
      await c1.uploadMediaList(items: [item1], source: source);
      await c2.uploadMediaList(items: [item2], source: source);
      await c3.uploadMediaList(items: [item3], source: source);
      await _waitUntil(() => server.totalUploadedMediaCount == 3);

      final revBeforeSwitch = c1.state.mediaModeRevision;
      c1.updateSettings(
        const LobbySettings(
          totalRounds: 3,
          roundDurationSeconds: 5,
          mediaMode: MediaMode.photosOnly,
        ),
      );
      await _waitUntil(
        () =>
            c2.state.settings.mediaMode == MediaMode.photosOnly &&
            c2.state.mediaModeRevision > revBeforeSwitch,
      );
      // Human ready was reset on mode switch, and only the 1 photo remains on server
      expect(
        c1.state.players.firstWhere((p) => p.id == 'guest_2').isReady,
        isFalse,
      );
      expect(server.totalUploadedMediaCount, 1);

      // Starting before c2 & c3 upload photos for photosOnly MUST fail!
      final errCountBeforePhotos = errors.length;
      c1.startGame();
      await _waitUntil(() => errors.length > errCountBeforePhotos);
      expect(server.phase, GamePhase.lobby);

      // Now c1, c2 & c3 upload photos and mark ready
      await c1.uploadMediaList(items: [item1], source: source);
      await c2.uploadMediaList(items: [item1C2], source: source);
      await c3.uploadMediaList(items: [item1C3], source: source);
      await _waitUntil(
        () =>
            server.totalUploadedMediaCount == 3 &&
            server.players.every((p) => p.isReady),
      );

      c1.startGame();

      for (var r = 0; r < 3; r++) {
        await _waitUntil(
          () =>
              c1.state.phase == GamePhase.roundActive &&
              c1.state.activeRound?.roundIndex == r,
          label: 'photosOnly roundActive r=$r (phase=${c1.state.phase}, idx=${c1.state.activeRound?.roundIndex})',
        );
        expect(c1.state.activeRound!.mediaType, MediaType.image);
        c1.castVote(roundIndex: r, targetPlayerId: 'host_1');
        c2.castVote(roundIndex: r, targetPlayerId: 'host_1');
        c3.castVote(roundIndex: r, targetPlayerId: 'host_1');
        await _waitUntil(
          () =>
              c1.state.phase == GamePhase.roundReveal &&
              c1.state.lastRoundSummary?.roundIndex == r,
          label: 'photosOnly roundReveal r=$r (phase=${c1.state.phase})',
        );
        c1.nextRound();
      }
      await _waitUntil(
        () => c1.state.phase == GamePhase.gameOver,
        label: 'photosOnly gameOver (phase=${c1.state.phase})',
      );

      // Re-upload videos for ALL 3 human players and verify MediaMode.videosOnly plays strictly videos!
      c1.returnToLobby();
      await _waitUntil(
        () => c1.state.phase == GamePhase.lobby,
        label: 'returnToLobby 2 (phase=${c1.state.phase})',
      );
      c1.updateSettings(
        const LobbySettings(
          totalRounds: 3,
          roundDurationSeconds: 5,
          mediaMode: MediaMode.videosOnly,
        ),
      );
      await _waitUntil(
        () => c2.state.settings.mediaMode == MediaMode.videosOnly,
        label: 'videosOnly settings (mode=${c2.state.settings.mediaMode})',
      );

      await c1.uploadMediaList(items: [item2C1], source: source);
      await c2.uploadMediaList(items: [item2], source: source);
      await c3.uploadMediaList(items: [item3], source: source);
      await _waitUntil(
        () =>
            server.totalUploadedMediaCount == 3 &&
            server.players.every((p) => p.isReady),
      );

      c1.startGame();
      for (var r = 0; r < 3; r++) {
        await _waitUntil(
          () =>
              c1.state.phase == GamePhase.roundActive &&
              c1.state.activeRound?.roundIndex == r,
          label: 'videosOnly roundActive r=$r (phase=${c1.state.phase}, idx=${c1.state.activeRound?.roundIndex})',
        );
        expect(c1.state.activeRound!.mediaType, MediaType.video);
        c1.castVote(roundIndex: r, targetPlayerId: 'guest_2');
        c2.castVote(roundIndex: r, targetPlayerId: 'guest_2');
        c3.castVote(roundIndex: r, targetPlayerId: 'guest_2');
        await _waitUntil(
          () =>
              c1.state.phase == GamePhase.roundReveal &&
              c1.state.lastRoundSummary?.roundIndex == r,
          label: 'videosOnly roundReveal r=$r (phase=${c1.state.phase})',
        );
        c1.nextRound();
      }
      await _waitUntil(
        () => c1.state.phase == GamePhase.gameOver,
        label: 'videosOnly gameOver (phase=${c1.state.phase})',
      );
    },
  );

  test(
    'Unresponsive client is kicked on startGame and reveal uses 10s / video duration',
    () async {
      final tempDir =
          await Directory.systemTemp.createTemp('photo_roulette_kick_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final demoPhoto = File('assets/demo/demo_photo_1.png');
      final server = HostServer(
        lockCountdownMs: 400,
        prepareTimeoutMs: 2000,
        startLivenessTimeoutMs: 450,
      );
      await server.start(
        hostPlayerId: 'host_1',
        hostName: 'Max',
        lobbyName: 'Max’ Lobby',
        preferredPort: 0,
        enableLanBeacon: false,
        storageBaseDir: tempDir,
      );
      addTearDown(server.stop);

      final hostClient = GameClient(cacheBaseDir: tempDir);
      addTearDown(hostClient.dispose);
      await hostClient.connect(
        hostIp: '127.0.0.1',
        port: server.port,
        playerId: 'host_1',
        name: 'Max',
        emoji: '📸',
        colorValue: 0xFFFF4D6D,
        totalMediaCount: 1,
      );

      final notices = <String>[];
      final noticeSub = hostClient.noticeStream.listen(notices.add);
      addTearDown(noticeSub.cancel);

      final item1 = LocalMediaItem(
        id: 'm_host_kick_test',
        type: MediaType.image,
        durationMs: 0,
        thumbnailBytes: Uint8List(0),
      );
      final source = _TestFileMediaSource(
        {item1.id: item1},
        {item1.id: demoPhoto},
      );
      await hostClient.uploadMediaList(items: [item1], source: source);

      // Connect a raw WebSocket client that ignores livenessCheck messages
      final silentWs =
          await WebSocket.connect('ws://127.0.0.1:${server.port}/ws');
      addTearDown(() async {
        try {
          await silentWs.close();
        } catch (_) {}
      });
      silentWs.add(
        jsonEncode(
          const ProtocolMessage(
            type: MessageTypes.join,
            payload: {
              'playerId': 'silent_ghost',
              'name': 'Geist',
              'emoji': '👻',
              'colorValue': 0xFFA855F7,
              'totalMediaCount': 0,
            },
          ).toJson(),
        ),
      );

      await _waitUntil(() => server.players.length == 2);
      // Add a test bot so the game can start after the unresponsive guest is kicked
      server.addBotPlayer(name: 'Bot-Lena');
      await _waitUntil(() => server.players.length == 3);

      hostClient.startGame();

      await _waitUntil(
        () =>
            notices.isNotEmpty &&
            server.phase != GamePhase.lobby &&
            !server.players.any((p) => p.id == 'silent_ghost'),
        label: 'silent client kicked & game started',
      );
      expect(notices.last, contains('Geist'));

      // Finish the first round and verify default 10s reveal duration is scheduled
      await _waitUntil(() => hostClient.state.phase == GamePhase.roundActive);
      hostClient.castVote(roundIndex: 0, targetPlayerId: 'host_1');
      await _waitUntil(() => hostClient.state.phase == GamePhase.roundReveal);

      final endsAt = hostClient.state.revealAutoAdvanceEndsAtServerMs!;
      final remainingMs = endsAt - hostClient.estimatedServerNowMs;
      expect(remainingMs, greaterThanOrEqualTo(8500));
      expect(remainingMs, lessThanOrEqualTo(10500));
    },
  );
}
