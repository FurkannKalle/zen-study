import 'package:flutter/material.dart';
import '../core/app_colors.dart';

/// Alev simgeli seri rozeti (ana sayfa, karşılama, oturum özeti)
class StreakPill extends StatelessWidget {
  final String text;

  const StreakPill(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final color = AppColors.of(context).streak;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: ShapeDecoration(color: color.withValues(alpha: 0.12), shape: const StadiumBorder()),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.local_fire_department, size: 18, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
