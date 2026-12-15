import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:uuid/uuid.dart';

import '../models/lobby_settings.dart';
import '../models/media_item.dart';

enum MediaPermissionResult {
  authorized,
  limited,
  denied,
}

class PreparedMediaPayload {
  const PreparedMediaPayload({
    required this.mediaId,
    required this.type,
    required this.durationMs,
    required this.ext,
    this.bytes,
    this.filePath,
  });

  final String mediaId;
  final MediaType type;
  final int durationMs;
  final String ext;
  final Uint8List? bytes;
  final String? filePath;

  Future<Stream<List<int>>> openStream() async {
    if (bytes != null) {
      return Stream.value(bytes!);
    }
    if (filePath != null) {
      return File(filePath!).openRead();
    }
    throw StateError('PreparedMediaPayload hat weder bytes noch filePath');
  }

  Future<int> contentLength() async {
    if (bytes != null) return bytes!.length;
    if (filePath != null) return File(filePath!).length();
    return 0;
  }
}

abstract class MediaSourceService {
  Future<MediaPermissionResult> requestPermission();

  Future<List<LocalMediaItem>> pickRandomDeck({
    required int count,
    required MediaMode mediaMode,
    Set<String> excludeAssetIds = const {},
  });

  Future<LocalMediaItem?> pickSingleReplacement({
    required MediaMode mediaMode,
    Set<String> excludeAssetIds = const {},
  });

  Future<PreparedMediaPayload> prepareUploadPayload(LocalMediaItem item);
}

class GalleryMediaSource implements MediaSourceService {
  GalleryMediaSource({Random? random}) : _random = random ?? Random();

  final Random _random;
  final Uuid _uuid = const Uuid();
  final Map<String, AssetEntity> _entityCache = {};

  @override
  Future<MediaPermissionResult> requestPermission() async {
    try {
      final state = await PhotoManager.requestPermissionExtend(
        requestOption: const PermissionRequestOption(
          iosAccessLevel: IosAccessLevel.readWrite,
        ),
      );
      if (state == PermissionState.authorized) {
        return MediaPermissionResult.authorized;
      }
      if (state == PermissionState.limited) {
        return MediaPermissionResult.limited;
      }
      return MediaPermissionResult.denied;
    } catch (_) {
      return MediaPermissionResult.denied;
    }
  }

  Future<AssetPathEntity?> _getAllAlbum(MediaMode mediaMode) async {
    final type = switch (mediaMode) {
      MediaMode.photosOnly => RequestType.image,
      MediaMode.videosOnly => RequestType.video,
      MediaMode.mixed => RequestType.common,
    };
    final paths = await PhotoManager.getAssetPathList(
      onlyAll: true,
      type: type,
    );
    if (paths.isEmpty) return null;
    return paths.first;
  }

  @override
  Future<List<LocalMediaItem>> pickRandomDeck({
    required int count,
    required MediaMode mediaMode,
    Set<String> excludeAssetIds = const {},
  }) async {
    final album = await _getAllAlbum(mediaMode);
    if (album == null) return const [];

    final totalCount = await album.assetCountAsync;
    if (totalCount == 0) return const [];

    final picked = <LocalMediaItem>[];
    final usedIds = Set<String>.from(excludeAssetIds);
    final triedIndices = <int>{};
    final maxAttempts = min(totalCount * 2 + 20, count * 14);
    final maxVideosInDeck = (mediaMode == MediaMode.mixed && count >= 4)
        ? max(1, (count * 0.4).floor())
        : count;
    var videoCount = 0;

    for (var attempt = 0;
        attempt < maxAttempts &&
            picked.length < count &&
            triedIndices.length < totalCount;
        attempt++) {
      final idx = _random.nextInt(totalCount);
      if (!triedIndices.add(idx)) continue;

      final list = await album.getAssetListRange(start: idx, end: idx + 1);
      if (list.isEmpty) continue;
      final entity = list.first;
      if (usedIds.contains(entity.id)) continue;
      if (entity.type != AssetType.image && entity.type != AssetType.video) {
        continue;
      }
      final mediaType =
          entity.type == AssetType.video ? MediaType.video : MediaType.image;
      if (!mediaMode.accepts(mediaType)) {
        continue;
      }
      if (entity.type == AssetType.video) {
        // Keep >= 60% photos in Mix mode so switching to Nur Fotos preserves plenty.
        if (mediaMode == MediaMode.mixed &&
            videoCount >= maxVideosInDeck &&
            attempt < maxAttempts - count) {
          continue;
        }
        // Prefer videos <= 90s so a random pick doesn't pull a huge movie.
        if (entity.videoDuration.inSeconds > 90 &&
            attempt < maxAttempts - count) {
          continue;
        }
      }

      final item = await _entityToLocalMediaItem(entity);
      if (item == null) continue;

      usedIds.add(entity.id);
      _entityCache[item.id] = entity;
      if (item.isVideo) videoCount++;
      picked.add(item);
    }

    // If exclusions prevented filling the deck, allow repeating outside excludeAssetIds.
    if (picked.length < count && excludeAssetIds.isNotEmpty) {
      final extra = await pickRandomDeck(
        count: count - picked.length,
        mediaMode: mediaMode,
        excludeAssetIds: picked.map((e) => e.assetId!).toSet(),
      );
      picked.addAll(extra);
    }

    return picked;
  }

