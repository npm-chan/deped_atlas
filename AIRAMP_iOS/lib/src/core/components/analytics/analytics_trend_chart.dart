import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class TrendPoint {
  final String label;
  final double value;

  const TrendPoint({required this.label, required this.value});
}

class AnalyticsTrendChart extends StatefulWidget {
  final List<TrendPoint> points;
  final double? minY;
  final double? maxY;
  final double? baselineY;
  final String? baselineLabel;
  final double height;
  final Color? lineColor;
  final bool isDark;
  final String valueSuffix;
  final bool showArea;
  final bool showDots;

  const AnalyticsTrendChart({
    super.key,
    required this.points,
    this.minY,
    this.maxY,
    this.baselineY,
    this.baselineLabel,
    this.height = 140.0,
    this.lineColor,
    required this.isDark,
    this.valueSuffix = '%',
    this.showArea = true,
    this.showDots = true,
  });

  @override
  State<AnalyticsTrendChart> createState() => _AnalyticsTrendChartState();
}

class _AnalyticsTrendChartState extends State<AnalyticsTrendChart> {
  int? _hoveredIndex;

  @override
  Widget build(BuildContext context) {
    if (widget.points.isEmpty) {
      return SizedBox(
        height: widget.height,
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.show_chart_rounded,
                size: 16,
                color: widget.isDark
                    ? AppTheme.darkTextMuted
                    : AppTheme.lightTextMuted,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'No trend data yet',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: widget.isDark
                        ? AppTheme.darkTextMuted
                        : AppTheme.lightTextMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final effectiveColor =
        widget.lineColor ??
        (widget.isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary);
    final textMuted = widget.isDark
        ? AppTheme.darkTextMuted
        : AppTheme.lightTextMuted;
    final activePoint =
        (_hoveredIndex != null &&
            _hoveredIndex! >= 0 &&
            _hoveredIndex! < widget.points.length)
        ? widget.points[_hoveredIndex!]
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.baselineY != null || activePoint != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (activePoint != null)
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: effectiveColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${activePoint.label}: ${activePoint.value.toStringAsFixed(1)}${widget.valueSuffix}',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: effectiveColor,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                else
                  const SizedBox.shrink(),
                if (widget.baselineY != null)
                  Flexible(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 14,
                          height: 1.5,
                          color: AppTheme.warning,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            widget.baselineLabel ??
                                'Target (${widget.baselineY!.toStringAsFixed(0)}${widget.valueSuffix})',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.warning,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        SizedBox(
          height: widget.height,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, widget.height);
              final rawMin = widget.points
                  .map((e) => e.value.isFinite ? e.value : 0.0)
                  .reduce(math.min);
              final rawMax = widget.points
                  .map((e) => e.value.isFinite ? e.value : 0.0)
                  .reduce(math.max);
              final minVal = widget.minY ?? rawMin;
              final maxVal = widget.maxY ?? rawMax;
              final range = (maxVal - minVal).abs() < 1e-6
                  ? 1.0
                  : (maxVal - minVal);

              const paddingX = 16.0;
              const paddingY = 16.0;
              final usableWidth = math.max(1.0, size.width - (paddingX * 2));
              final usableHeight = math.max(
                1.0,
                size.height - (paddingY * 2) - 20,
              );

              return ClipRect(
                child: Stack(
                  children: [
                    CustomPaint(
                      size: size,
                      painter: _TrendPainter(
                        points: widget.points,
                        minY: widget.minY,
                        maxY: widget.maxY,
                        baselineY: widget.baselineY,
                        lineColor: effectiveColor,
                        isDark: widget.isDark,
                        showArea: widget.showArea,
                        hoveredIndex: _hoveredIndex,
                      ),
                    ),
                    if (widget.showDots)
                      ...List.generate(widget.points.length, (i) {
                        final p = widget.points[i];
                        final safeVal = p.value.isFinite ? p.value : 0.0;
                        final x = widget.points.length == 1
                            ? paddingX + (usableWidth / 2)
                            : paddingX +
                                  (i *
                                      (usableWidth /
                                          (widget.points.length - 1)));
                        final normY = ((safeVal - minVal) / range).clamp(
                          0.0,
                          1.0,
                        );
                        final y =
                            paddingY + usableHeight - (normY * usableHeight);

                        final isHovered = _hoveredIndex == i;

                        return Positioned(
                          left: (x - 14).clamp(
                            0.0,
                            math.max(0.0, size.width - 28),
                          ),
                          top: (y - 14).clamp(
                            0.0,
                            math.max(0.0, size.height - 28),
                          ),
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _hoveredIndex = _hoveredIndex == i ? null : i;
                            }),
                            child: MouseRegion(
                              onEnter: (_) => setState(() => _hoveredIndex = i),
                              onExit: (_) =>
                                  setState(() => _hoveredIndex = null),
                              cursor: SystemMouseCursors.click,
                              child: Tooltip(
                                message:
                                    '${p.label}: ${safeVal.toStringAsFixed(1)}${widget.valueSuffix}',
                                child: Container(
                                  width: 28,
                                  height: 28,
                                  alignment: Alignment.center,
                                  color: Colors.transparent,
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 150),
                                    width: isHovered ? 12 : 7,
                                    height: isHovered ? 12 : 7,
                                    decoration: BoxDecoration(
                                      color: isHovered
                                          ? Colors.white
                                          : effectiveColor,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: effectiveColor,
                                        width: isHovered ? 3.0 : 1.5,
                                      ),
                                      boxShadow: isHovered
                                          ? [
                                              BoxShadow(
                                                color: effectiveColor
                                                    .withValues(alpha: 0.5),
                                                blurRadius: 6,
                                              ),
                                            ]
                                          : null,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                  ],
                ),
              );
            },
          ),
        ),
        // X-Axis Labels Row
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: widget.points.length == 1
              ? Center(
                  child: Text(
                    widget.points.first.label,
                    style: TextStyle(fontSize: 10, color: textMuted),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final w = constraints.maxWidth;
                    final showMiddle = w >= 150 && widget.points.length > 2;
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            widget.points.first.label,
                            style: TextStyle(fontSize: 10, color: textMuted),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ),
                        if (showMiddle)
                          Flexible(
                            child: Text(
                              widget
                                  .points[(widget.points.length / 2).floor()]
                                  .label,
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 10, color: textMuted),
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                            ),
                          ),
                        Flexible(
                          child: Text(
                            widget.points.last.label,
                            textAlign: TextAlign.end,
                            style: TextStyle(fontSize: 10, color: textMuted),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _TrendPainter extends CustomPainter {
  final List<TrendPoint> points;
  final double? minY;
  final double? maxY;
  final double? baselineY;
  final Color lineColor;
  final bool isDark;
  final bool showArea;
  final int? hoveredIndex;

  _TrendPainter({
    required this.points,
    required this.minY,
    required this.maxY,
    required this.baselineY,
    required this.lineColor,
    required this.isDark,
    required this.showArea,
    required this.hoveredIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    final rawMin = points
        .map((e) => e.value.isFinite ? e.value : 0.0)
        .reduce(math.min);
    final rawMax = points
        .map((e) => e.value.isFinite ? e.value : 0.0)
        .reduce(math.max);
    final minVal = minY ?? rawMin;
    final maxVal = maxY ?? rawMax;
    final range = (maxVal - minVal).abs() < 1e-6 ? 1.0 : (maxVal - minVal);

    const paddingX = 16.0;
    const paddingY = 16.0;
    final usableWidth = math.max(1.0, size.width - (paddingX * 2));
    final usableHeight = math.max(1.0, size.height - (paddingY * 2) - 20);

    // 1. Draw Baseline Target Line if present
    if (baselineY != null) {
      final normBase = ((baselineY! - minVal) / range).clamp(0.0, 1.0);
      final baseY = (paddingY + usableHeight - (normBase * usableHeight)).clamp(
        paddingY,
        paddingY + usableHeight,
      );
      final basePaint = Paint()
        ..color = AppTheme.warning.withValues(alpha: 0.5)
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke;

      const dashWidth = 5.0;
      const dashSpace = 4.0;
      double startX = paddingX;
      while (startX < size.width - paddingX) {
        canvas.drawLine(
          Offset(startX, baseY),
          Offset(math.min(startX + dashWidth, size.width - paddingX), baseY),
          basePaint,
        );
        startX += dashWidth + dashSpace;
      }
    }

    if (points.length == 1) {
      final safeVal = points[0].value.isFinite ? points[0].value : 0.0;
      final normY = ((safeVal - minVal) / range).clamp(0.0, 1.0);
      final y = paddingY + usableHeight - (normY * usableHeight);
      final guidePaint = Paint()
        ..color = lineColor.withValues(alpha: 0.25)
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(paddingX, y),
        Offset(size.width - paddingX, y),
        guidePaint,
      );
      return;
    }

    final stepX = usableWidth / (points.length - 1);

    // Compute pixel offsets
    final offsets = <Offset>[];
    for (int i = 0; i < points.length; i++) {
      final safeVal = points[i].value.isFinite ? points[i].value : 0.0;
      final x = paddingX + (i * stepX);
      final normY = ((safeVal - minVal) / range).clamp(0.0, 1.0);
      final y = paddingY + usableHeight - (normY * usableHeight);
      offsets.add(Offset(x, y));
    }

    // 2. Build Smooth Curve Path
    final path = Path();
    path.moveTo(offsets[0].dx, offsets[0].dy);

    for (int i = 0; i < offsets.length - 1; i++) {
      final p0 = offsets[i];
      final p1 = offsets[i + 1];
      final controlPoint1 = Offset(p0.dx + (p1.dx - p0.dx) / 2, p0.dy);
      final controlPoint2 = Offset(p0.dx + (p1.dx - p0.dx) / 2, p1.dy);
      path.cubicTo(
        controlPoint1.dx,
        controlPoint1.dy,
        controlPoint2.dx,
        controlPoint2.dy,
        p1.dx,
        p1.dy,
      );
    }

    // 3. Draw Gradient Fill Under Curve
    if (showArea) {
      final fillPath = Path.from(path);
      fillPath.lineTo(offsets.last.dx, paddingY + usableHeight);
      fillPath.lineTo(offsets.first.dx, paddingY + usableHeight);
      fillPath.close();

      final areaPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            lineColor.withValues(alpha: 0.28),
            lineColor.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
        ..style = PaintingStyle.fill;

      canvas.drawPath(fillPath, areaPaint);
    }

    // 4. Draw Main Line Stroke
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, linePaint);
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.minY != minY ||
      oldDelegate.maxY != maxY ||
      oldDelegate.baselineY != baselineY ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.isDark != isDark ||
      oldDelegate.showArea != showArea ||
      oldDelegate.hoveredIndex != hoveredIndex;
}
