import 'package:flutter/foundation.dart';

@immutable
class LobbySettings {
  const LobbySettings({
    this.roundDurationSeconds = 10,
    this.totalRounds = 10,
    this.includeVideos = true,
  });

  static const int minRoundDurationSeconds = 5;
  static const int maxRoundDurationSeconds = 30;
  static const int minTotalRounds = 3;
  static const int maxTotalRounds = 30;

  /// Minimum round length in seconds.
  /// For videos longer than this, the video length becomes the round length.
  final int roundDurationSeconds;
  final int totalRounds;
  final bool includeVideos;

  LobbySettings copyWith({
    int? roundDurationSeconds,
    int? totalRounds,
    bool? includeVideos,
  }) {
    return LobbySettings(
      roundDurationSeconds: (roundDurationSeconds ?? this.roundDurationSeconds)
          .clamp(minRoundDurationSeconds, maxRoundDurationSeconds),
      totalRounds: (totalRounds ?? this.totalRounds)
          .clamp(minTotalRounds, maxTotalRounds),
      includeVideos: includeVideos ?? this.includeVideos,
    );
  }

  /// Computes effective round length in milliseconds:
  /// For videos, videoDurationMs overrides if it is longer than the minimum round duration.
  int effectiveRoundDurationMs({required bool isVideo, required int videoDurationMs}) {
    final minMs = roundDurationSeconds * 1000;
    if (!isVideo) return minMs;
    return videoDurationMs > minMs ? videoDurationMs : minMs;
  }

  Map<String, dynamic> toJson() => {
        'roundDurationSeconds': roundDurationSeconds,
        'totalRounds': totalRounds,
        'includeVideos': includeVideos,
      };

  factory LobbySettings.fromJson(Map<String, dynamic> json) => LobbySettings(
        roundDurationSeconds: (json['roundDurationSeconds'] as int? ?? 10)
            .clamp(minRoundDurationSeconds, maxRoundDurationSeconds),
        totalRounds: (json['totalRounds'] as int? ?? 10)
            .clamp(minTotalRounds, maxTotalRounds),
        includeVideos: json['includeVideos'] as bool? ?? true,
      );
}