  @override
  Future<LocalMediaItem?> pickSingleReplacement({
    required MediaMode mediaMode,
    Set<String> excludeAssetIds = const {},
  }) async {
    final result = await pickRandomDeck(
      count: 1,
      mediaMode: mediaMode,
      excludeAssetIds: excludeAssetIds,
    );
    return result.isEmpty ? null : result.first;
  }

  Future<LocalMediaItem?> _entityToLocalMediaItem(AssetEntity entity) async {
    try {
      final thumb = await entity.thumbnailDataWithSize(
        const ThumbnailSize(480, 480),
        quality: 80,
      );
      if (thumb == null) return null;

      final isVideo = entity.type == AssetType.video;
      final durationMs = isVideo ? entity.videoDuration.inMilliseconds : 0;

      return LocalMediaItem(
        id: _uuid.v4(),
        type: isVideo ? MediaType.video : MediaType.image,
        durationMs: durationMs,
        thumbnailBytes: thumb,
        assetId: entity.id,
      );
    } catch (e) {
      debugPrint('Fehler beim Laden des Galerie-Elements: $e');
      return null;
    }
  }

  @override
  Future<PreparedMediaPayload> prepareUploadPayload(LocalMediaItem item) async {
    final entity = _entityCache[item.id] ??
        (item.assetId != null ? await AssetEntity.fromId(item.assetId!) : null);
    if (entity == null) {
      throw StateError('Galerie-Element nicht mehr verfügbar (${item.id})');
    }

    if (item.isVideo) {
      final file = await entity.file ?? await entity.originFile;
      if (file == null) {
        throw StateError('Video-Datei konnte nicht exportiert werden');
      }
      final ext = _extensionFromPath(file.path, fallback: 'mp4');
      return PreparedMediaPayload(
        mediaId: item.id,
        type: MediaType.video,
        durationMs: max(item.durationMs, entity.videoDuration.inMilliseconds),
        ext: ext,
        filePath: file.path,
      );
    }

    // Export resized JPEG (also converts HEIC/PNG cleanly for cross-platform display).
    final jpgBytes = await entity.thumbnailDataWithSize(
      const ThumbnailSize(1600, 1600),
      format: ThumbnailFormat.jpeg,
      quality: 82,
    );
    if (jpgBytes != null && jpgBytes.isNotEmpty) {
      return PreparedMediaPayload(
        mediaId: item.id,
        type: MediaType.image,
        durationMs: 0,
        ext: 'jpg',
        bytes: jpgBytes,
      );
    }

    final file = await entity.file;
    if (file != null) {
      return PreparedMediaPayload(
        mediaId: item.id,
        type: MediaType.image,
        durationMs: 0,
        ext: _extensionFromPath(file.path, fallback: 'jpg'),
        filePath: file.path,
      );
    }
    throw StateError('Bilddaten konnten nicht gelesen werden');
  }

  String _extensionFromPath(String path, {required String fallback}) {
    final dot = path.lastIndexOf('.');
    if (dot == -1 || dot == path.length - 1) return fallback;
    final raw = path.substring(dot + 1).toLowerCase();
    if (raw.length > 5) return fallback;
    return raw;
  }
}

class _DemoAssetSpec {
  const _DemoAssetSpec({
    required this.assetPath,
    required this.previewImageAssetPath,
    required this.type,
    required this.durationMs,
  });

  final String assetPath;
  final String previewImageAssetPath;
  final MediaType type;
  final int durationMs;
}

/// Built-in demo media source (used when user explicitly chooses Demo-Medien
/// on simulators/devices without gallery access or in tests).
class DemoMediaSource implements MediaSourceService {
  DemoMediaSource({Random? random}) : _random = random ?? Random();

  final Random _random;
  final Uuid _uuid = const Uuid();

