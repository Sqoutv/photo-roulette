import 'package:flutter/foundation.dart';

import 'media_item.dart';

enum MediaMode {
  photosOnly,
  mixed,
  videosOnly;

  bool get allowsPhotos => this != MediaMode.videosOnly;
  bool get allowsVideos => this != MediaMode.photosOnly;

  bool accepts(MediaType type) =>
      type == MediaType.image ? allowsPhotos : allowsVideos;

  String get label => switch (this) {
        MediaMode.photosOnly => 'Nur Fotos',
        MediaMode.mixed => 'Mix',
        MediaMode.videosOnly => 'Nur Videos',
      };

  String get fullLabel => switch (this) {
        MediaMode.photosOnly => 'Nur Fotos',
        MediaMode.mixed => 'Fotos & Videos (Mix)',
        MediaMode.videosOnly => 'Nur Videos',
      };

  String toJson() => name;

  static MediaMode fromJson(dynamic raw, {bool? legacyIncludeVideos}) {
    if (raw is String) {
      return MediaMode.values.firstWhere(
        (m) => m.name == raw,
        orElse: () => MediaMode.mixed,
      );
    }
    if (legacyIncludeVideos != null) {
      return legacyIncludeVideos ? MediaMode.mixed : MediaMode.photosOnly;
    }
    return MediaMode.mixed;
  }
}

@immutable
class LobbySettings {
  const LobbySettings({
    this.roundDurationSeconds = 10,
    this.totalRounds = 10,
    this.mediaMode = MediaMode.mixed,
    this.enableRevealPreviewAndReactions = true,
  });

  static const int minRoundDurationSeconds = 5;
  static const int maxRoundDurationSeconds = 30;
  static const int minTotalRounds = 3;
  static const int maxTotalRounds = 30;
  static const int defaultRevealPreviewMs = 10000;
  static const int compactRevealMs = 6000;

  /// Minimum round length in seconds.
  /// For videos longer than this, the video length becomes the round length.
  final int roundDurationSeconds;
  final int totalRounds;
  final MediaMode mediaMode;
  final bool enableRevealPreviewAndReactions;

  bool get includeVideos => mediaMode.allowsVideos;

  LobbySettings copyWith({
    int? roundDurationSeconds,
    int? totalRounds,
    MediaMode? mediaMode,
    bool? enableRevealPreviewAndReactions,
  }) {
    return LobbySettings(
      roundDurationSeconds: (roundDurationSeconds ?? this.roundDurationSeconds)
          .clamp(minRoundDurationSeconds, maxRoundDurationSeconds),
      totalRounds: (totalRounds ?? this.totalRounds)
          .clamp(minTotalRounds, maxTotalRounds),
      mediaMode: mediaMode ?? this.mediaMode,
      enableRevealPreviewAndReactions: enableRevealPreviewAndReactions ??
          this.enableRevealPreviewAndReactions,
    );
  }

  /// Computes effective round length in milliseconds:
  /// For videos, videoDurationMs overrides if it is longer than the minimum round duration.
  int effectiveRoundDurationMs({
    required bool isVideo,
    required int videoDurationMs,
  }) {
    final minMs = roundDurationSeconds * 1000;
    if (!isVideo) return minMs;
    return videoDurationMs > minMs ? videoDurationMs : minMs;
  }

  /// Computes how long the reveal screen stays open before advancing.
  int effectiveRevealDurationMs({
    required bool isVideo,
    required int videoDurationMs,
  }) {
    if (!enableRevealPreviewAndReactions) return compactRevealMs;
    if (!isVideo) return defaultRevealPreviewMs;
    return videoDurationMs > defaultRevealPreviewMs
        ? videoDurationMs
        : defaultRevealPreviewMs;
  }

  Map<String, dynamic> toJson() => {
        'roundDurationSeconds': roundDurationSeconds,
        'totalRounds': totalRounds,
        'mediaMode': mediaMode.toJson(),
        'includeVideos': includeVideos,
        'enableRevealPreviewAndReactions': enableRevealPreviewAndReactions,
      };

  factory LobbySettings.fromJson(Map<String, dynamic> json) => LobbySettings(
        roundDurationSeconds: (json['roundDurationSeconds'] as int? ?? 10)
            .clamp(minRoundDurationSeconds, maxRoundDurationSeconds),
        totalRounds: (json['totalRounds'] as int? ?? 10)
            .clamp(minTotalRounds, maxTotalRounds),
        mediaMode: MediaMode.fromJson(
          json['mediaMode'],
          legacyIncludeVideos: json['includeVideos'] as bool?,
        ),
        enableRevealPreviewAndReactions:
            json['enableRevealPreviewAndReactions'] as bool? ?? true,
      );
}
