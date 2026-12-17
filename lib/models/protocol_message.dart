import 'package:flutter/foundation.dart';

/// UDP LAN beacon broadcast by the lobby host so nearby players discover the game.
@immutable
class DiscoveredLobby {
  const DiscoveredLobby({
    required this.lobbyId,
    required this.lobbyName,
    required this.hostName,
    required this.hostIp,
    required this.port,
    required this.playerCount,
    required this.roundCount,
    required this.roundDurationSeconds,
    required this.inGame,
    required this.lastSeenMs,
  });

  final String lobbyId;
  final String lobbyName;
  final String hostName;
  final String hostIp;
  final int port;
  final int playerCount;
  final int roundCount;
  final int roundDurationSeconds;
  final bool inGame;
  final int lastSeenMs;

  DiscoveredLobby copyWith({
    int? playerCount,
    int? roundCount,
    int? roundDurationSeconds,
    bool? inGame,
    int? lastSeenMs,
    String? hostIp,
  }) =>
      DiscoveredLobby(
        lobbyId: lobbyId,
        lobbyName: lobbyName,
        hostName: hostName,
        hostIp: hostIp ?? this.hostIp,
        port: port,
        playerCount: playerCount ?? this.playerCount,
        roundCount: roundCount ?? this.roundCount,
        roundDurationSeconds: roundDurationSeconds ?? this.roundDurationSeconds,
        inGame: inGame ?? this.inGame,
        lastSeenMs: lastSeenMs ?? this.lastSeenMs,
      );

  Map<String, dynamic> toBeaconJson() => {
        'app': 'photo_roulette_v1',
        'lobbyId': lobbyId,
        'lobbyName': lobbyName,
        'hostName': hostName,
        'hostIp': hostIp,
        'port': port,
        'playerCount': playerCount,
        'roundCount': roundCount,
        'roundDurationSeconds': roundDurationSeconds,
        'inGame': inGame,
      };

  static DiscoveredLobby? tryFromBeaconJson(
    Map<String, dynamic> json, {
    required String fallbackIp,
    required int nowMs,
  }) {
    if (json['app'] != 'photo_roulette_v1') return null;
    final lobbyId = json['lobbyId'] as String?;
    final port = json['port'] as int?;
    if (lobbyId == null || port == null) return null;
    final advertisedIp = json['hostIp'] as String?;
    final resolvedIp =
        (advertisedIp != null && advertisedIp.isNotEmpty && advertisedIp != '0.0.0.0')
            ? advertisedIp
            : fallbackIp;
    return DiscoveredLobby(
      lobbyId: lobbyId,
      lobbyName: json['lobbyName'] as String? ?? 'Photo Roulette',
      hostName: json['hostName'] as String? ?? 'Host',
      hostIp: resolvedIp,
      port: port,
      playerCount: json['playerCount'] as int? ?? 1,
      roundCount: json['roundCount'] as int? ?? 10,
      roundDurationSeconds: json['roundDurationSeconds'] as int? ?? 10,
      inGame: json['inGame'] as bool? ?? false,
      lastSeenMs: nowMs,
    );
  }
}

/// Typed envelope for all WebSocket messages between host and clients.
@immutable
class ProtocolMessage {
  const ProtocolMessage({
    required this.type,
    required this.payload,
  });

  final String type;
  final Map<String, dynamic> payload;

  Map<String, dynamic> toJson() => {
        'type': type,
        'payload': payload,
      };

  factory ProtocolMessage.fromJson(Map<String, dynamic> json) => ProtocolMessage(
        type: json['type'] as String,
        payload: Map<String, dynamic>.from(
          json['payload'] as Map? ?? const <String, dynamic>{},
        ),
      );
}

class MessageTypes {
  static const join = 'join';
  static const lobbyState = 'lobby_state';
  static const updateSettings = 'update_settings';
  static const playerReady = 'player_ready';
  static const startGame = 'start_game';
  static const roundPrepare = 'round_prepare';
  static const mediaReady = 'media_ready';
  static const roundStart = 'round_start';
  static const castVote = 'cast_vote';
  static const voteStatus = 'vote_status';
  static const roundReveal = 'round_reveal';
  static const nextRound = 'next_round';
  static const togglePauseReveal = 'toggle_pause_reveal';
  static const sendReaction = 'send_reaction';
  static const reactionEvent = 'reaction_event';
  static const livenessCheck = 'liveness_check';
  static const livenessAck = 'liveness_ack';
  static const notice = 'notice';
  static const gameOver = 'game_over';
  static const returnToLobby = 'return_to_lobby';
  static const ping = 'ping';
  static const pong = 'pong';
  static const error = 'error';
}