  static const List<_DemoAssetSpec> _catalog = [
    _DemoAssetSpec(
      assetPath: 'assets/demo/demo_photo_1.png',
      previewImageAssetPath: 'assets/demo/demo_photo_1.png',
      type: MediaType.image,
      durationMs: 0,
    ),
    _DemoAssetSpec(
      assetPath: 'assets/demo/demo_photo_2.png',
      previewImageAssetPath: 'assets/demo/demo_photo_2.png',
      type: MediaType.image,
      durationMs: 0,
    ),
    _DemoAssetSpec(
      assetPath: 'assets/demo/demo_photo_3.png',
      previewImageAssetPath: 'assets/demo/demo_photo_3.png',
      type: MediaType.image,
      durationMs: 0,
    ),
    _DemoAssetSpec(
      assetPath: 'assets/demo/demo_photo_4.png',
      previewImageAssetPath: 'assets/demo/demo_photo_4.png',
      type: MediaType.image,
      durationMs: 0,
    ),
    _DemoAssetSpec(
      assetPath: 'assets/demo/demo_photo_5.png',
      previewImageAssetPath: 'assets/demo/demo_photo_5.png',
      type: MediaType.image,
      durationMs: 0,
    ),
    _DemoAssetSpec(
      assetPath: 'assets/demo/demo_photo_6.png',
      previewImageAssetPath: 'assets/demo/demo_photo_6.png',
      type: MediaType.image,
      durationMs: 0,
    ),
    _DemoAssetSpec(
      assetPath: 'assets/demo/demo_video_short.mp4',
      previewImageAssetPath: 'assets/demo/demo_photo_2.png',
      type: MediaType.video,
      durationMs: 4000,
    ),
    _DemoAssetSpec(
      assetPath: 'assets/demo/demo_video_long.mp4',
      previewImageAssetPath: 'assets/demo/demo_photo_4.png',
      type: MediaType.video,
      durationMs: 12000,
    ),
  ];

  @override
  Future<MediaPermissionResult> requestPermission() async =>
      MediaPermissionResult.authorized;

  @override
  Future<List<LocalMediaItem>> pickRandomDeck({
    required int count,
    required MediaMode mediaMode,
    Set<String> excludeAssetIds = const {},
  }) async {
    final pool = _catalog.where((e) => mediaMode.accepts(e.type)).toList();
    if (pool.isEmpty) return const [];

    final preferred =
        pool.where((e) => !excludeAssetIds.contains(e.assetPath)).toList();
    final sourcePool = preferred.isNotEmpty ? preferred : pool;

    final photos = sourcePool.where((e) => e.type == MediaType.image).toList()
      ..shuffle(_random);
    final videos = sourcePool.where((e) => e.type == MediaType.video).toList()
      ..shuffle(_random);

    final selectedSpecs = <_DemoAssetSpec>[];
    if (mediaMode == MediaMode.mixed &&
        count >= 4 &&
        photos.isNotEmpty &&
        videos.isNotEmpty) {
      final targetPhotos = max(1, (count * 0.7).ceil());
      final targetVideos = count - targetPhotos;
      for (var i = 0; i < targetPhotos; i++) {
        selectedSpecs.add(photos[i % photos.length]);
      }
      for (var i = 0; i < targetVideos; i++) {
        selectedSpecs.add(videos[i % videos.length]);
      }
      selectedSpecs.shuffle(_random);
    } else {
      final shuffled = List<_DemoAssetSpec>.from(sourcePool)..shuffle(_random);
      for (var i = 0; i < count; i++) {
        selectedSpecs.add(shuffled[i % shuffled.length]);
        if (i % shuffled.length == shuffled.length - 1) {
          shuffled.shuffle(_random);
        }
      }
    }

    final result = <LocalMediaItem>[];
    for (final spec in selectedSpecs) {
      final thumbData = await rootBundle.load(spec.previewImageAssetPath);
      result.add(
        LocalMediaItem(
          id: _uuid.v4(),
          type: spec.type,
          durationMs: spec.durationMs,
          thumbnailBytes: thumbData.buffer.asUint8List(),
          assetId: spec.assetPath,
          isDemo: true,
          demoAssetPath: spec.assetPath,
        ),
      );
    }
    return result;
  }

  @override
  Future<LocalMediaItem?> pickSingleReplacement({
    required MediaMode mediaMode,
    Set<String> excludeAssetIds = const {},
  }) async {
    final list = await pickRandomDeck(
      count: 1,
      mediaMode: mediaMode,
      excludeAssetIds: excludeAssetIds,
    );
    return list.isEmpty ? null : list.first;
  }

  @override
  Future<PreparedMediaPayload> prepareUploadPayload(LocalMediaItem item) async {
    final assetPath = item.demoAssetPath ?? item.assetId!;
    final data = await rootBundle.load(assetPath);
    final bytes = data.buffer.asUint8List();
    final ext = assetPath.split('.').last.toLowerCase();

    if (item.isVideo) {
      final tempDir = await getTemporaryDirectory();
      final outFile = File('${tempDir.path}/demo_upload_${item.id}.$ext');
      await outFile.writeAsBytes(bytes, flush: true);
      return PreparedMediaPayload(
        mediaId: item.id,
        type: MediaType.video,
        durationMs: item.durationMs,
        ext: ext,
        filePath: outFile.path,
      );
    }

    return PreparedMediaPayload(
      mediaId: item.id,
      type: MediaType.image,
      durationMs: 0,
      ext: ext,
      bytes: bytes,
    );
  }
}
