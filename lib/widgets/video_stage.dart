import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../theme/app_theme.dart';

class VideoStage extends StatefulWidget {
  const VideoStage({
    super.key,
    this.filePath,
    this.assetPath,
    this.networkUrl,
    this.durationMs = 0,
    this.autoPlay = true,
  });

  final String? filePath;
  final String? assetPath;
  final String? networkUrl;
  final int durationMs;
  final bool autoPlay;

  @override
  State<VideoStage> createState() => _VideoStageState();
}

class _VideoStageState extends State<VideoStage> {
  VideoPlayerController? _controller;
  bool _initialized = false;
  bool _failed = false;
  bool _muted = false;

  @override
  void initState() {
    super.initState();
    _initController();
  }

  @override
  void didUpdateWidget(VideoStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath ||
        oldWidget.assetPath != widget.assetPath ||
        oldWidget.networkUrl != widget.networkUrl) {
      _disposeController();
      _initController();
    }
  }

  Future<void> _initController() async {
    _initialized = false;
    _failed = false;

    try {
      final VideoPlayerController controller;
      if (widget.filePath != null &&
          widget.filePath!.isNotEmpty &&
          File(widget.filePath!).existsSync()) {
        controller = VideoPlayerController.file(File(widget.filePath!));
      } else if (widget.assetPath != null && widget.assetPath!.isNotEmpty) {
        controller = VideoPlayerController.asset(widget.assetPath!);
      } else if (widget.networkUrl != null && widget.networkUrl!.isNotEmpty) {
        controller = VideoPlayerController.networkUrl(
          Uri.parse(widget.networkUrl!),
        );
      } else {
        setState(() => _failed = true);
        return;
      }

      _controller = controller;
      await controller.initialize();
      await controller.setLooping(true);
      await controller.setVolume(_muted ? 0.0 : 1.0);
      if (widget.autoPlay) {
        await controller.play();
      }
      if (mounted) {
        setState(() => _initialized = true);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _failed = true);
      }
    }
  }

  void _disposeController() {
    final c = _controller;
    _controller = null;
    c?.dispose();
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  Future<void> _toggleMute() async {
    final next = !_muted;
    setState(() => _muted = next);
    try {
      await _controller?.setVolume(next ? 0.0 : 1.0);
    } catch (_) {}
  }

  Future<void> _togglePlay() async {
    final c = _controller;
    if (c == null || !_initialized) return;
    if (c.value.isPlaying) {
      await c.pause();
    } else {
      await c.play();
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final secs = (widget.durationMs / 1000).ceil();
    if (_failed) {
      return Container(
        color: AppColors.surfaceElevated,
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.videocam_rounded,
              size: 48,
              color: AppColors.sky,
            ),
            const SizedBox(height: 10),
            Text(
              secs > 0 ? 'Video (${secs}s)' : 'Video wird abgespielt',
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    if (!_initialized || _controller == null) {
      return Container(
        color: AppColors.surface,
        alignment: Alignment.center,
        child: const CircularProgressIndicator(color: AppColors.sky),
      );
    }

    final controller = _controller!;
    final aspect = controller.value.aspectRatio > 0
        ? controller.value.aspectRatio
        : 9 / 16;

    return GestureDetector(
      onTap: _togglePlay,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            color: Colors.black,
            alignment: Alignment.center,
            child: AspectRatio(
              aspectRatio: aspect,
              child: VideoPlayer(controller),
            ),
          ),
          Positioned(
            top: 12,
            left: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white24),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.videocam_rounded,
                    size: 14,
                    color: AppColors.sky,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    secs > 0 ? 'Video · ${secs}s' : 'Video',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 12,
            right: 12,
            child: IconButton.filled(
              onPressed: _toggleMute,
              style: IconButton.styleFrom(
                backgroundColor: Colors.black.withValues(alpha: 0.65),
                foregroundColor: Colors.white,
              ),
              icon: Icon(
                _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                size: 20,
              ),
              tooltip: _muted ? 'Ton einschalten' : 'Stummschalten',
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: VideoProgressIndicator(
              controller,
              allowScrubbing: false,
              padding: EdgeInsets.zero,
              colors: const VideoProgressColors(
                playedColor: AppColors.sky,
                bufferedColor: Colors.white24,
                backgroundColor: Colors.black38,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
