import 'package:flutter/material.dart';

import '../models/protocol_message.dart';
import '../services/game_controller.dart';
import '../theme/app_theme.dart';
import '../utils/qr_join_parser.dart';
import 'lobby_screen.dart';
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
          builder: (_) => LobbyScreen(controller: widget.controller),
        ),
      );
    } else if (widget.controller.lastError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.controller.lastError!)),
      );
    }
  }

  Future<void> _scanQrAndJoin() async {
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
                      const SizedBox(height: 14),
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
                                      'Lobbies im lokalen WLAN',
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
                                      'Suche nach offenen Lobbies...',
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
                    const SizedBox(height: 16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Manuell per IP verbinden',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: TextField(
                                    controller: _ipController,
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
                            Row(
                              children: [
                                ActionChip(
                                  label: const Text('127.0.0.1 (Lokal)'),
                                  onPressed: () {
                                    _ipController.text = '127.0.0.1';
                                    _portController.text = '8765';
                                  },
                                ),
                                const Spacer(),
                                FilledButton(
                                  onPressed: ctrl.isConnecting
                                      ? null
                                      : () {
                                          final ip = _ipController.text.trim();
                                          final port = int.tryParse(
                                                _portController.text.trim(),
                                              ) ??
                                              8765;
                                          if (ip.isEmpty) return;
                                          _connectTo(ip, port);
                                        },
                                  child: ctrl.isConnecting
                                      ? const SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.white,
                                          ),
                                        )
                                      : const Text('Verbinden'),
                                ),
                              ],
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
