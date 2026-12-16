import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/game_state.dart';
import '../models/lobby_settings.dart';
import '../models/media_item.dart';
import '../models/player.dart';
import '../models/protocol_message.dart';
import 'media_source_service.dart';

class GameClient {
  GameClient({this._cacheBaseDir});

  final Directory? _cacheBaseDir;

  WebSocket? _socket;
  HttpClient? _httpClient;
  Directory? _cacheDir;
  Timer? _pingTimer;

  String? _hostIp;
  int? _hostPort;
  String? _myPlayerId;
  int _serverOffsetMs = 0;

  GameStateSnapshot _state = const GameStateSnapshot();
  final StreamController<GameStateSnapshot> _stateController =
      StreamController<GameStateSnapshot>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();

  GameStateSnapshot get state => _state;
  Stream<GameStateSnapshot> get stateStream => _stateController.stream;
  Stream<String> get errorStream => _errorController.stream;
  bool get isConnected => _socket != null;
  int get serverOffsetMs => _serverOffsetMs;
  int get estimatedServerNowMs =>
      DateTime.now().millisecondsSinceEpoch + _serverOffsetMs;

  Future<void> connect({
    required String hostIp,
    required int port,
    required String playerId,
    required String name,
    required String emoji,
    required int colorValue,
    required int totalMediaCount,
  }) async {
    await disconnect();

    _hostIp = hostIp;
    _hostPort = port;
    _myPlayerId = playerId;

    final baseDir = _cacheBaseDir ?? await getTemporaryDirectory();
    _cacheDir = Directory('${baseDir.path}/photo_roulette_client_$playerId');
    await _cacheDir!.create(recursive: true);

    _httpClient = HttpClient()..connectionTimeout = const Duration(seconds: 6);

    final wsUrl = 'ws://$hostIp:$port/ws';
    _socket = await WebSocket.connect(wsUrl).timeout(const Duration(seconds: 6));

    _socket!.listen(
      (dynamic raw) {
        if (raw is! String) return;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is! Map<String, dynamic>) return;
          _handleMessage(ProtocolMessage.fromJson(decoded));
        } catch (e) {
          debugPrint('Client JSON Fehler: $e');
        }
      },
      onDone: () {
        _pingTimer?.cancel();
        _socket = null;
        if (!_errorController.isClosed) {
          _errorController.add('Verbindung zur Lobby getrennt.');
        }
      },
      onError: (Object e) {
        _pingTimer?.cancel();
        _socket = null;
        if (!_errorController.isClosed) {
          _errorController.add('Netzwerkfehler: $e');
        }
      },
    );

    _send(
      ProtocolMessage(
        type: MessageTypes.join,
        payload: {
          'playerId': playerId,
          'name': name,
          'emoji': emoji,
          'colorValue': colorValue,
          'totalMediaCount': totalMediaCount,
        },
      ),
    );

    _sendPing();
    _pingTimer = Timer.periodic(const Duration(seconds: 5), (_) => _sendPing());
  }

  Future<void> disconnect() async {
    _pingTimer?.cancel();
    _pingTimer = null;
    try {
      await _socket?.close();
    } catch (_) {}
    _socket = null;
    _httpClient?.close(force: true);
    _httpClient = null;
    _state = const GameStateSnapshot();

    final dir = _cacheDir;
    _cacheDir = null;
    if (dir != null && await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<void> clearUploadedMedia() async {
    final ip = _hostIp;
    final port = _hostPort;
    final pid = _myPlayerId;
    final client = _httpClient;
    if (ip == null || port == null || pid == null || client == null) return;

    final req = await client.post(ip, port, '/clear-media');
    req.headers.set('x-player-id', pid);
    final resp = await req.close();
    await resp.drain<void>();
  }

  Future<void> uploadMediaList({
    required List<LocalMediaItem> items,
    required MediaSourceService source,
    void Function(int completed, int total)? onProgress,
  }) async {
    final ip = _hostIp;
    final port = _hostPort;
    final pid = _myPlayerId;
    final client = _httpClient;
    if (ip == null || port == null || pid == null || client == null) {
      throw StateError('Nicht mit Lobby verbunden');
    }

    setReady(isReady: false, totalMediaCount: items.length);
    await clearUploadedMedia();
    if (items.isEmpty) {
      onProgress?.call(0, 0);
      return;
    }

    var completed = 0;
    const concurrency = 2;
    for (var i = 0; i < items.length; i += concurrency) {
      final chunk = items.sublist(i, (i + concurrency).clamp(0, items.length));
      await Future.wait(
        chunk.map((item) async {
          final payload = await source.prepareUploadPayload(item);
          await _uploadSingle(ip: ip, port: port, playerId: pid, payload: payload);
          completed++;
          onProgress?.call(completed, items.length);
        }),
      );
    }
    setReady(isReady: true, totalMediaCount: items.length);
  }

  Future<void> _uploadSingle({
    required String ip,
    required int port,
    required String playerId,
    required PreparedMediaPayload payload,
  }) async {
    final client = _httpClient!;
    final req = await client.post(ip, port, '/upload');
    req.headers.set('x-player-id', playerId);
    req.headers.set('x-media-id', payload.mediaId);
    req.headers.set('x-media-type', payload.type.toJson());
    req.headers.set('x-duration-ms', payload.durationMs.toString());
    req.headers.set('x-ext', payload.ext);
    req.headers.contentLength = await payload.contentLength();

    final stream = await payload.openStream();
    await req.addStream(stream);
    final resp = await req.close();
    await resp.drain<void>();
    if (resp.statusCode != HttpStatus.ok) {
      throw HttpException('Upload fehlgeschlagen (${resp.statusCode})');
    }
  }

  void updateSettings(LobbySettings settings) {
    _send(
      ProtocolMessage(
        type: MessageTypes.updateSettings,
        payload: settings.toJson(),
      ),
    );
  }

  void setReady({required bool isReady, int? totalMediaCount}) {
    _send(
      ProtocolMessage(
        type: MessageTypes.playerReady,
        payload: {
          'isReady': isReady,
          'totalMediaCount': ?totalMediaCount,
        },
      ),
    );
  }

  void startGame() {
    _send(const ProtocolMessage(type: MessageTypes.startGame, payload: {}));
  }

  void castVote({required int roundIndex, required String targetPlayerId}) {
    final active = _state.activeRound;
    if (active != null && active.roundIndex == roundIndex) {
      _emitState(
        _state.copyWith(
          activeRound: active.copyWith(myVoteTargetId: targetPlayerId),
        ),
      );
    }
    _send(
      ProtocolMessage(
        type: MessageTypes.castVote,
        payload: {
          'roundIndex': roundIndex,
          'targetPlayerId': targetPlayerId,
        },
      ),
    );
  }

  void nextRound() {
    _send(const ProtocolMessage(type: MessageTypes.nextRound, payload: {}));
  }

  void togglePauseReveal() {
    _send(const ProtocolMessage(type: MessageTypes.togglePauseReveal, payload: {}));
  }

  void returnToLobby() {
    _send(const ProtocolMessage(type: MessageTypes.returnToLobby, payload: {}));
  }

  void _sendPing() {
    _send(
      ProtocolMessage(
        type: MessageTypes.ping,
        payload: {'clientSentMs': DateTime.now().millisecondsSinceEpoch},
      ),
    );
  }

  void _send(ProtocolMessage msg) {
    final s = _socket;
    if (s == null) return;
    try {
      s.add(jsonEncode(msg.toJson()));
    } catch (_) {}
  }

  void _handleMessage(ProtocolMessage msg) {
    final p = msg.payload;
    final serverNow = p['serverNowMs'] as int?;
    if (serverNow != null && msg.type != MessageTypes.pong) {
      final localNow = DateTime.now().millisecondsSinceEpoch;
      _serverOffsetMs = serverNow - localNow;
    }

    switch (msg.type) {
      case MessageTypes.pong:
        final sent = p['clientSentMs'] as int?;
        if (sent != null && serverNow != null) {
          final now = DateTime.now().millisecondsSinceEpoch;
          final rtt = now - sent;
          final estimatedLocalAtServer = sent + (rtt ~/ 2);
          _serverOffsetMs = serverNow - estimatedLocalAtServer;
        }
        break;

      case MessageTypes.lobbyState:
        _emitState(
          _state.copyWith(
            lobbyName: p['lobbyName'] as String? ?? _state.lobbyName,
            phase: GamePhase.fromJson(p['phase'] as String? ?? 'lobby'),
            hostIp: p['hostIp'] as String?,
            hostPort: p['hostPort'] as int?,
            settings: LobbySettings.fromJson(
              Map<String, dynamic>.from(p['settings'] as Map? ?? const {}),
            ),
            mediaModeRevision:
                p['mediaModeRevision'] as int? ?? _state.mediaModeRevision,
            players: (p['players'] as List<dynamic>? ?? const [])
                .map((e) => Player.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList(),
            clearActiveRound: true,
            clearLastRoundSummary: true,
            clearRevealAutoAdvance: true,
          ),
        );
        break;

      case MessageTypes.roundPrepare:
        final roundIndex = p['roundIndex'] as int;
        final totalRounds = p['totalRounds'] as int;
        final mediaId = p['mediaId'] as String;
        final mediaUrl = p['mediaUrl'] as String;
        final mediaType = MediaType.fromJson(p['mediaType'] as String);
        final videoDurationMs = p['videoDurationMs'] as int? ?? 0;
        final effectiveRoundMs = p['effectiveRoundMs'] as int;
        final players = (p['players'] as List<dynamic>? ?? const [])
            .map((e) => Player.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();

        final active = ActiveRoundInfo(
          roundIndex: roundIndex,
          totalRounds: totalRounds,
          mediaId: mediaId,
          mediaUrl: mediaUrl,
          mediaType: mediaType,
          videoDurationMs: videoDurationMs,
          effectiveRoundMs: effectiveRoundMs,
        );

        _emitState(
          _state.copyWith(
            phase: GamePhase.roundPrepare,
            players: players,
            activeRound: active,
            clearRevealAutoAdvance: true,
          ),
        );

        unawaited(_downloadMediaAndConfirmReady(active));
        break;

      case MessageTypes.roundStart:
        final active = _state.activeRound;
        if (active == null) break;
        if (p['roundIndex'] != active.roundIndex) break;
        _emitState(
          _state.copyWith(
            phase: GamePhase.roundActive,
            activeRound: active.copyWith(
              startedAtServerMs: p['startedAtServerMs'] as int?,
              endsAtServerMs: p['endsAtServerMs'] as int?,
              lockCountdownActive: false,
            ),
          ),
        );
        break;

      case MessageTypes.voteStatus:
        final active = _state.activeRound;
        if (active == null) break;
        if (p['roundIndex'] != active.roundIndex) break;
        final voted = (p['votedPlayerIds'] as List<dynamic>? ?? const [])
            .map((e) => e as String)
            .toSet();
        _emitState(
          _state.copyWith(
            activeRound: active.copyWith(
              votedPlayerIds: voted,
              endsAtServerMs: p['endsAtServerMs'] as int?,
              lockCountdownActive: p['lockCountdownActive'] as bool? ?? false,
            ),
          ),
        );
        break;

      case MessageTypes.roundReveal:
        final summary = RoundSummary.fromJson(
          Map<String, dynamic>.from(p['summary'] as Map),
        );
        final players = (p['players'] as List<dynamic>? ?? const [])
            .map((e) => Player.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        _emitState(
          _state.copyWith(
            phase: GamePhase.roundReveal,
            players: players,
            lastRoundSummary: summary,
            revealAutoAdvanceEndsAtServerMs:
                p['autoAdvanceEndsAtServerMs'] as int?,
            revealAutoAdvancePaused: p['paused'] as bool? ?? false,
          ),
        );
        break;

      case MessageTypes.togglePauseReveal:
        _emitState(
          _state.copyWith(
            revealAutoAdvancePaused: p['paused'] as bool? ?? false,
            revealAutoAdvanceEndsAtServerMs:
                p['autoAdvanceEndsAtServerMs'] as int?,
          ),
        );
        break;

      case MessageTypes.gameOver:
        final players = (p['players'] as List<dynamic>? ?? const [])
            .map((e) => Player.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        final awards = (p['awards'] as List<dynamic>? ?? const [])
            .map((e) => GameAward.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        _emitState(
          _state.copyWith(
            phase: GamePhase.gameOver,
            players: players,
            awards: awards,
            clearActiveRound: true,
            clearRevealAutoAdvance: true,
          ),
        );
        break;

      case MessageTypes.error:
        final msgText = p['message'] as String? ?? 'Unbekannter Fehler';
        if (!_errorController.isClosed) {
          _errorController.add(msgText);
        }
        break;
    }
  }

  Future<void> _downloadMediaAndConfirmReady(ActiveRoundInfo round) async {
    final ip = _hostIp;
    final port = _hostPort;
    final client = _httpClient;
    final cacheDir = _cacheDir;
    String? localPath;

    if (ip != null && port != null && client != null && cacheDir != null) {
      try {
        final req = await client.get(ip, port, round.mediaUrl);
        final resp = await req.close();
        if (resp.statusCode == HttpStatus.ok) {
          final ext = _extFromMime(
            resp.headers.contentType?.mimeType,
            round.mediaType,
          );
          final outFile = File('${cacheDir.path}/${round.mediaId}.$ext');
          final sink = outFile.openWrite();
          await resp.pipe(sink);
          localPath = outFile.path;
        } else {
          await resp.drain<void>();
        }
      } catch (e) {
        debugPrint('Medien-Download Fehler: $e');
      }
    }

    final currentActive = _state.activeRound;
    if (localPath != null &&
        currentActive != null &&
        currentActive.roundIndex == round.roundIndex) {
      _emitState(
        _state.copyWith(
          activeRound: currentActive.copyWith(localMediaPath: localPath),
        ),
      );
    }

    _send(
      ProtocolMessage(
        type: MessageTypes.mediaReady,
        payload: {'roundIndex': round.roundIndex},
      ),
    );
  }

  String _extFromMime(String? mime, MediaType type) {
    if (mime == 'image/png') return 'png';
    if (mime == 'image/webp') return 'webp';
    if (mime == 'image/gif') return 'gif';
    if (mime == 'video/quicktime') return 'mov';
    if (mime == 'video/x-m4v') return 'm4v';
    if (mime == 'video/mp4') return 'mp4';
    return type == MediaType.video ? 'mp4' : 'jpg';
  }

  void _emitState(GameStateSnapshot next) {
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  Future<void> dispose() async {
    await disconnect();
    await _stateController.close();
    await _errorController.close();
  }
}
