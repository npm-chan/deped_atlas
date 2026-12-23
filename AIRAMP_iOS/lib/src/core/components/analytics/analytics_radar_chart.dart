import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class RadarDimension {
  final String label;
  final double value; // 0 to 100 or normalized
  final String? displayValue;

  const RadarDimension({
    required this.label,
    required this.value,
    this.displayValue,
  });
}

/// A modern dual-layer hexagonal radar chart with concentric polygon web
/// and optional side breakdown indicators, inspired by modern cyber-analytics telemetry.
class AnalyticsRadarChart extends StatelessWidget {
  final List<RadarDimension> dimensions;
  final List<RadarDimension>? secondaryDimensions;
  final double maxValue;
  final double size;
  final Color? color;
  final Color? secondaryColor;
  final bool isDark;
  final int webLevels;
  final bool showBreakdownList;
  final String? primaryLegend;
  final String? secondaryLegend;

  const AnalyticsRadarChart({
    super.key,
    required this.dimensions,
    this.secondaryDimensions,
    this.maxValue = 100.0,
    this.size = 200.0,
    this.color,
    this.secondaryColor,
    required this.isDark,
    this.webLevels = 4,
    this.showBreakdownList = false,
    this.primaryLegend = 'Mastery',
    this.secondaryLegend = 'Target',
  });

  @override
  Widget build(BuildContext context) {
    if (dimensions.length < 3) {
      return SizedBox(
        height: size,
        child: Center(
          child: Text(
            'Requires at least 3 dimensions for radar',
            style: TextStyle(
              fontSize: 12,
              color: isDark ? AppTheme.darkTextMuted : AppTheme.lightTextMuted,
            ),
          ),
        ),
      );
    }

    final effectiveColor = color ?? (isDark ? const Color(0xFF34D399) : const Color(0xFF0D9488)); // Subdued Teal/Mint
    final effectiveSecondary = secondaryColor ?? (isDark ? const Color(0xFF38BDF8) : const Color(0xFF2563EB)); // Refined Royal/Sky
    final textMuted = isDark ? AppTheme.darkTextMuted : AppTheme.lightTextMuted;

    if (!showBreakdownList) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final effectiveSize = constraints.hasBoundedWidth
              ? math.min(size, constraints.maxWidth)
              : size;
          return SizedBox(
            width: effectiveSize,
            height: effectiveSize,
            child: CustomPaint(
              size: Size(effectiveSize, effectiveSize),
              painter: _RadarPainter(
                dimensions: dimensions,
                secondaryDimensions: secondaryDimensions,
                maxValue: maxValue,
                color: effectiveColor,
                secondaryColor: effectiveSecondary,
                isDark: isDark,
                webLevels: webLevels,
              ),
            ),
          );
        },
      );
    }

    final breakdownColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Legend
        if (secondaryDimensions != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: effectiveColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        primaryLegend ?? 'Me',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: effectiveColor,
                        ),
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: effectiveSecondary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        secondaryLegend ?? 'Target',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: effectiveSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        // Category percentages
        ...dimensions.map((dim) {
          final pct = dim.value.round();
          Color pillColor = effectiveColor;
          if (pct >= 85) {
            pillColor = isDark ? const Color(0xFF34D399) : const Color(0xFF059669);
          } else if (pct < 75) {
            pillColor = isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
          }

          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 2.5),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    dim.label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: textMuted,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: pillColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: pillColor.withValues(alpha: 0.3), width: 1),
                  ),
                  child: Text(
                    '$pct%',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: pillColor,
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );

    // With side breakdown list (stacks vertically on narrow widths)
    return LayoutBuilder(
      builder: (context, constraints) {
        final effectiveSize = constraints.hasBoundedWidth
            ? math.min(size, constraints.maxWidth)
            : size;
        final responsiveRadar = SizedBox(
          width: effectiveSize,
          height: effectiveSize,
          child: CustomPaint(
            size: Size(effectiveSize, effectiveSize),
            painter: _RadarPainter(
              dimensions: dimensions,
              secondaryDimensions: secondaryDimensions,
              maxValue: maxValue,
              color: effectiveColor,
              secondaryColor: effectiveSecondary,
              isDark: isDark,
              webLevels: webLevels,
            ),
          ),
        );

        if (constraints.hasBoundedWidth && constraints.maxWidth < size + 140) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              responsiveRadar,
              const SizedBox(height: 12),
              breakdownColumn,
            ],
          );
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            responsiveRadar,
            const SizedBox(width: 14),
            Expanded(child: breakdownColumn),
          ],
        );
      },
    );
  }
}

class _RadarPainter extends CustomPainter {
  final List<RadarDimension> dimensions;
  final List<RadarDimension>? secondaryDimensions;
  final double maxValue;
  final Color color;
  final Color secondaryColor;
  final bool isDark;
  final int webLevels;

