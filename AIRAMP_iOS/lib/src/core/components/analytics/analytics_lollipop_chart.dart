import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class LollipopItem {
  final String label;
  final String? subtitle;
  final double value; // 0.0 to 100.0
  final Color color;
  final String? badgeText;

  const LollipopItem({
    required this.label,
    this.subtitle,
    required this.value,
    required this.color,
    this.badgeText,
  });
}

/// A clean, professional horizontal progress bar component compliant with
/// DepEd institutional reporting standards. Replaces glowing arcade/video-game
/// knobs with crisp, high-contrast administrative progress metrics.
class AnalyticsLollipopChart extends StatelessWidget {
  final List<LollipopItem> items;
  final double maxValue;
  final double? baselineValue;
  final String? baselineLabel;
  final bool isDark;

  const AnalyticsLollipopChart({
    super.key,
    required this.items,
    this.maxValue = 100.0,
    this.baselineValue = 75.0,
    this.baselineLabel = 'Target 75%',
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            'No subject competencies recorded yet',
            style: TextStyle(
              fontSize: 12,
              color: isDark ? AppTheme.darkTextMuted : AppTheme.lightTextMuted,
            ),
          ),
        ),
      );
    }

    final trackColor = isDark
        ? const Color(0xFF1E293B)
        : const Color(0xFFE2E8F0);
    final textPrimary = isDark ? AppTheme.darkTextBright : AppTheme.lightTextBright;
    final textMuted = isDark ? AppTheme.darkTextMuted : AppTheme.lightTextMuted;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (baselineValue != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Container(
                  width: 12,
                  height: 2,
                  color: AppTheme.warning,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    baselineLabel ?? 'Benchmark: ${baselineValue!.round()}%',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.warning,
                    ),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
              ],
            ),
          ),
        ...items.map((item) {
          final safeMax = (maxValue.isFinite && maxValue > 0) ? maxValue : 100.0;
          final safeVal = item.value.isFinite ? item.value : 0.0;
          final clamped = safeVal.clamp(0.0, safeMax);
          final pct = (clamped / safeMax).clamp(0.0, 1.0);

          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            flex: 2,
                            child: Text(
                              item.label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                                color: textPrimary,
                              ),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                          if (item.badgeText != null) ...[
                            const SizedBox(width: 8),
                            Flexible(
                              flex: 1,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 120),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: item.color.withValues(alpha: isDark ? 0.20 : 0.10),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: item.color.withValues(alpha: 0.35)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        item.badgeText!.toLowerCase().contains('master')
                                            ? Icons.verified_rounded
                                            : (item.badgeText!.toLowerCase().contains('pass')
                                                ? Icons.check_circle_rounded
                                                : Icons.sync_problem_rounded),
                                        size: 10,
                                        color: item.color,
                                      ),
                                      const SizedBox(width: 3),
                                      Flexible(
                                        child: Text(
                                          item.badgeText!.replaceAll(RegExp(r'[^\x00-\x7F]+'), '').trim(),
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: item.color,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                          maxLines: 1,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Text(
                      '${safeVal.round()}%',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: item.color,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ],
                ),
                if (item.subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.subtitle!,
                    style: TextStyle(
                      fontSize: 11,
                      color: textMuted,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                SizedBox(
                  height: 10,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final totalW = constraints.maxWidth;
                      final barW = (totalW * pct).clamp(0.0, totalW);
                      final baselineX = (baselineValue != null && baselineValue!.isFinite)
                          ? (totalW * (baselineValue! / safeMax)).clamp(0.0, totalW)
                          : null;

                      return Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.centerLeft,
                        children: [
                          // 1. Background Track (Subtle institutional neutral)
                          Container(
                            height: 8,
                            width: totalW,
                            decoration: BoxDecoration(
                              color: trackColor,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),

                          // 2. Colored Progress Bar (Clean, solid institutional bar)
                          if (barW > 0)
                            Container(
                              height: 8,
                              width: barW,
                              decoration: BoxDecoration(
                                color: item.color,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),

                          // 3. Baseline Benchmark Marker (Clean, precise indicator tick)
                          if (baselineX != null)
                            Positioned(
                              left: baselineX - 1,
                              top: -2,
                              child: Container(
                                width: 2,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: AppTheme.warning,
                                  borderRadius: BorderRadius.circular(1),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }
}
