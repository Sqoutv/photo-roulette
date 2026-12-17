import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/game_state.dart';
import '../models/lobby_settings.dart';
import '../models/player.dart';
import '../services/game_controller.dart';
import '../theme/app_theme.dart';
import '../utils/qr_join_parser.dart';
import '../widgets/player_avatar.dart';
import '../widgets/scoring_info_sheet.dart';
import 'game_screen.dart';
import 'media_prep_screen.dart';

class LobbyScreen extends StatefulWidget {
  const LobbyScreen({super.key, required this.controller});

  static const String routeName = '/lobby';

  final GameController controller;

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  bool _navigatedToGame = false;
  bool _openingReviewSheet = false;
  String? _shownError;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final ctrl = widget.controller;
    final err = ctrl.lastError;
    if (err != null && err != _shownError) {
      _shownError = err;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err)),
      );
      ctrl.clearError();
      _shownError = null;
    }

    if (ctrl.connectionLost && !_navigatedToGame) {
      unawaited(ctrl.leaveLobby());
      Navigator.of(context).popUntil((route) => route.isFirst);
      return;
    }

    if (ctrl.snapshot.phase != GamePhase.lobby && !_navigatedToGame) {
      _navigatedToGame = true;
      Navigator.of(context)
          .push(
            MaterialPageRoute<void>(
              settings: const RouteSettings(name: GameScreen.routeName),
              builder: (_) => GameScreen(controller: ctrl),
            ),
          )
          .then((_) {
        _navigatedToGame = false;
        if (mounted) {
          _maybeOpenMediaSelectionIfNeeded();
        }
      });
      return;
    }

    _maybeOpenMediaSelectionIfNeeded();
  }

  void _maybeOpenMediaSelectionIfNeeded() {
    if (!mounted) return;
    final ctrl = widget.controller;
    final shouldOpen = ctrl.needsFreshDeckAfterGame ||
        (!ctrl.isHost && ctrl.needsDeckReview);
    if (shouldOpen &&
        !_openingReviewSheet &&
        !_navigatedToGame &&
        ctrl.snapshot.phase == GamePhase.lobby) {
      _openingReviewSheet = true;
      Navigator.of(context)
          .push(
            MaterialPageRoute<void>(
              builder: (_) => MediaPrepScreen(
                controller: ctrl,
                editExistingLobby: true,
              ),
            ),
          )
          .then((_) {
        _openingReviewSheet = false;
      });
    }
  }

  void _showQrModal(BuildContext context, String ip, int port) {
    final address = '$ip:$port';
    final qrPayload = QrJoinParser.format(ip, port);
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'WLAN-Lobby teilen',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: QrImageView(
                  data: qrPayload,
                  version: QrVersions.auto,
                  size: 180,
                ),
              ),
              const SizedBox(height: 14),
              SelectableText(
                address,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.sky,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Im selben WLAN erscheint die Lobby auch automatisch in der Liste.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Schließen'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _leaveLobby() async {
    await widget.controller.leaveLobby();
    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final snap = ctrl.snapshot;
        final settings = snap.settings;
        final players = snap.players;
        final me = ctrl.localPlayer;
        final ip = snap.hostIp ?? '127.0.0.1';
        final port = snap.hostPort ?? 8765;

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) async {
            if (!didPop) {
              await _leaveLobby();
            }
          },
          child: Scaffold(
            appBar: AppBar(
              leading: IconButton(
                icon: const Icon(Icons.logout_rounded),
                tooltip: 'Lobby verlassen',
                onPressed: _leaveLobby,
              ),
              title: Text(snap.lobbyName),
              actions: [
                IconButton(
                  onPressed: () => showScoringInfoSheet(context),
                  icon: const Icon(Icons.balance_rounded),
                  tooltip: 'Punkteformel',
                ),
                IconButton(
                  onPressed: () => _showQrModal(context, ip, port),
                  icon: const Icon(Icons.qr_code_2_rounded),
                  tooltip: 'QR-Code & IP',
                ),
              ],
            ),
            body: AppBackdrop(
              child: SafeArea(
                child: ResponsiveContainer(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Column(
                    children: [
                      // Connection / Upload status chip
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.wifi_tethering_rounded,
                              color: AppColors.sky,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                ctrl.isUploading
                                    ? 'Lädt Medien hoch (${ctrl.uploadedCount}/${ctrl.uploadTotal})...'
                                    : 'WLAN: $ip:$port',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => MediaPrepScreen(
                                      controller: ctrl,
                                      editExistingLobby: true,
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.photo_library_rounded, size: 16),
                              label: Text(
                                ctrl.selectedDeck.isEmpty
                                    ? 'Medien wählen'
                                    : 'Auswahl ändern',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: ListView(
                          children: [
                            _SettingsCard(
                              settings: settings,
                              isHost: ctrl.isHost,
                              onChanged: ctrl.updateHostSettings,
                            ),
                            const SizedBox(height: 14),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Spieler (${players.length})',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (ctrl.isHost)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (players.any((p) => p.isBot))
                                        TextButton(
                                          onPressed: ctrl.removeTestBots,
                                          child: const Text('Bots entfernen'),
                                        ),
                                      TextButton.icon(
                                        key: const Key('add_bot_btn'),
                                        onPressed: ctrl.addTestBot,
                                        icon: const Icon(
                                          Icons.smart_toy_rounded,
                                          size: 17,
                                        ),
                                        label: const Text('+ Test-Bot'),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ...players.map((p) => _PlayerRow(player: p)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (ctrl.selectedDeck.isEmpty && !ctrl.isUploading)
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const Key('select_media_btn'),
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => MediaPrepScreen(
                                    controller: ctrl,
                                    editExistingLobby: true,
                                  ),
                                ),
                              );
                            },
                            icon: Icon(
                              settings.mediaMode == MediaMode.videosOnly
                                  ? Icons.videocam_rounded
                                  : Icons.photo_library_rounded,
                            ),
                            label: Text(switch (settings.mediaMode) {
                              MediaMode.photosOnly => 'Fotos auswählen',
                              MediaMode.mixed => 'Fotos & Videos auswählen',
                              MediaMode.videosOnly => 'Videos auswählen',
                            }),
                          ),
                        )
                      else if (ctrl.needsDeckReview && !ctrl.isUploading)
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const Key('review_media_btn'),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.amber,
                              foregroundColor: Colors.black,
                            ),
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => MediaPrepScreen(
                                    controller: ctrl,
                                    editExistingLobby: true,
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.fact_check_rounded),
                            label: const Text('Modus geändert – Medien prüfen'),
                          ),
                        )
                      else if (ctrl.isHost)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (ctrl.startBlockedReason != null) ...[
                              Container(
                                key: const Key('start_blocked_hint'),
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.amber.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: AppColors.amber.withValues(
                                      alpha: 0.55,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.info_outline_rounded,
                                      size: 18,
                                      color: AppColors.amber,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        ctrl.startBlockedReason!,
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
                            FilledButton.icon(
                              key: const Key('start_game_btn'),
                              onPressed: ctrl.canHostStartGame
                                  ? ctrl.startGame
                                  : null,
                              icon: ctrl.isStartingGame
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.play_arrow_rounded),
                              label: Text(
                                ctrl.isStartingGame
                                    ? 'Prüfe Spieler...'
                                    : 'Spiel starten',
                              ),
                            ),
                          ],
                        )
                      else
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const Key('ready_toggle_btn'),
                            onPressed: ctrl.toggleReady,
                            style: FilledButton.styleFrom(
                              backgroundColor: (me?.isReady ?? false)
                                  ? AppColors.success
                                  : AppColors.primary,
                            ),
                            icon: Icon(
                              (me?.isReady ?? false)
                                  ? Icons.check_circle_rounded
                                  : Icons.hourglass_top_rounded,
                            ),
                            label: Text(
                              (me?.isReady ?? false)
                                  ? 'Bereit – warte auf den Host'
                                  : 'Ich bin bereit',
                            ),
                          ),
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
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.settings,
    required this.isHost,
    required this.onChanged,
  });

  final LobbySettings settings;
  final bool isHost;
  final ValueChanged<LobbySettings> onChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.tune_rounded, color: AppColors.amber, size: 20),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Spielregeln',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                if (!isHost)
                  const Text(
                    'Nur Host',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            _SettingSliderRow(
              label: 'Rundenanzahl',
              valueLabel: '${settings.totalRounds} Runden',
              value: settings.totalRounds.toDouble(),
              min: LobbySettings.minTotalRounds.toDouble(),
              max: LobbySettings.maxTotalRounds.toDouble(),
              divisions:
                  LobbySettings.maxTotalRounds - LobbySettings.minTotalRounds,
              enabled: isHost,
              onDecrement: settings.totalRounds > LobbySettings.minTotalRounds
                  ? () => onChanged(
                        settings.copyWith(totalRounds: settings.totalRounds - 1),
                      )
                  : null,
              onIncrement: settings.totalRounds < LobbySettings.maxTotalRounds
                  ? () => onChanged(
                        settings.copyWith(totalRounds: settings.totalRounds + 1),
                      )
                  : null,
              onChanged: (v) =>
                  onChanged(settings.copyWith(totalRounds: v.round())),
              decrementKey: const Key('rounds_dec_btn'),
              incrementKey: const Key('rounds_inc_btn'),
            ),
            const Divider(color: AppColors.border, height: 22),
            _SettingSliderRow(
              label: 'Rundenzeit (Minimum)',
              subtitle:
                  'Videos laufen mindestens so lange wie ihre eigene Länge.',
              valueLabel: '${settings.roundDurationSeconds}s',
              value: settings.roundDurationSeconds.toDouble(),
              min: LobbySettings.minRoundDurationSeconds.toDouble(),
              max: LobbySettings.maxRoundDurationSeconds.toDouble(),
              divisions: LobbySettings.maxRoundDurationSeconds -
                  LobbySettings.minRoundDurationSeconds,
              enabled: isHost,
              onDecrement: settings.roundDurationSeconds >
                      LobbySettings.minRoundDurationSeconds
                  ? () => onChanged(
                        settings.copyWith(
                          roundDurationSeconds:
                              settings.roundDurationSeconds - 1,
                        ),
                      )
                  : null,
              onIncrement: settings.roundDurationSeconds <
                      LobbySettings.maxRoundDurationSeconds
                  ? () => onChanged(
                        settings.copyWith(
                          roundDurationSeconds:
                              settings.roundDurationSeconds + 1,
                        ),
                      )
                  : null,
              onChanged: (v) =>
                  onChanged(settings.copyWith(roundDurationSeconds: v.round())),
              decrementKey: const Key('duration_dec_btn'),
              incrementKey: const Key('duration_inc_btn'),
            ),
            const Divider(color: AppColors.border, height: 22),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.perm_media_rounded,
                      color: AppColors.sky,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Medienmodus',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (!isHost)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          settings.mediaMode.fullLabel,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.sky,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'Bei einem Wechsel bleiben passende Medien erhalten.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
                if (isHost) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<MediaMode>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment<MediaMode>(
                          value: MediaMode.photosOnly,
                          label: Text(
                            'Fotos',
                            key: Key('mode_photos_btn'),
                          ),
                          icon: Icon(Icons.photo_rounded, size: 17),
                        ),
                        ButtonSegment<MediaMode>(
                          value: MediaMode.mixed,
                          label: Text(
                            'Mix',
                            key: Key('mode_mixed_btn'),
                          ),
                          icon: Icon(Icons.auto_awesome_rounded, size: 17),
                        ),
                        ButtonSegment<MediaMode>(
                          value: MediaMode.videosOnly,
                          label: Text(
                            'Videos',
                            key: Key('mode_videos_btn'),
                          ),
                          icon: Icon(Icons.videocam_rounded, size: 17),
                        ),
                      ],
                      selected: {settings.mediaMode},
                      onSelectionChanged: (selection) {
                        if (selection.isEmpty) return;
                        onChanged(settings.copyWith(mediaMode: selection.first));
                      },
                    ),
                  ),
                ],
              ],
            ),
            const Divider(color: AppColors.border, height: 22),
            Row(
              children: [
                const Icon(
                  Icons.add_reaction_rounded,
                  color: AppColors.amber,
                  size: 20,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Vorschau & Emoji-Reaktionen',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Zeigt Foto/Video nach jeder Runde mit Live-Emojis (10 s bzw. Videolänge).',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (isHost)
                  Switch.adaptive(
                    key: const Key('reveal_preview_switch'),
                    value: settings.enableRevealPreviewAndReactions,
                    onChanged: (val) => onChanged(
                      settings.copyWith(enableRevealPreviewAndReactions: val),
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      settings.enableRevealPreviewAndReactions ? 'An' : 'Aus',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.sky,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingSliderRow extends StatelessWidget {
  const _SettingSliderRow({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.enabled,
    required this.onChanged,
    this.subtitle,
    this.onDecrement,
    this.onIncrement,
    this.decrementKey,
    this.incrementKey,
  });

  final String label;
  final String? subtitle;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final bool enabled;
  final ValueChanged<double> onChanged;
  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;
  final Key? decrementKey;
  final Key? incrementKey;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (enabled) ...[
              IconButton.outlined(
                key: decrementKey,
                onPressed: onDecrement,
                icon: const Icon(Icons.remove_rounded, size: 16),
                style: IconButton.styleFrom(
                  minimumSize: const Size(32, 32),
                  padding: EdgeInsets.zero,
                ),
              ),
              const SizedBox(width: 8),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                valueLabel,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.sky,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (enabled) ...[
              const SizedBox(width: 8),
              IconButton.outlined(
                key: incrementKey,
                onPressed: onIncrement,
                icon: const Icon(Icons.add_rounded, size: 16),
                style: IconButton.styleFrom(
                  minimumSize: const Size(32, 32),
                  padding: EdgeInsets.zero,
                ),
              ),
            ],
          ],
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(
            subtitle!,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ],
        if (enabled)
          Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
      ],
    );
  }
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({required this.player});

  final Player player;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: player.isConnected ? AppColors.border : AppColors.danger,
        ),
      ),
      child: Row(
        children: [
          PlayerAvatar.fromPlayer(
            player,
            size: 42,
            showReadyDot: true,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        player.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    if (player.isHost) ...[
                      const SizedBox(width: 6),
                      _Pill(label: 'HOST', color: AppColors.amber),
                    ],
                    if (player.isBot) ...[
                      const SizedBox(width: 6),
                      _Pill(label: 'BOT', color: AppColors.sky),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                _buildMediaStatusText(player),
              ],
            ),
          ),
          Icon(
            player.isReady ? Icons.check_circle_rounded : Icons.schedule_rounded,
            color: player.isReady ? AppColors.success : AppColors.textSecondary,
            size: 20,
          ),
        ],
      ),
    );
  }

  Widget _buildMediaStatusText(Player player) {
    if (player.isBot) {
      return const Text(
        'Test-Bot · stimmt automatisch ab',
        style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
      );
    }
    if (player.totalMediaCount <= 0 || player.uploadedMediaCount == 0) {
      return const Text(
        'Keine Medien ausgewählt',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.amber,
        ),
      );
    }
    if (player.uploadedMediaCount < player.totalMediaCount) {
      return Text(
        'Lädt hoch: ${player.uploadedMediaCount}/${player.totalMediaCount}',
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.sky,
        ),
      );
    }
    if (!player.isReady) {
      return Text(
        '${player.uploadedMediaCount}/${player.totalMediaCount} Medien · noch nicht bestätigt',
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.amber,
        ),
      );
    }
    return Text(
      '${player.uploadedMediaCount}/${player.totalMediaCount} Medien bereit',
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: AppColors.success,
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}
