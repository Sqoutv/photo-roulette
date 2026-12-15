import 'package:flutter/foundation.dart';

enum MediaType {
  image,
  video;

  String toJson() => name;

  static MediaType fromJson(String value) =>
      value == 'video' ? MediaType.video : MediaType.image;
}

/// Media item selected locally on a player's device before or during upload.
@immutable
class LocalMediaItem {
  const LocalMediaItem({
    required this.id,
    required this.type,
    required this.durationMs,
    this.thumbnailBytes,
    this.localPath,
    this.assetId,
    this.isDemo = false,
    this.demoAssetPath,
  });

  final String id;
  final MediaType type;
  final int durationMs;
  final Uint8List? thumbnailBytes;
  final String? localPath;
  final String? assetId;
  final bool isDemo;
  final String? demoAssetPath;

  bool get isVideo => type == MediaType.video;

  String get formattedDuration {
    final totalSeconds = (durationMs / 1000).ceil();
    final mins = totalSeconds ~/ 60;
    final secs = totalSeconds % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }
}

/// Host-side metadata for an uploaded media file.
/// [ownerPlayerId] is kept strictly private on the host until round reveal.
@immutable
class RemoteMediaMeta {
  const RemoteMediaMeta({
    required this.mediaId,
    required this.ownerPlayerId,
    required this.type,
    required this.durationMs,
    required this.ext,
    required this.filePath,
  });

  final String mediaId;
  final String ownerPlayerId;
  final MediaType type;
  final int durationMs;
  final String ext;
  final String filePath;

  Map<String, dynamic> toJson() => {
        'mediaId': mediaId,
        'ownerPlayerId': ownerPlayerId,
        'type': type.toJson(),
        'durationMs': durationMs,
        'ext': ext,
        'filePath': filePath,
      };
}
