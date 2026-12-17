import 'package:flutter/material.dart';

import '../services/game_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/player_avatar.dart';
import '../widgets/scoring_info_sheet.dart';
import 'join_lobby_screen.dart';
import 'lobby_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final GameController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.controller.playerName);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  bool _validateName() {
    final trimmed = _nameController.text.trim();
    if (trimmed.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bitte gib zuerst deinen Spielernamen ein.')),
      );
      return false;
    }
    widget.controller.updateProfile(name: trimmed);
    return true;
  }

  Future<void> _createHostLobby() async {
    if (!_validateName()) return;
    final ctrl = widget.controller;
    final ok = await ctrl.createAndJoinHostLobby();
    if (!mounted) return;
    if (ok) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: LobbyScreen.routeName),
          builder: (_) => LobbyScreen(controller: ctrl),
        ),
      );
    } else if (ctrl.lastError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ctrl.lastError!)),
      );
    }
  }

  void _openJoinLobby() {
    if (!_validateName()) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => JoinLobbyScreen(controller: widget.controller),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        return Scaffold(
          body: AppBackdrop(
            child: SafeArea(
              child: ResponsiveContainer(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.wifi_rounded,
                                size: 15,
                                color: AppColors.sky,
                              ),
                              SizedBox(width: 6),
                              Text(
                                'Lokales WLAN',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton.outlined(
                          onPressed: () => showScoringInfoSheet(context),
                          icon: const Icon(Icons.balance_rounded, size: 20),
                          tooltip: 'Faire Punkteformel',
                        ),
                      ],
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _HeroBanner(),
                            const SizedBox(height: 22),
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(18),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        PlayerAvatar(
                                          emoji: ctrl.playerEmoji,
                                          colorValue: ctrl.playerColorValue,
                                          size: 56,
                                          isHighlighted: true,
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: TextField(
                                            key: const Key('player_name_field'),
                                            controller: _nameController,
                                            textInputAction: TextInputAction.done,
                                            maxLength: 20,
                                            onChanged: (v) =>
                                                ctrl.updateProfile(name: v),
                                            decoration: const InputDecoration(
                                              labelText: 'Dein Spielername',
                                              hintText: 'z. B. Max',
                                              counterText: '',
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 16),
                                    const Text(
                                      'Avatar',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    SizedBox(
                                      height: 44,
                                      child: ListView.separated(
                                        scrollDirection: Axis.horizontal,
                                        itemCount:
                                            GameController.availableEmojis.length,
                                        separatorBuilder: (_, _) =>
                                            const SizedBox(width: 8),
                                        itemBuilder: (context, i) {
                                          final emoji =
                                              GameController.availableEmojis[i];
                                          final selected =
                                              emoji == ctrl.playerEmoji;
                                          return InkWell(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            onTap: () =>
                                                ctrl.updateProfile(emoji: emoji),
                                            child: AnimatedContainer(
                                              duration: const Duration(
                                                milliseconds: 180,
                                              ),
                                              width: 44,
                                              height: 44,
                                              decoration: BoxDecoration(
                                                color: selected
                                                    ? AppColors.primary
                                                        .withValues(alpha: 0.22)
                                                    : AppColors.surfaceElevated,
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                                border: Border.all(
                                                  color: selected
                                                      ? AppColors.primary
                                                      : AppColors.border,
                                                ),
                                              ),
                                              alignment: Alignment.center,
                                              child: Text(
                                                emoji,
                                                style: const TextStyle(
                                                  fontSize: 22,
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    const Text(
                                      'Farbe',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 10,
                                      children: GameController.availableColors
                                          .map((colorVal) {
                                        final selected =
                                            colorVal == ctrl.playerColorValue;
                                        return GestureDetector(
                                          onTap: () => ctrl.updateProfile(
                                            colorValue: colorVal,
                                          ),
                                          child: AnimatedContainer(
                                            duration: const Duration(
                                              milliseconds: 180,
                                            ),
                                            width: 30,
                                            height: 30,
                                            decoration: BoxDecoration(
                                              color: Color(colorVal),
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: selected
                                                    ? Colors.white
                                                    : Colors.transparent,
                                                width: 2.5,
                                              ),
                                            ),
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 22),
                            FilledButton.icon(
                              key: const Key('create_lobby_btn'),
                              onPressed: ctrl.isConnecting ? null : _createHostLobby,
                              icon: ctrl.isConnecting
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.celebration_rounded),
                              label: const Text('Lobby erstellen'),
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              key: const Key('join_lobby_btn'),
                              onPressed: ctrl.isConnecting ? null : _openJoinLobby,
                              icon: const Icon(Icons.group_add_rounded),
                              label: const Text('Lobby beitreten'),
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'Fotos & Videos wählst du direkt nach dem Beitritt – passend zu den Regeln des Hosts.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: AppColors.textSecondary,
                                height: 1.4,
                              ),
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
        );
      },
    );
  }
}

class _HeroBanner extends StatelessWidget {
  const _HeroBanner();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 112,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Transform.rotate(
                angle: -0.14,
                child: _MiniPolaroid(
                  offset: const Offset(-42, 6),
                  color: AppColors.sky,
                  icon: Icons.videocam_rounded,
                ),
              ),
              Transform.rotate(
                angle: 0.14,
                child: _MiniPolaroid(
                  offset: const Offset(42, 6),
                  color: AppColors.amber,
                  icon: Icons.casino_rounded,
                ),
              ),
              _MiniPolaroid(
                offset: Offset.zero,
                color: AppColors.primary,
                icon: Icons.photo_camera_back_rounded,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Photo Roulette',
          style: TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.9,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Zufällige Fotos & Videos · Im selben WLAN',
          style: TextStyle(
            fontSize: 14.5,
            color: AppColors.textSecondary,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _MiniPolaroid extends StatelessWidget {
  const _MiniPolaroid({
    required this.offset,
    required this.color,
    required this.icon,
  });

  final Offset offset;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: offset,
      child: Container(
        width: 72,
        height: 86,
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 16),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.7), width: 1.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Container(
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Icon(icon, color: color, size: 28),
        ),
      ),
    );
  }
}
