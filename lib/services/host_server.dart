import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../models/game_state.dart';
import '../models/lobby_settings.dart';
import '../models/media_item.dart';
import '../models/player.dart';
import '../models/protocol_message.dart';
import 'lan_discovery_service.dart';
import 'scoring_engine.dart';

class _ClientConnection {
  _ClientConnection(this.socket);

  final WebSocket socket;
  String? playerId;
}

class HostServer {
  HostServer({
    this.lockCountdownMs = 2000,
    this.prepareTimeoutMs = 4500,
    this.revealAutoAdvanceMs,
    this.startLivenessTimeoutMs = 2500,
    this.defaultStorageBaseDir,
    this.allowLanBeacon = true,
    Random? random,
  }) : _random = random ?? Random();

  final int lockCountdownMs;
  final int prepareTimeoutMs;
  final int? revealAutoAdvanceMs;
  final int startLivenessTimeoutMs;
  final Directory? defaultStorageBaseDir;
  final bool allowLanBeacon;
  final Random _random;
  final Uuid _uuid = const Uuid();

  HttpServer? _httpServer;
  Directory? _sessionDir;
  final LanDiscoveryService _discovery = LanDiscoveryService();

  late String _lobbyId;
  late String _lobbyName;
  late String _hostName;
  late String _hostPlayerId;
  String _hostIp = '127.0.0.1';
  int _port = 8765;

  GamePhase _phase = GamePhase.lobby;
  LobbySettings _settings = const LobbySettings();
  int _mediaModeRevision = 0;
  int _deckResetRevision = 0;
  final List<Player> _players = [];
  final Map<String, _ClientConnection> _connectionsByPlayerId = {};
  final Set<_ClientConnection> _allConnections = {};

  final Map<String, RemoteMediaMeta> _mediaById = {};
  final List<RemoteMediaMeta> _roundDeck = [];
  int _currentRoundIndex = -1;
  RemoteMediaMeta? _currentMedia;
  int _currentEffectiveRoundMs = 10000;
  int _currentRevealDurationMs = LobbySettings.defaultRevealPreviewMs;
  int _roundStartedAtMs = 0;
  int _roundEndsAtMs = 0;
  bool _lockCountdownActive = false;
  final Set<String> _prepareReadyPlayerIds = {};
  final Map<String, VoteRecord> _votes = {};
  final List<RoundSummary> _history = [];
  List<GameAward> _lastAwards = const [];

  bool _startingGameCheck = false;
  String? _activeLivenessCheckId;
  final Set<String> _livenessAckedPlayerIds = {};
  Set<String> _livenessTargetPlayerIds = const {};
  Completer<void>? _livenessCompleter;

  Timer? _prepareTimer;
  Timer? _roundEndTimer;
  Timer? _revealAdvanceTimer;
  final List<Timer> _botTimers = [];
  bool _revealPaused = false;
  int? _revealAutoAdvanceEndsAtMs;
  bool _stopped = false;

  String get hostIp => _hostIp;
  int get port => _port;
  String get lobbyId => _lobbyId;
  LobbySettings get settings => _settings;
  GamePhase get phase => _phase;
  List<Player> get players => List.unmodifiable(_players);
  int get totalUploadedMediaCount => _mediaById.length;

  DiscoveredLobby _currentBeacon() => DiscoveredLobby(
        lobbyId: _lobbyId,
        lobbyName: _lobbyName,
        hostName: _hostName,
        hostIp: _hostIp,
        port: _port,
        playerCount: _players.where((p) => p.isConnected).length,
        roundCount: _settings.totalRounds,
        roundDurationSeconds: _settings.roundDurationSeconds,
        inGame: _phase != GamePhase.lobby,
        lastSeenMs: DateTime.now().millisecondsSinceEpoch,
      );

  Future<void> start({
    required String hostPlayerId,
    required String hostName,
    required String lobbyName,
    int preferredPort = 8765,
    bool enableLanBeacon = true,
    Directory? storageBaseDir,
  }) async {
    _stopped = false;
    _lobbyId = _uuid.v4();
    _hostPlayerId = hostPlayerId;
    _hostName = hostName;
    _lobbyName = lobbyName;

    _hostIp = await LanDiscoveryService.resolveLocalIpv4();

    final baseDir =
        storageBaseDir ?? defaultStorageBaseDir ?? await getTemporaryDirectory();
    _sessionDir = Directory('${baseDir.path}/photo_roulette_host_$_lobbyId');
    await _sessionDir!.create(recursive: true);

    try {
      _httpServer = await HttpServer.bind(InternetAddress.anyIPv4, preferredPort);
    } catch (_) {
      _httpServer = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _port = _httpServer!.port;

    _httpServer!.listen(_handleHttpRequest, onError: (Object e) {
      debugPrint('Host HTTP Fehler: $e');
    });

    if (enableLanBeacon && allowLanBeacon) {
      await _discovery.startBroadcasting(_currentBeacon);
    }
  }

  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    _cancelAllTimers();
    await _discovery.dispose();

    for (final conn in _allConnections.toList()) {
      try {
        await conn.socket.close();
      } catch (_) {}
    }
    _allConnections.clear();
    _connectionsByPlayerId.clear();

    try {
      await _httpServer?.close(force: true);
    } catch (_) {}
    _httpServer = null;

    final dir = _sessionDir;
    _sessionDir = null;
    if (dir != null && await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  }

  void _cancelAllTimers() {
    _prepareTimer?.cancel();
    _prepareTimer = null;
    _roundEndTimer?.cancel();
    _roundEndTimer = null;
    _revealAdvanceTimer?.cancel();
    _revealAdvanceTimer = null;
    for (final t in _botTimers) {
      t.cancel();
    }
    _botTimers.clear();
  }

  Future<void> _handleHttpRequest(HttpRequest request) async {
    final path = request.uri.path;
    if (path == '/ws' && WebSocketTransformer.isUpgradeRequest(request)) {
      final ws = await WebSocketTransformer.upgrade(request);
      _handleWebSocket(ws);
      return;
    }

    if (path == '/upload' && request.method == 'POST') {
      await _handleUpload(request);
      return;
    }

    if (path == '/clear-media' && request.method == 'POST') {
      await _handleClearPlayerMedia(request);
      return;
    }

    if (path.startsWith('/media/') &&
        (request.method == 'GET' || request.method == 'HEAD')) {
      final mediaId = path.substring('/media/'.length);
      await _handleServeMedia(request, mediaId);
      return;
    }

    if (path == '/health') {
      final payload = _currentBeacon().toBeaconJson()..['ok'] = true;
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(payload));
      await request.response.close();
      return;
    }

    request.response.statusCode = HttpStatus.notFound;
    await request.response.close();
  }

