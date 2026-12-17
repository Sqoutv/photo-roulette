import 'package:flutter/foundation.dart';
import 'lobby_settings.dart';
import 'media_item.dart';
import 'player.dart';

enum GamePhase {
  lobby,
  roundPrepare,
  roundActive,
  roundReveal,
  gameOver;

  static GamePhase fromJson(String value) => GamePhase.values.firstWhere(
        (p) => p.name == value,
        orElse: () => GamePhase.lobby,
      );
}

@immutable
class VoteRecord {
  const VoteRecord({
    required this.voterId,
    required this.targetPlayerId,
    required this.firstVotedAtMs,
    required this.lastVotedAtMs,
  });

  final String voterId;
  final String targetPlayerId;
  final int firstVotedAtMs;
  final int lastVotedAtMs;

  VoteRecord copyWith({
    String? targetPlayerId,
    int? lastVotedAtMs,
  }) =>
      VoteRecord(
        voterId: voterId,
        targetPlayerId: targetPlayerId ?? this.targetPlayerId,
        firstVotedAtMs: firstVotedAtMs,
        lastVotedAtMs: lastVotedAtMs ?? this.lastVotedAtMs,
      );

  Map<String, dynamic> toJson() => {
        'voterId': voterId,
        'targetPlayerId': targetPlayerId,
        'firstVotedAtMs': firstVotedAtMs,
        'lastVotedAtMs': lastVotedAtMs,
      };

  factory VoteRecord.fromJson(Map<String, dynamic> json) => VoteRecord(
        voterId: json['voterId'] as String,
        targetPlayerId: json['targetPlayerId'] as String,
        firstVotedAtMs: json['firstVotedAtMs'] as int,
        lastVotedAtMs: json['lastVotedAtMs'] as int,
      );
}

@immutable
class PlayerRoundScore {
  const PlayerRoundScore({
    required this.playerId,
    required this.guessedPlayerId,
    required this.isCorrect,
    required this.isOwnMedia,
    required this.basePoints,
    required this.rarityBonus,
    required this.camouflageBonus,
    required this.speedBonus,
    required this.totalDelta,
    required this.newTotalScore,
  });

  final String playerId;
  final String? guessedPlayerId;
  final bool isCorrect;
  final bool isOwnMedia;
  final int basePoints;
  final int rarityBonus;
  final int camouflageBonus;
  final int speedBonus;
  final int totalDelta;
  final int newTotalScore;

  Map<String, dynamic> toJson() => {
        'playerId': playerId,
        'guessedPlayerId': guessedPlayerId,
        'isCorrect': isCorrect,
        'isOwnMedia': isOwnMedia,
        'basePoints': basePoints,
        'rarityBonus': rarityBonus,
        'camouflageBonus': camouflageBonus,
        'speedBonus': speedBonus,
        'totalDelta': totalDelta,
        'newTotalScore': newTotalScore,
      };

  factory PlayerRoundScore.fromJson(Map<String, dynamic> json) =>
      PlayerRoundScore(
        playerId: json['playerId'] as String,
        guessedPlayerId: json['guessedPlayerId'] as String?,
        isCorrect: json['isCorrect'] as bool,
        isOwnMedia: json['isOwnMedia'] as bool,
        basePoints: json['basePoints'] as int,
        rarityBonus: json['rarityBonus'] as int,
        camouflageBonus: json['camouflageBonus'] as int,
        speedBonus: json['speedBonus'] as int,
        totalDelta: json['totalDelta'] as int,
        newTotalScore: json['newTotalScore'] as int,
      );
}

@immutable
class EmojiReaction {
  const EmojiReaction({
    required this.id,
    required this.roundIndex,
    required this.senderPlayerId,
    required this.senderName,
    required this.emoji,
    required this.createdAtMs,
  });

  final String id;
  final int roundIndex;
  final String senderPlayerId;
  final String senderName;
  final String emoji;
  final int createdAtMs;

  Map<String, dynamic> toJson() => {
        'id': id,
        'roundIndex': roundIndex,
        'senderPlayerId': senderPlayerId,
        'senderName': senderName,
        'emoji': emoji,
        'createdAtMs': createdAtMs,
      };

