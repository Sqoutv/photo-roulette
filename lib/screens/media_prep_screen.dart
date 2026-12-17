import 'dart:async';

import 'package:flutter/material.dart';

import '../models/game_state.dart';
import '../models/lobby_settings.dart';
import '../models/media_item.dart';
import '../services/game_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/video_stage.dart';
import 'game_screen.dart';
import 'lobby_screen.dart';

class MediaPrepScreen extends StatefulWidget {
  const MediaPrepScreen({
    super.key,
    required this.controller,
    this.isPostJoinFlow = false,
    this.editExistingLobby = false,
  });

  final GameController controller;
  final bool isPostJoinFlow;
  final bool editExistingLobby;

  @override
  State<MediaPrepScreen> createState() => _MediaPrepScreenState();
}

class _MediaPrepScreenState extends State<MediaPrepScreen> {
  bool _navigatedToGame = false;
  late MediaMode _lastHostMediaMode;

  @override
  void initState() {
    super.initState();
    _lastHostMediaMode = widget.controller.snapshot.settings.mediaMode;
    widget.controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.controller.prepareDeckForLobby();
      }
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final ctrl = widget.controller;
    final hostMode = ctrl.snapshot.settings.mediaMode;
    if (hostMode != _lastHostMediaMode) {
      _lastHostMediaMode = hostMode;
      unawaited(ctrl.reconcileDeckForMode(hostMode, markForReview: true));
    }