  Future<void> _handleUpload(HttpRequest request) async {
    try {
      final playerId = request.headers.value('x-player-id');
      final mediaId = request.headers.value('x-media-id');
      final typeRaw = request.headers.value('x-media-type') ?? 'image';
      final durationMs =
          int.tryParse(request.headers.value('x-duration-ms') ?? '0') ?? 0;
      final extRaw = request.headers.value('x-ext') ??
          (typeRaw == 'video' ? 'mp4' : 'jpg');
      final ext = extRaw.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase();

      if (playerId == null ||
          mediaId == null ||
          _sessionDir == null ||
          !_players.any((p) => p.id == playerId)) {
        request.response.statusCode = HttpStatus.badRequest;
        await request.response.close();
        return;
      }

      final parsedType = MediaType.fromJson(typeRaw);
      if (!_settings.mediaMode.accepts(parsedType)) {
        await request.drain<void>();
        request.response.statusCode = HttpStatus.conflict;
        await request.response.close();
        return;
      }

      final safeExt = ext.isEmpty ? (typeRaw == 'video' ? 'mp4' : 'jpg') : ext;
      final outFile = File('${_sessionDir!.path}/$mediaId.$safeExt');
      final sink = outFile.openWrite();
      await request.cast<List<int>>().pipe(sink);

      final meta = RemoteMediaMeta(
        mediaId: mediaId,
        ownerPlayerId: playerId,
        type: parsedType,
        durationMs: durationMs,
        ext: safeExt,
        filePath: outFile.path,
      );
      _mediaById[mediaId] = meta;

      _recomputePlayerUploadCounts();
      if (_phase == GamePhase.lobby) {
        _broadcastLobbyState();
      }

      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'ok': true, 'mediaId': mediaId}));
      await request.response.close();
    } catch (e) {
      debugPrint('Upload Fehler: $e');
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> _handleClearPlayerMedia(HttpRequest request) async {
    final playerId = request.headers.value('x-player-id');
    if (playerId != null) {
      final toRemove = _mediaById.values
          .where((m) => m.ownerPlayerId == playerId)
          .toList();
      for (final meta in toRemove) {
        _mediaById.remove(meta.mediaId);
        try {
          final f = File(meta.filePath);
          if (await f.exists()) await f.delete();
        } catch (_) {}
      }
      _recomputePlayerUploadCounts();
      if (_phase == GamePhase.lobby) {
        _broadcastLobbyState();
      }
    }
    request.response
      ..statusCode = HttpStatus.ok
      ..write('ok');
    await request.response.close();
  }

  Future<void> _handleServeMedia(HttpRequest request, String mediaId) async {
    final meta = _mediaById[mediaId];
    if (meta == null) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    final file = File(meta.filePath);
    if (!await file.exists()) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    final fileLength = await file.length();
    final contentType = _mimeTypeForExt(meta.ext, meta.type);
    final response = request.response;
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    response.headers.contentType = contentType;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');

    final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      final spec = rangeHeader.substring('bytes='.length).split(',').first.trim();
      final parts = spec.split('-');
      int start = 0;
      int end = fileLength - 1;

      if (parts.length == 2) {
        if (parts[0].isEmpty && parts[1].isNotEmpty) {
          final suffix = int.tryParse(parts[1]) ?? 0;
          start = max(0, fileLength - suffix);
        } else {
          start = int.tryParse(parts[0]) ?? 0;
          if (parts[1].isNotEmpty) {
            end = min(fileLength - 1, int.tryParse(parts[1]) ?? (fileLength - 1));
          }
        }
      }

      if (start < 0 || start >= fileLength || end < start) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$fileLength');
        await response.close();
        return;
      }

      final chunkLength = end - start + 1;
      response.statusCode = HttpStatus.partialContent;
      response.headers.contentLength = chunkLength;
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$fileLength',
      );
      if (request.method == 'HEAD') {
        await response.close();
        return;
      }
      await file.openRead(start, end + 1).pipe(response);
      return;
    }

    response.statusCode = HttpStatus.ok;
    response.headers.contentLength = fileLength;
    if (request.method == 'HEAD') {
      await response.close();
      return;
    }
    await file.openRead().pipe(response);
  }

  ContentType _mimeTypeForExt(String ext, MediaType type) {
    switch (ext) {
      case 'png':
        return ContentType('image', 'png');
      case 'webp':
        return ContentType('image', 'webp');
      case 'gif':
        return ContentType('image', 'gif');
      case 'mp4':
        return ContentType('video', 'mp4');
      case 'mov':
        return ContentType('video', 'quicktime');
      case 'm4v':
        return ContentType('video', 'x-m4v');
      default:
        return type == MediaType.video
            ? ContentType('video', 'mp4')
            : ContentType('image', 'jpeg');
    }
  }

  void _handleWebSocket(WebSocket socket) {
    final conn = _ClientConnection(socket);
    _allConnections.add(conn);

    socket.listen(
      (dynamic raw) {
        if (raw is! String) return;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is! Map<String, dynamic>) return;
          final msg = ProtocolMessage.fromJson(decoded);
          _handleMessage(conn, msg);
        } catch (e) {
          debugPrint('WebSocket Nachricht fehlerhaft: $e');
        }
      },
      onDone: () => _onDisconnect(conn),
      onError: (_) => _onDisconnect(conn),
    );
  }

  void _onDisconnect(_ClientConnection conn) {
    _allConnections.remove(conn);
    final pid = conn.playerId;
    if (pid == null) return;
    if (_connectionsByPlayerId[pid] == conn) {
      _connectionsByPlayerId.remove(pid);
    }

    final idx = _players.indexWhere((p) => p.id == pid);
    if (idx != -1) {
      _players[idx] = _players[idx].copyWith(isConnected: false);
    }

    if (_phase == GamePhase.lobby) {
      _broadcastLobbyState();
    } else if (_phase == GamePhase.roundPrepare) {
      _checkAllPrepared();
    } else if (_phase == GamePhase.roundActive) {
      _checkAllVotedAndMaybeLock();
    }
  }

  void _handleMessage(_ClientConnection conn, ProtocolMessage msg) {
    final payload = msg.payload;
    switch (msg.type) {
      case MessageTypes.join:
        _handleJoin(conn, payload);
        break;
      case MessageTypes.updateSettings:
        if (conn.playerId == _hostPlayerId && _phase == GamePhase.lobby) {
          final previousMode = _settings.mediaMode;
          _settings = LobbySettings.fromJson(payload);
          if (_settings.mediaMode != previousMode) {
            _mediaModeRevision++;
            _purgeIncompatibleMedia(_settings.mediaMode);
            for (var i = 0; i < _players.length; i++) {
              final p = _players[i];
              if (!p.isBot) {
                _players[i] = p.copyWith(isReady: false);
              }
            }
            _recomputePlayerUploadCounts();
          }
          _broadcastLobbyState();
        }
        break;
      case MessageTypes.playerReady:
        final pid = conn.playerId;
        if (pid != null && _phase == GamePhase.lobby) {
          final requestedReady = payload['isReady'] as bool? ?? false;
          final totalMedia = payload['totalMediaCount'] as int?;
          final idx = _players.indexWhere((p) => p.id == pid);
          if (idx != -1) {
            final current = _players[idx];
            final nextTotal = totalMedia ?? current.totalMediaCount;
            final uploadedCount = _eligibleMediaCountForPlayer(pid);
            final allowedReady = current.isBot
                ? requestedReady
                : (requestedReady &&
                    nextTotal > 0 &&
                    uploadedCount >= nextTotal);
            _players[idx] = current.copyWith(
              isReady: allowedReady,
              totalMediaCount: nextTotal,
              uploadedMediaCount: uploadedCount,
            );
            _broadcastLobbyState();
          }
        }
        break;
      case MessageTypes.startGame:
        if (conn.playerId == _hostPlayerId && _phase == GamePhase.lobby) {
          unawaited(_verifyClientsAndStart(conn));
        }
        break;
      case MessageTypes.livenessAck:
        final pid = conn.playerId;
        final checkId = payload['checkId'] as String?;
        if (pid != null &&
            _activeLivenessCheckId != null &&
            checkId == _activeLivenessCheckId) {
          _livenessAckedPlayerIds.add(pid);
          if (_livenessTargetPlayerIds.every(_livenessAckedPlayerIds.contains) &&
              _livenessCompleter != null &&
              !_livenessCompleter!.isCompleted) {
            _livenessCompleter!.complete();
          }
        }
        break;
      case MessageTypes.mediaReady:
        final pid = conn.playerId;
        final roundIdx = payload['roundIndex'] as int?;
        if (pid != null &&
            _phase == GamePhase.roundPrepare &&
            roundIdx == _currentRoundIndex) {
          _prepareReadyPlayerIds.add(pid);
          _checkAllPrepared();
        }
        break;
      case MessageTypes.castVote:
        final pid = conn.playerId;
        final roundIdx = payload['roundIndex'] as int?;
        final targetId = payload['targetPlayerId'] as String?;
        if (pid != null &&
            targetId != null &&
            _phase == GamePhase.roundActive &&
            roundIdx == _currentRoundIndex) {
          _recordVote(voterId: pid, targetPlayerId: targetId);
        }
        break;
      case MessageTypes.sendReaction:
        final pid = conn.playerId;
        final roundIdx = payload['roundIndex'] as int?;
        final rawEmoji = (payload['emoji'] as String? ?? '').trim();
        if (pid != null &&
            _phase == GamePhase.roundReveal &&
            _settings.enableRevealPreviewAndReactions &&
            roundIdx == _currentRoundIndex &&
            rawEmoji.isNotEmpty &&
            rawEmoji.runes.length <= 4) {
          final sender = _players.where((p) => p.id == pid).firstOrNull;
          if (sender != null) {
            final event = EmojiReaction(
              id: _uuid.v4(),
              roundIndex: roundIdx!,
              senderPlayerId: pid,
              senderName: sender.name,
              emoji: rawEmoji,
              createdAtMs: _nowMs(),
            );
            _broadcast(
              ProtocolMessage(
                type: MessageTypes.reactionEvent,
                payload: event.toJson(),
              ),
            );
          }
        }
        break;
      case MessageTypes.nextRound:
        if (conn.playerId == _hostPlayerId && _phase == GamePhase.roundReveal) {
          _revealAdvanceTimer?.cancel();
          _advanceToNextRoundOrGameOver();
        }
        break;
      case MessageTypes.togglePauseReveal:
        if (conn.playerId == _hostPlayerId && _phase == GamePhase.roundReveal) {
          _togglePauseReveal();
        }
        break;
      case MessageTypes.returnToLobby:
        if (conn.playerId == _hostPlayerId) {
          _returnToLobby();
        }
        break;
      case MessageTypes.ping:
        _sendTo(
          conn,
          ProtocolMessage(
            type: MessageTypes.pong,
            payload: {
              'clientSentMs': payload['clientSentMs'],
              'serverNowMs': _nowMs(),
            },
          ),
        );
        break;
    }
  }

  void _handleJoin(_ClientConnection conn, Map<String, dynamic> payload) {
    final playerId = payload['playerId'] as String? ?? _uuid.v4();
    final name = (payload['name'] as String? ?? 'Spieler').trim();
    final emoji = payload['emoji'] as String? ?? '📸';
    final colorValue = payload['colorValue'] as int? ?? 0xFFFF4D6D;
    final totalMediaCount = payload['totalMediaCount'] as int? ?? 0;

    if (_phase != GamePhase.lobby && !_players.any((p) => p.id == playerId)) {
      _sendTo(
        conn,
        const ProtocolMessage(
          type: MessageTypes.error,
          payload: {'message': 'Die Runde läuft bereits – bitte warte auf das nächste Spiel.'},
        ),
      );
      return;
    }

    conn.playerId = playerId;
    _connectionsByPlayerId[playerId] = conn;

    final existingIdx = _players.indexWhere((p) => p.id == playerId);
    if (existingIdx != -1) {
      _players[existingIdx] = _players[existingIdx].copyWith(
        name: name.isEmpty ? _players[existingIdx].name : name,
        emoji: emoji,
        colorValue: colorValue,
        totalMediaCount:
            totalMediaCount > 0 ? totalMediaCount : _players[existingIdx].totalMediaCount,
        isConnected: true,
      );
    } else {
      _players.add(
        Player(
          id: playerId,
          name: name.isEmpty ? 'Spieler ${_players.length + 1}' : name,
          emoji: emoji,
          colorValue: colorValue,
          isHost: playerId == _hostPlayerId,
          isBot: false,
          isReady: false,
          uploadedMediaCount: 0,
          totalMediaCount: totalMediaCount,
          isConnected: true,
          totalScore: 0,
        ),
      );
    }

    _recomputePlayerUploadCounts();
    if (_phase == GamePhase.lobby) {
      _broadcastLobbyState();
    } else {
      _sendReconnectSnapshot(conn);
    }
  }

  void _sendReconnectSnapshot(_ClientConnection conn) {
    final media = _currentMedia;
    switch (_phase) {
      case GamePhase.lobby:
        _broadcastLobbyState();
        break;
      case GamePhase.roundPrepare:
        if (media != null) {
          _sendTo(
            conn,
            ProtocolMessage(
              type: MessageTypes.roundPrepare,
              payload: {
                'roundIndex': _currentRoundIndex,
                'totalRounds': _roundDeck.length,
                'mediaId': media.mediaId,
                'mediaUrl': '/media/${media.mediaId}',
                'mediaType': media.type.toJson(),
                'videoDurationMs': media.durationMs,
                'effectiveRoundMs': _currentEffectiveRoundMs,
                'players': _players.map((p) => p.toJson()).toList(),
                'serverNowMs': _nowMs(),
              },
            ),
          );
        }
        break;
      case GamePhase.roundActive:
        if (media != null) {
          _sendTo(
            conn,
            ProtocolMessage(
              type: MessageTypes.roundPrepare,
              payload: {
                'roundIndex': _currentRoundIndex,
                'totalRounds': _roundDeck.length,
                'mediaId': media.mediaId,
                'mediaUrl': '/media/${media.mediaId}',
                'mediaType': media.type.toJson(),
                'videoDurationMs': media.durationMs,
                'effectiveRoundMs': _currentEffectiveRoundMs,
                'players': _players.map((p) => p.toJson()).toList(),
                'serverNowMs': _nowMs(),
              },
            ),
          );
          _sendTo(
            conn,
            ProtocolMessage(
              type: MessageTypes.roundStart,
              payload: {
                'roundIndex': _currentRoundIndex,
                'startedAtServerMs': _roundStartedAtMs,
                'endsAtServerMs': _roundEndsAtMs,
                'effectiveRoundMs': _currentEffectiveRoundMs,
                'serverNowMs': _nowMs(),
              },
            ),
          );
        }
        break;
      case GamePhase.roundReveal:
        if (_history.isNotEmpty) {
          _sendTo(
            conn,
            ProtocolMessage(
              type: MessageTypes.roundReveal,
              payload: {
                'summary': _history.last.toJson(),
                'players': _players.map((p) => p.toJson()).toList(),
                'autoAdvanceEndsAtServerMs': _revealAutoAdvanceEndsAtMs,
                'paused': _revealPaused,
                'serverNowMs': _nowMs(),
              },
            ),
          );
        }
        break;
      case GamePhase.gameOver:
        final sortedPlayers = List<Player>.from(_players)
          ..sort((a, b) => b.totalScore.compareTo(a.totalScore));
        _sendTo(
          conn,
          ProtocolMessage(
            type: MessageTypes.gameOver,
            payload: {
              'players': sortedPlayers.map((p) => p.toJson()).toList(),
              'awards': _lastAwards.map((a) => a.toJson()).toList(),
              'history': _history.map((h) => h.toJson()).toList(),
              'serverNowMs': _nowMs(),
            },
          ),
        );
        break;
    }
  }

  /// Adds a simulated bot player (host-only helper for solo/party testing).
  /// The bot uses uploaded media from the pool or joins as a voting participant.
  void addBotPlayer({String? name}) {
    if (_phase != GamePhase.lobby) return;
    final botNames = ['Max', 'Lena', 'Jonas', 'Mira', 'Ben', 'Klara'];
    final botEmojis = ['🤖', '🦊', '🐼', '🦄', '🐸', '🐙'];
    final botColors = [
      0xFF38BDF8,
      0xFFA855F7,
      0xFF22C55E,
      0xFFF59E0B,
      0xFFEC4899,
      0xFF14B8A6,
    ];
    final botIndex = _players.where((p) => p.isBot).length;
    final chosenName =
        name ?? '${botNames[botIndex % botNames.length]} (Bot)';
    _players.add(
      Player(
        id: 'bot_${_uuid.v4()}',
        name: chosenName,
        emoji: botEmojis[botIndex % botEmojis.length],
        colorValue: botColors[botIndex % botColors.length],
        isHost: false,
        isBot: true,
        isReady: true,
        uploadedMediaCount: 0,
        totalMediaCount: 0,
        isConnected: true,
        totalScore: 0,
      ),
    );
    _broadcastLobbyState();
  }

  void removeBotPlayers() {
    if (_phase != GamePhase.lobby) return;
    _players.removeWhere((p) => p.isBot);
    _broadcastLobbyState();
  }

  int _eligibleMediaCountForPlayer(String playerId) {
    var count = 0;
    for (final meta in _mediaById.values) {
      if (meta.ownerPlayerId == playerId &&
          _settings.mediaMode.accepts(meta.type)) {
        count++;
      }
    }
    return count;
  }

  void _recomputePlayerUploadCounts() {
    final counts = <String, int>{};
    for (final meta in _mediaById.values) {
      if (_settings.mediaMode.accepts(meta.type)) {
        counts[meta.ownerPlayerId] = (counts[meta.ownerPlayerId] ?? 0) + 1;
      }
    }
    for (var i = 0; i < _players.length; i++) {
      final p = _players[i];
      _players[i] = p.copyWith(uploadedMediaCount: counts[p.id] ?? 0);
    }
  }

  Future<void> _verifyClientsAndStart(_ClientConnection hostConn) async {
    if (_startingGameCheck || _stopped || _phase != GamePhase.lobby) return;
    _startingGameCheck = true;
    try {
      final kickedNames = <String>[];

      // 1. Remove already disconnected human players first
      final disconnectedHumans =
          _players.where((p) => !p.isBot && !p.isConnected).toList();
      for (final p in disconnectedHumans) {
        _kickPlayerAndPurgeMedia(p.id);
        kickedNames.add(p.name);
      }

      // 2. Probe connected remote human clients for live responsiveness
      final remoteHumans = _players
          .where((p) => p.isConnected && !p.isBot && p.id != _hostPlayerId)
          .toList();

      if (remoteHumans.isNotEmpty) {
        final checkId = _uuid.v4();
        _activeLivenessCheckId = checkId;
        _livenessAckedPlayerIds.clear();
        _livenessTargetPlayerIds = remoteHumans.map((p) => p.id).toSet();
        _livenessCompleter = Completer<void>();

        for (final p in remoteHumans) {
          final conn = _connectionsByPlayerId[p.id];
          if (conn != null) {
            _sendTo(
              conn,
              ProtocolMessage(
                type: MessageTypes.livenessCheck,
                payload: {'checkId': checkId},
              ),
            );
          }
        }

        await _livenessCompleter!.future.timeout(
          Duration(milliseconds: startLivenessTimeoutMs),
          onTimeout: () {},
        );

        for (final p in remoteHumans) {
          if (!_livenessAckedPlayerIds.contains(p.id)) {
            _kickPlayerAndPurgeMedia(p.id);
            kickedNames.add(p.name);
          }
        }
      }

      if (_stopped || _phase != GamePhase.lobby) return;

      if (kickedNames.isNotEmpty) {
        _recomputePlayerUploadCounts();
        _broadcastLobbyState();
        _sendTo(
          hostConn,
          ProtocolMessage(
            type: MessageTypes.notice,
            payload: {
              'message':
                  'Ohne Reaktion entfernt: ${kickedNames.join(', ')}.',
            },
          ),
        );
      }

      _startGame(hostConn);
    } finally {
      _startingGameCheck = false;
      _activeLivenessCheckId = null;
      _livenessTargetPlayerIds = const {};
      _livenessCompleter = null;
    }
  }

  void _kickPlayerAndPurgeMedia(String playerId) {
    final conn = _connectionsByPlayerId.remove(playerId);
    if (conn != null) {
      conn.playerId = null;
      _allConnections.remove(conn);
      try {
        unawaited(conn.socket.close());
      } catch (_) {}
    }
    _players.removeWhere((p) => p.id == playerId);

    final toRemove = _mediaById.values
        .where((m) => m.ownerPlayerId == playerId)
        .toList();
    for (final meta in toRemove) {
      _mediaById.remove(meta.mediaId);
      try {
        final f = File(meta.filePath);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }

  void _startGame(_ClientConnection hostConn) {
    final activePlayers = _players.where((p) => p.isConnected).toList();
    if (activePlayers.length < 2) {
      _sendTo(
        hostConn,
        const ProtocolMessage(
          type: MessageTypes.error,
          payload: {'message': 'Mindestens 2 Spieler (oder ein Test-Bot) benötigt.'},
        ),
      );
      return;
    }

    _recomputePlayerUploadCounts();
    final incompleteNames = <String>[];
    for (final p in activePlayers) {
      if (p.isBot) continue;
      final eligibleCount = _eligibleMediaCountForPlayer(p.id);
      if (eligibleCount == 0 ||
          p.totalMediaCount <= 0 ||
          eligibleCount < p.totalMediaCount ||
          !p.isReady) {
        incompleteNames.add('${p.name} ($eligibleCount/${p.totalMediaCount})');
      }
    }
    if (incompleteNames.isNotEmpty) {
      _sendTo(
        hostConn,
        ProtocolMessage(
          type: MessageTypes.error,
          payload: {
            'message':
                'Spiel kann noch nicht starten – es fehlen Medien von: ${incompleteNames.join(', ')}.',
          },
        ),
      );
      return;
    }

    final eligibleMedia = _mediaById.values
        .where((m) => _settings.mediaMode.accepts(m.type))
        .toList();

    if (eligibleMedia.isEmpty) {
      final modeErr = switch (_settings.mediaMode) {
        MediaMode.photosOnly =>
          'Keine Fotos im Pool – bitte Fotos im Deck auswählen oder Modus wechseln.',
        MediaMode.videosOnly =>
          'Keine Videos im Pool – bitte Videos im Deck auswählen oder Modus wechseln.',
        MediaMode.mixed => 'Noch keine Fotos oder Videos hochgeladen.',
      };
      _sendTo(
        hostConn,
        ProtocolMessage(
          type: MessageTypes.error,
          payload: {
            'message': _mediaById.isEmpty
                ? 'Noch keine Fotos oder Videos hochgeladen.'
                : modeErr,
          },
        ),
      );
      return;
    }

    _cancelAllTimers();
    _history.clear();
    for (var i = 0; i < _players.length; i++) {
      _players[i] = _players[i].copyWith(totalScore: 0);
    }

    _roundDeck
      ..clear()
      ..addAll(_buildBalancedDeck(_settings.totalRounds));
    _currentRoundIndex = 0;
    _prepareCurrentRound();
  }

  void _purgeIncompatibleMedia(MediaMode mode) {
    final toRemove =
        _mediaById.values.where((m) => !mode.accepts(m.type)).toList();
    for (final meta in toRemove) {
      _mediaById.remove(meta.mediaId);
      try {
        final f = File(meta.filePath);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }

  /// Interleaves uploaded media fairly across owners and shuffles the order
  /// randomly (avoiding predictable A, B, A, B alternation while preserving fairness).
  List<RemoteMediaMeta> _buildBalancedDeck(int desiredRounds) {
    final eligible = _mediaById.values
        .where((meta) => _settings.mediaMode.accepts(meta.type))
        .toList();
    return buildRandomizedFairDeck(
      eligibleMedia: eligible,
      desiredRounds: desiredRounds,
      random: _random,
    );
  }

  @visibleForTesting
  static List<RemoteMediaMeta> buildRandomizedFairDeck({
    required List<RemoteMediaMeta> eligibleMedia,
    required int desiredRounds,
    required Random random,
  }) {
    if (eligibleMedia.isEmpty || desiredRounds <= 0) return const [];

    final byOwner = <String, List<RemoteMediaMeta>>{};
    for (final meta in eligibleMedia) {
      byOwner.putIfAbsent(meta.ownerPlayerId, () => []).add(meta);
    }

    final ownerIds = byOwner.keys.toList()..shuffle(random);
    for (final list in byOwner.values) {
      list.shuffle(random);
    }

    final uniqueBalanced = <RemoteMediaMeta>[];
    var depth = 0;
    while (true) {
      var addedAny = false;
      for (final owner in ownerIds) {
        final list = byOwner[owner]!;
        if (depth < list.length) {
          uniqueBalanced.add(list[depth]);
          addedAny = true;
        }
      }
      if (!addedAny) break;
      depth++;
    }

    if (uniqueBalanced.isEmpty) return const [];

    // Take fair balanced prefix first, then shuffle randomly across rounds.
    if (desiredRounds <= uniqueBalanced.length) {
      final slice = uniqueBalanced.sublist(0, desiredRounds)..shuffle(random);
      return slice;
    }

    final deck = <RemoteMediaMeta>[];
    while (deck.length < desiredRounds) {
      final remaining = desiredRounds - deck.length;
      final chunk = remaining >= uniqueBalanced.length
          ? List<RemoteMediaMeta>.from(uniqueBalanced)
          : uniqueBalanced.sublist(0, remaining);
      chunk.shuffle(random);

      // Avoid repeating the exact same media back-to-back across cycle boundaries.
      if (deck.isNotEmpty &&
          chunk.length > 1 &&
          chunk.first.mediaId == deck.last.mediaId) {
        final swapIdx = 1 + random.nextInt(chunk.length - 1);
        final tmp = chunk[0];
        chunk[0] = chunk[swapIdx];
        chunk[swapIdx] = tmp;
      }
      deck.addAll(chunk);
    }
    return deck;
  }

  void _prepareCurrentRound() {
    if (_stopped) return;
    if (_currentRoundIndex >= _roundDeck.length) {
      _finishGame();
      return;
    }

    _cancelAllTimers();
    _phase = GamePhase.roundPrepare;
    _votes.clear();
    _prepareReadyPlayerIds.clear();
    _lockCountdownActive = false;

    final media = _roundDeck[_currentRoundIndex];
    _currentMedia = media;
    _currentEffectiveRoundMs = _settings.effectiveRoundDurationMs(
      isVideo: media.type == MediaType.video,
      videoDurationMs: media.durationMs,
    );

    _broadcast(
      ProtocolMessage(
        type: MessageTypes.roundPrepare,
        payload: {
          'roundIndex': _currentRoundIndex,
          'totalRounds': _roundDeck.length,
          'mediaId': media.mediaId,
          'mediaUrl': '/media/${media.mediaId}',
          'mediaType': media.type.toJson(),
          'videoDurationMs': media.durationMs,
          'effectiveRoundMs': _currentEffectiveRoundMs,
          'players': _players.map((p) => p.toJson()).toList(),
          'serverNowMs': _nowMs(),
        },
      ),
    );

    _prepareTimer = Timer(Duration(milliseconds: prepareTimeoutMs), () {
      if (_phase == GamePhase.roundPrepare) {
        _beginRoundActive();
      }
    });
    _checkAllPrepared();
  }

  void _checkAllPrepared() {
    if (_phase != GamePhase.roundPrepare) return;
    final requiredHumans =
        _players.where((p) => p.isConnected && !p.isBot).map((p) => p.id).toSet();
    if (requiredHumans.every(_prepareReadyPlayerIds.contains)) {
      _prepareTimer?.cancel();
      _beginRoundActive();
    }
  }

  void _beginRoundActive() {
    if (_stopped || _phase != GamePhase.roundPrepare) return;
    _prepareTimer?.cancel();
    _phase = GamePhase.roundActive;

    final now = _nowMs();
    _roundStartedAtMs = now;
    _roundEndsAtMs = now + _currentEffectiveRoundMs;
    _lockCountdownActive = false;

    _broadcast(
      ProtocolMessage(
        type: MessageTypes.roundStart,
        payload: {
          'roundIndex': _currentRoundIndex,
          'startedAtServerMs': _roundStartedAtMs,
          'endsAtServerMs': _roundEndsAtMs,
          'effectiveRoundMs': _currentEffectiveRoundMs,
          'serverNowMs': now,
        },
      ),
    );

    _roundEndTimer = Timer(
      Duration(milliseconds: _currentEffectiveRoundMs),
      _finishCurrentRound,
    );

    _scheduleBotVotes();
  }

  void _scheduleBotVotes() {
    final bots = _players.where((p) => p.isBot && p.isConnected).toList();
    if (bots.isEmpty || _players.isEmpty) return;

    final candidateIds = _players.map((p) => p.id).toList();
    for (final bot in bots) {
      final maxDelay = max(1200, min(5500, _currentEffectiveRoundMs - 1500));
      final delayMs = 900 + _random.nextInt(max(500, maxDelay - 900));
      final timer = Timer(Duration(milliseconds: delayMs), () {
        if (_phase != GamePhase.roundActive || _stopped) return;
        final choice = candidateIds[_random.nextInt(candidateIds.length)];
        _recordVote(voterId: bot.id, targetPlayerId: choice);
      });
      _botTimers.add(timer);
    }
  }

  void _recordVote({
    required String voterId,
    required String targetPlayerId,
  }) {
    if (_phase != GamePhase.roundActive) return;
    if (!_players.any((p) => p.id == voterId)) return;
    if (!_players.any((p) => p.id == targetPlayerId)) return;

    final now = _nowMs();
    final existing = _votes[voterId];
    if (existing == null) {
      _votes[voterId] = VoteRecord(
        voterId: voterId,
        targetPlayerId: targetPlayerId,
        firstVotedAtMs: now,
        lastVotedAtMs: now,
      );
    } else {
      _votes[voterId] = existing.copyWith(
        targetPlayerId: targetPlayerId,
        lastVotedAtMs: now,
      );
    }

    _checkAllVotedAndMaybeLock(nowMs: now);
  }

  void _checkAllVotedAndMaybeLock({int? nowMs}) {
    if (_phase != GamePhase.roundActive) return;
    final now = nowMs ?? _nowMs();
    final activeVoters =
        _players.where((p) => p.isConnected).map((p) => p.id).toSet();
    final allVoted =
        activeVoters.isNotEmpty && activeVoters.every(_votes.containsKey);

    var shouldBroadcastLock = false;
    if (allVoted && !_lockCountdownActive) {
      _lockCountdownActive = true;
      shouldBroadcastLock = true;
      final remainingMs = _roundEndsAtMs - now;
      if (remainingMs > lockCountdownMs) {
        _roundEndsAtMs = now + lockCountdownMs;
        _roundEndTimer?.cancel();
        _roundEndTimer = Timer(
          Duration(milliseconds: lockCountdownMs),
          _finishCurrentRound,
        );
      }
    }

    // For fairness, never disclose individual votes or live vote counts mid-round.
    // Only notify clients when all players have voted and the 2s lock countdown begins.
    if (shouldBroadcastLock) {
      _broadcast(
        ProtocolMessage(
          type: MessageTypes.voteStatus,
          payload: {
            'roundIndex': _currentRoundIndex,
            'votedPlayerIds': const <String>[],
            'endsAtServerMs': _roundEndsAtMs,
            'lockCountdownActive': _lockCountdownActive,
            'serverNowMs': now,
          },
        ),
      );
    }
  }

  void _finishCurrentRound() {
    if (_stopped || _phase != GamePhase.roundActive) return;
    _cancelAllTimers();
    _phase = GamePhase.roundReveal;

    final media = _currentMedia!;
    final summary = ScoringEngine.evaluateRound(
      roundIndex: _currentRoundIndex,
      totalRounds: _roundDeck.length,
      mediaId: media.mediaId,
      mediaType: media.type,
      videoDurationMs: media.durationMs,
      mediaUrl: '/media/${media.mediaId}',
      ownerPlayerId: media.ownerPlayerId,
      players: _players,
      votesByVoterId: _votes,
      roundStartedAtMs: _roundStartedAtMs,
      effectiveRoundMs: _currentEffectiveRoundMs,
    );
    _history.add(summary);

    final scoreByPlayer = {
      for (final s in summary.scores) s.playerId: s.newTotalScore,
    };
    for (var i = 0; i < _players.length; i++) {
      final p = _players[i];
      _players[i] = p.copyWith(totalScore: scoreByPlayer[p.id] ?? p.totalScore);
    }

    _revealPaused = false;
    final revealDurationMs = revealAutoAdvanceMs ??
        _settings.effectiveRevealDurationMs(
          isVideo: media.type == MediaType.video,
          videoDurationMs: media.durationMs,
        );
    _currentRevealDurationMs = revealDurationMs;
    final now = _nowMs();
    _revealAutoAdvanceEndsAtMs = now + revealDurationMs;

    _broadcast(
      ProtocolMessage(
        type: MessageTypes.roundReveal,
        payload: {
          'summary': summary.toJson(),
          'players': _players.map((p) => p.toJson()).toList(),
          'autoAdvanceEndsAtServerMs': _revealAutoAdvanceEndsAtMs,
          'paused': _revealPaused,
          'serverNowMs': now,
        },
      ),
    );

    _revealAdvanceTimer = Timer(
      Duration(milliseconds: revealDurationMs),
      _advanceToNextRoundOrGameOver,
    );
  }

  void _togglePauseReveal() {
    if (_phase != GamePhase.roundReveal) return;
    _revealPaused = !_revealPaused;
    _revealAdvanceTimer?.cancel();
    _revealAdvanceTimer = null;
    final now = _nowMs();

    if (!_revealPaused) {
      _revealAutoAdvanceEndsAtMs = now + _currentRevealDurationMs;
      _revealAdvanceTimer = Timer(
        Duration(milliseconds: _currentRevealDurationMs),
        _advanceToNextRoundOrGameOver,
      );
    } else {
      _revealAutoAdvanceEndsAtMs = null;
    }

    _broadcast(
      ProtocolMessage(
        type: MessageTypes.togglePauseReveal,
        payload: {
          'paused': _revealPaused,
          'autoAdvanceEndsAtServerMs': _revealAutoAdvanceEndsAtMs,
          'serverNowMs': now,
        },
      ),
    );
  }

  void _advanceToNextRoundOrGameOver() {
    if (_stopped || _phase != GamePhase.roundReveal) return;
    _currentRoundIndex++;
    if (_currentRoundIndex >= _roundDeck.length) {
      _finishGame();
    } else {
      _prepareCurrentRound();
    }
  }

  void _finishGame() {
    if (_stopped) return;
    _cancelAllTimers();
    _phase = GamePhase.gameOver;

    final sortedPlayers = List<Player>.from(_players)
      ..sort((a, b) => b.totalScore.compareTo(a.totalScore));
    final awards = ScoringEngine.computeAwards(
      players: _players,
      history: _history,
    );
    _lastAwards = awards;

    _broadcast(
      ProtocolMessage(
        type: MessageTypes.gameOver,
        payload: {
          'players': sortedPlayers.map((p) => p.toJson()).toList(),
          'awards': awards.map((a) => a.toJson()).toList(),
          'history': _history.map((h) => h.toJson()).toList(),
          'serverNowMs': _nowMs(),
        },
      ),
    );
  }

  void _returnToLobby() {
    _cancelAllTimers();
    _phase = GamePhase.lobby;
    _currentRoundIndex = -1;
    _currentMedia = null;
    _votes.clear();
    _history.clear();
    _lastAwards = const [];

    // Purge all media from the finished game so fresh items are selected next.
    for (final meta in _mediaById.values.toList()) {
      try {
        final f = File(meta.filePath);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
    _mediaById.clear();
    _roundDeck.clear();
    _deckResetRevision++;

    for (var i = 0; i < _players.length; i++) {
      final p = _players[i];
      _players[i] = p.copyWith(
        totalScore: 0,
        uploadedMediaCount: 0,
        totalMediaCount: 0,
        isReady: p.isBot,
      );
    }
    _broadcastLobbyState();
  }

  void _broadcastLobbyState() {
    _broadcast(
      ProtocolMessage(
        type: MessageTypes.lobbyState,
        payload: {
          'lobbyName': _lobbyName,
          'phase': _phase.name,
          'hostIp': _hostIp,
          'hostPort': _port,
          'settings': _settings.toJson(),
          'mediaModeRevision': _mediaModeRevision,
          'deckResetRevision': _deckResetRevision,
          'players': _players.map((p) => p.toJson()).toList(),
          'serverNowMs': _nowMs(),
        },
      ),
    );
  }

  void _broadcast(ProtocolMessage msg) {
    final encoded = jsonEncode(msg.toJson());
    for (final conn in _connectionsByPlayerId.values.toList()) {
      try {
        conn.socket.add(encoded);
      } catch (_) {}
    }
  }

  void _sendTo(_ClientConnection conn, ProtocolMessage msg) {
    try {
      conn.socket.add(jsonEncode(msg.toJson()));
    } catch (_) {}
  }

  int _nowMs() => DateTime.now().millisecondsSinceEpoch;
}