  factory EmojiReaction.fromJson(Map<String, dynamic> json) => EmojiReaction(
        id: json['id'] as String,
        roundIndex: json['roundIndex'] as int,
        senderPlayerId: json['senderPlayerId'] as String,
        senderName: json['senderName'] as String? ?? 'Spieler',
        emoji: json['emoji'] as String,
        createdAtMs: json['createdAtMs'] as int? ?? 0,
      );
}

@immutable
class RoundSummary {
  const RoundSummary({
    required this.roundIndex,
    required this.totalRounds,
    required this.mediaId,
    required this.mediaType,
    this.videoDurationMs = 0,
    this.mediaUrl,
    required this.ownerPlayerId,
    required this.effectiveRoundMs,
    required this.scores,
    required this.correctNonOwnerCount,
    required this.totalNonOwnerCount,
  });

  final int roundIndex;
  final int totalRounds;
  final String mediaId;
  final MediaType mediaType;
  final int videoDurationMs;
  final String? mediaUrl;
  final String ownerPlayerId;
  final int effectiveRoundMs;
  final List<PlayerRoundScore> scores;
  final int correctNonOwnerCount;
  final int totalNonOwnerCount;

  Map<String, dynamic> toJson() => {
        'roundIndex': roundIndex,
        'totalRounds': totalRounds,
        'mediaId': mediaId,
        'mediaType': mediaType.toJson(),
        'videoDurationMs': videoDurationMs,
        'mediaUrl': mediaUrl,
        'ownerPlayerId': ownerPlayerId,
        'effectiveRoundMs': effectiveRoundMs,
        'scores': scores.map((s) => s.toJson()).toList(),
        'correctNonOwnerCount': correctNonOwnerCount,
        'totalNonOwnerCount': totalNonOwnerCount,
      };

  factory RoundSummary.fromJson(Map<String, dynamic> json) => RoundSummary(
        roundIndex: json['roundIndex'] as int,
        totalRounds: json['totalRounds'] as int,
        mediaId: json['mediaId'] as String,
        mediaType: MediaType.fromJson(json['mediaType'] as String),
        videoDurationMs: json['videoDurationMs'] as int? ?? 0,
        mediaUrl: json['mediaUrl'] as String?,
        ownerPlayerId: json['ownerPlayerId'] as String,
        effectiveRoundMs: json['effectiveRoundMs'] as int,
        scores: (json['scores'] as List<dynamic>)
            .map((e) => PlayerRoundScore.fromJson(e as Map<String, dynamic>))
            .toList(),
        correctNonOwnerCount: json['correctNonOwnerCount'] as int,
        totalNonOwnerCount: json['totalNonOwnerCount'] as int,
      );
}

@immutable
class GameAward {
  const GameAward({
    required this.title,
    required this.subtitle,
    required this.emoji,
    required this.playerId,
    required this.valueLabel,
  });

  final String title;
  final String subtitle;
  final String emoji;
  final String playerId;
  final String valueLabel;

  Map<String, dynamic> toJson() => {
        'title': title,
        'subtitle': subtitle,
        'emoji': emoji,
        'playerId': playerId,
        'valueLabel': valueLabel,
      };

  factory GameAward.fromJson(Map<String, dynamic> json) => GameAward(
        title: json['title'] as String,
        subtitle: json['subtitle'] as String,
        emoji: json['emoji'] as String,
        playerId: json['playerId'] as String,
        valueLabel: json['valueLabel'] as String,
      );
}

@immutable
class ActiveRoundInfo {
  const ActiveRoundInfo({
    required this.roundIndex,
    required this.totalRounds,
    required this.mediaId,
    required this.mediaUrl,
    required this.mediaType,
    required this.videoDurationMs,
    required this.effectiveRoundMs,
    this.startedAtServerMs,
    this.endsAtServerMs,
    this.lockCountdownActive = false,
    this.votedPlayerIds = const {},
    this.myVoteTargetId,
    this.localMediaPath,
    this.fallbackNetworkUrl,
  });