  _RadarPainter({
    required this.dimensions,
    this.secondaryDimensions,
    required this.maxValue,
    required this.color,
    required this.secondaryColor,
    required this.isDark,
    required this.webLevels,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (dimensions.isEmpty) return;
    final safeMax = (maxValue.isFinite && maxValue > 0) ? maxValue : 100.0;
    final center = Offset(size.width / 2, size.height / 2);
    // Reserve generous margin so vertex labels never clip horizontally or vertically
    final radius = (math.min(size.width, size.height) / 2) - 34.0;
    if (radius <= 0) return;

    final count = dimensions.length;
    final angleStep = (2 * math.pi) / count;
    const startAngle = -math.pi / 2;

    final gridPaint = Paint()
      ..color = isDark
          ? const Color(0xFF334155).withValues(alpha: 0.7)
          : const Color(0xFFCBD5E1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final spokePaint = Paint()
      ..color = isDark
          ? const Color(0xFF1E293B).withValues(alpha: 0.9)
          : const Color(0xFFE2E8F0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    // 1. Concentric Polygon Webs
    for (int level = 1; level <= webLevels; level++) {
      final levelRadius = radius * (level / webLevels);
      final webPath = Path();

      for (int i = 0; i < count; i++) {
        final angle = startAngle + (i * angleStep);
        final x = center.dx + levelRadius * math.cos(angle);
        final y = center.dy + levelRadius * math.sin(angle);
        if (i == 0) {
          webPath.moveTo(x, y);
        } else {
          webPath.lineTo(x, y);
        }
      }
      webPath.close();
      canvas.drawPath(webPath, gridPaint);
    }

    // 2. Radial Spokes & Vertex Labels
    final textPainter = TextPainter(
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    );

    for (int i = 0; i < count; i++) {
      final angle = startAngle + (i * angleStep);
      final spokeEnd = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
      canvas.drawLine(center, spokeEnd, spokePaint);

      // Vertex label
      final labelRadius = radius + 16.0;
      final labelX = center.dx + labelRadius * math.cos(angle);
      final labelY = center.dy + labelRadius * math.sin(angle);

      final dim = dimensions[i];
      textPainter.text = TextSpan(
        text: dim.label,
        style: TextStyle(
          fontSize: 8.5,
          fontWeight: FontWeight.w600,
          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
        ),
      );
      textPainter.layout(maxWidth: 72);

      final textOffset = Offset(
        (labelX - (textPainter.width / 2)).clamp(2.0, math.max(2.0, size.width - textPainter.width - 2.0)),
        (labelY - (textPainter.height / 2)).clamp(2.0, math.max(2.0, size.height - textPainter.height - 2.0)),
      );
      textPainter.paint(canvas, textOffset);
    }

    // 3. Secondary Polygon (Benchmark / Target Layer, e.g. Cyber Cyan)
    if (secondaryDimensions != null && secondaryDimensions!.length == count) {
      final secPath = Path();
      final secPoints = <Offset>[];

      for (int i = 0; i < count; i++) {
        final angle = startAngle + (i * angleStep);
        final rawSec = secondaryDimensions![i].value;
        final safeSec = rawSec.isFinite ? rawSec : 0.0;
        final valPct = (safeSec / safeMax).clamp(0.05, 1.0);
        final r = radius * valPct;
        final pt = Offset(
          center.dx + r * math.cos(angle),
          center.dy + r * math.sin(angle),
        );
        secPoints.add(pt);
        if (i == 0) {
          secPath.moveTo(pt.dx, pt.dy);
        } else {
          secPath.lineTo(pt.dx, pt.dy);
        }
      }
      secPath.close();

      // Subtle cyan fill
      final secFill = Paint()
        ..color = secondaryColor.withValues(alpha: isDark ? 0.15 : 0.10)
        ..style = PaintingStyle.fill;
      canvas.drawPath(secPath, secFill);

      // Dashed or semi-transparent stroke
      final secStroke = Paint()
        ..color = secondaryColor.withValues(alpha: 0.8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(secPath, secStroke);
    }

    // 4. Primary Data Polygon (Student Profile, Glowing Gold)
    final dataPath = Path();
    final dataPoints = <Offset>[];

    for (int i = 0; i < count; i++) {
      final angle = startAngle + (i * angleStep);
      final rawVal = dimensions[i].value;
      final safeVal = rawVal.isFinite ? rawVal : 0.0;
      final valPct = (safeVal / safeMax).clamp(0.05, 1.0);
      final r = radius * valPct;
      final pt = Offset(
        center.dx + r * math.cos(angle),
        center.dy + r * math.sin(angle),
      );
      dataPoints.add(pt);

      if (i == 0) {
        dataPath.moveTo(pt.dx, pt.dy);
      } else {
        dataPath.lineTo(pt.dx, pt.dy);
      }
    }
    dataPath.close();

    // Data polygon fill with gradient-like opacity
    final fillPaint = Paint()
      ..color = color.withValues(alpha: isDark ? 0.28 : 0.20)
      ..style = PaintingStyle.fill;
    canvas.drawPath(dataPath, fillPaint);

    // Glowing border stroke
    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(dataPath, strokePaint);

    // Vertex circular dots (white core + colored border + outer halo)
    final haloPaint = Paint()
      ..color = color.withValues(alpha: 0.3)
      ..style = PaintingStyle.fill;
    final dotFill = Paint()
      ..color = isDark ? const Color(0xFF0F172A) : Colors.white
      ..style = PaintingStyle.fill;
    final dotBorder = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    for (final pt in dataPoints) {
      canvas.drawCircle(pt, 6.0, haloPaint);
      canvas.drawCircle(pt, 3.5, dotFill);
      canvas.drawCircle(pt, 3.5, dotBorder);
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) =>
      oldDelegate.dimensions != dimensions ||
      oldDelegate.secondaryDimensions != secondaryDimensions ||
      oldDelegate.maxValue != maxValue ||
      oldDelegate.color != color ||
      oldDelegate.secondaryColor != secondaryColor ||
      oldDelegate.isDark != isDark ||
      oldDelegate.webLevels != webLevels;
}
