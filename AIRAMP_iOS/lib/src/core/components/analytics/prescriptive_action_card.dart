import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

enum PrescriptionPriority { critical, warning, recommended, routine }

class PrescriptiveActionCard extends StatefulWidget {
  final String title;
  final String description;
  final String badgeText;
  final IconData icon;
  final PrescriptionPriority priority;
  final String actionLabel;
  final VoidCallback? onAction;
  final bool isDark;

  const PrescriptiveActionCard({
    super.key,
    required this.title,
    required this.description,
    required this.badgeText,
    this.icon = Icons.lightbulb_outline_rounded,
    this.priority = PrescriptionPriority.recommended,
    required this.actionLabel,
    this.onAction,
    required this.isDark,
  });

  @override
  State<PrescriptiveActionCard> createState() => _PrescriptiveActionCardState();
}

class _PrescriptiveActionCardState extends State<PrescriptiveActionCard> {
  bool _isHovered = false;

  Color _getPriorityColor() {
    switch (widget.priority) {
      case PrescriptionPriority.critical:
        return AppTheme.error;
      case PrescriptionPriority.warning:
        return AppTheme.warning;
      case PrescriptionPriority.recommended:
        return widget.isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
      case PrescriptionPriority.routine:
        return widget.isDark ? AppTheme.darkAccent : AppTheme.lightAccent;
    }
  }

  @override
  Widget build(BuildContext context) {
    final priorityColor = _getPriorityColor();
    final surfaceColor = widget.isDark ? AppTheme.darkSurface : Colors.white;
    final borderColor = _isHovered
        ? priorityColor.withValues(alpha: 0.6)
        : (widget.isDark ? AppTheme.darkBorder : AppTheme.lightBorder);

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor, width: _isHovered ? 1.5 : 1.0),
          boxShadow: [
            BoxShadow(
              color: _isHovered
                  ? priorityColor.withValues(alpha: widget.isDark ? 0.2 : 0.08)
                  : Colors.black.withValues(alpha: widget.isDark ? 0.15 : 0.02),
              blurRadius: _isHovered ? 10 : 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isVeryNarrow = constraints.maxWidth < 250;
            final iconBadge = Container(
              width: isVeryNarrow ? 30 : 38,
              height: isVeryNarrow ? 30 : 38,
              decoration: BoxDecoration(
                color: priorityColor.withValues(
                  alpha: widget.isDark ? 0.18 : 0.12,
                ),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: priorityColor.withValues(alpha: 0.28),
                ),
              ),
              alignment: Alignment.center,
              child: Icon(
                widget.icon,
                size: isVeryNarrow ? 16 : 19,
                color: priorityColor,
              ),
            );

            final badgeChip = Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
              decoration: BoxDecoration(
                color: priorityColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                widget.badgeText.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  color: priorityColor,
                  letterSpacing: 0.3,
                ),
              ),
            );

            final actionButton = Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: ElevatedButton.icon(
                  onPressed: widget.onAction,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 12),
                  label: Text(
                    widget.actionLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: priorityColor,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 32),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            );

            if (isVeryNarrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      iconBadge,
                      const SizedBox(width: 8),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: badgeChip,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: widget.isDark
                          ? AppTheme.darkTextBright
                          : AppTheme.lightTextBright,
                      letterSpacing: -0.2,
                    ),
                  ),
                  if (widget.description.trim().isNotEmpty) ...[
                    const SizedBox(height: 2.5),
                    Text(
                      widget.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.25,
                        color: widget.isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  actionButton,
                ],
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                iconBadge,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            widget.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: widget.isDark
                                  ? AppTheme.darkTextBright
                                  : AppTheme.lightTextBright,
                              letterSpacing: -0.2,
                            ),
                          ),
                          badgeChip,
                        ],
                      ),
                      if (widget.description.trim().isNotEmpty) ...[
                        const SizedBox(height: 2.5),
                        Text(
                          widget.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.25,
                            color: widget.isDark
                                ? AppTheme.darkTextSecondary
                                : AppTheme.lightTextSecondary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      actionButton,
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