  final int roundIndex;
  final int totalRounds;
  final String mediaId;
  final String mediaUrl;
  final MediaType mediaType;
  final int videoDurationMs;
  final int effectiveRoundMs;
  final int? startedAtServerMs;
  final int? endsAtServerMs;
  final bool lockCountdownActive;
  final Set<String> votedPlayerIds;
  final String? myVoteTargetId;
  final String? localMediaPath;
  final String? fallbackNetworkUrl;

  ActiveRoundInfo copyWith({
    int? startedAtServerMs,
    int? endsAtServerMs,
    bool? lockCountdownActive,
    Set<String>? votedPlayerIds,
    String? myVoteTargetId,
    String? localMediaPath,
    String? fallbackNetworkUrl,
  }) =>
      ActiveRoundInfo(
        roundIndex: roundIndex,
        totalRounds: totalRounds,
        mediaId: mediaId,
        mediaUrl: mediaUrl,
        mediaType: mediaType,
        videoDurationMs: videoDurationMs,
        effectiveRoundMs: effectiveRoundMs,
        startedAtServerMs: startedAtServerMs ?? this.startedAtServerMs,
        endsAtServerMs: endsAtServerMs ?? this.endsAtServerMs,
        lockCountdownActive: lockCountdownActive ?? this.lockCountdownActive,
        votedPlayerIds: votedPlayerIds ?? this.votedPlayerIds,
        myVoteTargetId: myVoteTargetId ?? this.myVoteTargetId,
        localMediaPath: localMediaPath ?? this.localMediaPath,
        fallbackNetworkUrl: fallbackNetworkUrl ?? this.fallbackNetworkUrl,
      );
}

@immutable
class GameStateSnapshot {
  const GameStateSnapshot({
    this.lobbyName = 'Photo Roulette',
    this.phase = GamePhase.lobby,
    this.players = const [],
    this.settings = const LobbySettings(),
    this.mediaModeRevision = 0,
    this.deckResetRevision = 0,
    this.activeRound,
    this.lastRoundSummary,
    this.revealAutoAdvanceEndsAtServerMs,
    this.revealAutoAdvancePaused = false,
    this.awards = const [],
    this.hostIp,
    this.hostPort,
  });

  final String lobbyName;
  final GamePhase phase;
  final List<Player> players;
  final LobbySettings settings;
  final int mediaModeRevision;
  final int deckResetRevision;
  final ActiveRoundInfo? activeRound;
  final RoundSummary? lastRoundSummary;
  final int? revealAutoAdvanceEndsAtServerMs;
  final bool revealAutoAdvancePaused;
  final List<GameAward> awards;
  final String? hostIp;
  final int? hostPort;

  GameStateSnapshot copyWith({
    String? lobbyName,
    GamePhase? phase,
    List<Player>? players,
    LobbySettings? settings,
    int? mediaModeRevision,
    int? deckResetRevision,
    ActiveRoundInfo? activeRound,
    bool clearActiveRound = false,
    RoundSummary? lastRoundSummary,
    bool clearLastRoundSummary = false,
    int? revealAutoAdvanceEndsAtServerMs,
    bool clearRevealAutoAdvance = false,
    bool? revealAutoAdvancePaused,
    List<GameAward>? awards,
    String? hostIp,
    int? hostPort,
  }) {
    return GameStateSnapshot(
      lobbyName: lobbyName ?? this.lobbyName,
      phase: phase ?? this.phase,
      players: players ?? this.players,
      settings: settings ?? this.settings,
      mediaModeRevision: mediaModeRevision ?? this.mediaModeRevision,
      deckResetRevision: deckResetRevision ?? this.deckResetRevision,
      activeRound: clearActiveRound ? null : (activeRound ?? this.activeRound),
      lastRoundSummary: clearLastRoundSummary
          ? null
          : (lastRoundSummary ?? this.lastRoundSummary),
      revealAutoAdvanceEndsAtServerMs: clearRevealAutoAdvance
          ? null
          : (revealAutoAdvanceEndsAtServerMs ??
              this.revealAutoAdvanceEndsAtServerMs),
      revealAutoAdvancePaused:
          revealAutoAdvancePaused ?? this.revealAutoAdvancePaused,
      awards: awards ?? this.awards,
      hostIp: hostIp ?? this.hostIp,
      hostPort: hostPort ?? this.hostPort,
    );
  }
}
