import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

Future<void> showScoringInfoSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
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
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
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
              const SizedBox(height: 18),
              const Row(
                children: [
                  Icon(Icons.balance_rounded, color: AppColors.amber, size: 26),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Faire Punkteformel',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Schnelligkeit entscheidet nicht allein – Entscheidend sind Treffsicherheit, Seltenheit und ob es dein eigenes Medium ist.',
                style: TextStyle(color: AppColors.textSecondary, height: 1.4),
              ),
              const SizedBox(height: 16),
              _FormulaCard(
                icon: Icons.auto_awesome_rounded,
                accent: AppColors.primary,
                title: 'Fremdes Foto/Video erraten (500–1050 Pkt)',
                bullets: const [
                  'Basis: 500 Punkte für jeden richtigen Tipp.',
                  'Seltenheits-Bonus (0–500 Pkt): Je weniger andere richtig lagen, desto höher der Bonus! Liegst du als Einziger richtig, gibt es volle +500 Pkt.',
                  'Tempo-Bonus (0–50 Pkt): Nur ein kleiner Tiebreaker für schnelle Entscheider.',
                ],
              ),
              const SizedBox(height: 12),
              _FormulaCard(
                icon: Icons.person_pin_rounded,
                accent: AppColors.sky,
                title: 'Eigenes Foto/Video (250–400 Pkt)',
                bullets: const [
                  'Eigene Medien geben bewusst weniger Punkte als fremde Treffer.',
                  'Basis: 250 Punkte, wenn du für dich selbst stimmst.',
                  'Tarnungs-Bonus (0–150 Pkt): Je weniger Mitspieler dich enttarnen, desto mehr Bonus.',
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
                      '• Du liegst als Einziger bei Max\' Bild richtig:\n'
                      '  500 Basis + 500 Seltenheit + bis 50 Tempo = bis 1050 Pkt\n'
                      '• Alle 3 anderen erkennen Max\' Bild:\n'
                      '  500 Basis + 0 Seltenheit + bis 50 Tempo = bis 550 Pkt\n'
                      '• Eigenes Bild (niemand sonst erkennt dich):\n'
                      '  250 Basis + 150 Tarnung = 400 Pkt',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Verstanden'),
                ),
              ),
            ],
          ),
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