    if (widget.isPostJoinFlow &&
        ctrl.snapshot.phase != GamePhase.lobby &&
        !_navigatedToGame) {
      _navigatedToGame = true;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: GameScreen.routeName),
          builder: (_) => GameScreen(controller: ctrl),
        ),
      );
    }
  }

  Future<void> _onContinue() async {
    final ctrl = widget.controller;
    if (ctrl.selectedDeck.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bitte wähle zuerst Fotos, Videos oder Demo-Medien aus.'),
        ),
      );
      return;
    }

    ctrl.markDeckReviewed();
    unawaited(ctrl.uploadSelectedDeck());
    if (widget.isPostJoinFlow) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: LobbyScreen.routeName),
          builder: (_) => LobbyScreen(controller: ctrl),
        ),
      );
    } else {
      Navigator.of(context).pop();
    }
  }

  void _openPreview(BuildContext context, int index, LocalMediaItem item) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppColors.surface,
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  Icon(
                    item.isVideo ? Icons.videocam_rounded : Icons.photo_rounded,
                    color: item.isVideo ? AppColors.sky : AppColors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item.isVideo
                          ? 'Video (${item.formattedDuration})'
                          : 'Foto #${index + 1}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: item.isVideo && item.demoAssetPath != null
                    ? VideoStage(
                        assetPath: item.demoAssetPath,
                        durationMs: item.durationMs,
                      )
                    : (item.thumbnailBytes != null
                        ? InteractiveViewer(
                            child: Image.memory(
                              item.thumbnailBytes!,
                              fit: BoxFit.contain,
                            ),
                          )
                        : const SizedBox(height: 220)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        await widget.controller.rerollSingle(index);
                      },
                      icon: const Icon(Icons.casino_rounded),
                      label: const Text('Dieses neu würfeln'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final width = MediaQuery.sizeOf(context).width;
        final cols = width > 560 ? 3 : 2;

        return PopScope(
          canPop: !widget.isPostJoinFlow,
          onPopInvokedWithResult: (didPop, _) async {
            if (!didPop && widget.isPostJoinFlow) {
              await ctrl.leaveLobby();
              if (context.mounted) Navigator.of(context).pop();
            }
          },
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Deine Zufallsauswahl'),
              actions: [
                if (ctrl.usingDemoMedia)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      label: const Text('Demo aktiv'),
                      avatar: const Icon(Icons.science_rounded, size: 16),
                      onPressed: () => ctrl.useGalleryMediaDeck(),
                    ),
                  ),
              ],
            ),
            body: AppBackdrop(
              child: SafeArea(
                child: ResponsiveContainer(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              switch (ctrl.snapshot.settings.mediaMode) {
                                MediaMode.photosOnly => Icons.photo_rounded,
                                MediaMode.mixed => Icons.auto_awesome_rounded,
                                MediaMode.videosOnly => Icons.videocam_rounded,
                              },
                              color: AppColors.sky,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Modus: ${ctrl.snapshot.settings.mediaMode.fullLabel}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (ctrl.modeChangeNotice != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          key: const Key('mode_change_notice_banner'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.amber.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: AppColors.amber.withValues(alpha: 0.6),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.info_outline_rounded,
                                color: AppColors.amber,
                                size: 19,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  ctrl.modeChangeNotice!,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    const SizedBox(height: 12),
                    Expanded(
                      child: _buildBody(context, ctrl, cols),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('reroll_all_btn'),
                            onPressed: ctrl.deckStatus == MediaDeckStatus.loading
                                ? null
                                : () => ctrl.rerollAll(),
                            icon: const Icon(Icons.shuffle_rounded),
                            label: const Text('Neu würfeln'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton.icon(
                            key: const Key('continue_media_btn'),
                            onPressed: ctrl.isConnecting ||
                                    ctrl.selectedDeck.isEmpty
                                ? null
                                : _onContinue,
                            icon: ctrl.isConnecting
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.arrow_forward_rounded),
                            label: Text(
                              widget.isPostJoinFlow
                                  ? 'In die Lobby'
                                  : 'Übernehmen',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, GameController ctrl, int cols) {
    if (ctrl.deckStatus == MediaDeckStatus.loading) {
      final loadingLabel = switch (ctrl.snapshot.settings.mediaMode) {
        MediaMode.photosOnly => 'Zufällige Fotos werden geladen...',
        MediaMode.videosOnly => 'Zufällige Videos werden geladen...',
        MediaMode.mixed => 'Zufällige Fotos & Videos werden geladen...',
      };
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: AppColors.primary),
            const SizedBox(height: 14),
            Text(
              loadingLabel,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ),
      );
    }

    if (ctrl.selectedDeck.isEmpty) {
      return Center(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.photo_library_outlined,
                  size: 46,
                  color: AppColors.amber,
                ),
                const SizedBox(height: 12),
                Text(
                  ctrl.deckMessage ??
                      'Keine Medien in der Galerie gefunden.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(height: 1.4),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => ctrl.loadRandomDeck(forceReload: true),
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Erneut prüfen'),
                    ),
                    FilledButton.icon(
                      key: const Key('use_demo_media_btn'),
                      onPressed: () => ctrl.useDemoMediaDeck(),
                      icon: const Icon(Icons.science_rounded),
                      label: const Text('Demo-Medien nutzen'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return GridView.builder(
      itemCount: ctrl.selectedDeck.length,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: cols,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 0.84,
      ),
      itemBuilder: (context, index) {
        final item = ctrl.selectedDeck[index];
        final isRerolling = ctrl.isRerollingIndex(index);

        return _MediaDeckTile(
          item: item,
          index: index,
          isRerolling: isRerolling,
          onTap: () => _openPreview(context, index, item),
          onReroll: () => ctrl.rerollSingle(index),
        );
      },
    );
  }
}

class _MediaDeckTile extends StatelessWidget {
  const _MediaDeckTile({
    required this.item,
    required this.index,
    required this.isRerolling,
    required this.onTap,
    required this.onReroll,
  });

  final LocalMediaItem item;
  final int index;
  final bool isRerolling;
  final VoidCallback onTap;
  final VoidCallback onReroll;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: Material(
        key: ValueKey('${item.id}_$isRerolling'),
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (item.thumbnailBytes != null)
                Image.memory(
                  item.thumbnailBytes!,
                  fit: BoxFit.cover,
                )
              else
                Container(
                  color: AppColors.surfaceElevated,
                  alignment: Alignment.center,
                  child: const Icon(Icons.image_outlined, size: 36),
                ),
              // Subtle bottom gradient for badge legibility
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 52,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.72),
                      ],
                    ),
                  ),
                ),
              ),
              if (item.isVideo)
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.play_arrow_rounded,
                          size: 14,
                          color: AppColors.sky,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          item.formattedDuration,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Positioned(
                top: 8,
                left: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '#${index + 1}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 6,
                bottom: 6,
                child: IconButton.filled(
                  key: Key('reroll_card_$index'),
                  onPressed: isRerolling ? null : onReroll,
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.surfaceElevated.withValues(
                      alpha: 0.92,
                    ),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(38, 38),
                    padding: EdgeInsets.zero,
                  ),
                  tooltip: 'Dieses Medium neu würfeln',
                  icon: isRerolling
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.casino_rounded, size: 19),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
