import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

Future<void> showScoringInfoSheet(BuildContext context) {
  final maxHeight = MediaQuery.sizeOf(context).height * 0.84;
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    isDismissible: true,
    enableDrag: true,
    backgroundColor: AppColors.surface,
    constraints: BoxConstraints(maxHeight: maxHeight),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (context) => const ScoringInfoSheet(),
  );
}

class ScoringInfoSheet extends StatelessWidget {
  const ScoringInfoSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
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
                const Icon(
                  Icons.balance_rounded,
                  color: AppColors.amber,
                  size: 26,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Faire Punkteformel',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('close_scoring_sheet_btn'),
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'Schließen',
                ),
              ],
            ),
            const SizedBox(height: 6),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Wer schnell rät, punktet nicht automatisch am höchsten – entscheidend sind Treffsicherheit, Seltenheit und ob es dein eigenes Medium ist.',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const _FormulaCard(
                      icon: Icons.auto_awesome_rounded,
                      accent: AppColors.primary,
                      title: 'Fremdes Foto/Video erraten (500–1050 Pkt.)',
                      bullets: [
                        'Basis: 500 Punkte für jeden richtigen Tipp.',
                        'Seltenheitsbonus (0–500 Pkt.): Je weniger andere richtig lagen, desto höher der Bonus! Liegst du als Einziger richtig, gibt es volle +500 Pkt.',
                        'Tempobonus (0–50 Pkt.): Kleiner Bonus bei Gleichstand für schnelle Tipps.',
                      ],
                    ),
                    const SizedBox(height: 12),
                    const _FormulaCard(
                      icon: Icons.person_pin_rounded,
                      accent: AppColors.sky,
                      title: 'Eigenes Foto/Video (250–400 Pkt.)',
                      bullets: [
                        'Eigene Medien geben bewusst weniger Punkte als fremde Treffer.',
                        'Basis: 250 Punkte, wenn du für dich selbst stimmst.',
                        'Tarnungsbonus (0–150 Pkt.): Je weniger Mitspieler dich enttarnen, desto mehr Bonus.',
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Rechenbeispiel (4 Spieler)',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppColors.amber,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            '• Du liegst als Einziger bei Max’ Bild richtig:\n'
                            '  500 Basis + 500 Seltenheit + bis 50 Tempo = bis 1050 Pkt.\n'
                            '• Alle 3 anderen erkennen Max’ Bild:\n'
                            '  500 Basis + 0 Seltenheit + bis 50 Tempo = bis 550 Pkt.\n'
                            '• Eigenes Bild (niemand sonst erkennt dich):\n'
                            '  250 Basis + 150 Tarnung = 400 Pkt.',
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.45,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('scoring_sheet_ok_btn'),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Verstanden'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FormulaCard extends StatelessWidget {
  const _FormulaCard({
    required this.icon,
    required this.accent,
    required this.title,
    required this.bullets,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final List<String> bullets;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: accent, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final b in bullets) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '• $b',
                style: const TextStyle(fontSize: 13, height: 1.38),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
