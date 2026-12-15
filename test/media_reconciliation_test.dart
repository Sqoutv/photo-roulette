import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:photo_roulette/models/lobby_settings.dart';
import 'package:photo_roulette/models/media_item.dart';
import 'package:photo_roulette/services/game_controller.dart';
import 'package:photo_roulette/services/media_source_service.dart';

class _StubMediaSource implements MediaSourceService {
  int _counter = 0;

  @override
  Future<MediaPermissionResult> requestPermission() async =>
      MediaPermissionResult.authorized;

  @override
  Future<List<LocalMediaItem>> pickRandomDeck({
    required int count,
    required MediaMode mediaMode,
    Set<String> excludeAssetIds = const {},
  }) async {
    final result = <LocalMediaItem>[];
    for (var i = 0; i < count; i++) {
      _counter++;
      final type = switch (mediaMode) {
        MediaMode.photosOnly => MediaType.image,
        MediaMode.videosOnly => MediaType.video,
        MediaMode.mixed => i.isEven ? MediaType.image : MediaType.video,
      };
      result.add(
        LocalMediaItem(
          id: 'new_${type.name}_$_counter',
          type: type,
          durationMs: type == MediaType.video ? 5000 : 0,
          thumbnailBytes: Uint8List(0),
          assetId: 'new_asset_$_counter',
        ),
      );
    }
    return result;
  }

  @override
  Future<LocalMediaItem?> pickSingleReplacement({
    required MediaMode mediaMode,
    Set<String> excludeAssetIds = const {},
  }) async =>
      null;

  @override
  Future<PreparedMediaPayload> prepareUploadPayload(LocalMediaItem item) =>
      throw UnimplementedError();
}

List<LocalMediaItem> _makeMixedDeck({required int photos, required int videos}) {
  return [
    for (var i = 0; i < photos; i++)
      LocalMediaItem(
        id: 'orig_photo_$i',
        type: MediaType.image,
        durationMs: 0,
        thumbnailBytes: Uint8List(0),
        assetId: 'orig_photo_asset_$i',
      ),
    for (var i = 0; i < videos; i++)
      LocalMediaItem(
        id: 'orig_video_$i',
        type: MediaType.video,
        durationMs: 6000,
        thumbnailBytes: Uint8List(0),
        assetId: 'orig_video_asset_$i',
      ),
  ];
}

void main() {
  group('GameController.reconcileDeckForMode', () {
    test('mixed -> photosOnly keeps all 7 photos and replaces only the 3 videos',
        () async {
      final stub = _StubMediaSource();
      final ctrl = GameController(gallerySource: stub, demoSource: stub);
      addTearDown(ctrl.dispose);

      final initial = _makeMixedDeck(photos: 7, videos: 3);
      ctrl.setTestDeck(initial, mediaMode: MediaMode.mixed);

      await ctrl.reconcileDeckForMode(MediaMode.photosOnly);

      expect(ctrl.selectedDeck.length, 10);
      expect(ctrl.selectedDeck.every((m) => m.type == MediaType.image), isTrue);
      for (var i = 0; i < 7; i++) {
        expect(
          ctrl.selectedDeck.any((m) => m.id == 'orig_photo_$i'),
          isTrue,
        );
      }
      expect(ctrl.needsDeckReview, isTrue);
      expect(ctrl.modeChangeNotice, isNotNull);
    });

    test('mixed -> videosOnly keeps all 3 videos and replaces only the 7 photos',
        () async {
      final stub = _StubMediaSource();
      final ctrl = GameController(gallerySource: stub, demoSource: stub);
      addTearDown(ctrl.dispose);

      final initial = _makeMixedDeck(photos: 7, videos: 3);
      ctrl.setTestDeck(initial, mediaMode: MediaMode.mixed);

      await ctrl.reconcileDeckForMode(MediaMode.videosOnly);

      expect(ctrl.selectedDeck.length, 10);
      expect(ctrl.selectedDeck.every((m) => m.type == MediaType.video), isTrue);
      for (var i = 0; i < 3; i++) {
        expect(
          ctrl.selectedDeck.any((m) => m.id == 'orig_video_$i'),
          isTrue,
        );
      }
      expect(ctrl.needsDeckReview, isTrue);
    });

    test('photosOnly -> mixed keeps all 10 existing photos without deleting them',
        () async {
      final stub = _StubMediaSource();
      final ctrl = GameController(gallerySource: stub, demoSource: stub);
      addTearDown(ctrl.dispose);

      final initial = _makeMixedDeck(photos: 10, videos: 0);
      ctrl.setTestDeck(initial, mediaMode: MediaMode.photosOnly);

      await ctrl.reconcileDeckForMode(MediaMode.mixed);

      expect(ctrl.selectedDeck.length, 10);
      expect(
        ctrl.selectedDeck.map((e) => e.id).toList(),
        initial.map((e) => e.id).toList(),
      );
      expect(ctrl.needsDeckReview, isTrue);
    });

    test('videosOnly -> mixed keeps all 10 existing videos without deleting them',
        () async {
      final stub = _StubMediaSource();
      final ctrl = GameController(gallerySource: stub, demoSource: stub);
      addTearDown(ctrl.dispose);

      final initial = _makeMixedDeck(photos: 0, videos: 10);
      ctrl.setTestDeck(initial, mediaMode: MediaMode.videosOnly);

      await ctrl.reconcileDeckForMode(MediaMode.mixed);

      expect(ctrl.selectedDeck.length, 10);
      expect(
        ctrl.selectedDeck.map((e) => e.id).toList(),
        initial.map((e) => e.id).toList(),
      );
      expect(ctrl.needsDeckReview, isTrue);
    });

    test('photosOnly -> videosOnly replaces all 10 items with videos', () async {
      final stub = _StubMediaSource();
      final ctrl = GameController(gallerySource: stub, demoSource: stub);
      addTearDown(ctrl.dispose);

      ctrl.setTestDeck(
        _makeMixedDeck(photos: 10, videos: 0),
        mediaMode: MediaMode.photosOnly,
      );
      await ctrl.reconcileDeckForMode(MediaMode.videosOnly);

      expect(ctrl.selectedDeck.length, 10);
      expect(ctrl.selectedDeck.every((m) => m.type == MediaType.video), isTrue);
      expect(ctrl.needsDeckReview, isTrue);
    });
  });
}
