import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/theme_provider.dart';
import '../../../core/utils/announcement_helper.dart';
import '../../../core/utils/philippine_time_helper.dart';
import '../../auth/application/auth_provider.dart';
import '../../admin/data/admin_repository.dart';
import '../../teacher/data/teacher_schedule_repository.dart';
import '../data/student_repository.dart';
import 'components/student_schedule_widget.dart';
import 'components/student_announcements_sheet.dart';
import 'components/student_sticky_top_header.dart';
import 'components/student_four_tier_analytics_widget.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/components/skeleton_loader.dart';
import '../../submissions/data/submissions_repository.dart';

class StudentHomeScreen extends ConsumerStatefulWidget {
  const StudentHomeScreen({super.key});

  @override
  ConsumerState<StudentHomeScreen> createState() => _StudentHomeScreenState();
}

class _StudentHomeScreenState extends ConsumerState<StudentHomeScreen> {
  Timer? _scheduleTicker;

  @override
  void initState() {
    super.initState();
    _startScheduleTicker();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(studentCoursesProvider.notifier).reload();
        ref.read(studentProgressProvider.notifier).loadProgress();
        ref.read(studentFourTierAnalyticsProvider.notifier).loadAnalytics();
        ref.read(studentQuizAssignmentsProvider.notifier).reload();
        ref.invalidate(announcementsProvider);
        final user = ref.read(authProvider);
        if (user != null) {
          ref.invalidate(
            studentAssignmentsProvider((studentId: user.id, subjectId: null)),
          );
        }
      }
    });
  }

  void _startScheduleTicker() {
    _scheduleTicker?.cancel();
    _scheduleTicker = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _scheduleTicker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(themeProvider);
    final currentUser = ref.watch(authProvider);
    final courses = ref.watch(studentCoursesProvider);
    final allAnnouncements = ref.watch(announcementsProvider);

    if (currentUser == null) return const SizedBox.shrink();

    if (currentUser.mustChangePassword) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) context.go('/student/profile');
      });
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final assignedQuizzes = ref.watch(studentQuizAssignmentsProvider);
    final pendingQuizzes = assignedQuizzes
        .where((q) => q['status'] == 'pending')
        .toList();

    // Filter announcements for students (considering audience and section)
    final studentSection = currentUser.section?.trim().toLowerCase();
    final studentAnnouncements = allAnnouncements.where((a) {
      final aud = (a['target_audience'] as String? ?? 'all').toLowerCase();
      if (aud != 'all' && aud != 'students') return false;

      final aSec = (a['section'] as String?)?.trim();
      if (aSec == null ||
          aSec.isEmpty ||
          aSec == 'All Sections' ||
          aSec == 'All Handled Sections') {
        return true;
      }
      if (studentSection != null && studentSection.isNotEmpty) {
        return aSec.toLowerCase() == studentSection;
      }
      return false;
    }).toList();

    // Determine Continue Learning subject
    Map<String, dynamic>? activeCourse;
    if (courses.isNotEmpty) {
      activeCourse = courses.firstWhere(
        (c) =>
            ((c['completed_los'] as int? ?? 0) < (c['total_los'] as int? ?? 1)),
        orElse: () => courses.first,
      );
    }

    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 1050;
    final isCompact = screenWidth < 400;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Column(
          children: [
            // Persistent Sticky Top Header (Profile on Left, Institutional Actions on Right)
            StudentStickyTopHeader(isCompact: isCompact),

            // Scrollable Dashboard Body
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  if (currentUser.section != null &&
                      currentUser.section!.isNotEmpty) {
                    ref.invalidate(
                      sectionSchedulesProvider(currentUser.section!.trim()),
                    );
                  }
                  ref.invalidate(allClassSchedulesProvider);
                  ref.invalidate(scheduledSectionsProvider);
                  // Force sync latest cloud data on pull-to-refresh
                  await DatabaseHelper().syncAllCloudData(force: true);
                  await Future.wait([
                    ref.read(studentCoursesProvider.notifier).reload(),
                    ref.read(studentProgressProvider.notifier).loadProgress(),
                    ref.read(studentFourTierAnalyticsProvider.notifier).loadAnalytics(),
                    ref.read(studentQuizAssignmentsProvider.notifier).reload(),
                  ]);
                  ref.invalidate(announcementsProvider);
                  ref.invalidate(
                    studentAssignmentsProvider((
                      studentId: currentUser.id,
                      subjectId: null,
                    )),
                  );
                },
                color: AppTheme.primary,
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(isDesktop ? 24 : 16),
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 4-Tier Learning Analytics: Displayed on Desktop; on phone accessed via the top-right Progress button
                      if (isDesktop) ...[
                        const StudentFourTierAnalyticsWidget(),
                        const SizedBox(height: 20),
                      ],

                      // Responsive Body: Balanced 50/50 Columns on Desktop, 1 Column on Mobile
                      if (isDesktop)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Left Column (Balanced 50%): Continue Learning, Class Schedule
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildContinueLearningSection(
                                    context,
                                    activeCourse,
                                  ),
                                  const SizedBox(height: 20),
                                  StudentScheduleWidget(
                                    sectionName: currentUser.section,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 20),
                            // Right Column (Balanced 50%): Quizzes, Assignments, Announcements
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildQuizzesSection(
                                    context,
                                    pendingQuizzes,
                                  ),
                                  const SizedBox(height: 20),
                                  _buildAssignmentsSection(
                                    context,
                                    currentUser.id,
                                  ),
                                  const SizedBox(height: 20),
                                  _buildAnnouncementsSection(
                                    studentAnnouncements,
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
                            StudentScheduleWidget(
                              sectionName: currentUser.section,
                            ),
                            const SizedBox(height: 16),
                            _buildQuizzesSection(context, pendingQuizzes),
                            const SizedBox(height: 20),
                            _buildAssignmentsSection(
                              context,
                              currentUser.id,
                            ),
                            const SizedBox(height: 20),
                            _buildAnnouncementsSection(
                              studentAnnouncements,
                            ),
                            const SizedBox(height: 20),
                            _buildContinueLearningSection(
                              context,
                              activeCourse,
                            ),
                          ],
                        ),
                      const SizedBox(height: 60),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAssignmentsSection(BuildContext context, String studentId) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final assignmentsAsync = ref.watch(
      studentAssignmentsProvider((studentId: studentId, subjectId: null)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.assignment_outlined,
                      color: AppTheme.primary,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      'Coursework & Assignments',
                      style: TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.text,
                        letterSpacing: -0.2,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            assignmentsAsync.maybeWhen(
              data: (assignments) {
                final pending = assignments
                    .where((a) => a.submissionId == null)
                    .length;
                if (pending == 0) return const SizedBox.shrink();
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppTheme.darkSurfaceLight
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Text(
                    '$pending Due',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                );
              },
              orElse: () => const SizedBox.shrink(),
            ),
          ],
        ),
        const SizedBox(height: 12),
        assignmentsAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: SkeletonListView(itemCount: 2),
          ),
          error: (e, _) => Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.border),
            ),
            child: Text(
              'Failed to load assignments: $e',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
            ),
          ),
          data: (assignments) {
            if (assignments.isEmpty) {
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Row(
                  children: [
                    Icon(Icons.task_alt, color: AppTheme.success, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'All caught up! No assignments assigned right now.',
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }

            return Column(
              children: assignments.map((a) {
                final isSubmitted = a.submissionId != null;
                final isResubmissionAllowed = a.studentSubmissionStatus == 'resubmission_allowed';
                final isGraded =
                    a.studentSubmissionStatus == 'graded' ||
                    a.studentGrade != null;
                final dueDateStr = a.dueDate;
                DateTime? dueDate;
                if (dueDateStr != null && dueDateStr.isNotEmpty) {
                  try {
                    dueDate = DateTime.parse(dueDateStr);
                  } catch (_) {}
                }
                final isOverdue =
                    !isSubmitted &&
                    dueDate != null &&
                    DateTime.now().isAfter(dueDate);

                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isOverdue
                          ? AppTheme.error.withValues(alpha: 0.5)
                          : AppTheme.border,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              a.subjectName ?? 'Subject',
                              style: TextStyle(
                                color: AppTheme.primary,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: isGraded
                                  ? AppTheme.success.withValues(alpha: 0.15)
                                  : (isResubmissionAllowed
                                        ? Colors.amber.withValues(alpha: 0.15)
                                        : (isSubmitted
                                            ? AppTheme.primary.withValues(
                                                alpha: 0.15,
                                              )
                                            : (isOverdue
                                                ? AppTheme.error.withValues(
                                                    alpha: 0.15,
                                                  )
                                                : AppTheme.border.withValues(
                                                    alpha: 0.2,
                                                  )))),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              isGraded
                                  ? 'Score: ${a.studentGrade?.toStringAsFixed(0)}/${a.totalPoints}'
                                  : (isResubmissionAllowed
                                        ? 'Resubmission Allowed'
                                        : (isSubmitted
                                            ? 'Submitted'
                                            : (isOverdue ? 'Overdue' : 'Due Soon'))),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: isGraded
                                    ? AppTheme.success
                                    : (isResubmissionAllowed
                                          ? Colors.amber.shade700
                                          : (isSubmitted
                                              ? AppTheme.primary
                                              : (isOverdue
                                                    ? AppTheme.error
                                                    : AppTheme.textSecondary))),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        a.title,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: AppTheme.text,
                        ),
                      ),
                      if (a.description != null &&
                          a.description!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          a.description!,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Icon(
                            Icons.calendar_today_outlined,
                            size: 12,
                            color: AppTheme.textMuted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            dueDate != null
                                ? 'Due: ${dueDateStr!.substring(0, 10)}'
                                : 'No deadline',
                            style: TextStyle(
                              fontSize: 11,
                              color: isOverdue
                                  ? AppTheme.error
                                  : AppTheme.textMuted,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Icon(
                            Icons.star_outline,
                            size: 13,
                            color: AppTheme.textMuted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${a.totalPoints} pts',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppTheme.textMuted,
                            ),
                          ),
                        ],
                      ),
                      if (a.attachmentName != null &&
                          a.attachmentName!.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.background,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.attach_file,
                                size: 14,
                                color: AppTheme.primary,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  'Handout: ${a.attachmentName}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppTheme.primary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: () {
                            context.push('/submissions/${a.id}').then((_) {
                              ref.invalidate(
                                studentAssignmentsProvider((
                                  studentId: studentId,
                                  subjectId: null,
                                )),
                              );
                            });
                          },
                          icon: Icon(
                            isResubmissionAllowed
                                ? Icons.edit_note_rounded
                                : (isSubmitted
                                    ? Icons.visibility_outlined
                                    : Icons.upload_file),
                            size: 16,
                          ),
                          label: Text(
                            isResubmissionAllowed
                                ? 'Resubmit Assignment'
                                : (isSubmitted
                                    ? 'View Submission'
                                    : 'Submit Assignment'),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isResubmissionAllowed
                                ? Colors.amber.shade700
                                : (isSubmitted
                                    ? AppTheme.surface
                                    : AppTheme.primary),
                            foregroundColor: isResubmissionAllowed
                                ? Colors.white
                                : (isSubmitted
                                    ? AppTheme.text
                                    : Colors.black),
                            side: (isSubmitted && !isResubmissionAllowed)
                                ? BorderSide(color: AppTheme.border)
                                : null,
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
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
  }

  Widget _buildQuizzesSection(
    BuildContext context,
    List<Map<String, dynamic>> pendingQuizzes,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.quiz_outlined,
                      color: AppTheme.primary,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      'Assigned Quizzes',
                      style: TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.text,
                        letterSpacing: -0.2,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            if (pendingQuizzes.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppTheme.darkSurfaceLight
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Text(
                  '${pendingQuizzes.length} To Answer',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (pendingQuizzes.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.border),
            ),
            child: Row(
              children: [
                Icon(Icons.task_alt, color: AppTheme.success, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'All caught up! No pending quizzes assigned right now.',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
                  ),
                ),
              ],
            ),
          )
        else if (pendingQuizzes.length >= 3)
          Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.45,
            ),
            child: ListView.separated(
              shrinkWrap: true,
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: pendingQuizzes.length,
              separatorBuilder: (context, index) => const SizedBox(height: 12),
              itemBuilder: (context, index) =>
                  _buildQuizCard(pendingQuizzes[index]),
            ),
          )
        else
          ...pendingQuizzes.map(
            (q) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _buildQuizCard(q),
            ),
          ),
      ],
    );
  }

  Widget _buildAnnouncementsSection(
    List<Map<String, dynamic>> studentAnnouncements,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.text,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            if (studentAnnouncements.isNotEmpty)
              GestureDetector(
                onTap: () => showStudentAnnouncementsSheet(
                  context,
                  studentAnnouncements,
                ),
                child: Text(
                  'View All (${studentAnnouncements.length})',
                  style: TextStyle(
                    color: AppTheme.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (studentAnnouncements.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.border),
            ),
            child: Text(
              'No announcements at this time.',
              style: TextStyle(color: AppTheme.textMuted),
            ),
          )
        else
          _buildAnnouncementCard(
            title: studentAnnouncements.first['title']?.toString() ?? '',
            body: studentAnnouncements.first['message']?.toString() ?? '',
            priority:
                studentAnnouncements.first['priority']?.toString() ?? 'medium',
            section: studentAnnouncements.first['section']?.toString(),
            authorName: studentAnnouncements.first['author_name']?.toString(),
          ),
      ],
    );
  }

  Widget _buildContinueLearningSection(
    BuildContext context,
    Map<String, dynamic>? activeCourse,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.play_circle_outline, color: AppTheme.primary, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Continue Learning',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.text,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (activeCourse != null)
          _buildContinueLearningCard(
            id: activeCourse['id'] as int,
            subject: activeCourse['name']?.toString() ?? '',
            code: activeCourse['subject_code']?.toString() ?? '',
            progressPct: (activeCourse['progress'] as int?) ?? 0,
          )
        else
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.school_outlined,
                  size: 36,
                  color: AppTheme.textMuted,
                ),
                const SizedBox(height: 8),
                Text(
                  'Enroll in a course to begin learning',
                  style: TextStyle(
                    color: AppTheme.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: () => context.go('/student/courses'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text(
                    'Browse Courses',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildAnnouncementCard({
    required String title,
    required String body,
    required String priority,
    String? section,
    String? authorName,
  }) {
    final priorityUpper = AnnouncementPriorityHelper.formatUpper(priority);
    final priorityColor = AnnouncementPriorityHelper.getColor(priority);
    final hasSpecificSec =
        section != null &&
        section.isNotEmpty &&
        section != 'All Sections' &&
        section != 'All Handled Sections';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: priorityColor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  priorityUpper,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: priorityColor,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              if (hasSpecificSec) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.background,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Text(
                    'Section: $section',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppTheme.text,
                    fontSize: 16,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: TextStyle(color: AppTheme.textSecondary, height: 1.4),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (authorName != null && authorName.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.person_outline, size: 12, color: AppTheme.textMuted),
                const SizedBox(width: 4),
                Text(
                  'By $authorName',
                  style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildContinueLearningCard({
    required int id,
    required String subject,
    required String code,
    required int progressPct,
  }) {
    return InkWell(
      onTap: () => context.push('/student/course/$id'),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.border),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.book, color: AppTheme.primary),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    code,
                    style: TextStyle(
                      color: AppTheme.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subject,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppTheme.text,
                      fontSize: 15,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$progressPct% completed',
                    style: TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: AppTheme.textMuted),
          ],
        ),
      ),
    );
  }

  Widget _buildQuizCard(Map<String, dynamic> q) {
    final title = q['title']?.toString() ?? 'Quiz';
    final subjectCode = q['subject_code']?.toString() ?? '';
    final teacherName = q['teacher_name']?.toString() ?? '';
    final qCount = q['question_count'] ?? 0;
    final timeLimit = q['time_limit_minutes'] ?? 0;
    final dueDate = q['due_date']?.toString();
    final quizId = q['quiz_id'];
    final scheduleStart = q['schedule_start']?.toString();
    final scheduleEnd = q['schedule_end']?.toString();
    final effectiveDeadline = (scheduleEnd != null && scheduleEnd.isNotEmpty)
        ? scheduleEnd
        : dueDate;

    final isDeadlinePassed =
        effectiveDeadline != null &&
        effectiveDeadline.isNotEmpty &&
        PhilippineTimeHelper.isDatePassed(effectiveDeadline);
    final isNotYetAvailable =
        !isDeadlinePassed &&
        scheduleStart != null &&
        scheduleStart.isNotEmpty &&
        !PhilippineTimeHelper.isDatePassed(scheduleStart);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (subjectCode.isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    subjectCode,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppTheme.text,
                    fontSize: 15,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (effectiveDeadline != null && effectiveDeadline.isNotEmpty)
                _buildDueDateBadge(effectiveDeadline),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.help_outline, size: 13, color: AppTheme.textMuted),
              const SizedBox(width: 4),
              Text(
                '$qCount ${qCount == 1 ? 'question' : 'questions'}',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              const SizedBox(width: 14),
              Icon(Icons.timer_outlined, size: 13, color: AppTheme.textMuted),
              const SizedBox(width: 4),
              Text(
                timeLimit > 0 ? '${timeLimit}m limit' : 'No time limit',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              if (teacherName.isNotEmpty) ...[
                const SizedBox(width: 14),
                Icon(Icons.person_outline, size: 13, color: AppTheme.textMuted),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    teacherName,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: isDeadlinePassed
                ? Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      vertical: 9,
                      horizontal: 12,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? AppTheme.darkSurfaceLight
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? AppTheme.darkBorder
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.event_busy_rounded,
                          size: 15,
                          color: AppTheme.textMuted,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Submission Closed (Overdue)',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                            color: AppTheme.textMuted,
                          ),
                        ),
                      ],
                    ),
                  )
                : isNotYetAvailable
                ? OutlinedButton.icon(
                    onPressed: () async {
                      if (PhilippineTimeHelper.isDatePassed(scheduleStart)) {
                        if (quizId != null) {
                          await context.push('/quiz/$quizId');
                          if (context.mounted) {
                            ref
                                .read(studentQuizAssignmentsProvider.notifier)
                                .reload();
                            ref
                                .read(studentProgressProvider.notifier)
                                .loadProgress();
                            ref.read(studentCoursesProvider.notifier).reload();
                          }
                        }
                      } else {
                        final remaining = PhilippineTimeHelper.timeUntil(
                          scheduleStart,
                        );
                        final timeStr = PhilippineTimeHelper.formatRemaining(
                          remaining,
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Quiz unlocks in $timeStr (at ${PhilippineTimeHelper.formatDateTime(scheduleStart)}). It will automatically unlock!',
                            ),
                            duration: const Duration(seconds: 3),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    },
                    icon: Icon(
                      Icons.lock_clock,
                      size: 16,
                      color: AppTheme.textMuted,
                    ),
                    label: Text(
                      'Locked — Opens ${PhilippineTimeHelper.formatDateTime(scheduleStart)}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: AppTheme.textMuted,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.textMuted,
                      side: BorderSide(
                        color: AppTheme.border.withValues(alpha: 0.6),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  )
                : ElevatedButton.icon(
                    onPressed: () async {
                      if (quizId != null) {
                        await context.push('/quiz/$quizId');
                        if (context.mounted) {
                          ref
                              .read(studentQuizAssignmentsProvider.notifier)
                              .reload();
                          ref
                              .read(studentProgressProvider.notifier)
                              .loadProgress();
                          ref.read(studentCoursesProvider.notifier).reload();
                        }
                      }
                    },
                    icon: const Icon(Icons.play_arrow, size: 16),
                    label: const Text(
                      'Start Quiz',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDueDateBadge(String rawDate) {
    final dt = PhilippineTimeHelper.parseToPht(rawDate);
    String label;
    Color badgeColor;

    if (dt == null) {
      label = rawDate.length > 10 ? rawDate.substring(0, 10) : rawDate;
      badgeColor = AppTheme.error;
    } else {
      final now = PhilippineTimeHelper.now();
      final diff = dt.difference(now);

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
      final monthStr = months[dt.month - 1];
      final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final minute = dt.minute.toString().padLeft(2, '0');
      final period = dt.hour >= 12 ? 'PM' : 'AM';
      final timeStr = '$hour:$minute $period';

      if (diff.isNegative) {
        label = 'Overdue ($monthStr ${dt.day})';
        badgeColor = AppTheme.error;
      } else if (dt.year == now.year &&
          dt.month == now.month &&
          dt.day == now.day) {
        label = 'Due Today • $timeStr';
        badgeColor = AppTheme.warning;
      } else if (diff.inHours < 48 &&
          dt.day == now.add(const Duration(days: 1)).day) {
        label = 'Due Tomorrow • $timeStr';
        badgeColor = AppTheme.warning;
      } else if (diff.inDays < 7) {
        label = 'Due in ${diff.inDays}d • $timeStr';
        badgeColor = AppTheme.primary;
      } else {
        label = 'Due $monthStr ${dt.day} • $timeStr';
        badgeColor = AppTheme.textSecondary;
      }
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: badgeColor.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.schedule_rounded, size: 11, color: badgeColor),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: badgeColor,
            ),
          ),
        ],
      ),
    );
  }
}
