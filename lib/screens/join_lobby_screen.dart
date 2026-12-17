import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/protocol_message.dart';
import '../services/game_controller.dart';
import '../services/startup_permissions_service.dart';
import '../theme/app_theme.dart';
import '../utils/qr_join_parser.dart';
import 'media_prep_screen.dart';
import 'qr_scan_screen.dart';

class JoinLobbyScreen extends StatefulWidget {
  const JoinLobbyScreen({super.key, required this.controller});

  final GameController controller;

  @override
  State<JoinLobbyScreen> createState() => _JoinLobbyScreenState();
}

class _JoinLobbyScreenState extends State<JoinLobbyScreen> {
  final TextEditingController _ipController = TextEditingController();
  final TextEditingController _portController =
      TextEditingController(text: '8765');

  @override
  void initState() {
    super.initState();
    widget.controller.startDiscovery();
  }

  @override
  void dispose() {
    widget.controller.stopDiscovery();
    _ipController.dispose();
    _portController.dispose();
    super.dispose();
  }

  Future<void> _connectTo(String ip, int port) async {
    final ok = await widget.controller.joinLobby(hostIp: ip, port: port);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => MediaPrepScreen(
            controller: widget.controller,
            isPostJoinFlow: true,
          ),
        ),
      );
    } else {
      widget.controller.startDiscovery();
      final err = widget.controller.lastError;
      if (err != null) {
        final showSettings = widget.controller.lastErrorIsLocalNetworkBlocked;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(err),
            action: showSettings
                ? SnackBarAction(
                    label: 'Einstellungen',
                    onPressed: () {
                      openAppSettings();
                    },
                  )
                : null,
          ),
        );
      }
    }
  }

  Future<void> _scanQrAndJoin() async {
    final granted = await StartupPermissionsService.requestCameraPermission();
    if (!mounted) return;
    if (!granted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Für den QR-Code-Scanner wird Kamerazugriff benötigt.',
          ),
          action: SnackBarAction(
            label: 'Einstellungen',
            onPressed: () {
              openAppSettings();
            },
          ),
        ),
      );
      return;
    }

    final target = await Navigator.of(context).push<QrJoinTarget>(
      MaterialPageRoute<QrJoinTarget>(
        builder: (_) => const QrScanScreen(),
      ),
    );
    if (target == null || !mounted) return;
    _ipController.text = target.hostIp;
    _portController.text = target.port.toString();
    await _connectTo(target.hostIp, target.port);
  }

  Future<void> _showManualJoinSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(Icons.lan_rounded, color: AppColors.sky),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Manuell per IP verbinden',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      key: const Key('manual_ip_field'),
                      controller: _ipController,
                      autofocus: true,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Host-IP',
                        hintText: '192.168.1.42',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 1,
                    child: TextField(
                      key: const Key('manual_port_field'),
                      controller: _portController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Port',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: ActionChip(
                  label: const Text('127.0.0.1 (Lokal)'),
                  onPressed: () {
                    _ipController.text = '127.0.0.1';
                    _portController.text = '8765';
                  },
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                key: const Key('manual_connect_submit_btn'),
                onPressed: () {
                  final ip = _ipController.text.trim();
                  final port =
                      int.tryParse(_portController.text.trim()) ?? 8765;
                  if (ip.isEmpty) return;
                  Navigator.of(ctx).pop();
                  _connectTo(ip, port);
                },
                child: const Text('Verbinden'),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final lobbies = ctrl.discoveredLobbies;

        return Scaffold(
          appBar: AppBar(title: const Text('Lobby beitreten')),
          body: AppBackdrop(
            child: SafeArea(
              child: ResponsiveContainer(
                padding: const EdgeInsets.all(16),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FilledButton.icon(
                        key: const Key('scan_qr_btn'),
                        onPressed: ctrl.isConnecting ? null : _scanQrAndJoin,
                        icon: const Icon(Icons.qr_code_scanner_rounded),
                        label: const Text('QR-Code scannen'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        key: const Key('manual_join_btn'),
                        onPressed:
                            ctrl.isConnecting ? null : _showManualJoinSheet,
                        icon: const Icon(Icons.lan_rounded),
                        label: const Text('Manuell beitreten'),
                      ),
                      const SizedBox(height: 16),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.radar_rounded,
                                    color: AppColors.sky,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  const Expanded(
                                    child: Text(
                                      'Lobbys im WLAN',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 16,
                                      ),
                                    ),
                                  ),
                                  TextButton.icon(
                                    key: const Key('refresh_discovery_btn'),
                                    onPressed: () => ctrl.refreshDiscovery(),
                                    icon: const Icon(
                                      Icons.refresh_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('Neu suchen'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Alle Spieler müssen im selben WLAN sein.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              if (ctrl.localNetworkLikelyBlocked) ...[
                                const SizedBox(height: 10),
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: AppColors.amber.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: AppColors.amber.withValues(alpha: 0.55),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.wifi_lock_rounded,
                                        size: 18,
                                        color: AppColors.amber,
                                      ),
                                      const SizedBox(width: 8),
                                      const Expanded(
                                        child: Text(
                                          'Zugriff auf das lokale Netzwerk ist ggf. blockiert. Aktiviere „Lokales Netzwerk“ in den iOS-Einstellungen.',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () => openAppSettings(),
                                        child: const Text('Öffnen'),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              if (lobbies.isEmpty)
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 24,
                                    horizontal: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceElevated,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: const Column(
                                    children: [
                                      SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: AppColors.sky,
                                        ),
                                      ),
                                      SizedBox(height: 10),
                                      Text(
                                        'Suche nach offenen Lobbys...',
                                        style: TextStyle(
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                Column(
                                  children: lobbies
                                      .map((lobby) => _LobbyTile(
                                            lobby: lobby,
                                            busy: ctrl.isConnecting,
                                            onJoin: () => _connectTo(
                                              lobby.hostIp,
                                              lobby.port,
                                            ),
                                          ))
                                      .toList(),
                                ),
                            ],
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

class _LobbyTile extends StatelessWidget {
  const _LobbyTile({
    required this.lobby,
    required this.busy,
    required this.onJoin,
  });

  final DiscoveredLobby lobby;
  final bool busy;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.photo_camera_front_rounded,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  lobby.lobbyName,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${lobby.playerCount} Spieler · ${lobby.roundCount} Runden · ${lobby.roundDurationSeconds}s · ${lobby.hostIp}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: busy || lobby.inGame ? null : onJoin,
            style: FilledButton.styleFrom(
              minimumSize: const Size(84, 40),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            child: Text(lobby.inGame ? 'Läuft' : 'Rein'),
          ),
        ],
      ),
    );
  }
}
