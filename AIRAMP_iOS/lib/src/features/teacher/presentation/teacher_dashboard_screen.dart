import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/theme_provider.dart';
import '../../auth/application/auth_provider.dart';
import '../data/teacher_repository.dart';
import 'components/post_announcement_dialog.dart';
import 'components/assignment_roster_dialog.dart';
import 'components/quiz_item_analysis_dialog.dart';
import 'components/class_overview_widget.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/utils/announcement_helper.dart';
import '../../../core/components/app_toast.dart';
import '../../../core/components/empty_state.dart';
import '../../../core/components/skeleton_loader.dart';
import '../../../core/components/user_avatar_widget.dart';
import '../../../core/animations/app_transitions.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/components/analytics_donut_chart.dart';
import '../../submissions/data/submissions_repository.dart';
import '../../../core/components/kpi_summary_card.dart';
import '../../../core/components/lo_mastery_matrix.dart';
import '../../../core/components/analytics/analytics_components.dart';

class TeacherDashboardScreen extends ConsumerStatefulWidget {
  const TeacherDashboardScreen({super.key});

  @override
  ConsumerState<TeacherDashboardScreen> createState() =>
      _TeacherDashboardScreenState();
}

class _TeacherDashboardScreenState
    extends ConsumerState<TeacherDashboardScreen> {
  String _activeSectionFilter = 'All Handled Sections';
  int _analyticsViewIndex =
      0; // 0: Cards View, 1: Donut Breakdown, 2: Performance Mastery
  String _analyticsSectionFilter = 'All Handled Sections';
  String _analyticsStudentFilter = 'All';

  @override
  void initState() {
    super.initState();
    _loadAnalyticsPreferences();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.invalidate(teacherHandledSectionsDetailsProvider);
      ref.invalidate(teacherHandledSectionsProvider);
      ref
          .read(teacherDashboardProvider.notifier)
          .reload(
            section: _analyticsSectionFilter,
            studentId: _analyticsStudentFilter,
          );
    });
  }

  Future<void> _loadAnalyticsPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) {
        setState(() {
          _analyticsViewIndex =
              prefs.getInt('teacher_analytics_view_index') ?? 0;
        });
      }
    } catch (_) {}
  }

  Future<void> _saveAnalyticsPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('teacher_analytics_view_index', _analyticsViewIndex);
    } catch (_) {}
  }

  String _formatDate(String? isoString) {
    if (isoString == null || isoString.isEmpty) return 'Recent';
    try {
      final dt = DateTime.parse(isoString);
      const months = [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];
      return '${months[dt.month - 1]} ${dt.day.toString().padLeft(2, '0')}, ${dt.year}';
    } catch (_) {
      return 'Recent';
    }
  }

  /// Opens the complete Class Performance & Analytics view in a dedicated, distraction-free modal sheet or desktop dialog.
  void _showAnalyticsModal(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 900;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Widget buildModalContent(BuildContext modalCtx) {
      return StatefulBuilder(
        builder: (modalContext, setModalState) {
          return Consumer(
            builder: (consumerCtx, ref, _) {
              final stats = ref.watch(teacherDashboardProvider);
              final handledSectionsAsync = ref.watch(
                teacherHandledSectionsProvider,
              );
              final handledSections = handledSectionsAsync.value ?? [];
              final allStudents = ref.watch(teacherStudentsProvider);

              final totalSubjects = stats['totalSubjects'] as int? ?? 0;
              final totalStudents = stats['totalStudents'] as int? ?? 0;
              final totalAttempts = stats['totalAttempts'] as int? ?? 0;
              final passedAttempts = stats['passedAttempts'] as int? ?? 0;
              final passRate = stats['passRate'] as int? ?? 0;
              final avgScore = stats['avgScore'] as int? ?? 0;

              return Container(
                constraints: BoxConstraints(
                  maxWidth: isDesktop ? 1180 : double.infinity,
                  maxHeight: screenHeight * 0.90,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: isDesktop
                      ? BorderRadius.circular(20)
                      : const BorderRadius.vertical(top: Radius.circular(24)),
                  border: Border.all(
                    color: AppTheme.border.withValues(alpha: 0.8),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.4 : 0.15,
                      ),
                      blurRadius: isDesktop ? 28 : 20,
                      offset: Offset(0, isDesktop ? 8 : -4),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    // Modal Drag Handle (Only on mobile)
                    if (!isDesktop) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: 44,
                        height: 4.5,
                        decoration: BoxDecoration(
                          color: AppTheme.border,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ] else
                      const SizedBox(height: 6),

                    // Modal Header
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: isDesktop ? 24 : 20,
                        vertical: isDesktop ? 12 : 0,
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppTheme.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.analytics_outlined,
                              size: isDesktop ? 24 : 22,
                              color: AppTheme.primary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        isDesktop
                                            ? 'Class Performance & Analytics'
                                            : 'Class Performance',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: isDesktop ? 17 : 16,
                                          fontWeight: FontWeight.bold,
                                          color: AppTheme.text,
                                        ),
                                      ),
                                    ),
                                    if (totalAttempts > 0) ...[
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color:
                                              (passRate >= 75
                                                      ? AppTheme.success
                                                      : AppTheme.warning)
                                                  .withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Text(
                                          '$passRate% Pass Rate',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: passRate >= 75
                                                ? AppTheme.success
                                                : AppTheme.warning,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Real-time metrics, competency mastery & section filters',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              Icons.close_rounded,
                              color: AppTheme.textSecondary,
                              size: isDesktop ? 24 : 22,
                            ),
                            tooltip: 'Close Analytics',
                            onPressed: () => Navigator.of(modalCtx).pop(),
                          ),
                        ],
                      ),
                    ),
                    if (isDesktop) const SizedBox(height: 6),
                    Divider(
                      height: 1,
                      color: AppTheme.border.withValues(alpha: 0.6),
                    ),

                    // Scrollable Analytics Body
                    Expanded(
                      child: SingleChildScrollView(
                        padding: EdgeInsets.all(isDesktop ? 24 : 20),
                        child: _buildAnalyticsExpandedBody(
                          isDesktop: isDesktop,
                          totalSubjects: totalSubjects,
                          totalStudents: totalStudents,
                          totalAttempts: totalAttempts,
                          passedAttempts: passedAttempts,
                          passRate: passRate,
                          avgScore: avgScore,
                          handledSections: handledSections,
                          allStudents: allStudents,
                          isDark: isDark,
                          recentAttempts:
                              (stats['recentAttempts'] as List<dynamic>?)
                                  ?.cast<Map<String, dynamic>>() ??
                              [],
                          masteryCount: stats['masteryCount'] as int? ?? 0,
                          proficientCount:
                              stats['proficientCount'] as int? ?? 0,
                          needsAttentionCount:
                              stats['needsAttentionCount'] as int? ?? 0,
                          forecastPassRate: stats['forecastPassRate'] as int?,
                          atRiskStudents:
                              (stats['atRiskStudents'] as List<dynamic>?)
                                  ?.cast<Map<String, dynamic>>() ??
                              [],
                          recommendedActions:
                              (stats['recommendedActions'] as List<dynamic>?)
                                  ?.cast<Map<String, dynamic>>() ??
                              [],
                          classAssessmentTrajectory:
                              (stats['classAssessmentTrajectory'] as List<dynamic>?)
                                  ?.cast<Map<String, dynamic>>() ??
                              [],
                          topicMastery:
                              (stats['topicMastery'] as List<dynamic>?)
                                  ?.cast<Map<String, dynamic>>() ??
                              [],
                          turnInRate: stats['turnInRate'] as int? ?? 0,
                          turnInSubmitted: stats['turnInSubmitted'] as int? ?? 0,
                          turnInTotal: stats['turnInTotal'] as int? ?? 0,
                          turnInPending: stats['turnInPending'] as int? ?? 0,
                          onStateChanged: () => setModalState(() {}),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
    }

    if (isDesktop) {
      AppModalTransitions.showSmoothDialog(
        context: context,
        barrierDismissible: true,
        builder: (modalCtx) {
          return Dialog(
            backgroundColor: Colors.transparent,
            elevation: 0,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 32,
              vertical: 24,
            ),
            child: buildModalContent(modalCtx),
          );
        },
      );
    } else {
      AppModalTransitions.showSmoothBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (modalCtx) => buildModalContent(modalCtx),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(themeProvider);
    final currentUser = ref.watch(authProvider);
    if (currentUser?.mustChangePassword == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) context.go('/teacher/profile');
      });
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final stats = ref.watch(teacherDashboardProvider);
    final subjects = ref.watch(teacherSubjectsProvider);
    final announcements = ref.watch(teacherAnnouncementsProvider);
    final handledSectionsAsync = ref.watch(teacherHandledSectionsProvider);
    final handledSections = handledSectionsAsync.value ?? [];
    final handledSectionsDetailsAsync = ref.watch(
      teacherHandledSectionsDetailsProvider,
    );
    final allStudents = ref.watch(teacherStudentsProvider);
    final recentAttempts =
        (stats['recentAttempts'] as List<dynamic>?)
            ?.cast<Map<String, dynamic>>() ??
        [];

    final totalSubjects = stats['totalSubjects'] as int? ?? subjects.length;
    final totalStudents = stats['totalStudents'] as int? ?? allStudents.length;
    final totalAttempts = stats['totalAttempts'] as int? ?? 0;
    final passedAttempts = stats['passedAttempts'] as int? ?? 0;
    final passRate = stats['passRate'] as int? ?? 0;
    final avgScore = stats['avgScore'] as int? ?? 0;

    final teacherName = currentUser?.fullName ?? 'Faculty Instructor';
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 900;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Column(
          children: [
            // Top Header: On mobile, show personal card; on desktop, show executive workspace header
            if (!isDesktop)
              _buildStickyTopHeader(context, currentUser, teacherName)
            else
              _buildDesktopTopBar(context, currentUser),

            // Scrollable Dashboard Body
            Expanded(
              child: Builder(
                builder: (context) {
                  final dashboardContent = SingleChildScrollView(
                    physics: isDesktop
                        ? const ClampingScrollPhysics()
                        : const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      isDesktop ? 24 : 16,
                      16,
                      isDesktop ? 24 : 16,
                      isDesktop ? 24 : 16,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 1. Today's Class Schedule Banner (Time-sensitive daily operational context)
                        const TodayScheduleBanner(),
                        const SizedBox(height: 20),

                        // 3. Faculty 4-Tier Learning Analytics: On Desktop, show full inline dashboard card; on Mobile, accessed via top-right button modal
                        if (isDesktop) ...[
                          _buildTeacherInlineAnalyticsCard(
                            context: context,
                            isDesktop: isDesktop,
                            isDark: isDark,
                            totalSubjects: totalSubjects,
                            totalStudents: totalStudents,
                            totalAttempts: totalAttempts,
                            passedAttempts: passedAttempts,
                            passRate: passRate,
                            avgScore: avgScore,
                            masteryCount: stats['masteryCount'] as int? ?? 0,
                            proficientCount:
                                stats['proficientCount'] as int? ?? 0,
                            needsAttentionCount:
                                stats['needsAttentionCount'] as int? ?? 0,
                            forecastPassRate: stats['forecastPassRate'] as int?,
                            atRiskStudents:
                                (stats['atRiskStudents'] as List<dynamic>?)
                                    ?.cast<Map<String, dynamic>>() ??
                                [],
                            recommendedActions:
                                (stats['recommendedActions'] as List<dynamic>?)
                                    ?.cast<Map<String, dynamic>>() ??
                                [],
                            classAssessmentTrajectory:
                                (stats['classAssessmentTrajectory'] as List<dynamic>?)
                                    ?.cast<Map<String, dynamic>>() ??
                                [],
                            topicMastery:
                                (stats['topicMastery'] as List<dynamic>?)
                                    ?.cast<Map<String, dynamic>>() ??
                                [],
                            turnInRate: stats['turnInRate'] as int? ?? 0,
                            turnInSubmitted: stats['turnInSubmitted'] as int? ?? 0,
                            turnInTotal: stats['turnInTotal'] as int? ?? 0,
                            turnInPending: stats['turnInPending'] as int? ?? 0,
                            handledSections: handledSections,
                            allStudents: allStudents,
                          ),
                          const SizedBox(height: 24),
                        ],

                        // 4. Responsive Balanced Area: 50/50 Desktop Columns, 1 Column on Mobile
                        if (isDesktop)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Left Column: Class Overview & Quizzes & Assignment Submissions
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const ClassOverviewWidget(),
                                    const SizedBox(height: 24),
                                    _buildSubmissionsSection(
                                      context,
                                      recentAttempts,
                                    ),
                                    const SizedBox(height: 24),
                                    _buildRecentAssignmentSubmissionsSection(
                                      context,
                                      currentUser?.id ?? '',
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 20),
                              // Right Column: Assigned Subjects, Handled Sections & Announcements
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _buildAssignedSubjectsSection(
                                      context,
                                      subjects,
                                    ),
                                    const SizedBox(height: 24),
                                    _buildHandledSectionsSection(
                                      context,
                                      handledSectionsDetailsAsync,
                                    ),
                                    const SizedBox(height: 24),
                                    _buildAnnouncementsSection(
                                      currentUser,
                                      announcements,
                                      handledSections,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          )
                        else
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const ClassOverviewWidget(),
                              const SizedBox(height: 24),
                              _buildAssignedSubjectsSection(context, subjects),
                              const SizedBox(height: 24),
                              _buildHandledSectionsSection(
                                context,
                                handledSectionsDetailsAsync,
                              ),
                              const SizedBox(height: 24),
                              _buildAnnouncementsSection(
                                currentUser,
                                announcements,
                                handledSections,
                              ),
                              const SizedBox(height: 24),
                              _buildSubmissionsSection(context, recentAttempts),
                              const SizedBox(height: 24),
                              _buildRecentAssignmentSubmissionsSection(
                                context,
                                currentUser?.id ?? '',
                              ),
                            ],
                          ),
                        SizedBox(height: isDesktop ? 28 : 110),
                      ],
                    ),
                  );

                  if (isDesktop) {
                    return dashboardContent;
                  }

                  return RefreshIndicator(
                    onRefresh: () async {
                      await Future.wait([
                        DatabaseHelper().syncAllCloudData(force: true),
                        ref
                            .read(teacherDashboardProvider.notifier)
                            .reload(
                              section: _analyticsSectionFilter,
                              studentId: _analyticsStudentFilter,
                            ),
                        ref.read(teacherSubjectsProvider.notifier).reload(),
                        ref
                            .read(teacherAnnouncementsProvider.notifier)
                            .reload(sectionFilter: _activeSectionFilter),
                        ref.refresh(teacherHandledSectionsProvider.future),
                        ref.refresh(
                          teacherHandledSectionsDetailsProvider.future,
                        ),
                      ]);
                    },
                    child: dashboardContent,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Executive Top Bar rendered exclusively on desktop web viewports.
  Widget _buildDesktopTopBar(BuildContext context, dynamic currentUser) {
    final now = DateTime.now();
    const dayNames = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const monthNames = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final dateStr =
        '${dayNames[now.weekday - 1]}, ${monthNames[now.month - 1]} ${now.day}, ${now.year}';

    return Container(
      margin: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: AppTheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              Icons.school_rounded,
              color: AppTheme.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Faculty Workspace',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.text,
                ),
              ),
              Text(
                dateStr,
                style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
              ),
            ],
          ),
          const Spacer(),
          ElevatedButton.icon(
            onPressed: () => _showAnalyticsModal(context),
            icon: const Icon(Icons.bar_chart_rounded, size: 16),
            label: const Text(
              'Performance & Analytics',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary.withValues(alpha: 0.12),
              foregroundColor: AppTheme.primary,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
                side: BorderSide(
                  color: AppTheme.primary.withValues(alpha: 0.25),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Consumer(
            builder: (context, ref, _) {
              final unreadCount =
                  ref
                      .watch(
                        unreadNotificationsCountProvider(currentUser?.id ?? ''),
                      )
                      .value ??
                  0;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: AppTheme.inputBg,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: IconButton(
                      icon: Icon(
                        Icons.notifications_outlined,
                        color: AppTheme.text,
                        size: 18,
                      ),
                      tooltip: 'Activity Notifications',
                      constraints: const BoxConstraints(
                        minWidth: 34,
                        minHeight: 34,
                      ),
                      padding: const EdgeInsets.all(6),
                      onPressed: () => context.push('/notifications'),
                    ),
                  ),
                  if (unreadCount > 0)
                    Positioned(
                      right: -3,
                      top: -3,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.error,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: AppTheme.surface,
                            width: 1.5,
                          ),
                        ),
                        constraints: const BoxConstraints(
                          minWidth: 16,
                          minHeight: 16,
                        ),
                        child: Text(
                          unreadCount > 9 ? '9+' : '$unreadCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  /// Persistent Sticky Header pinned to the top of the Teacher Dashboard.
  /// Displays the formal faculty identity, institutional accreditation, and executive quick controls.
  Widget _buildStickyTopHeader(
    BuildContext context,
    dynamic currentUser,
    String teacherName,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final displayName = teacherName.isNotEmpty ? teacherName : 'Faculty Member';

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppTheme.border.withValues(alpha: isDark ? 0.6 : 0.8),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.04),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Left: Interactive Faculty Identity (Avatar + Formal Name + Institutional Badge)
          Expanded(
            child: InkWell(
              onTap: () {
                HapticFeedback.lightImpact();
                context.go('/teacher/profile');
              },
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildProfileAvatarButton(
                      context,
                      currentUser,
                      teacherName,
                    ),
                    const SizedBox(width: 12),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.text,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Icon(
                                Icons.verified_rounded,
                                size: 14,
                                color: AppTheme.primary,
                              ),
                            ],
                          ),
                          const SizedBox(height: 2.5),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.primary.withValues(
                                    alpha: 0.10,
                                  ),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'FACULTY',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.primary,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'DepEd SHS',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(width: 10),

          // Right: Analytics Launcher + Notifications Bell
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Analytics Quick Launcher Button
              Container(
                decoration: BoxDecoration(
                  color: AppTheme.surfaceLight,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppTheme.border.withValues(
                      alpha: isDark ? 0.7 : 0.9,
                    ),
                    width: 1.0,
                  ),
                ),
                child: IconButton(
                  icon: Icon(
                    Icons.bar_chart_rounded,
                    color: AppTheme.primary,
                    size: 20,
                  ),
                  tooltip: 'Class Performance & Analytics',
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  padding: const EdgeInsets.all(7),
                  onPressed: () => _showAnalyticsModal(context),
                ),
              ),
              const SizedBox(width: 8),

              // Notifications bell with badge
              Consumer(
                builder: (context, ref, _) {
                  final unreadCount =
                      ref
                          .watch(
                            unreadNotificationsCountProvider(
                              currentUser?.id ?? '',
                            ),
                          )
                          .value ??
                      0;
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceLight,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppTheme.border.withValues(
                              alpha: isDark ? 0.7 : 0.9,
                            ),
                            width: 1.0,
                          ),
                        ),
                        child: IconButton(
                          icon: Icon(
                            Icons.notifications_outlined,
                            color: AppTheme.text,
                            size: 20,
                          ),
                          tooltip: 'Activity Notifications',
                          constraints: const BoxConstraints(
                            minWidth: 36,
                            minHeight: 36,
                          ),
                          padding: const EdgeInsets.all(7),
                          onPressed: () => context.push('/notifications'),
                        ),
                      ),
                      if (unreadCount > 0)
                        Positioned(
                          right: -3,
                          top: -3,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.error,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: AppTheme.surface,
                                width: 1.5,
                              ),
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 16,
                              minHeight: 16,
                            ),
                            child: Text(
                              unreadCount > 9 ? '9+' : '$unreadCount',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSubmissionsSection(
    BuildContext context,
    List<Map<String, dynamic>> recentAttempts,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Live Student Quiz Submissions',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.text,
                ),
              ),
            ),
            TextButton(
              onPressed: () => context.go('/teacher/scores'),
              child: Text(
                'View All',
                style: TextStyle(color: AppTheme.primary, fontSize: 13),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (recentAttempts.isEmpty)
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: AppEmptyState(
              compact: true,
              icon: Icons.quiz_outlined,
              title: 'No Quiz Submissions Yet',
              message:
                  'When enrolled students complete quizzes in your subjects, their live results will appear here.',
              actionLabel: 'View Quiz Scores',
              actionIcon: Icons.insights_rounded,
              onAction: () => context.go('/teacher/scores'),
            ),
          )
        else
          ...recentAttempts.take(5).map((attempt) {
            final isPassed =
                attempt['is_passed'] == 1 || attempt['is_passed'] == true;
            final studentName =
                attempt['student_name']?.toString() ?? 'Student';
            final subjectName =
                attempt['subject_name']?.toString() ?? 'Subject';
            final score = attempt['score'] ?? 0;
            final total = attempt['total_questions'] ?? 0;
            final pct = (attempt['percentage'] as num?)?.round() ?? 0;

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                children: [
                  Stack(
                    children: [
                      UserAvatarWidget(
                        imageSource:
                            (attempt['student_profile_image'] ??
                                    attempt['profile_image'] ??
                                    attempt['profileImage'])
                                as String?,
                        fallbackInitial: studentName.isNotEmpty
                            ? studentName[0].toUpperCase()
                            : 'S',
                        size: 38,
                        backgroundColor: isPassed
                            ? AppTheme.success.withValues(alpha: 0.15)
                            : AppTheme.error.withValues(alpha: 0.15),
                        textColor: isPassed ? AppTheme.success : AppTheme.error,
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: isPassed ? AppTheme.success : AppTheme.error,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppTheme.surface,
                              width: 1.5,
                            ),
                          ),
                          child: Icon(
                            isPassed ? Icons.check : Icons.close,
                            size: 9,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          studentName,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: AppTheme.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subjectName,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '$score / $total ($pct%)',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: isPassed ? AppTheme.success : AppTheme.error,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: isPassed
                              ? AppTheme.success.withValues(alpha: 0.1)
                              : AppTheme.error.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          isPassed ? 'PASSED' : 'FAILED',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: isPassed ? AppTheme.success : AppTheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildRecentAssignmentSubmissionsSection(
    BuildContext context,
    String teacherId,
  ) {
    if (teacherId.isEmpty) return const SizedBox.shrink();

    return Consumer(
      builder: (context, ref, _) {
        final recentSubmissionsAsync = ref.watch(
          teacherRecentSubmissionsProvider(teacherId),
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Student Assignment Submissions',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.text,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            recentSubmissionsAsync.when(
              loading: () => const SkeletonListView(itemCount: 2),
              error: (e, _) => Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Text(
                  'Unable to load assignment submissions: $e',
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                ),
              ),
              data: (submissions) {
                if (submissions.isEmpty) {
                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 24,
                      horizontal: 16,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Column(
                      children: [
                        Icon(
                          Icons.assignment_turned_in_outlined,
                          size: 36,
                          color: AppTheme.textMuted,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'No Assignment Submissions Yet',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: AppTheme.text,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'When students upload files, links, or text responses for your assignments, they will appear here ready to review.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  );
                }

                return Column(
                  children: submissions.take(5).map((sub) {
                    final studentName =
                        sub['student_full_name']?.toString() ??
                        sub['student_name']?.toString() ??
                        'Student';
                    final aTitle =
                        sub['assignment_title']?.toString() ?? 'Activity';
                    final subName =
                        sub['subject_name']?.toString() ?? 'Subject';
                    final status = sub['status']?.toString() ?? 'submitted';
                    final isGraded = status == 'graded' || sub['grade'] != null;
                    final isLate = status == 'late';
                    final subType =
                        (sub['submission_type']?.toString() ?? 'file')
                            .toUpperCase();
                    final points = sub['total_points'] ?? 100;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Row(
                        children: [
                          UserAvatarWidget(
                            imageSource:
                                sub['student_profile_image'] as String?,
                            fallbackInitial: studentName.isNotEmpty
                                ? studentName[0].toUpperCase()
                                : 'S',
                            size: 36,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        studentName,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13.5,
                                          color: AppTheme.text,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isGraded
                                            ? AppTheme.success.withValues(
                                                alpha: 0.15,
                                              )
                                            : (isLate
                                                  ? AppTheme.error.withValues(
                                                      alpha: 0.15,
                                                    )
                                                  : AppTheme.primary.withValues(
                                                      alpha: 0.15,
                                                    )),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        isGraded
                                            ? 'GRADED: ${sub['grade']}/$points'
                                            : (isLate
                                                  ? 'LATE'
                                                  : 'PENDING REVIEW'),
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold,
                                          color: isGraded
                                              ? AppTheme.success
                                              : (isLate
                                                    ? AppTheme.error
                                                    : AppTheme.primary),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '$aTitle · $subName',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.textSecondary,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 3),
                                Row(
                                  children: [
                                    Icon(
                                      Icons.attachment_rounded,
                                      size: 12,
                                      color: AppTheme.textMuted,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Format: $subType',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.textMuted,
                                      ),
                                    ),
                                    if (sub['file_name'] != null) ...[
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          sub['file_name'].toString(),
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: AppTheme.primary,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          ElevatedButton(
                            onPressed: () {
                              showDialog(
                                context: context,
                                builder: (ctx) => AssignmentRosterDialog(
                                  assignmentId: sub['assignment_id'] as int,
                                  assignmentTitle: aTitle,
                                  totalPoints: (points as num).toInt(),
                                  dueDate: sub['due_date'] as String?,
                                  gdriveFolderUrl:
                                      sub['gdrive_folder_url'] as String? ??
                                      (sub['storage_url'] != null &&
                                              sub['storage_url']
                                                  .toString()
                                                  .contains('drive.google.com')
                                          ? sub['storage_url'] as String?
                                          : null),
                                ),
                              ).then((_) {
                                ref.invalidate(
                                  teacherRecentSubmissionsProvider(teacherId),
                                );
                              });
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: isGraded
                                  ? AppTheme.surface
                                  : AppTheme.primary,
                              foregroundColor: isGraded
                                  ? AppTheme.text
                                  : Colors.black,
                              side: isGraded
                                  ? BorderSide(color: AppTheme.border)
                                  : null,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              visualDensity: VisualDensity.compact,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: Text(
                              isGraded ? 'Review' : 'Grade',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildAssignedSubjectsSection(
    BuildContext context,
    List<Map<String, dynamic>> subjects,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Your Assigned Subjects',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.text,
                ),
              ),
            ),
            TextButton(
              onPressed: () => context.go('/teacher/subjects'),
              child: Text(
                'Manage',
                style: TextStyle(color: AppTheme.primary, fontSize: 13),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (subjects.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: Center(
              child: Text(
                'No subjects currently assigned. School Administrators assign subjects in the Admin Portal.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
            ),
          )
        else
          ...subjects.map((sub) {
            final subId = sub['id'] as int;
            final name = sub['name']?.toString() ?? 'Subject';
            final code = sub['subject_code']?.toString() ?? '';
            final unlockType = sub['unlock_type']?.toString() ?? 'Sequential';
            final semester = sub['semester']?.toString() ?? '';

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.menu_book,
                      color: AppTheme.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (code.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.border.withValues(alpha: 0.6),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  code,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.text,
                                  ),
                                ),
                              ),
                            Text(
                              unlockType,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                            if (semester.isNotEmpty)
                              Text(
                                '· $semester',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.textMuted,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          name,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: AppTheme.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.arrow_forward_ios,
                      size: 16,
                      color: AppTheme.primary,
                    ),
                    tooltip: 'Open Curriculum & Quizzes',
                    onPressed: () => context.push('/teacher/subjects/$subId'),
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildTeacherInlineAnalyticsCard({
    required BuildContext context,
    required bool isDesktop,
    required bool isDark,
    required int totalSubjects,
    required int totalStudents,
    required int totalAttempts,
    required int passedAttempts,
    required int passRate,
    required int avgScore,
    required int masteryCount,
    required int proficientCount,
    required int needsAttentionCount,
    required int? forecastPassRate,
    required List<Map<String, dynamic>> atRiskStudents,
    required List<Map<String, dynamic>> recommendedActions,
    List<Map<String, dynamic>> classAssessmentTrajectory = const [],
    List<Map<String, dynamic>> topicMastery = const [],
    int turnInRate = 0,
    int turnInSubmitted = 0,
    int turnInTotal = 0,
    int turnInPending = 0,
    required List<String> handledSections,
    required List<Map<String, dynamic>> allStudents,
  }) {
    final sectionOptions = <String>[
      'All Handled Sections',
      ...handledSections.where(
        (s) => s.isNotEmpty && s != 'All Handled Sections',
      ),
    ];
    final effectiveSection = sectionOptions.contains(_analyticsSectionFilter)
        ? _analyticsSectionFilter
        : 'All Handled Sections';

    final availableStudents = effectiveSection == 'All Handled Sections'
        ? allStudents
        : allStudents.where((s) {
            final sec = (s['section'] as String?)?.toLowerCase().trim() ?? '';
            return sec == effectiveSection.toLowerCase().trim();
          }).toList();

    final effectiveStudentId =
        availableStudents.any((s) => s['id'] == _analyticsStudentFilter)
        ? _analyticsStudentFilter
        : 'All';

    String selectedStudentName = 'Student';
    if (effectiveStudentId != 'All') {
      final match = availableStudents.firstWhere(
        (s) => s['id'] == effectiveStudentId,
        orElse: () => <String, dynamic>{},
      );
      selectedStudentName = match['full_name'] as String? ?? 'Student';
    }

    final tier1 = _buildScoreDistributionSection(
      context,
      isDesktop: isDesktop,
      totalAttempts: totalAttempts,
      masteryCount: masteryCount,
      proficientCount: proficientCount,
      needsAttentionCount: needsAttentionCount,
      isDark: isDark,
    );

    final tier2 = _buildDiagnosticSection(
      context,
      isDesktop: isDesktop,
      totalAttempts: totalAttempts,
      isDark: isDark,
      classAssessmentTrajectory: classAssessmentTrajectory,
      topicMastery: topicMastery,
      turnInRate: turnInRate,
      turnInSubmitted: turnInSubmitted,
      turnInTotal: turnInTotal,
      turnInPending: turnInPending,
      onOpenHeatmap: () => _showAnalyticsModal(context),
    );

    final tier3 = _buildPredictiveSection(
      context,
      isDesktop: isDesktop,
      forecastPassRate: forecastPassRate,
      atRiskStudents: atRiskStudents,
      totalAttempts: totalAttempts,
      classAssessmentTrajectory: classAssessmentTrajectory,
      isDark: isDark,
      onSelectStudent: (studentId) {
        setState(() => _analyticsStudentFilter = studentId);
        ref
            .read(teacherDashboardProvider.notifier)
            .reload(
              section: _analyticsSectionFilter,
              studentId: _analyticsStudentFilter,
            );
      },
    );

    final tier4 = _buildPrescriptiveSection(
      context,
      isDesktop: isDesktop,
      recommendedActions: recommendedActions,
      isDark: isDark,
    );

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(isDesktop ? 20 : 16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.analytics_outlined,
                  size: 20,
                  color: AppTheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Class Performance & Learning Analytics',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.text,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Class quiz scores, subject strengths, passing forecast, and recommended teacher actions',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (isDesktop) ...[
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: () => _showAnalyticsModal(context),
                  icon: const Icon(Icons.open_in_new_rounded, size: 14),
                  label: const Text(
                    'Open Detailed Diagnostics',
                    style: TextStyle(fontSize: 12),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.primary,
                    side: BorderSide(color: AppTheme.border),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 18),

          // 4 Metric Summary Cards
          _buildTeacherCardsView(
            isDesktop: isDesktop,
            totalSubjects: totalSubjects,
            totalStudents: totalStudents,
            totalAttempts: totalAttempts,
            passedAttempts: passedAttempts,
            passRate: passRate,
            avgScore: avgScore,
            effectiveStudentId: effectiveStudentId,
            selectedStudentName: selectedStudentName,
            effectiveSection: effectiveSection,
          ),
          const SizedBox(height: 20),

          // 4-Tier Educational Analytics Grid
          if (isDesktop)
            Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: tier1),
                    const SizedBox(width: 16),
                    Expanded(child: tier2),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: tier3),
                    const SizedBox(width: 16),
                    Expanded(child: tier4),
                  ],
                ),
              ],
            )
          else
            Column(
              children: [
                tier1,
                const SizedBox(height: 14),
                tier2,
                const SizedBox(height: 14),
                tier3,
                const SizedBox(height: 14),
                tier4,
              ],
            ),
        ],
      ),
    );
  }

  /// Core modular analytics body containing segments, filters, chart/matrix views,
  /// and rich descriptive, predictive, and prescriptive learning analytics.
  /// Powering the dedicated top modal for Class Performance.
  Widget _buildAnalyticsExpandedBody({
    required bool isDesktop,
    required int totalSubjects,
    required int totalStudents,
    required int totalAttempts,
    required int passedAttempts,
    required int passRate,
    required int avgScore,
    required List<String> handledSections,
    required List<Map<String, dynamic>> allStudents,
    required bool isDark,
    List<Map<String, dynamic>> recentAttempts = const [],
    int masteryCount = 0,
    int proficientCount = 0,
    int needsAttentionCount = 0,
    int? forecastPassRate,
    List<Map<String, dynamic>> atRiskStudents = const [],
    List<Map<String, dynamic>> recommendedActions = const [],
    List<Map<String, dynamic>> classAssessmentTrajectory = const [],
    List<Map<String, dynamic>> topicMastery = const [],
    int turnInRate = 0,
    int turnInSubmitted = 0,
    int turnInTotal = 0,
    int turnInPending = 0,
    VoidCallback? onStateChanged,
  }) {
    final sectionOptions = <String>[
      'All Handled Sections',
      ...handledSections.where(
        (s) => s.isNotEmpty && s != 'All Handled Sections',
      ),
    ];
    final effectiveSection = sectionOptions.contains(_analyticsSectionFilter)
        ? _analyticsSectionFilter
        : 'All Handled Sections';

    final availableStudents = effectiveSection == 'All Handled Sections'
        ? allStudents
        : allStudents.where((s) {
            final sec = (s['section'] as String?)?.toLowerCase().trim() ?? '';
            return sec == effectiveSection.toLowerCase().trim();
          }).toList();

    final effectiveStudentId =
        availableStudents.any((s) => s['id'] == _analyticsStudentFilter)
        ? _analyticsStudentFilter
        : 'All';

    final hasActiveFilter =
        effectiveSection != 'All Handled Sections' ||
        effectiveStudentId != 'All';

    String selectedStudentName = 'Student';
    if (effectiveStudentId != 'All') {
      final match = availableStudents.firstWhere(
        (s) => s['id'] == effectiveStudentId,
        orElse: () => <String, dynamic>{},
      );
      selectedStudentName = match['full_name'] as String? ?? 'Student';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // View switcher and filter controls
        const SizedBox(height: 12),
        if (isDesktop) ...[
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                // Constrained Segmented Switcher
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: SizedBox(
                    height: 38,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppTheme.darkSurfaceLight
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppTheme.border.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        children: [
                          _buildMobileViewSegment(
                            0,
                            Icons.grid_view_rounded,
                            'Cards',
                            onStateChanged: onStateChanged,
                          ),
                          _buildMobileViewSegment(
                            1,
                            Icons.pie_chart_rounded,
                            'Donut',
                            onStateChanged: onStateChanged,
                          ),
                          _buildMobileViewSegment(
                            2,
                            Icons.trending_up_rounded,
                            'Mastery',
                            onStateChanged: onStateChanged,
                          ),
                          _buildMobileViewSegment(
                            3,
                            Icons.grid_on_rounded,
                            'Heatmap',
                            onStateChanged: onStateChanged,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    // Section Filter Dropdown
                    SizedBox(
                      width: 220,
                      height: 38,
                      child: _buildSectionDropdownWidget(
                        effectiveSection: effectiveSection,
                        sectionOptions: sectionOptions,
                        allStudents: allStudents,
                        onStateChanged: onStateChanged,
                      ),
                    ),
                    // Student Filter Dropdown
                    SizedBox(
                      width: 220,
                      height: 38,
                      child: _buildStudentDropdownWidget(
                        effectiveStudentId: effectiveStudentId,
                        effectiveSection: effectiveSection,
                        availableStudents: availableStudents,
                        onStateChanged: onStateChanged,
                      ),
                    ),
                    if (hasActiveFilter) _buildResetFilterBtnWidget(onStateChanged),
                  ],
                ),
              ],
            ),
          ),
        ] else ...[
          Container(
            height: 38,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: isDark
                  ? AppTheme.darkSurfaceLight
                  : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.border.withValues(alpha: 0.5)),
            ),
            child: Row(
              children: [
                _buildMobileViewSegment(
                  0,
                  Icons.grid_view_rounded,
                  'Cards',
                  onStateChanged: onStateChanged,
                ),
                _buildMobileViewSegment(
                  1,
                  Icons.pie_chart_rounded,
                  'Donut',
                  onStateChanged: onStateChanged,
                ),
                _buildMobileViewSegment(
                  2,
                  Icons.trending_up_rounded,
                  'Mastery',
                  onStateChanged: onStateChanged,
                ),
                _buildMobileViewSegment(
                  3,
                  Icons.grid_on_rounded,
                  'Heatmap',
                  onStateChanged: onStateChanged,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                flex: 5,
                child: _buildSectionDropdownWidget(
                  effectiveSection: effectiveSection,
                  sectionOptions: sectionOptions,
                  allStudents: allStudents,
                  onStateChanged: onStateChanged,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 5,
                child: _buildStudentDropdownWidget(
                  effectiveStudentId: effectiveStudentId,
                  effectiveSection: effectiveSection,
                  availableStudents: availableStudents,
                  onStateChanged: onStateChanged,
                ),
              ),
              if (hasActiveFilter) ...[
                const SizedBox(width: 6),
                _buildResetFilterBtnWidget(onStateChanged),
              ],
            ],
          ),
        ],

        // Active filter indicator badge
        if (hasActiveFilter)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Icon(
                  Icons.filter_alt_outlined,
                  size: 13,
                  color: AppTheme.primary,
                ),
                const SizedBox(width: 4),
                Text(
                  'Showing stats for: ',
                  style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                ),
                Text(
                  effectiveStudentId != 'All'
                      ? selectedStudentName
                      : effectiveSection,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.primary,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),

        // View Content based on _analyticsViewIndex (0: Cards, 1: Donut Breakdown, 2: Performance Mastery, 3: LO Heatmap Matrix)
        if (_analyticsViewIndex == 3)
          LoMasteryMatrix(
            teacherId: ref.watch(authProvider)?.id,
            initialSection: effectiveSection == 'All Handled Sections'
                ? null
                : effectiveSection,
            initialStudentId: effectiveStudentId == 'All'
                ? null
                : effectiveStudentId,
          )
        else if (_analyticsViewIndex == 1)
          _buildTeacherDonutView(
            totalSubjects: totalSubjects,
            totalStudents: totalStudents,
            totalAttempts: totalAttempts,
            passedAttempts: passedAttempts,
            passRate: passRate,
            avgScore: avgScore,
          )
        else if (_analyticsViewIndex == 2)
          _buildTeacherGaugeView(
            totalSubjects: totalSubjects,
            totalStudents: totalStudents,
            totalAttempts: totalAttempts,
            passedAttempts: passedAttempts,
            passRate: passRate,
            avgScore: avgScore,
            recentAttempts: recentAttempts,
          )
        else
          _buildTeacherCardsView(
            isDesktop: isDesktop,
            totalSubjects: totalSubjects,
            totalStudents: totalStudents,
            totalAttempts: totalAttempts,
            passedAttempts: passedAttempts,
            passRate: passRate,
            avgScore: avgScore,
            effectiveStudentId: effectiveStudentId,
            selectedStudentName: selectedStudentName,
            effectiveSection: effectiveSection,
          ),

        // Four-Tier Educational Analytics Framework: Descriptive, Diagnostic, Predictive, and Prescriptive
        if (_analyticsViewIndex != 3) ...[
          const SizedBox(height: 22),

          // 1. Descriptive Analytics: Score Distribution & Activity Overview
          _buildScoreDistributionSection(
            context,
            isDesktop: isDesktop,
            totalAttempts: totalAttempts,
            masteryCount: masteryCount,
            proficientCount: proficientCount,
            needsAttentionCount: needsAttentionCount,
            isDark: isDark,
          ),
          const SizedBox(height: 18),

          // 2. Diagnostic Analytics: Psychometric Item Analysis & Competency Gaps
          _buildDiagnosticSection(
            context,
            isDesktop: isDesktop,
            totalAttempts: totalAttempts,
            isDark: isDark,
            isModal: true,
            classAssessmentTrajectory: classAssessmentTrajectory,
            topicMastery: topicMastery,
            turnInRate: turnInRate,
            turnInSubmitted: turnInSubmitted,
            turnInTotal: turnInTotal,
            turnInPending: turnInPending,
            onOpenHeatmap: () {
              setState(() => _analyticsViewIndex = 3);
              onStateChanged?.call();
            },
          ),
          const SizedBox(height: 18),

          // 3. Predictive Analytics: Learning Forecast & Attention Needed
          _buildPredictiveSection(
            context,
            isDesktop: isDesktop,
            forecastPassRate: forecastPassRate,
            atRiskStudents: atRiskStudents,
            totalAttempts: totalAttempts,
            classAssessmentTrajectory: classAssessmentTrajectory,
            isDark: isDark,
            onSelectStudent: (studentId) {
              setState(() => _analyticsStudentFilter = studentId);
              ref
                  .read(teacherDashboardProvider.notifier)
                  .reload(
                    section: _analyticsSectionFilter,
                    studentId: _analyticsStudentFilter,
                  );
              onStateChanged?.call();
            },
          ),
          const SizedBox(height: 18),

          // 4. Prescriptive Analytics: Suggested Next Steps for Today
          _buildPrescriptiveSection(
            context,
            isDesktop: isDesktop,
            recommendedActions: recommendedActions,
            isDark: isDark,
          ),
        ],
      ],
    );
  }

  Widget _buildSectionDropdownWidget({
    required String effectiveSection,
    required List<String> sectionOptions,
    required List<Map<String, dynamic>> allStudents,
    VoidCallback? onStateChanged,
  }) {
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: AppTheme.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          value: effectiveSection,
          borderRadius: BorderRadius.circular(12),
          elevation: 3,
          icon: Icon(
            Icons.keyboard_arrow_down,
            size: 18,
            color: AppTheme.textSecondary,
          ),
          style: TextStyle(
            fontSize: 12,
            color: AppTheme.text,
            fontWeight: FontWeight.w500,
          ),
          dropdownColor: AppTheme.surface,
          items: sectionOptions.map((sec) {
            return DropdownMenuItem(
              value: sec,
              child: Text(
                sec == 'All Handled Sections' ? 'All Sections' : sec,
                overflow: TextOverflow.ellipsis,
              ),
            );
          }).toList(),
          onChanged: (val) {
            if (val != null) {
              setState(() {
                _analyticsSectionFilter = val;
                if (val != 'All Handled Sections' &&
                    _analyticsStudentFilter != 'All') {
                  final inSec = allStudents.any(
                    (s) =>
                        s['id'] == _analyticsStudentFilter &&
                        (s['section'] as String?)?.toLowerCase().trim() ==
                            val.toLowerCase().trim(),
                  );
                  if (!inSec) _analyticsStudentFilter = 'All';
                }
              });
              ref
                  .read(teacherDashboardProvider.notifier)
                  .reload(
                    section: _analyticsSectionFilter,
                    studentId: _analyticsStudentFilter,
                  );
              onStateChanged?.call();
            }
          },
        ),
      ),
    );
  }

  Widget _buildStudentDropdownWidget({
    required String effectiveStudentId,
    required String effectiveSection,
    required List<Map<String, dynamic>> availableStudents,
    VoidCallback? onStateChanged,
  }) {
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: AppTheme.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.border),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          value: effectiveStudentId,
          borderRadius: BorderRadius.circular(12),
          elevation: 3,
          icon: Icon(
            Icons.keyboard_arrow_down,
            size: 18,
            color: AppTheme.textSecondary,
          ),
          style: TextStyle(
            fontSize: 12,
            color: AppTheme.text,
            fontWeight: FontWeight.w500,
          ),
          dropdownColor: AppTheme.surface,
          items: [
            const DropdownMenuItem(
              value: 'All',
              child: Text('All Students', overflow: TextOverflow.ellipsis),
            ),
            ...availableStudents.map((st) {
              final name = st['full_name'] as String? ?? 'Student';
              final sec = st['section'] as String? ?? '';
              final label =
                  effectiveSection == 'All Handled Sections' && sec.isNotEmpty
                  ? '$name ($sec)'
                  : name;
              return DropdownMenuItem(
                value: st['id'] as String,
                child: Text(label, overflow: TextOverflow.ellipsis),
              );
            }),
          ],
          onChanged: (val) {
            if (val != null) {
              setState(() => _analyticsStudentFilter = val);
              ref
                  .read(teacherDashboardProvider.notifier)
                  .reload(
                    section: _analyticsSectionFilter,
                    studentId: _analyticsStudentFilter,
                  );
              onStateChanged?.call();
            }
          },
        ),
      ),
    );
  }

  Widget _buildResetFilterBtnWidget(VoidCallback? onStateChanged) {
    return IconButton(
      icon: const Icon(Icons.close, size: 18),
      tooltip: 'Reset Analytics Filter',
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      style: IconButton.styleFrom(
        backgroundColor: AppTheme.background,
        padding: EdgeInsets.zero,
      ),
      onPressed: () {
        setState(() {
          _analyticsSectionFilter = 'All Handled Sections';
          _analyticsStudentFilter = 'All';
        });
        ref
            .read(teacherDashboardProvider.notifier)
            .reload(section: 'All Handled Sections', studentId: 'All');
        onStateChanged?.call();
      },
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
    String? trendText,
    double? progress,
    String? badgeText,
  }) {
    return KpiSummaryCard(
      title: title,
      value: value,
      subtitle: subtitle,
      icon: icon,
      color: color,
      trendText: trendText,
      progress: progress,
      badgeText: badgeText,
    );
  }

  Widget _buildMobileViewSegment(
    int index,
    IconData icon,
    String label, {
    VoidCallback? onStateChanged,
  }) {
    final isSelected = _analyticsViewIndex == index;
    final primary = Theme.of(context).colorScheme.primary;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () {
          HapticFeedback.lightImpact();
          setState(() => _analyticsViewIndex = index);
          _saveAnalyticsPreferences();
          onStateChanged?.call();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected ? primary : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: primary.withValues(alpha: 0.25),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: isSelected ? Colors.white : AppTheme.textSecondary,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    color: isSelected ? Colors.white : AppTheme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTeacherCardsView({
    required bool isDesktop,
    required int totalSubjects,
    required int totalStudents,
    required int totalAttempts,
    required int passedAttempts,
    required int passRate,
    required int avgScore,
    required String effectiveStudentId,
    required String selectedStudentName,
    required String effectiveSection,
  }) {
    if (isDesktop) {
      return Row(
        children: [
          Expanded(
            child: _buildMetricCard(
              title: 'Assigned Subjects',
              value: '$totalSubjects',
              subtitle: effectiveStudentId != 'All'
                  ? 'Enrolled subjects'
                  : (totalSubjects == 0
                        ? 'No active subjects'
                        : 'Active courses'),
              icon: Icons.menu_book_outlined,
              color: AppTheme.primary,
              trendText: null,
              progress: null,
              badgeText: 'Active Curriculum',
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _buildMetricCard(
              title: effectiveStudentId != 'All'
                  ? 'Target Student'
                  : 'Enrolled Students',
              value: '$totalStudents',
              subtitle: effectiveStudentId != 'All'
                  ? selectedStudentName
                  : effectiveSection != 'All Handled Sections'
                  ? 'In $effectiveSection'
                  : (totalStudents == 0
                        ? 'No students enrolled'
                        : 'Across your classes'),
              icon: Icons.people_alt_outlined,
              color: AppTheme.info,
              trendText: null,
              progress: null,
              badgeText: effectiveSection != 'All Handled Sections'
                  ? effectiveSection
                  : 'All Sections',
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _buildMetricCard(
              title: effectiveStudentId != 'All'
                  ? 'Student Pass Rate'
                  : 'Class Pass Rate',
              value: '$passRate%',
              subtitle: totalAttempts == 0
                  ? 'No attempts yet'
                  : '$passedAttempts passed ($totalAttempts attempts)',
              icon: Icons.verified_outlined,
              color: totalAttempts == 0
                  ? AppTheme.textSecondary
                  : (passRate >= 75 ? AppTheme.success : AppTheme.warning),
              trendText: totalAttempts > 0
                  ? (passRate >= 75 ? 'Target Met' : 'Below 75%')
                  : null,
              progress: totalAttempts > 0 ? (passRate / 100.0) : 0.0,
              badgeText: 'Standard ≥75%',
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _buildMetricCard(
              title: effectiveStudentId != 'All'
                  ? 'Student Avg Score'
                  : 'Average Score',
              value: '$avgScore%',
              subtitle: totalAttempts == 0
                  ? 'No attempts yet'
                  : 'Overall assessments',
              icon: Icons.trending_up,
              color: totalAttempts == 0
                  ? AppTheme.textSecondary
                  : AppTheme.accent,
              trendText: totalAttempts > 0
                  ? (avgScore >= 85 ? 'Mastery' : (avgScore >= 75 ? 'Proficient' : 'Needs Review'))
                  : null,
              progress: totalAttempts > 0 ? (avgScore / 100.0) : 0.0,
              badgeText: 'LO Mastery',
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                title: 'Assigned Subjects',
                value: '$totalSubjects',
                subtitle: effectiveStudentId != 'All'
                    ? 'Enrolled subjects'
                    : (totalSubjects == 0
                          ? 'No active subjects'
                          : 'Active courses'),
                icon: Icons.menu_book_outlined,
                color: AppTheme.primary,
                trendText: null,
                progress: null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMetricCard(
                title: effectiveStudentId != 'All'
                    ? 'Target Student'
                    : 'Enrolled Students',
                value: '$totalStudents',
                subtitle: effectiveStudentId != 'All'
                    ? selectedStudentName
                    : effectiveSection != 'All Handled Sections'
                    ? 'In $effectiveSection'
                    : (totalStudents == 0
                          ? 'No students enrolled'
                          : 'Across your classes'),
                icon: Icons.people_alt_outlined,
                color: AppTheme.info,
                trendText: null,
                progress: null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                title: effectiveStudentId != 'All'
                    ? 'Student Pass Rate'
                    : 'Class Pass Rate',
                value: '$passRate%',
                subtitle: totalAttempts == 0
                    ? 'No attempts yet'
                    : '$passedAttempts passed ($totalAttempts attempts)',
                icon: Icons.verified_outlined,
                color: totalAttempts == 0
                    ? AppTheme.textSecondary
                    : (passRate >= 75 ? AppTheme.success : AppTheme.warning),
                trendText: totalAttempts > 0
                    ? (passRate >= 75 ? 'Target Met' : 'Below 75%')
                    : null,
                progress: totalAttempts > 0 ? (passRate / 100.0) : 0.0,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMetricCard(
                title: effectiveStudentId != 'All'
                    ? 'Student Avg Score'
                    : 'Average Score',
                value: '$avgScore%',
                subtitle: totalAttempts == 0
                    ? 'No attempts yet'
                    : 'Overall assessments',
                icon: Icons.trending_up,
                color: totalAttempts == 0
                    ? AppTheme.textSecondary
                    : AppTheme.accent,
                trendText: totalAttempts > 0
                    ? (avgScore >= 85 ? 'Mastery' : (avgScore >= 75 ? 'Proficient' : 'Needs Review'))
                    : null,
                progress: totalAttempts > 0 ? (avgScore / 100.0) : 0.0,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTeacherDonutView({
    required int totalSubjects,
    required int totalStudents,
    required int totalAttempts,
    required int passedAttempts,
    required int passRate,
    required int avgScore,
  }) {
    final needsReview = (totalAttempts - passedAttempts).clamp(
      0,
      totalAttempts,
    );
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Row(
      children: [
        // Donut Chart Graphic (Enlarged to 155x155 with stroke 18)
        SizedBox(
          width: 155,
          height: 155,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: const Size(155, 155),
                painter: AnalyticsDonutPainter(
                  valueA: passedAttempts.toDouble(),
                  valueB: needsReview.toDouble(),
                  colorA: AppTheme.success,
                  colorB: AppTheme.warning,
                  trackColor: isDark
                      ? AppTheme.darkBorder
                      : AppTheme.lightBorder,
                  strokeWidth: 18.0,
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$passRate%',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.text,
                      letterSpacing: -0.5,
                    ),
                  ),
                  Text(
                    totalAttempts > 0 ? 'PASS RATE' : 'NO DATA',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: AppTheme.textMuted,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),

        // Legend Breakdown List
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildTeacherChartLegendItem(
                label: 'Passed Assessments',
                value: '$passedAttempts',
                color: AppTheme.success,
                subtext: totalAttempts > 0
                    ? '$passRate% passing rate'
                    : 'No attempts',
              ),
              const SizedBox(height: 8),
              _buildTeacherChartLegendItem(
                label: 'Needs Review',
                value: '$needsReview',
                color: AppTheme.warning,
                subtext: totalAttempts > 0
                    ? '${100 - passRate}% attention required'
                    : 'Clear',
              ),
              const SizedBox(height: 8),
              _buildTeacherChartLegendItem(
                label: 'Enrolled Students',
                value: '$totalStudents',
                color: AppTheme.primary,
                subtext: 'Active in class scope',
              ),
              const SizedBox(height: 8),
              _buildTeacherChartLegendItem(
                label: 'Class Avg Score',
                value: '$avgScore%',
                color: AppTheme.accent,
                subtext: 'Overall assessment mastery',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTeacherChartLegendItem({
    required String label,
    required String value,
    required Color color,
    required String subtext,
  }) {
    return Row(
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.35),
                blurRadius: 3,
                offset: const Offset(0, 1),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.text,
                    ),
                  ),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ],
              ),
              Text(
                subtext,
                style: TextStyle(fontSize: 10, color: AppTheme.textMuted),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTeacherGaugeView({
    required int totalSubjects,
    required int totalStudents,
    required int totalAttempts,
    required int passedAttempts,
    required int passRate,
    required int avgScore,
    List<Map<String, dynamic>> recentAttempts = const [],
  }) {
    final double passRatio = (passRate / 100.0).clamp(0.0, 1.0);
    final double avgRatio = (avgScore / 100.0).clamp(0.0, 1.0);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final String statusText;
    final IconData statusIcon;

    if (totalAttempts == 0) {
      statusText = 'No assessments completed yet for this selection.';
      statusIcon = Icons.info_outline;
    } else if (passRate >= 85) {
      statusText = 'DepEd Mastery Standard achieved (≥85%).';
      statusIcon = Icons.verified_outlined;
    } else if (passRate >= 75) {
      statusText = 'Class meets standard 75% passing benchmark.';
      statusIcon = Icons.check_circle_outline;
    } else {
      statusText = 'Class pass rate is below target (75%). Review suggested.';
      statusIcon = Icons.help_outline;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Pass Rate Bar
        Row(
          children: [
            Expanded(
              child: Text(
                'Class Pass Rate Benchmark',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.text,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: isDark
                    ? AppTheme.darkSurfaceLight
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isDark ? AppTheme.darkBorder : const Color(0xFFE2E8F0),
                  width: 0.8,
                ),
              ),
              child: Text(
                '$passRate%',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: isDark ? AppTheme.darkText : const Color(0xFF1E293B),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Stack(
            children: [
              Container(
                height: 7,
                width: double.infinity,
                color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
              ),
              FractionallySizedBox(
                widthFactor: passRatio > 0 ? passRatio : 0.001,
                child: Container(
                  height: 7,
                  decoration: BoxDecoration(
                    color: AppTheme.primary,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2. Average Score Bar
        Row(
          children: [
            Expanded(
              child: Text(
                'Average Score Mastery',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.text,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: isDark
                    ? AppTheme.darkSurfaceLight
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isDark ? AppTheme.darkBorder : const Color(0xFFE2E8F0),
                  width: 0.8,
                ),
              ),
              child: Text(
                '$avgScore%',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: isDark ? AppTheme.darkText : const Color(0xFF1E293B),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Stack(
            children: [
              Container(
                height: 7,
                width: double.infinity,
                color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
              ),
              FractionallySizedBox(
                widthFactor: avgRatio > 0 ? avgRatio : 0.001,
                child: Container(
                  height: 7,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF64748B)
                        : const Color(0xFF334155),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 3. Status Banner & Quick Chips
        Row(
          children: [
            Icon(statusIcon, size: 14, color: AppTheme.textSecondary),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                statusText,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.textSecondary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            _buildTeacherMiniChip('Attempts: $totalAttempts'),
            const SizedBox(width: 4),
            _buildTeacherMiniChip('Students: $totalStudents'),
          ],
        ),

        const SizedBox(height: 16),

        // 4. Score Mastery & Growth Trajectory Visualization (Up and down growth curve)
        _buildMasteryGrowthTrajectoryCard(
          context: context,
          totalAttempts: totalAttempts,
          avgScore: avgScore,
          passRate: passRate,
          recentAttempts: recentAttempts,
          isDark: isDark,
        ),
      ],
    );
  }

  Widget _buildMasteryGrowthTrajectoryCard({
    required BuildContext context,
    required int totalAttempts,
    required int avgScore,
    required int passRate,
    required List<Map<String, dynamic>> recentAttempts,
    required bool isDark,
  }) {
    final milestones = _buildGrowthMilestones(recentAttempts, avgScore);

    if (milestones.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDark ? AppTheme.darkBorder : const Color(0xFFE2E8F0),
            width: 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.show_chart_rounded,
                color: AppTheme.primary,
                size: 22,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Score Mastery & Assessment Timeline',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'No completed student quiz attempts recorded yet. As students take quizzes, their actual score progression will be charted here.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppTheme.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final scores = milestones.map((m) => m.score).toList();
    final firstScore = scores.first;
    final lastScore = scores.last;
    final maxScore = scores.reduce((a, b) => a > b ? a : b);
    final netGrowth = milestones.length > 1 ? (lastScore - firstScore) : 0.0;

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : const Color(0xFFE2E8F0),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with Title & Net Velocity Badge
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: isDark
                      ? AppTheme.darkSurfaceLight
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isDark
                        ? AppTheme.darkBorder
                        : const Color(0xFFE2E8F0),
                    width: 0.8,
                  ),
                ),
                child: Center(
                  child: Icon(
                    Icons.show_chart_rounded,
                    color: AppTheme.primary,
                    size: 19,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Score Mastery & Assessment Timeline',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.text,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Actual assessment progression across ${milestones.length} recorded attempt(s)',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 3.5,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppTheme.darkSurfaceLight
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: isDark
                        ? AppTheme.darkBorder
                        : const Color(0xFFE2E8F0),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (milestones.length > 1) ...[
                      Icon(
                        netGrowth >= 0
                            ? Icons.trending_up_rounded
                            : Icons.trending_down_rounded,
                        size: 13,
                        color: isDark
                            ? AppTheme.darkTextSecondary
                            : const Color(0xFF475569),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${netGrowth >= 0 ? '+' : ''}${netGrowth.toStringAsFixed(1)}%',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: isDark
                              ? AppTheme.darkText
                              : const Color(0xFF1E293B),
                        ),
                      ),
                    ] else ...[
                      Text(
                        '${lastScore.toStringAsFixed(0)}% Score',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // KPI Trio (Baseline, Peak, Latest)
          Row(
            children: [
              Expanded(
                child: _buildGrowthKpiCard(
                  label: 'Initial Score',
                  value: '${firstScore.toStringAsFixed(0)}%',
                  subtitle: milestones.length > 1
                      ? 'First attempt'
                      : 'Single assessment',
                  isDark: isDark,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildGrowthKpiCard(
                  label: 'Peak Score',
                  value: '${maxScore.toStringAsFixed(0)}%',
                  subtitle: 'Highest score',
                  isDark: isDark,
                  badge: 'Peak',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildGrowthKpiCard(
                  label: 'Latest Score',
                  value: '${lastScore.toStringAsFixed(0)}%',
                  subtitle:
                      '${milestones.length} attempt${milestones.length == 1 ? '' : 's'}',
                  isDark: isDark,
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // Interactive Growth Graph
          _MasteryGrowthGraphWidget(milestones: milestones, isDark: isDark),

          const SizedBox(height: 12),

          // Growth Insight Strip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              color: isDark
                  ? AppTheme.darkSurfaceLight
                  : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isDark ? AppTheme.darkBorder : const Color(0xFFE2E8F0),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 14,
                  color: isDark
                      ? AppTheme.darkTextSecondary
                      : const Color(0xFF64748B),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    milestones.length == 1
                        ? 'Single assessment recorded: ${lastScore.toStringAsFixed(0)}% (${lastScore >= 75 ? 'DepEd standard met' : 'Remediation suggested'}).'
                        : (netGrowth >= 0
                              ? 'Positive progression: Score mastery has improved by +${netGrowth.toStringAsFixed(1)}% across recent assessments.'
                              : 'Score variance detected across assessments (-${netGrowth.abs().toStringAsFixed(1)}%); review recommended on foundational modules.'),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGrowthKpiCard({
    required String label,
    required String value,
    required String subtitle,
    required bool isDark,
    String? badge,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurfaceLight : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : const Color(0xFFE2E8F0),
          width: 0.8,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppTheme.darkBorder
                        : const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? AppTheme.darkTextSecondary
                          : const Color(0xFF475569),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppTheme.text,
            ),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 9.5, color: AppTheme.textMuted),
          ),
        ],
      ),
    );
  }

  List<_GrowthMilestone> _buildGrowthMilestones(
    List<Map<String, dynamic>> recentAttempts,
    int avgScore,
  ) {
    if (recentAttempts.isEmpty) {
      return [];
    }

    // Sort chronologically ascending (oldest first to newest last)
    final chronological = List<Map<String, dynamic>>.from(recentAttempts);
    try {
      chronological.sort((a, b) {
        final dateA = a['attempted_at']?.toString() ?? '';
        final dateB = b['attempted_at']?.toString() ?? '';
        return dateA.compareTo(dateB);
      });
    } catch (_) {}

    // Take up to the last 8 recent attempts for a clean timeline
    final window = chronological.length > 8
        ? chronological.sublist(chronological.length - 8)
        : chronological;

    return List.generate(window.length, (index) {
      final item = window[index];
      final pct = (item['percentage'] as num?)?.toDouble() ?? 0.0;
      final rawTitle =
          (item['quiz_title'] as String?) ??
          (item['lo_title'] as String?) ??
          (item['subject_name'] as String?) ??
          'Assessment ${index + 1}';

      String dateStr = 'Attempt ${index + 1}';
      final iso = item['attempted_at']?.toString();
      if (iso != null && iso.isNotEmpty) {
        try {
          final dt = DateTime.parse(iso).toLocal();
          const months = [
            'Jan',
            'Feb',
            'Mar',
            'Apr',
            'May',
            'Jun',
            'Jul',
            'Aug',
            'Sep',
            'Oct',
            'Nov',
            'Dec',
          ];
          dateStr = '${months[dt.month - 1]} ${dt.day}';
        } catch (_) {}
      }

      final short = 'A${index + 1}';
      return _GrowthMilestone(
        label: rawTitle,
        shortCode: short,
        score: pct.clamp(0.0, 100.0),
        date: dateStr,
      );
    });
  }

  Widget _buildTeacherMiniChip(String text, [Color? color]) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurfaceLight : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : const Color(0xFFE2E8F0),
          width: 0.8,
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color:
              color ??
              (isDark ? AppTheme.darkTextSecondary : const Color(0xFF475569)),
        ),
      ),
    );
  }

  // ── DESCRIPTIVE ANALYTICS: SCORE DISTRIBUTION BREAKDOWN ──────────────────────
  Widget _buildScoreDistributionSection(
    BuildContext context, {
    required bool isDesktop,
    required int totalAttempts,
    required int masteryCount,
    required int proficientCount,
    required int needsAttentionCount,
    required bool isDark,
  }) {
    final effMastery = masteryCount;
    final effProficient = proficientCount;
    final effNeedsAttention = needsAttentionCount;
    final effTotal = effMastery + effProficient + effNeedsAttention;
    final effMasteryPct = effTotal > 0
        ? ((effMastery / effTotal) * 100).round()
        : 0;
    final effProficientPct = effTotal > 0
        ? ((effProficient / effTotal) * 100).round()
        : 0;
    final effNeedsAttentionPct = effTotal > 0
        ? ((effNeedsAttention / effTotal) * 100).round()
        : 0;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurfaceLight : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        Icons.bar_chart_rounded,
                        size: 16,
                        color: AppTheme.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Score Distribution (Historical)',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.text,
                        ),
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Gradebook Distribution',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Distribution Legend Cards (Row on desktop, Column on mobile)
          if (isDesktop)
            Row(
              children: [
                Expanded(
                  child: _buildScoreDistributionPill(
                    label: 'High Mastery (≥90%)',
                    count: effMastery,
                    percentage: effMasteryPct,
                    color: AppTheme.success,
                    subtitle: 'Exceeding targets',
                    isDark: isDark,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildScoreDistributionPill(
                    label: 'Proficient (75–89%)',
                    count: effProficient,
                    percentage: effProficientPct,
                    color: AppTheme.primary,
                    subtitle: 'Meeting standard',
                    isDark: isDark,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildScoreDistributionPill(
                    label: 'Needs Review (<75%)',
                    count: effNeedsAttention,
                    percentage: effNeedsAttentionPct,
                    color: AppTheme.warning,
                    subtitle: 'Intervention suggested',
                    isDark: isDark,
                  ),
                ),
              ],
            )
          else
            Column(
              children: [
                _buildScoreDistributionPill(
                  label: 'High Mastery (≥90%)',
                  count: effMastery,
                  percentage: effMasteryPct,
                  color: AppTheme.success,
                  subtitle: 'Exceeding targets',
                  isDark: isDark,
                ),
                const SizedBox(height: 6),
                _buildScoreDistributionPill(
                  label: 'Proficient (75–89%)',
                  count: effProficient,
                  percentage: effProficientPct,
                  color: AppTheme.primary,
                  subtitle: 'Meeting standard',
                  isDark: isDark,
                ),
                const SizedBox(height: 6),
                _buildScoreDistributionPill(
                  label: 'Needs Review (<75%)',
                  count: effNeedsAttention,
                  percentage: effNeedsAttentionPct,
                  color: AppTheme.warning,
                  subtitle: 'Intervention suggested',
                  isDark: isDark,
                ),
              ],
            ),
          const SizedBox(height: 14),

          // Institutional DepEd K-12 Achievement Standards Breakdown Table
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? AppTheme.darkBackground : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isDark ? AppTheme.darkBorder : const Color(0xFFE2E8F0),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Text(
                        'DepEd K-12 Achievement Standards',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: isDark ? AppTheme.darkText : AppTheme.lightText,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.primary.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'DepEd Order No. 8, s. 2015',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _buildInstitutionalTierRow(
                  tier: 'Outstanding (Honors)',
                  range: '90–100%',
                  count: effMastery,
                  pct: effMasteryPct,
                  color: AppChartPalette.mastery(isDark),
                  status: 'Eligible for Academic Honors',
                  action: 'Provide extension challenge modules and peer-mentoring leadership',
                  isDark: isDark,
                ),
                const SizedBox(height: 8),
                _buildInstitutionalTierRow(
                  tier: 'Very Satisfactory & Satisfactory',
                  range: '75–89%',
                  count: effProficient,
                  pct: effProficientPct,
                  color: AppChartPalette.passing(isDark),
                  status: 'Meets Grade-Level Standards',
                  action: 'Maintain core curriculum pacing and scheduled formative assessments',
                  isDark: isDark,
                ),
                const SizedBox(height: 8),
                _buildInstitutionalTierRow(
                  tier: 'Did Not Meet Expectations',
                  range: 'Below 75%',
                  count: effNeedsAttention,
                  pct: effNeedsAttentionPct,
                  color: AppChartPalette.atRisk(isDark),
                  status: 'Requires Targeted Remediation',
                  action: 'Schedule targeted remediation and open retake window',
                  isDark: isDark,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInstitutionalTierRow({
    required String tier,
    required String range,
    required int count,
    required int pct,
    required Color color,
    required String status,
    required String action,
    required bool isDark,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      '$tier ($range)',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: isDark ? AppTheme.darkText : AppTheme.lightText,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                '$count Students • $pct%',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (pct / 100.0).clamp(0.0, 1.0),
            minHeight: 6,
            backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
        const SizedBox(height: 3),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          runSpacing: 4,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(3),
              ),
              child: Text(
                status,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: color),
              ),
            ),
            Text(
              '→ $action',
              style: TextStyle(
                fontSize: 10,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildScoreDistributionPill({
    required String label,
    required int count,
    required int percentage,
    required Color color,
    required String subtitle,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkBackground : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.text,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text(
                '$count',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: color,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '($percentage%)',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 9.5, color: AppTheme.textMuted),
          ),
        ],
      ),
    );
  }

  // ── DIAGNOSTIC ANALYTICS: ITEM & COMPETENCY DIAGNOSIS ──────────────────────
  Widget _buildDiagnosticSection(
    BuildContext context, {
    required bool isDesktop,
    required int totalAttempts,
    required bool isDark,
    bool isModal = false,
    List<Map<String, dynamic>> classAssessmentTrajectory = const [],
    List<Map<String, dynamic>> topicMastery = const [],
    int turnInRate = 0,
    int turnInSubmitted = 0,
    int turnInTotal = 0,
    int turnInPending = 0,
    VoidCallback? onOpenHeatmap,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurfaceLight : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppTheme.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.troubleshoot_rounded,
                  size: 16,
                  color: AppTheme.accent,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Class Quiz Scores & Topic Review',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.text,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Quiz & Topic Mastery',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Class Quiz Turn-In Rate & Missing Work Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.accent.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.accent.withValues(alpha: 0.2)),
            ),
            child: Row(
              children: [
                Icon(Icons.assignment_turned_in_rounded, size: 18, color: AppTheme.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        turnInTotal > 0
                            ? 'Quiz Turn-In Rate: $turnInRate% on Time ($turnInSubmitted of $turnInTotal submitted)'
                            : 'Quiz Turn-In Rate: No assigned quizzes recorded yet',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.text),
                      ),
                      Text(
                        turnInTotal > 0
                            ? '$turnInPending student(s) have pending assignments or missed deadlines.'
                            : 'Create and assign a quiz to track student turn-in pacing.',
                        style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Assessment Trajectory Line Chart over Quizzes
          Text(
            'Class Average Trend (Across Quizzes & Exams)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: AppTheme.text,
            ),
          ),
          const SizedBox(height: 6),
          AnalyticsMultiLineChart(
            series: [
              LineSeries(
                name: 'Class Average',
                color: AppTheme.accent,
                points: classAssessmentTrajectory.isNotEmpty
                    ? classAssessmentTrajectory.map((t) => TrendPoint(
                        label: (t['label'] as String? ?? 'Quiz').length > 10
                            ? (t['label'] as String).substring(0, 10)
                            : (t['label'] as String? ?? 'Quiz'),
                        value: (t['value'] as num?)?.toDouble() ?? 0.0,
                      )).toList()
                    : [const TrendPoint(label: 'Baseline', value: 0)],
              ),
            ],
            baselineY: 75.0,
            baselineLabel: 'DepEd 75% Benchmark',
            height: 165,
            isDark: isDark,
          ),
          const SizedBox(height: 16),

          // Curriculum Topic Mastery Diagnosis Bar Chart
          Text(
            'Student Topic Mastery Breakdown',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: AppTheme.text,
            ),
          ),
          const SizedBox(height: 6),
          AnalyticsBarChart(
            items: topicMastery.isNotEmpty
                ? topicMastery.map((t) {
                    final label = (t['label'] as String? ?? 'Topic').trim();
                    final val = (t['value'] as num?)?.toDouble() ?? 0.0;
                    return BarChartItem(
                      label: label.length > 8 ? label.substring(0, 8) : label,
                      value: val,
                      color: val >= 85
                          ? AppChartPalette.mastery(isDark)
                          : (val >= 75
                              ? AppChartPalette.passing(isDark)
                              : (val >= 60
                                  ? AppChartPalette.needsReview(isDark)
                                  : AppChartPalette.atRisk(isDark))),
                      tooltip: '$label: ${val.round()}% mastery',
                    );
                  }).toList()
                : <BarChartItem>[],
            baselineValue: 75.0,
            baselineLabel: 'DepEd 75%',
            valueSuffix: '%',
            height: 175,
            isDark: isDark,
          ),
          const SizedBox(height: 12),

          // Diagnostic Actions Row
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 6,
            children: [
              if (onOpenHeatmap != null)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    side: BorderSide(
                      color: AppTheme.accent.withValues(alpha: 0.5),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: onOpenHeatmap,
                  icon: Icon(
                    Icons.grid_on_rounded,
                    size: 14,
                    color: AppTheme.accent,
                  ),
                  label: Text(
                    'Topic Progress Grid',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.accent,
                    ),
                  ),
                ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: AppTheme.accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: () {
                  if (isModal && Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  }
                  Future.microtask(() {
                    if (context.mounted) {
                      QuizItemAnalysisDialog.show(context);
                    }
                  });
                },
                icon: const Icon(Icons.analytics_outlined, size: 14),
                label: const Text(
                  'Item Analysis',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── PREDICTIVE ANALYTICS: FORECAST & STUDENTS NEEDING ATTENTION ──────────────
  Widget _buildPredictiveSection(
    BuildContext context, {
    required bool isDesktop,
    required int? forecastPassRate,
    required List<Map<String, dynamic>> atRiskStudents,
    required int totalAttempts,
    List<Map<String, dynamic>> classAssessmentTrajectory = const [],
    required bool isDark,
    required Function(String studentId) onSelectStudent,
  }) {
    final effPassRate = forecastPassRate ?? 0;
    final effectiveAtRisk = atRiskStudents;
    final atRiskColor = AppChartPalette.atRisk(isDark);
    final List<TrendPoint> predictivePoints = totalAttempts == 0
        ? const []
        : [
            if (classAssessmentTrajectory.isNotEmpty)
              ...classAssessmentTrajectory.map(
                (item) => TrendPoint(
                  label: (item['label'] as String? ?? 'Quiz').trim(),
                  value: ((item['value'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 100.0),
                ),
              )
            else
              TrendPoint(
                label: 'Current',
                value: effPassRate.toDouble().clamp(0.0, 100.0),
              ),
            TrendPoint(
              label: 'Projected',
              value: effPassRate.toDouble().clamp(0.0, 100.0),
            ),
          ];

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurfaceLight : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border.withValues(alpha: 0.6)),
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
                child: Icon(
                  Icons.health_and_safety_outlined,
                  size: 16,
                  color: AppTheme.primary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Class Passing Estimate & Students Needing Help',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.text,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Support Needed',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Bold Full-Sized Gauge Meter + Trajectory Trend Chart (Responsive for Mobile & Desktop)
          LayoutBuilder(
            builder: (context, constraints) {
              final isNarrow = constraints.maxWidth < 420;
              final gauge = AnalyticsGaugeMeter(
                value: totalAttempts > 0 ? effPassRate.toDouble() : 0.0,
                label: 'Predicted Pass',
                statusText: totalAttempts == 0 ? 'No Data' : (effPassRate >= 75 ? 'Optimal' : 'Needs Support'),
                size: isNarrow ? 135 : 155,
                isDark: isDark,
              );
              final trend = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Class Score History & Passing Estimate',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  AnalyticsTrendChart(
                    points: predictivePoints,
                    height: isNarrow ? 165 : 190,
                    baselineY: 75.0,
                    baselineLabel: 'Target 75%',
                    isDark: isDark,
                    lineColor: totalAttempts == 0
                        ? AppTheme.textMuted
                        : (effPassRate >= 75
                            ? AppTheme.success
                            : AppTheme.warning),
                  ),
                ],
              );

              if (isNarrow) {
                return Column(
                  children: [
                    Center(child: gauge),
                    const SizedBox(height: 12),
                    trend,
                  ],
                );
              }

              return Row(
                children: [
                  gauge,
                  const SizedBox(width: 14),
                  Expanded(child: trend),
                ],
              );
            },
          ),
          const SizedBox(height: 12),

          // Health Status Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: isDark ? AppTheme.darkBackground : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.border.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                Icon(
                  effPassRate >= 75
                      ? Icons.check_circle_outline_rounded
                      : Icons.error_outline_rounded,
                  size: 16,
                  color: effPassRate >= 75
                      ? AppTheme.success
                      : AppTheme.warning,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    totalAttempts > 0
                        ? (effPassRate >= 75
                            ? 'Class Standard: $effPassRate% Projected Pass Rate • Meeting 75% DepEd Standard'
                            : 'Class Standard: $effPassRate% Projected Pass Rate • Below 75% DepEd Standard')
                        : 'Class Standard: No assessment attempts recorded yet for class passing forecast.',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Students Needing Support Subheading
          Text(
            'Students Flagged for Early Review',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: AppTheme.text,
            ),
          ),
          const SizedBox(height: 8),

          if (effectiveAtRisk.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(
                    totalAttempts > 0
                        ? Icons.check_circle_outline_rounded
                        : Icons.person_search_outlined,
                    size: 16,
                    color: totalAttempts > 0
                        ? AppTheme.success
                        : AppTheme.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      totalAttempts > 0
                          ? 'Great news! All active students are currently meeting the 75% passing benchmark.'
                          : 'No students currently flagged. Risk detection activates as quiz attempts are completed.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: totalAttempts > 0
                            ? AppTheme.success
                            : AppTheme.textSecondary,
                        fontWeight: totalAttempts > 0
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: effectiveAtRisk.map((st) {
                final name = st['name'] as String? ?? 'Student';
                final rawSec = st['section'] as String?;
                final sec = (rawSec != null && rawSec.trim().isNotEmpty)
                    ? rawSec.trim()
                    : 'Unassigned';
                final rawAvg = (st['avgScore'] as num?)?.round();
                final scoreStr = st['grade']?.toString() ??
                    (rawAvg != null ? '$rawAvg%' : 'N/A');
                final reason = (st['gap'] ?? st['riskReason'] ?? 'Needs review')
                    .toString();
                final studentId = (st['id'] ?? '').toString();

                return InkWell(
                  onTap: studentId.isNotEmpty
                      ? () => onSelectStudent(studentId)
                      : null,
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.warning.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppTheme.warning.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: atRiskColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            scoreStr,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: atRiskColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.text,
                                ),
                              ),
                              Text(
                                '$sec • Gap: $reason',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  // ── PRESCRIPTIVE ANALYTICS: ACTION RECOMMENDATIONS ──────────────────────────
  Widget _buildPrescriptiveSection(
    BuildContext context, {
    required bool isDesktop,
    required List<Map<String, dynamic>> recommendedActions,
    required bool isDark,
  }) {
    final effectiveActions = recommendedActions;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurfaceLight : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppTheme.info.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.lightbulb_outline_rounded,
                  size: 16,
                  color: AppTheme.info,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Practical Classroom Next Steps',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.text,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.info.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Action Steps',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.info,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Action cards grid/column or clean empty state
          if (effectiveActions.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark ? AppTheme.darkBackground : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isDark ? AppTheme.darkBorder : const Color(0xFFE2E8F0),
                ),
              ),
              child: Text(
                'No immediate intervention recommendations yet. Recommendations will appear once class enrollments and assessments are active.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondary,
                ),
              ),
            )
          else if (isDesktop && effectiveActions.length > 1)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: effectiveActions.map((action) {
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: _buildActionItemCard(context, action, isDark),
                  ),
                );
              }).toList(),
            )
          else
            Column(
              children: effectiveActions.map((action) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _buildActionItemCard(context, action, isDark),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildActionItemCard(
    BuildContext context,
    Map<String, dynamic> action,
    bool isDark,
  ) {
    final title = action['title'] as String? ?? 'Action';
    final description = action['description'] as String? ?? '';
    final badge = action['badge'] as String? ?? 'Recommendation';
    final actionType = action['actionType'] as String? ?? '';

    PrescriptionPriority priority = PrescriptionPriority.recommended;
    final bLower = badge.toLowerCase();
    if (bLower.contains('intervention') ||
        bLower.contains('critical') ||
        action['priority'] == 'high') {
      priority = PrescriptionPriority.warning;
    } else if (bLower.contains('make-up') ||
        bLower.contains('window') ||
        action['priority'] == 'medium') {
      priority = PrescriptionPriority.routine;
    }

    IconData icon = Icons.lightbulb_outline_rounded;
    final iconStr = action['icon']?.toString() ?? '';
    if (iconStr == 'support_agent_outlined') {
      icon = Icons.support_agent_outlined;
    } else if (iconStr == 'quiz_outlined') {
      icon = Icons.quiz_outlined;
    } else if (iconStr == 'menu_book_outlined') {
      icon = Icons.menu_book_outlined;
    } else if (iconStr == 'check_circle_outline_rounded') {
      icon = Icons.check_circle_outline_rounded;
    }

    return PrescriptiveActionCard(
      title: title,
      description: description,
      badgeText: badge,
      icon: icon,
      priority: priority,
      actionLabel: _getActionBtnLabel(actionType),
      isDark: isDark,
      onAction: () {
        Navigator.of(context).pop(); // dismiss modal
        if (actionType == 'create_quiz') {
          context.go('/teacher/subjects');
        } else if (actionType == 'post_announcement') {
          Future.microtask(() {
            if (context.mounted) {
              PostAnnouncementDialog.show(context);
            }
          });
        } else if (actionType == 'view_roster' ||
            actionType == 'view_students') {
          context.go('/teacher/students');
        } else if (actionType == 'create_subject') {
          context.go('/teacher/subjects');
        } else if (actionType == 'item_analysis') {
          Future.microtask(() {
            if (context.mounted) {
              QuizItemAnalysisDialog.show(context);
            }
          });
        }
      },
    );
  }

  String _getActionBtnLabel(String actionType) {
    switch (actionType) {
      case 'create_quiz':
        return 'Create Quiz';
      case 'post_announcement':
        return 'Post Announcement';
      case 'view_roster':
      case 'view_students':
        return 'Open Roster';
      case 'create_subject':
        return 'View Subjects';
      case 'item_analysis':
        return 'Item Analysis';
      default:
        return 'Take Action';
    }
  }

  Widget _buildAnnouncementsSection(
    User? currentUser,
    List<Map<String, dynamic>> announcements,
    List<String> handledSections,
  ) {
    final detailNames =
        (ref.watch(teacherHandledSectionsDetailsProvider).value ?? [])
            .map((d) => d['name']?.toString().trim() ?? '')
            .where((n) => n.isNotEmpty)
            .toList();

    final sectionOptions = <String>{
      'All Handled Sections',
      ...handledSections.where(
        (s) => s.isNotEmpty && s != 'All Handled Sections',
      ),
      ...detailNames.where((s) => s.isNotEmpty && s != 'All Handled Sections'),
    }.toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section Header
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                children: [
                  Icon(
                    Icons.campaign_outlined,
                    color: AppTheme.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Announcements',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ElevatedButton.icon(
              onPressed: () => PostAnnouncementDialog.show(
                context,
                defaultSection: _activeSectionFilter,
              ),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Post Announcement'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
                minimumSize: const Size(0, 34),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Section Filter Chips Bar
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: sectionOptions.map((sec) {
              final isSelected = _activeSectionFilter == sec;
              final isAll = sec == 'All Handled Sections';
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isAll ? Icons.domain : Icons.class_outlined,
                        size: 13,
                        color: isSelected
                            ? Colors.white
                            : AppTheme.textSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        sec,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: isSelected ? Colors.white : AppTheme.text,
                        ),
                      ),
                    ],
                  ),
                  selected: isSelected,
                  selectedColor: AppTheme.primary,
                  backgroundColor: AppTheme.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: BorderSide(
                      color: isSelected ? AppTheme.primary : AppTheme.border,
                    ),
                  ),
                  onSelected: (selected) {
                    if (selected) {
                      setState(() => _activeSectionFilter = sec);
                      ref
                          .read(teacherAnnouncementsProvider.notifier)
                          .reload(sectionFilter: sec);
                    }
                  },
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 12),

        // Announcements Cards or Empty State
        if (announcements.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.campaign_outlined,
                  size: 36,
                  color: AppTheme.textMuted,
                ),
                const SizedBox(height: 8),
                Text(
                  'No announcements for $_activeSectionFilter',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppTheme.text,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Broadcast class updates, assignments, or reminders to students.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => PostAnnouncementDialog.show(
                    context,
                    defaultSection: _activeSectionFilter,
                  ),
                  icon: const Icon(Icons.add, size: 14),
                  label: const Text('Post First Announcement'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.primary,
                    side: BorderSide(color: AppTheme.primary),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    textStyle: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          ...announcements.take(5).map((a) {
            final id = a['id'] as int? ?? 0;
            final title = a['title']?.toString() ?? '';
            final message = a['message']?.toString() ?? '';
            final priority = a['priority']?.toString();
            final priorityUpper = AnnouncementPriorityHelper.formatUpper(
              priority,
            );
            final priorityColor = AnnouncementPriorityHelper.getColor(priority);
            final section = a['section']?.toString() ?? 'All Handled Sections';
            final authorId = a['author_id']?.toString() ?? '';
            final authorName = a['author_name']?.toString() ?? 'Faculty';
            final date = _formatDate(a['created_at']?.toString());
            final isAuthor =
                currentUser != null &&
                (authorId == currentUser.id || authorId.isEmpty);

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top row: Badges
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      // Priority Badge
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: priorityColor.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: priorityColor.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                color: priorityColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              priorityUpper,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                                color: priorityColor,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Section Badge
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.background,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.groups_outlined,
                              size: 11,
                              color: AppTheme.textSecondary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              section.toUpperCase(),
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textSecondary,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Title
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.text,
                    ),
                  ),
                  const SizedBox(height: 4),

                  // Message
                  Text(
                    message,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Footer: Author & Date (Left) + Management Actions (Right)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // Attribution
                      Expanded(
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.person_outline,
                                  size: 12,
                                  color: AppTheme.textMuted,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  isAuthor ? '$authorName (You)' : authorName,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: AppTheme.textMuted,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.access_time,
                                  size: 12,
                                  color: AppTheme.textMuted,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  date,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppTheme.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      // Refined Author Action Capsule: Edit & Delete
                      if (isAuthor) ...[
                        const SizedBox(width: 8),
                        Container(
                          height: 28,
                          decoration: BoxDecoration(
                            color: AppTheme.background,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Tooltip(
                                message: 'Edit announcement',
                                child: InkWell(
                                  onTap: () => PostAnnouncementDialog.show(
                                    context,
                                    existing: a,
                                  ),
                                  borderRadius: const BorderRadius.horizontal(
                                    left: Radius.circular(7),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.edit_rounded,
                                          size: 13,
                                          color: AppTheme.textSecondary,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Edit',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              Container(
                                width: 1,
                                height: 14,
                                color: AppTheme.border,
                              ),
                              Tooltip(
                                message: 'Delete announcement',
                                child: InkWell(
                                  onTap: () =>
                                      _showDeleteAnnouncementConfirm(id, title),
                                  borderRadius: const BorderRadius.horizontal(
                                    right: Radius.circular(7),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.delete_outline_rounded,
                                          size: 13,
                                          color: AppTheme.error,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Delete',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: AppTheme.error,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  void _showDeleteAnnouncementConfirm(int id, String title) {
    AppModalTransitions.showSmoothDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.delete_outline, color: AppTheme.error, size: 22),
            const SizedBox(width: 8),
            Text(
              'Delete Announcement?',
              style: TextStyle(color: AppTheme.text, fontSize: 16),
            ),
          ],
        ),
        content: Text(
          'Are you sure you want to delete "$title"? This cannot be undone.',
          style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Cancel',
              style: TextStyle(color: AppTheme.textSecondary),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.error,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () async {
              Navigator.of(ctx).pop();
              await ref
                  .read(teacherAnnouncementsProvider.notifier)
                  .deleteAnnouncement(id);
              if (mounted) {
                AppToast.showSuccess(context, 'Announcement deleted.');
              }
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  Widget _buildHandledSectionsSection(
    BuildContext context,
    AsyncValue<List<Map<String, dynamic>>> sectionsAsync,
  ) {
    final sections = sectionsAsync.value ?? [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                children: [
                  Icon(Icons.layers, size: 20, color: AppTheme.primary),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Your Handled Sections',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => context.go('/teacher/students'),
              child: Text(
                'View Roster',
                style: TextStyle(color: AppTheme.primary, fontSize: 13),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (sectionsAsync.isLoading && sections.isEmpty)
          Container(
            width: double.infinity,
            height: 100,
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: const Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (sections.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: Center(
              child: Column(
                children: [
                  Icon(
                    Icons.layers_clear_outlined,
                    size: 36,
                    color: AppTheme.textMuted,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'No handled class sections yet',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppTheme.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sections are linked when students in your assigned subjects enroll.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          SizedBox(
            height: 136,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              itemCount: sections.length,
              itemBuilder: (context, index) {
                final sec = sections[index];
                final name = sec['name'] as String? ?? 'Section';
                final grade = sec['grade'] as String? ?? 'Senior High';
                final studentCount = sec['student_count'] as int? ?? 0;
                final room = sec['room'] as String? ?? '';
                final subjectsList =
                    (sec['subjects'] as List<dynamic>?)?.cast<String>() ?? [];

                return Container(
                  width: 205,
                  margin: const EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.border),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.03),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      context.go(
                        '/teacher/students?section=${Uri.encodeComponent(name)}',
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.primary.withValues(
                                    alpha: 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  grade,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.primary,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.arrow_forward_ios,
                                size: 12,
                                color: AppTheme.textMuted,
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.text,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                room.isNotEmpty
                                    ? room
                                    : (subjectsList.isNotEmpty
                                          ? subjectsList.first
                                          : 'Handled Section'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              Icon(
                                Icons.people_alt_outlined,
                                size: 14,
                                color: AppTheme.primary,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  '$studentCount ${studentCount == 1 ? 'Student' : 'Students'}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.text,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'View Roster',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildProfileAvatarButton(
    BuildContext context,
    dynamic currentUser,
    String teacherName,
  ) {
    return _TeacherHeaderAvatarButton(
      currentUser: currentUser,
      teacherName: teacherName,
      onTap: () => context.go('/teacher/profile'),
    );
  }
}

/// A modern, tactile, interactive faculty profile avatar button for the teacher dashboard header.
///
/// Features:
/// - Outer interactive accent ring line with subtle depth and glow.
/// - Clean separation gap to prevent obstructing the user's avatar/initial.
/// - Side clickable indicator badge (subtle chevron indicator) signaling interaction without blocking the center.
/// - Haptic press and hover scaling feedback.
class _TeacherHeaderAvatarButton extends StatefulWidget {
  final dynamic currentUser;
  final String teacherName;
  final VoidCallback onTap;

  const _TeacherHeaderAvatarButton({
    required this.currentUser,
    required this.teacherName,
    required this.onTap,
  });

  @override
  State<_TeacherHeaderAvatarButton> createState() =>
      _TeacherHeaderAvatarButtonState();
}

class _TeacherHeaderAvatarButtonState
    extends State<_TeacherHeaderAvatarButton> {
  bool _isPressed = false;
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final initial = widget.teacherName.isNotEmpty
        ? widget.teacherName[0].toUpperCase()
        : 'T';

    return Tooltip(
      message: 'Faculty Profile & Settings',
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTapDown: (_) => setState(() => _isPressed = true),
          onTapUp: (_) => setState(() => _isPressed = false),
          onTapCancel: () => setState(() => _isPressed = false),
          onTap: () {
            HapticFeedback.lightImpact();
            widget.onTap();
          },
          child: AnimatedScale(
            scale: _isPressed ? 0.92 : (_isHovered ? 1.05 : 1.0),
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                // Outer interactive accent ring line with glow
                Container(
                  width: 44,
                  height: 44,
                  padding: const EdgeInsets.all(2.0),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        AppTheme.primary,
                        AppTheme.primary.withValues(alpha: 0.45),
                        AppTheme.primaryDark,
                      ],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.primary.withValues(
                          alpha: _isHovered ? 0.45 : 0.25,
                        ),
                        blurRadius: _isHovered ? 10 : 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(1.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppTheme.surface,
                    ),
                    child: UserAvatarWidget(
                      imageSource: widget.currentUser?.profileImage,
                      fallbackInitial: initial,
                      size: 40,
                    ),
                  ),
                ),

                // Institutional faculty active presence indicator
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      color: AppTheme.success,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppTheme.surface, width: 2.0),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.15),
                          blurRadius: 2,
                          offset: const Offset(0, 1),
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
  }
}

/// Model representing an assessment milestone point on the growth trajectory graph.
class _GrowthMilestone {
  final String label;
  final String shortCode;
  final double score;
  final String date;

  const _GrowthMilestone({
    required this.label,
    required this.shortCode,
    required this.score,
    required this.date,
  });
}

/// Interactive mastery and score growth trajectory visualization widget.
class _MasteryGrowthGraphWidget extends StatefulWidget {
  final List<_GrowthMilestone> milestones;
  final bool isDark;

  const _MasteryGrowthGraphWidget({
    required this.milestones,
    required this.isDark,
  });

  @override
  State<_MasteryGrowthGraphWidget> createState() =>
      _MasteryGrowthGraphWidgetState();
}

class _MasteryGrowthGraphWidgetState extends State<_MasteryGrowthGraphWidget> {
  int? _selectedIndex;

  @override
  void initState() {
    super.initState();
    if (widget.milestones.isNotEmpty) {
      _selectedIndex = widget.milestones.length - 1;
    }
  }

  @override
  void didUpdateWidget(covariant _MasteryGrowthGraphWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedIndex != null && _selectedIndex! >= widget.milestones.length) {
      _selectedIndex = widget.milestones.isNotEmpty
          ? widget.milestones.length - 1
          : null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.milestones.isEmpty) {
      return const SizedBox.shrink();
    }

    final selected =
        (_selectedIndex != null && _selectedIndex! < widget.milestones.length)
        ? widget.milestones[_selectedIndex!]
        : widget.milestones.last;

    double? prevDelta;
    if (_selectedIndex != null && _selectedIndex! > 0) {
      prevDelta = selected.score - widget.milestones[_selectedIndex! - 1].score;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final chartWidth = constraints.maxWidth;
        const chartHeight = 150.0;
        const leftPadding = 34.0;
        const rightPadding = 16.0;
        const bottomPadding = 26.0;
        const topPadding = 18.0;

        return Column(
          children: [
            // Active Milestone Callout Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: widget.isDark
                    ? AppTheme.darkSurfaceLight
                    : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: widget.isDark
                      ? AppTheme.darkBorder
                      : const Color(0xFFE2E8F0),
                  width: 1.0,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: AppTheme.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            selected.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: widget.isDark
                                  ? AppTheme.darkText
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '(${selected.date})',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Row(
                    children: [
                      Text(
                        '${selected.score.toStringAsFixed(1)}%',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.text,
                        ),
                      ),
                      if (prevDelta != null) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: widget.isDark
                                ? AppTheme.darkBorder
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: widget.isDark
                                  ? AppTheme.darkBorder
                                  : const Color(0xFFE2E8F0),
                              width: 0.6,
                            ),
                          ),
                          child: Text(
                            '${prevDelta >= 0 ? '▲ +' : '▼ '}${prevDelta.abs().toStringAsFixed(1)}%',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: widget.isDark
                                  ? AppTheme.darkTextSecondary
                                  : const Color(0xFF475569),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),

            // Canvas with CustomPainter & Touch/Click Listener
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (details) {
                final localX = details.localPosition.dx;
                final availableWidth = chartWidth - leftPadding - rightPadding;
                if (availableWidth <= 0 || widget.milestones.length < 2) return;
                final stepX = availableWidth / (widget.milestones.length - 1);
                final tappedIndex =
                    ((localX - leftPadding + (stepX / 2)) / stepX)
                        .floor()
                        .clamp(0, widget.milestones.length - 1);
                HapticFeedback.selectionClick();
                setState(() => _selectedIndex = tappedIndex);
              },
              child: SizedBox(
                width: chartWidth,
                height: chartHeight,
                child: CustomPaint(
                  painter: _MasteryGrowthPainter(
                    milestones: widget.milestones,
                    selectedIndex: _selectedIndex,
                    isDark: widget.isDark,
                    leftPadding: leftPadding,
                    rightPadding: rightPadding,
                    topPadding: topPadding,
                    bottomPadding: bottomPadding,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MasteryGrowthPainter extends CustomPainter {
  final List<_GrowthMilestone> milestones;
  final int? selectedIndex;
  final bool isDark;
  final double leftPadding;
  final double rightPadding;
  final double topPadding;
  final double bottomPadding;

  _MasteryGrowthPainter({
    required this.milestones,
    required this.selectedIndex,
    required this.isDark,
    required this.leftPadding,
    required this.rightPadding,
    required this.topPadding,
    required this.bottomPadding,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (milestones.isEmpty) return;

    final plotWidth = size.width - leftPadding - rightPadding;
    final plotHeight = size.height - topPadding - bottomPadding;
    if (plotWidth <= 0 || plotHeight <= 0) return;

    final gridColor = (isDark ? AppTheme.darkBorder : const Color(0xFFE2E8F0))
        .withValues(alpha: 0.6);
    final benchmarkColor = const Color(
      0xFF94A3B8,
    ); // Neutral slate for academic standard benchmark

    // 1. Horizontal Reference Grid Lines & Y-Axis Labels
    final gridLevels = [
      {'val': 1.0, 'label': '100%'},
      {'val': 0.75, 'label': '75%'},
      {'val': 0.50, 'label': '50%'},
      {'val': 0.25, 'label': '25%'},
    ];

    for (final grid in gridLevels) {
      final v = grid['val'] as double;
      final label = grid['label'] as String;
      final y = topPadding + (plotHeight * (1.0 - v));

      if (v == 0.75) {
        // Benchmark Standard Line (75% DepEd Standard)
        final dashPaint = Paint()
          ..color = benchmarkColor.withValues(alpha: 0.75)
          ..strokeWidth = 1.0
          ..style = PaintingStyle.stroke;
        _drawDashedLine(
          canvas,
          Offset(leftPadding, y),
          Offset(size.width - rightPadding, y),
          dashPaint,
        );

        _drawText(
          canvas,
          label,
          Offset(4, y - 6),
          style: TextStyle(
            fontSize: 8.5,
            fontWeight: FontWeight.w600,
            color: benchmarkColor,
          ),
        );

        _drawText(
          canvas,
          '75% Benchmark',
          Offset(size.width - rightPadding - 64, y - 11),
          style: TextStyle(
            fontSize: 8.5,
            fontWeight: FontWeight.w500,
            color: benchmarkColor,
          ),
        );
      } else {
        // Standard light grid line
        final linePaint = Paint()
          ..color = gridColor
          ..strokeWidth = 0.6
          ..style = PaintingStyle.stroke;
        canvas.drawLine(
          Offset(leftPadding, y),
          Offset(size.width - rightPadding, y),
          linePaint,
        );

        _drawText(
          canvas,
          label,
          Offset(6, y - 5),
          style: TextStyle(fontSize: 8.5, color: AppTheme.textMuted),
        );
      }
    }

    // 2. Compute Node Points
    final points = <Offset>[];
    if (milestones.length == 1) {
      final x = leftPadding + (plotWidth / 2);
      final norm = (milestones[0].score / 100.0).clamp(0.0, 1.0);
      final y = topPadding + (plotHeight * (1.0 - norm));
      points.add(Offset(x, y));
    } else {
      final stepX = plotWidth / (milestones.length - 1);
      for (int i = 0; i < milestones.length; i++) {
        final x = leftPadding + (i * stepX);
        final norm = (milestones[i].score / 100.0).clamp(0.0, 1.0);
        final y = topPadding + (plotHeight * (1.0 - norm));
        points.add(Offset(x, y));
      }
    }

    // 3. Construct Smooth Cubic Bezier Spline (if >= 2 points) or Baseline Guide Line (if 1 point)
    if (points.length >= 2) {
      final path = Path();
      final fillPath = Path();
      path.moveTo(points[0].dx, points[0].dy);
      fillPath.moveTo(points[0].dx, topPadding + plotHeight);
      fillPath.lineTo(points[0].dx, points[0].dy);

      for (int i = 1; i < points.length; i++) {
        final pPrev = points[i - 1];
        final pCur = points[i];
        final cx1 = pPrev.dx + (pCur.dx - pPrev.dx) / 2;
        final cy1 = pPrev.dy;
        final cx2 = pPrev.dx + (pCur.dx - pPrev.dx) / 2;
        final cy2 = pCur.dy;
        path.cubicTo(cx1, cy1, cx2, cy2, pCur.dx, pCur.dy);
        fillPath.cubicTo(cx1, cy1, cx2, cy2, pCur.dx, pCur.dy);
      }

      fillPath.lineTo(points.last.dx, topPadding + plotHeight);
      fillPath.close();

      // 4. Subtle, formal Area Fill Beneath Curve
      final fillPaint = Paint()
        ..style = PaintingStyle.fill
        ..shader =
            LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                AppTheme.primary.withValues(alpha: isDark ? 0.08 : 0.04),
                AppTheme.primary.withValues(alpha: 0.0),
              ],
            ).createShader(
              Rect.fromLTWH(leftPadding, topPadding, plotWidth, plotHeight),
            );
      canvas.drawPath(fillPath, fillPaint);

      // 5. Solid Authoritative Curve Stroke (No Rainbow Gradient)
      final strokePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = AppTheme.primary;
      canvas.drawPath(path, strokePaint);
    } else if (points.length == 1) {
      // 1 point: draw a clean horizontal baseline guide line through the score
      final p = points[0];
      final guidePaint = Paint()
        ..color = AppTheme.primary.withValues(alpha: 0.35)
        ..strokeWidth = 1.0;
      _drawDashedLine(
        canvas,
        Offset(leftPadding, p.dy),
        Offset(size.width - rightPadding, p.dy),
        guidePaint,
      );
    }

    // 6. Draw Milestone Nodes & High/Low Annotations
    for (int i = 0; i < points.length; i++) {
      final p = points[i];
      final isSel = i == selectedIndex;

      if (isSel) {
        // Vertical guideline
        final guidePaint = Paint()
          ..color = AppTheme.primary.withValues(alpha: 0.20)
          ..strokeWidth = 1.0;
        _drawDashedLine(
          canvas,
          Offset(p.dx, topPadding),
          Offset(p.dx, topPadding + plotHeight),
          guidePaint,
        );

        // Outer halo
        canvas.drawCircle(
          p,
          6.5,
          Paint()..color = AppTheme.primary.withValues(alpha: 0.15),
        );
        // Middle ring
        canvas.drawCircle(p, 4.2, Paint()..color = AppTheme.primary);
        // Center white dot
        canvas.drawCircle(p, 2.0, Paint()..color = Colors.white);
      } else {
        // Formal uniform data point: primary circle with white center
        canvas.drawCircle(p, 3.2, Paint()..color = AppTheme.primary);
        canvas.drawCircle(
          p,
          1.6,
          Paint()..color = isDark ? AppTheme.darkSurface : Colors.white,
        );
      }

      // X-Axis Milestone Label
      final shortLabel = milestones[i].shortCode;
      _drawText(
        canvas,
        shortLabel,
        Offset(p.dx - 10, topPadding + plotHeight + 6),
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: isSel ? FontWeight.bold : FontWeight.w500,
          color: isSel
              ? (isDark ? Colors.white : const Color(0xFF0F172A))
              : (isDark ? AppTheme.darkTextSecondary : const Color(0xFF64748B)),
        ),
      );
    }
  }

  void _drawDashedLine(
    Canvas canvas,
    Offset p1,
    Offset p2,
    Paint paint, {
    double dashWidth = 4,
    double dashSpace = 3,
  }) {
    double currentX = p1.dx;
    while (currentX < p2.dx) {
      canvas.drawLine(
        Offset(currentX, p1.dy),
        Offset(min(currentX + dashWidth, p2.dx), p1.dy),
        paint,
      );
      currentX += dashWidth + dashSpace;
    }
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset offset, {
    TextStyle? style,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: style ?? TextStyle(fontSize: 9, color: AppTheme.textMuted),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _MasteryGrowthPainter oldDelegate) {
    return oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.milestones != milestones ||
        oldDelegate.isDark != isDark;
  }
}
