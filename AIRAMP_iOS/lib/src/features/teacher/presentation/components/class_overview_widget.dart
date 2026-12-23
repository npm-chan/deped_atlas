import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/components/user_avatar_widget.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../data/teacher_repository.dart';
import '../../data/teacher_schedule_repository.dart';
import 'halftone_pattern.dart';

class ClassOverviewWidget extends ConsumerStatefulWidget {
  const ClassOverviewWidget({super.key});

  @override
  ConsumerState<ClassOverviewWidget> createState() => _ClassOverviewWidgetState();
}

class _ClassOverviewWidgetState extends ConsumerState<ClassOverviewWidget> {
  String _activeSection = 'All Handled Sections';
  String _activityFilter = 'All'; // 'All', 'Active', 'Pending', 'Needs Help'
  bool _isCollapsed = false; // Collapse entire student list to keep dashboard minimal
  bool _showAllStudents = false; // Show 3 by default vs all

  @override
  Widget build(BuildContext context) {
    ref.watch(themeProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    AppTheme.setDark(isDark);
    final handledSectionsAsync = ref.watch(teacherHandledSectionsProvider);
    final sections = handledSectionsAsync.value ?? [];
    final availableSections = <String>['All Handled Sections', ...sections];
    final safeActiveSection = availableSections.contains(_activeSection)
        ? _activeSection
        : 'All Handled Sections';
    final students = ref.watch(teacherStudentsProvider);

    // Filter students by section
    final sectionStudents = students.where((s) {
      if (safeActiveSection == 'All Handled Sections' || safeActiveSection == 'All Sections') {
        return true;
      }
      final sec = (s['section'] as String?)?.toLowerCase().trim() ?? '';
      return sec == safeActiveSection.toLowerCase().trim();
    }).toList();

    // Categorize activity status (pass-aware: failing average always needs help)
    final activeStudents = <Map<String, dynamic>>[];
    final pendingStudents = <Map<String, dynamic>>[];
    final needsHelpStudents = <Map<String, dynamic>>[];

    for (final s in sectionStudents) {
      final completed = (s['completed_los'] as num?)?.toInt() ?? 0;
      final enrolled = (s['enrolled_subjects'] as num?)?.toInt() ?? 0;
      final avgScore = (s['avg_score'] as num?)?.toDouble();

      if (avgScore != null && avgScore > 0 && avgScore < 75.0) {
        needsHelpStudents.add(s);
      } else if (completed >= 3 || (enrolled > 0 && completed >= enrolled)) {
        activeStudents.add(s);
      } else if (completed >= 1) {
        pendingStudents.add(s);
      } else {
        needsHelpStudents.add(s);
      }
    }

    final filteredStudents = _activityFilter == 'Active'
        ? activeStudents
        : _activityFilter == 'Pending'
            ? pendingStudents
            : _activityFilter == 'Needs Help'
                ? needsHelpStudents
                : sectionStudents;

    // Prioritize actionable students (needs help / pending first)
    final sortedStudents = List<Map<String, dynamic>>.from(filteredStudents)
      ..sort((a, b) {
        final aComp = (a['completed_los'] as num?)?.toInt() ?? 0;
        final bComp = (b['completed_los'] as num?)?.toInt() ?? 0;
        return aComp.compareTo(bComp);
      });

    final displayStudents = _showAllStudents
        ? sortedStudents
        : sortedStudents.take(3).toList();

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Title, Subtitle, and Collapse Toggle
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.dashboard_customize_outlined, size: 20, color: AppTheme.primary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Class Overview & Student Activity',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.text,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Real-time student progress & submission health',
                      style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: AnimatedRotation(
                  turns: _isCollapsed ? 0.0 : 0.5,
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeInOutCubic,
                  child: Icon(
                    Icons.keyboard_arrow_down,
                    color: AppTheme.textMuted,
                    size: 22,
                  ),
                ),
                tooltip: _isCollapsed ? 'Expand Student List' : 'Collapse Student List',
                onPressed: () => setState(() => _isCollapsed = !_isCollapsed),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Dropdown Selectors Row: Section Selector & Status Filter Dropdown
          Row(
            children: [
              // Section Selector Dropdown
              Expanded(
                flex: 5,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.background,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: safeActiveSection,
                      dropdownColor: AppTheme.surface,
                      style: TextStyle(color: AppTheme.text, fontSize: 12, fontWeight: FontWeight.w600),
                      items: availableSections.map((sec) {
                        return DropdownMenuItem<String>(
                          value: sec,
                          child: Text(sec, overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            _activeSection = val;
                            _showAllStudents = false;
                          });
                          ref.read(teacherStudentsProvider.notifier).reload(
                                section: val == 'All Handled Sections' ? null : val,
                              );
                        }
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),

              // Activity Status Dropdown Filter
              Expanded(
                flex: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.background,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: _activityFilter,
                      dropdownColor: AppTheme.surface,
                      style: TextStyle(color: AppTheme.text, fontSize: 12, fontWeight: FontWeight.w600),
                      items: const [
                        DropdownMenuItem(value: 'All', child: Text('All Status', overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 'Active', child: Text('On Track', overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 'Pending', child: Text('Pending', overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 'Needs Help', child: Text('Needs Help', overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            _activityFilter = val;
                            _showAllStudents = false;
                          });
                        }
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Status Category Pills / Quick Filter Counters
          Row(
            children: [
              Expanded(
                child: _buildStatusFilterCard(
                  label: 'Total',
                  count: sectionStudents.length,
                  filterKey: 'All',
                  color: AppTheme.textSecondary,
                  icon: Icons.people_alt_outlined,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildStatusFilterCard(
                  label: 'On Track',
                  count: activeStudents.length,
                  filterKey: 'Active',
                  color: AppTheme.success,
                  icon: Icons.check_circle_outline,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildStatusFilterCard(
                  label: 'Pending',
                  count: pendingStudents.length,
                  filterKey: 'Pending',
                  color: AppTheme.warning,
                  icon: Icons.hourglass_top_rounded,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildStatusFilterCard(
                  label: 'Needs Help',
                  count: needsHelpStudents.length,
                  filterKey: 'Needs Help',
                  color: AppTheme.error,
                  icon: Icons.error_outline_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Student Activity List or Collapsed State (direct layout without oscillation-prone AnimatedSize)
          if (_isCollapsed)
            InkWell(
              key: const ValueKey('student_list_collapsed'),
              onTap: () => setState(() => _isCollapsed = false),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                decoration: BoxDecoration(
                  color: AppTheme.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.unfold_more, size: 16, color: AppTheme.primary),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Showing ${filteredStudents.length} students (Collapsed) • Tap to view',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.primary),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (filteredStudents.isEmpty)
            Container(
              key: const ValueKey('student_list_empty'),
              padding: const EdgeInsets.symmetric(vertical: 24),
              alignment: Alignment.center,
              child: Column(
                children: [
                  Icon(Icons.person_search_outlined, size: 32, color: AppTheme.textMuted),
                  const SizedBox(height: 6),
                  Text(
                    'No students match "$_activityFilter" in $_activeSection',
                    style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            )
          else
            Column(
              key: const ValueKey('student_list_expanded'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (int i = 0; i < displayStudents.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _buildStudentRow(displayStudents[i], context),
                ],
                const SizedBox(height: 12),
                // Controls: Show More / Show Less & View All in Roster
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (sortedStudents.length > 3)
                      InkWell(
                        onTap: () => setState(() => _showAllStudents = !_showAllStudents),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _showAllStudents ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                                size: 16,
                                color: AppTheme.primary,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  _showAllStudents
                                      ? 'Show Less'
                                      : 'Show More (${sortedStudents.length - 3} more)',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: AppTheme.primary,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                    TextButton.icon(
                      onPressed: () {
                        final target =
                            safeActiveSection == 'All Handled Sections'
                            ? '/teacher/students'
                            : '/teacher/students?section=${Uri.encodeQueryComponent(safeActiveSection)}';
                        context.go(target);
                      },
                      icon: const Icon(Icons.arrow_forward, size: 14),
                      label: Text(
                        'View All (${sectionStudents.length}) in Roster',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildStatusFilterCard({
    required String label,
    required int count,
    required String filterKey,
    required Color color,
    required IconData icon,
  }) {
    final isSel = _activityFilter == filterKey;

    return InkWell(
      onTap: () => setState(() => _activityFilter = filterKey),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        decoration: BoxDecoration(
          color: isSel ? color.withValues(alpha: 0.12) : AppTheme.background,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSel ? color : AppTheme.border,
            width: isSel ? 1.5 : 1,
          ),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 13, color: color),
                const SizedBox(width: 4),
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: isSel ? color : AppTheme.text,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: isSel ? FontWeight.bold : FontWeight.w500,
                color: isSel ? color : AppTheme.textMuted,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStudentRow(Map<String, dynamic> student, BuildContext context) {
    final name = (student['full_name'] as String?) ?? 'Student';
    final section = (student['section'] as String?) ?? 'Section';
    final completed = (student['completed_los'] as num?)?.toInt() ?? 0;
    final enrolled = (student['enrolled_subjects'] as num?)?.toInt() ?? 1;

    Color statusColor;
    String statusLabel;
    if (completed >= 3 || (enrolled > 0 && completed >= enrolled)) {
      statusColor = AppTheme.success;
      statusLabel = 'On Track';
    } else if (completed >= 1) {
      statusColor = AppTheme.warning;
      statusLabel = 'Pending Work';
    } else {
      statusColor = AppTheme.error;
      statusLabel = 'Needs Attention';
    }

    return InkWell(
      onTap: () => context.go('/teacher/scores'),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppTheme.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Row 1: Avatar, Name & Section, Status Badge
            Row(
              children: [
                UserAvatarWidget(
                  imageSource: (student['profile_image'] ?? student['profileImage']) as String?,
                  fallbackInitial: name,
                  size: 32,
                  fontSize: 13,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.text,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        section,
                        style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // Activity Status Pill
                Flexible(
                  fit: FlexFit.loose,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: statusColor.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            statusLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: statusColor,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Row 2: Progress indicator & activities completed
            Row(
              children: [
                Flexible(
                  child: Text(
                    'Activities: $completed completed',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.textMuted),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: enrolled > 0 ? (completed / (enrolled * 3)).clamp(0.0, 1.0) : 0.0,
                      backgroundColor: AppTheme.border,
                      valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                      minHeight: 5,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.chevron_right, size: 14, color: AppTheme.textMuted),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Today's Class Schedule Banner Widget
class TodayScheduleBanner extends ConsumerWidget {
  const TodayScheduleBanner({super.key});

  String _formatDisplayTime(String? timeStr) {
    if (timeStr == null || !timeStr.contains(':')) return timeStr ?? '';
    try {
      final parts = timeStr.split(':');
      final hour = int.parse(parts[0]);
      final minute = int.parse(parts[1]);
      final h = hour % 12 == 0 ? 12 : hour % 12;
      final m = minute.toString().padLeft(2, '0');
      final period = hour >= 12 ? 'PM' : 'AM';
      return '$h:$m $period';
    } catch (_) {
      return timeStr;
    }
  }

  bool _isClassOngoing(Map<String, dynamic> sched) {
    final schedDay = sched['day_of_week'] as String?;
    if (schedDay != getCurrentDayOfWeek()) return false;

    final now = TimeOfDay.now();
    final nowMinutes = now.hour * 60 + now.minute;

    final startParts = (sched['start_time'] as String? ?? '').split(':');
    final endParts = (sched['end_time'] as String? ?? '').split(':');
    if (startParts.length < 2 || endParts.length < 2) return false;

    final startMinutes = int.parse(startParts[0]) * 60 + int.parse(startParts[1]);
    final endMinutes = int.parse(endParts[0]) * 60 + int.parse(endParts[1]);

    return nowMinutes >= startMinutes && nowMinutes < endMinutes;
  }

  Color _parseColor(String? hexString, Color fallback) {
    if (hexString == null || hexString.isEmpty) return fallback;
    try {
      final hex = hexString.replaceAll('#', '');
      return Color(int.parse('FF$hex', radix: 16));
    } catch (_) {
      return fallback;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(themeProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    AppTheme.setDark(isDark);

    final todayAsync = ref.watch(todayTeacherSchedulesProvider);
    final todayName = getCurrentDayOfWeek();

    return todayAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (schedules) {
        if (schedules.isEmpty) {
          return Container(
            margin: const EdgeInsets.only(bottom: 20),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.border),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final textScale = MediaQuery.textScalerOf(context).scale(1.0);
                final isNarrow = constraints.maxWidth < 340 || textScale > 1.2;
                final infoRow = Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.free_cancellation_outlined, color: AppTheme.primary, size: 22),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'No Classes Scheduled for Today ($todayName)',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: AppTheme.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'You have no assigned class hours for today. View timetable to check your weekly schedule.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!isNarrow) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        fit: FlexFit.loose,
                        child: TextButton(
                          onPressed: () => context.go('/teacher/schedule'),
                          style: TextButton.styleFrom(foregroundColor: AppTheme.primary),
                          child: const Text(
                            'View Timetable',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ],
                );

                if (!isNarrow) return infoRow;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    infoRow,
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => context.go('/teacher/schedule'),
                        style: TextButton.styleFrom(foregroundColor: AppTheme.primary),
                        child: const Text(
                          'View Timetable',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          );
        }

        return Container(
          margin: const EdgeInsets.only(bottom: 20),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(Icons.calendar_today_rounded, size: 16, color: AppTheme.primary),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      "Today's Class Schedule ($todayName)",
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: AppTheme.text,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    fit: FlexFit.loose,
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => context.go('/teacher/schedule'),
                        borderRadius: BorderRadius.circular(8),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  'View Timetable',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(Icons.arrow_forward_rounded, size: 14, color: AppTheme.primary),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Column(
                children: schedules.map((sched) {
                  final subject = sched['subject_name'] as String? ?? 'Subject';
                  final section = sched['section_name'] as String? ?? 'Section';
                  final day = sched['day_of_week'] as String? ?? todayName;
                  final room = sched['room'] as String?;
                  final start = _formatDisplayTime(sched['start_time'] as String?);
                  final end = _formatDisplayTime(sched['end_time'] as String?);
                  final isOngoing = _isClassOngoing(sched);
                  final color = _parseColor(sched['color_code'] as String?, AppTheme.primary);

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => context.go('/teacher/schedule'),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            decoration: BoxDecoration(
                              color: AppTheme.surface,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: isOngoing
                                    ? color
                                    : color.withValues(alpha: isDark ? 0.35 : 0.25),
                                width: isOngoing ? 1.5 : 1,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: color.withValues(alpha: isDark ? 0.08 : 0.04),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Stack(
                              children: [
                                // Halftone Dot Matrix Accent on Right
                                HalftoneCardDecoration(
                                  color: color,
                                  width: 110,
                                  baseOpacity: isDark ? 0.14 : 0.20,
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Row(
                                    children: [
                                      // Time & Day Block
                                      Container(
                                        width: 82,
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                        decoration: BoxDecoration(
                                          color: isDark ? AppTheme.background : const Color(0xFFF1F5F9),
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(
                                            color: isDark ? AppTheme.border : const Color(0xFFE2E8F0).withValues(alpha: 0.7),
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              day,
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: day == getCurrentDayOfWeek()
                                                    ? AppTheme.primary
                                                    : (isDark ? AppTheme.textSecondary : const Color(0xFF334155)),
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              start,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.bold,
                                                color: AppTheme.text,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            Text(
                                              'to $end',
                                              style: TextStyle(
                                                fontSize: 9,
                                                color: AppTheme.textSecondary,
                                                fontWeight: FontWeight.w500,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 12),

                                      // Subject & Info - Full Width, No Truncation
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            // Top row: Section Badge + LIVE indicator + Admin Assigned pill
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: color.withValues(alpha: isDark ? 0.20 : 0.12),
                                                      borderRadius: BorderRadius.circular(6),
                                                      border: Border.all(color: color.withValues(alpha: isDark ? 0.35 : 0.22)),
                                                    ),
                                                    child: Text(
                                                      section,
                                                      style: TextStyle(
                                                        fontSize: 10.5,
                                                        fontWeight: FontWeight.bold,
                                                        color: isDark ? Color.lerp(color, Colors.white, 0.25) : color,
                                                      ),
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                ),
                                                if (isOngoing) ...[
                                                  const SizedBox(width: 5),
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                                    decoration: BoxDecoration(
                                                      color: AppTheme.success.withValues(alpha: 0.15),
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                    child: Row(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        Container(
                                                          width: 5,
                                                          height: 5,
                                                          decoration: BoxDecoration(
                                                            color: AppTheme.success,
                                                            shape: BoxShape.circle,
                                                          ),
                                                        ),
                                                        const SizedBox(width: 3),
                                                        Text(
                                                          'LIVE',
                                                          style: TextStyle(
                                                            fontSize: 8.5,
                                                            fontWeight: FontWeight.bold,
                                                            color: AppTheme.success,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ],
                                                const Spacer(),
                                                // Admin Assigned Tag
                                                Flexible(
                                                  fit: FlexFit.loose,
                                                  child: Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                                                    decoration: BoxDecoration(
                                                      color: isDark ? AppTheme.background : const Color(0xFFF8FAFC),
                                                      borderRadius: BorderRadius.circular(6),
                                                      border: Border.all(color: isDark ? AppTheme.border : const Color(0xFFE2E8F0)),
                                                    ),
                                                    child: Row(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        Icon(Icons.lock_clock_outlined, size: 10, color: AppTheme.textMuted),
                                                        const SizedBox(width: 3),
                                                        Flexible(
                                                          child: Text(
                                                            'Assigned',
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                            style: TextStyle(
                                                              fontSize: 9.5,
                                                              color: AppTheme.textMuted,
                                                              fontWeight: FontWeight.w500,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 5),

                                            // Full Subject Title (up to 2 lines so words are not cut off)
                                            Text(
                                              subject,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.bold,
                                                color: AppTheme.text,
                                                height: 1.25,
                                              ),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            const SizedBox(height: 5),

                                            // Metadata: Room Chip using Wrap (avoids horizontal squeezing)
                                            if (room != null && room.isNotEmpty)
                                              Wrap(
                                                spacing: 8,
                                                runSpacing: 4,
                                                crossAxisAlignment: WrapCrossAlignment.center,
                                                children: [
                                                  Row(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      Icon(Icons.meeting_room_outlined, size: 12, color: AppTheme.textSecondary),
                                                      const SizedBox(width: 3),
                                                      Text(
                                                        room,
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          color: AppTheme.textSecondary,
                                                          fontWeight: FontWeight.w500,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        );
      },
    );
  }
}
