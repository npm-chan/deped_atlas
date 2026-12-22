import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/animations/app_transitions.dart';
import '../../../../core/components/components.dart';
import '../../../../core/database/database_helper.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/file_download_helper.dart';
import '../../../student/data/student_repository.dart';
import '../../data/teacher_repository.dart';
import '../../domain/item_analysis_model.dart';

/// Modal dialog that presents automated psychometric Item Analysis per quiz.
/// Includes a dropdown at the top to switch between quizzes smoothly.
class QuizItemAnalysisDialog extends ConsumerStatefulWidget {
  final int? initialQuizId;
  final int? subjectId;

  const QuizItemAnalysisDialog({super.key, this.initialQuizId, this.subjectId});

  /// Static helper to display the modal from any screen.
  static Future<void> show(
    BuildContext context, {
    int? initialQuizId,
    int? subjectId,
  }) {
    return AppModalTransitions.showSmoothDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => QuizItemAnalysisDialog(
        initialQuizId: initialQuizId,
        subjectId: subjectId,
      ),
    );
  }

  @override
  ConsumerState<QuizItemAnalysisDialog> createState() =>
      _QuizItemAnalysisDialogState();
}

class _QuizItemAnalysisDialogState
    extends ConsumerState<QuizItemAnalysisDialog> {
  int? _selectedQuizId;
  int _activeFilter = 0; // 0: All, 1: Needs Attention, 2: Retained
  final Set<int> _expandedQuestions = {};
  bool _onlyWithAttempts = false;

  Widget _buildPurgeInfoRow(
    IconData icon,
    Color color,
    String title,
    String subtitle,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.text,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11,
                  color: AppTheme.textSecondary,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _confirmPurgeGarbageQuizzes() async {
    bool includeTestAttempts = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          return Dialog(
            backgroundColor: AppTheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: AppTheme.border.withValues(alpha: 0.6)),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Header with Icon, Title and Close Button
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppTheme.warning.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: AppTheme.warning.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Icon(
                            Icons.auto_delete_rounded,
                            color: AppTheme.warning,
                            size: 26,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Purge Automated Test Quizzes',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.text,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Clean residual test fixtures, duplicate drafts, and mock submissions.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.close_rounded,
                            size: 20,
                            color: AppTheme.textMuted,
                          ),
                          onPressed: () => Navigator.pop(ctx, false),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          splashRadius: 18,
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // Explanation Cards
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppTheme.background,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppTheme.border.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Column(
                        children: [
                          _buildPurgeInfoRow(
                            Icons.layers_clear_outlined,
                            AppTheme.warning,
                            'Automated Test Quizzes',
                            'Deletes test runner items (e.g. Diagnostic Quiz Sprint, Quantum Mechanics, World War 2, Photosynthesis, timestamps).',
                          ),
                          const Divider(height: 18),
                          _buildPurgeInfoRow(
                            Icons.person_off_outlined,
                            AppTheme.primary,
                            'Mock Submissions & Attempts',
                            'Cleans up score records submitted by automated test accounts (e.g. bulk_student, student_1, student_loop).',
                          ),
                          const Divider(height: 18),
                          _buildPurgeInfoRow(
                            Icons.copy_rounded,
                            AppTheme.warning,
                            'Zero-Attempt Duplicate Drafts',
                            'Removes duplicate quiz copies in the same subject with 0 student submissions.',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Safety Guarantee Banner
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.success.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppTheme.success.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.verified_user_outlined,
                            color: AppTheme.success,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Official student grades and real classroom quizzes are protected and will never be touched.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: AppTheme.success,
                                fontWeight: FontWeight.w600,
                                height: 1.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Toggle Checkbox for mock submissions
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        setModalState(() {
                          includeTestAttempts = !includeTestAttempts;
                        });
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 4,
                          horizontal: 2,
                        ),
                        child: Row(
                          children: [
                            Checkbox(
                              value: includeTestAttempts,
                              activeColor: AppTheme.warning,
                              onChanged: (val) {
                                setModalState(() {
                                  includeTestAttempts = val ?? true;
                                });
                              },
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                'Include mock test attempts (allows deleting quizzes that have 1 test submission)',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: AppTheme.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Actions
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 10,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: Text(
                              'Cancel',
                              style: TextStyle(
                                color: AppTheme.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.warning,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 0,
                            ),
                            onPressed: () => Navigator.pop(ctx, true),
                            icon: const Icon(
                              Icons.delete_sweep_rounded,
                              size: 18,
                            ),
                            label: const Text(
                              'Purge Test Quizzes',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (confirmed == true && mounted) {
      final purged = await DatabaseHelper().purgeGarbageTestQuizzes(
        includeTestAttempts: includeTestAttempts,
      );
      if (mounted) {
        AiraActionToast.showSuccess(
          context,
          title: 'Purge Complete',
          message: purged > 0
              ? 'Successfully purged $purged test artifact(s) and mock attempts!'
              : 'No orphan test quizzes found to purge.',
        );
        ref.invalidate(teacherQuizzesForAnalysisProvider);
        ref.invalidate(teacherQuizzesForAnalysisProvider(widget.subjectId));
        try {
          ref.read(teacherScoresProvider.notifier).loadScores(forceRefresh: true);
        } catch (_) {}
        setState(() {
          _selectedQuizId = null;
        });
      }
    }
  }

  Future<void> _confirmDeleteSingleQuiz(
    int quizId,
    String quizTitle, {
    int attemptCount = 0,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.error.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.delete_forever_rounded,
                color: AppTheme.error,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            const Text(
              'Delete Quiz',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                attemptCount > 0
                    ? 'Are you sure you want to delete "$quizTitle"? This quiz has $attemptCount student submission(s) which will also be permanently deleted from the database and cloud sync.'
                    : 'Are you sure you want to delete "$quizTitle"? This quiz has 0 student attempts and will be removed permanently.',
                style: TextStyle(
                  fontSize: 13.5,
                  color: AppTheme.textSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.error.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: AppTheme.error,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'This action is irreversible.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Cancel',
              style: TextStyle(
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.error,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.delete_forever_rounded, size: 16),
            label: const Text(
              'Delete Quiz',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await DatabaseHelper().deleteQuiz(quizId);
      if (mounted) {
        AiraActionToast.showSuccess(
          context,
          title: 'Quiz Deleted',
          message: 'Quiz "$quizTitle" deleted successfully.',
        );
        setState(() {
          _selectedQuizId = null;
        });
        ref.invalidate(teacherQuizzesForAnalysisProvider);
        ref.invalidate(teacherQuizzesForAnalysisProvider(widget.subjectId));
        try {
          ref.read(teacherScoresProvider.notifier).loadScores(forceRefresh: true);
        } catch (_) {}
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _selectedQuizId = widget.initialQuizId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        if (_selectedQuizId != null) {
          ref.invalidate(quizItemAnalysisProvider(_selectedQuizId!));
        }
        ref.invalidate(teacherQuizzesForAnalysisProvider(widget.subjectId));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final useScrollBody = screenWidth < 650 || screenHeight < 780 || textScale > 1.15;
    final quizzesAsync = ref.watch(
      teacherQuizzesForAnalysisProvider(widget.subjectId),
    );

    final dropdownWidget = quizzesAsync.when(
      loading: () => const LinearProgressIndicator(),
      error: (err, _) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          'Error loading quizzes: $err',
          style: TextStyle(color: AppTheme.error),
        ),
      ),
      data: (rawList) {
        final sanitizedList = rawList.where((q) {
          final title = (q['title']?.toString() ?? '').toLowerCase().trim();
          return !title.startsWith('diagnostic quiz') &&
              !title.startsWith('quantum mechanics') &&
              !title.startsWith('world war 2') &&
              !title.startsWith('photosynthesis') &&
              !title.startsWith('initial science') &&
              !title.startsWith('updated science') &&
              !title.startsWith('math roster quiz') &&
              !title.startsWith('loop science') &&
              !title.startsWith('db quiz') &&
              !title.contains('1794') &&
              title != '1' &&
              title.isNotEmpty;
        }).toList();

        final quizList = _onlyWithAttempts
            ? sanitizedList
                  .where((q) => ((q['attempt_count'] as num?)?.toInt() ?? 0) > 0)
                  .toList()
            : sanitizedList;

        final int? effectiveQuizId = quizList.any((q) => q['id'] == _selectedQuizId)
            ? _selectedQuizId
            : (quizList.isNotEmpty ? (quizList.first['id'] as int) : null);

        // Safely synchronize current selection
        _selectedQuizId = effectiveQuizId;

        return _buildQuizDropdown(rawList, quizList, effectiveQuizId);
      },
    );

    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: screenWidth > 900 ? 40 : 16,
        vertical: 24,
      ),
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        width: screenWidth > 950 ? 900 : double.infinity,
        height: screenHeight * 0.88,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Modal Header
            _buildModalHeader(context),
            const Divider(height: 24),

            if (useScrollBody)
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      dropdownWidget,
                      const SizedBox(height: 14),
                      _selectedQuizId == null
                          ? _buildSelectQuizPrompt()
                          : _buildReportBody(_selectedQuizId!, shrinkWrapList: true),
                    ],
                  ),
                ),
              )
            else ...[
              dropdownWidget,
              const SizedBox(height: 14),
              Expanded(
                child: _selectedQuizId == null
                    ? _buildSelectQuizPrompt()
                    : _buildReportBody(_selectedQuizId!),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildModalHeader(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppTheme.primary.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            Icons.analytics_outlined,
            color: AppTheme.primary,
            size: 24,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Quiz Item Analysis',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.text,
                ),
              ),
              Text(
                'Automated difficulty, discrimination, and distractor efficiency calculations',
                style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Purge Empty Test Quizzes',
          onPressed: () => _confirmPurgeGarbageQuizzes(),
          icon: Icon(
            Icons.auto_delete_outlined,
            color: AppTheme.warning,
            size: 20,
          ),
        ),
        IconButton(
          tooltip: 'Refresh Analysis',
          onPressed: () {
            if (_selectedQuizId != null) {
              ref.invalidate(quizItemAnalysisProvider(_selectedQuizId!));
            }
            ref.invalidate(teacherQuizzesForAnalysisProvider(widget.subjectId));
          },
          icon: Icon(Icons.refresh_rounded, color: AppTheme.primary),
        ),
        IconButton(
          onPressed: () => Navigator.pop(context),
          icon: Icon(Icons.close, color: AppTheme.textMuted),
          tooltip: 'Close Modal',
        ),
      ],
    );
  }

  Widget _buildFilterHeader(int totalCount, int shownCount) {
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Text(
            'Select Quiz ($shownCount of $totalCount shown)',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              setState(() {
                _onlyWithAttempts = !_onlyWithAttempts;
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _onlyWithAttempts
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    size: 16,
                    color: _onlyWithAttempts
                        ? AppTheme.primary
                        : AppTheme.textMuted,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      'With submissions only',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: _onlyWithAttempts
                            ? FontWeight.bold
                            : FontWeight.normal,
                        color: _onlyWithAttempts
                            ? AppTheme.primary
                            : AppTheme.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuizDropdown(
    List<Map<String, dynamic>> rawList,
    List<Map<String, dynamic>> quizList,
    int? effectiveQuizId,
  ) {
    if (quizList.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildFilterHeader(rawList.length, 0),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.border),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline,
                  color: AppTheme.textMuted,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _onlyWithAttempts
                        ? 'No quizzes have student submissions yet. Toggle filter above to view all.'
                        : 'No quizzes available for analysis yet.',
                    style: TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildFilterHeader(rawList.length, quizList.length),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(
            color: AppTheme.background,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.primary.withValues(alpha: 0.35)),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              isExpanded: true,
              itemHeight: null,
              value: effectiveQuizId,
              hint: Row(
                children: [
                  Icon(Icons.quiz_outlined, size: 18, color: AppTheme.primary),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      'Choose a Quiz to view Item Analysis...',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: AppTheme.textSecondary),
                    ),
                  ),
                ],
              ),
              icon: Icon(
                Icons.keyboard_arrow_down_rounded,
                color: AppTheme.primary,
              ),
              dropdownColor: AppTheme.surface,
              selectedItemBuilder: (context) => quizList.map((q) {
                final qId = q['id'] as int;
                final title = q['title']?.toString() ?? 'Quiz #$qId';
                final attempts = q['attempt_count'] ?? 0;
                return Row(
                  children: [
                    Icon(
                      Icons.quiz_outlined,
                      size: 18,
                      color: AppTheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.text,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      flex: 1,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: attempts > 0
                              ? AppTheme.success.withValues(alpha: 0.15)
                              : AppTheme.warning.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          attempts > 0
                              ? '$attempts Submissions'
                              : 'No Attempts',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: attempts > 0
                                ? AppTheme.success
                                : AppTheme.warning,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }).toList(),
              items: quizList.map((q) {
                final qId = q['id'] as int;
                final title = q['title']?.toString() ?? 'Quiz #$qId';
                final subject = q['subject_name']?.toString() ?? '';
                final code = q['subject_code']?.toString() ?? '';
                final questions = q['question_count'] ?? 0;
                final attempts = q['attempt_count'] ?? 0;

                final subtitle = [
                  if (code.isNotEmpty)
                    code
                  else if (subject.isNotEmpty)
                    subject,
                  '$questions items',
                  '$attempts attempts',
                ].join(' · ');

                return DropdownMenuItem<int>(
                  value: qId,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          Icons.quiz_outlined,
                          size: 18,
                          color: AppTheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.text,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          flex: 1,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: attempts > 0
                                  ? AppTheme.success.withValues(alpha: 0.15)
                                  : AppTheme.warning.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              attempts > 0
                                  ? '$attempts Submissions'
                                  : 'No Attempts',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: attempts > 0
                                    ? AppTheme.success
                                    : AppTheme.warning,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
              onChanged: (newId) {
                if (newId != null) {
                  setState(() {
                    _selectedQuizId = newId;
                    _expandedQuestions.clear();
                    _activeFilter = 0;
                  });
                  ref.invalidate(quizItemAnalysisProvider(newId));
                }
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSelectQuizPrompt() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.touch_app_outlined, size: 48, color: AppTheme.textMuted),
          const SizedBox(height: 12),
          Text(
            'Select a Quiz from the dropdown above',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 15,
              color: AppTheme.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Item analysis metrics and distractor statistics will compute automatically.',
            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildReportBody(int quizId, {bool shrinkWrapList = false}) {
    final reportAsync = ref.watch(quizItemAnalysisProvider(quizId));

    return reportAsync.when(
      loading: () => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: AppTheme.primary),
            const SizedBox(height: 16),
            Text(
              'Computing psychometric item analysis...',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
            ),
          ],
        ),
      ),
      error: (e, st) => Center(
        child: Text(
          'Failed to calculate item analysis: $e',
          style: TextStyle(color: AppTheme.error),
        ),
      ),
      data: (report) {
        if (!report.hasAttempts) {
          return _buildZeroAttemptsState(report);
        }

        return Column(
          children: [
            // Top action bar with Export and Sample info
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Text(
                      '${report.quizTitle} (${report.totalAttempts} students · ${report.totalQuestions} questions)',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: AppTheme.text,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.error,
                            side: BorderSide(
                              color: AppTheme.error.withValues(alpha: 0.5),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          onPressed: () => _confirmDeleteSingleQuiz(
                            report.quizId,
                            report.quizTitle,
                            attemptCount: report.totalAttempts,
                          ),
                          icon: const Icon(Icons.delete_outline_rounded, size: 16),
                          label: const Text(
                            'Delete',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.primary,
                            side: BorderSide(
                              color: AppTheme.primary.withValues(alpha: 0.5),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          onPressed: () => _exportCsvReport(context, report),
                          icon: const Icon(Icons.download_rounded, size: 16),
                          label: const Text(
                            'Export CSV',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // Small sample size warning if N < 5
            if (report.isSmallSample)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppTheme.warning.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.tips_and_updates_outlined,
                      color: AppTheme.warning,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Initial Assessment Phase (${report.totalAttempts} ${report.totalAttempts == 1 ? 'submission' : 'submissions'}): Question difficulty and item quality metrics will achieve full statistical reliability as more students complete this quiz.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.text,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Summary KPI Cards
            _buildKpiCards(report),
            const SizedBox(height: 12),

            // Filter Tabs
            _buildFilterPills(report),
            const SizedBox(height: 10),

            // Questions List
            if (shrinkWrapList)
              _buildQuestionsList(report, shrinkWrap: true)
            else
              Expanded(child: _buildQuestionsList(report)),
          ],
        );
      },
    );
  }

  Widget _buildZeroAttemptsState(ItemAnalysisReport report) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.assessment_outlined,
              size: 56,
              color: AppTheme.textMuted,
            ),
            const SizedBox(height: 14),
            Text(
              'No Student Submissions Yet',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppTheme.text,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Item analysis calculates automatically once students attempt "${report.quizTitle}".',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () {
                if (_selectedQuizId != null) {
                  ref.invalidate(quizItemAnalysisProvider(_selectedQuizId!));
                }
                ref.invalidate(
                  teacherQuizzesForAnalysisProvider(widget.subjectId),
                );
              },
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Refresh Submissions'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () =>
                  _confirmDeleteSingleQuiz(report.quizId, report.quizTitle),
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 16,
                color: AppTheme.error,
              ),
              label: Text(
                'Delete Unused Quiz',
                style: TextStyle(color: AppTheme.error, fontSize: 12),
              ),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: AppTheme.error.withValues(alpha: 0.5)),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKpiCards(ItemAnalysisReport report) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 600;

        final card1 = _buildKpiCard(
          title: 'Class Average',
          value: '${report.meanScore.toStringAsFixed(1)} pts',
          subtitle: 'Pass Rate: ${report.passRate.toStringAsFixed(0)}%',
          icon: Icons.score_outlined,
          color: AppTheme.primary,
        );

        final card2 = _buildKpiCard(
          title: 'KR-20 Reliability',
          value: report.kr20Reliability != null
              ? report.kr20Reliability!.toStringAsFixed(2)
              : 'N/A',
          subtitle: 'Rating: ${report.reliabilityRating}',
          icon: Icons.verified_outlined,
          color:
              report.kr20Reliability != null && report.kr20Reliability! >= 0.70
              ? AppTheme.success
              : AppTheme.warning,
        );

        final card3 = _buildKpiCard(
          title: 'Mean Difficulty (p)',
          value: report.meanDifficulty.toStringAsFixed(2),
          subtitle: _getDifficultySummaryLabel(report.meanDifficulty),
          icon: Icons.speed_outlined,
          color: AppTheme.accent,
        );

        final card4 = _buildKpiCard(
          title: 'Quality Breakdown',
          value: '${report.retainCount} Retain',
          subtitle:
              '${report.reviseCount} Revise · ${report.discardCount + report.checkKeyCount} Discard/Key',
          icon: Icons.inventory_2_outlined,
          color: report.checkKeyCount > 0 ? AppTheme.error : AppTheme.success,
        );

        if (isCompact) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: card1),
                  const SizedBox(width: 8),
                  Expanded(child: card2),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: card3),
                  const SizedBox(width: 8),
                  Expanded(child: card4),
                ],
              ),
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: card1),
            const SizedBox(width: 8),
            Expanded(child: card2),
            const SizedBox(width: 8),
            Expanded(child: card3),
            const SizedBox(width: 8),
            Expanded(child: card4),
          ],
        );
      },
    );
  }

  Widget _buildKpiCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: AppTheme.text,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  title,
                  style: TextStyle(fontSize: 10, color: AppTheme.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterPills(ItemAnalysisReport report) {
    final needsAttentionCount =
        report.reviseCount + report.discardCount + report.checkKeyCount;

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        _buildFilterChip('All (${report.questions.length})', 0),
        _buildFilterChip(
          'Needs Attention ($needsAttentionCount)',
          1,
          badgeColor: needsAttentionCount > 0 ? AppTheme.warning : null,
        ),
        _buildFilterChip('Retained (${report.retainCount})', 2),
      ],
    );
  }

  Widget _buildFilterChip(String label, int index, {Color? badgeColor}) {
    final isActive = _activeFilter == index;
    return InkWell(
      onTap: () => setState(() => _activeFilter = index),
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isActive ? AppTheme.primary : AppTheme.background,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isActive
                ? AppTheme.primary
                : (badgeColor ?? AppTheme.border),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
            color: isActive
                ? Colors.black
                : (badgeColor ?? AppTheme.textSecondary),
          ),
        ),
      ),
    );
  }

  Widget _buildQuestionsList(ItemAnalysisReport report, {bool shrinkWrap = false}) {
    final filtered = report.questions.where((q) {
      if (_activeFilter == 1) return q.isNeedsAttention;
      if (_activeFilter == 2) return q.recommendation == ItemAction.retain;
      return true;
    }).toList();

    if (filtered.isEmpty) {
      return Center(
        child: Text(
          'No questions in this filter.',
          style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
        ),
      );
    }

    return ListView.builder(
      shrinkWrap: shrinkWrap,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      itemCount: filtered.length,
      itemBuilder: (context, i) {
        final q = filtered[i];
        final isExpanded = _expandedQuestions.contains(q.questionId);

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: AppTheme.background,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: q.recommendation == ItemAction.checkKey
                  ? AppTheme.error.withValues(alpha: 0.5)
                  : q.isNeedsAttention
                  ? AppTheme.warning.withValues(alpha: 0.4)
                  : AppTheme.border,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Question Header Bar
              InkWell(
                onTap: () {
                  setState(() {
                    if (isExpanded) {
                      _expandedQuestions.remove(q.questionId);
                    } else {
                      _expandedQuestions.add(q.questionId);
                    }
                  });
                },
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Question Number Badge
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Text(
                          '#${q.index}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: AppTheme.text,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),

                      // Stem and Metrics
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              q.questionText,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                color: AppTheme.text,
                              ),
                              maxLines: isExpanded ? null : 2,
                              overflow: isExpanded
                                  ? null
                                  : TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                _buildBadge(
                                  'Key: ${q.correctOption}',
                                  AppTheme.success,
                                ),
                                _buildBadge(
                                  'p: ${q.difficultyIndex.toStringAsFixed(2)} (${q.difficultyLabel})',
                                  _getDifficultyColor(q.difficultyIndex),
                                ),
                                _buildBadge(
                                  'D: ${q.discriminationIndex.toStringAsFixed(2)} (${q.discriminationLabel})',
                                  _getDiscriminationColor(
                                    q.discriminationIndex,
                                  ),
                                ),
                                _buildActionBadge(
                                  q.recommendation,
                                  q.recommendationLabel,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      Icon(
                        isExpanded ? Icons.expand_less : Icons.expand_more,
                        color: AppTheme.textMuted,
                      ),
                    ],
                  ),
                ),
              ),

              // Expanded Deep Dive Content
              if (isExpanded) ...[
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Distractor Distribution Chart
                      Text(
                        'Option Choice Distribution:',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: AppTheme.text,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ...[
                        'A',
                        'B',
                        'C',
                        'D',
                      ].map((opt) => _buildOptionRow(q, opt)),
                      const SizedBox(height: 12),

                      // Upper vs Lower Group Mini Table
                      _buildUpperLowerTable(q),
                      const SizedBox(height: 12),

                      // Warnings
                      if (q.distractorWarnings.isNotEmpty) ...[
                        ...q.distractorWarnings.map(
                          (w) => Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.warning_amber_rounded,
                                  size: 14,
                                  color: AppTheme.warning,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    w,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppTheme.warning,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],

                      // Pedagogical Advice Callout
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: _getActionBgColor(q.recommendation),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _getActionBorderColor(q.recommendation),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.lightbulb_outline,
                              size: 16,
                              color: _getActionColor(q.recommendation),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                q.pedagogicalAdvice,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: AppTheme.text,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildOptionRow(QuestionItemAnalysis q, String opt) {
    final text = q.optionTexts[opt] ?? '';
    final count = q.totalSelections[opt] ?? 0;
    final pct = q.selectionPercentages[opt] ?? 0.0;
    final isCorrect = opt == q.correctOption;

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 20,
                height: 20,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isCorrect ? AppTheme.success : AppTheme.surface,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isCorrect ? AppTheme.success : AppTheme.border,
                  ),
                ),
                child: Text(
                  opt,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: isCorrect ? Colors.black : AppTheme.text,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text.isNotEmpty ? text : '(Empty Option)',
                  style: TextStyle(
                    fontSize: 11,
                    color: isCorrect
                        ? AppTheme.success
                        : AppTheme.textSecondary,
                    fontWeight: isCorrect ? FontWeight.bold : FontWeight.normal,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                fit: FlexFit.loose,
                child: Text(
                  '$count (${pct.toStringAsFixed(0)}%)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: isCorrect ? AppTheme.success : AppTheme.text,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (pct / 100.0).clamp(0.0, 1.0),
              minHeight: 5,
              backgroundColor: AppTheme.surface,
              valueColor: AlwaysStoppedAnimation<Color>(
                isCorrect
                    ? AppTheme.success
                    : AppTheme.primary.withValues(alpha: 0.4),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUpperLowerTable(QuestionItemAnalysis q) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Upper vs Lower Group Choice Comparison:',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 11,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _buildGroupCell('Group', isHeader: true),
              _buildGroupCell(
                'A',
                isHeader: true,
                isKey: q.correctOption == 'A',
              ),
              _buildGroupCell(
                'B',
                isHeader: true,
                isKey: q.correctOption == 'B',
              ),
              _buildGroupCell(
                'C',
                isHeader: true,
                isKey: q.correctOption == 'C',
              ),
              _buildGroupCell(
                'D',
                isHeader: true,
                isKey: q.correctOption == 'D',
              ),
            ],
          ),
          const Divider(height: 8),
          Row(
            children: [
              _buildGroupCell('Upper Group'),
              _buildGroupCell(
                '${q.upperGroupSelections['A'] ?? 0}',
                isKey: q.correctOption == 'A',
              ),
              _buildGroupCell(
                '${q.upperGroupSelections['B'] ?? 0}',
                isKey: q.correctOption == 'B',
              ),
              _buildGroupCell(
                '${q.upperGroupSelections['C'] ?? 0}',
                isKey: q.correctOption == 'C',
              ),
              _buildGroupCell(
                '${q.upperGroupSelections['D'] ?? 0}',
                isKey: q.correctOption == 'D',
              ),
            ],
          ),
          Row(
            children: [
              _buildGroupCell('Lower Group'),
              _buildGroupCell(
                '${q.lowerGroupSelections['A'] ?? 0}',
                isKey: q.correctOption == 'A',
              ),
              _buildGroupCell(
                '${q.lowerGroupSelections['B'] ?? 0}',
                isKey: q.correctOption == 'B',
              ),
              _buildGroupCell(
                '${q.lowerGroupSelections['C'] ?? 0}',
                isKey: q.correctOption == 'C',
              ),
              _buildGroupCell(
                '${q.lowerGroupSelections['D'] ?? 0}',
                isKey: q.correctOption == 'D',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGroupCell(
    String text, {
    bool isHeader = false,
    bool isKey = false,
  }) {
    return Expanded(
      child: Text(
        text,
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 10,
          fontWeight: isHeader || isKey ? FontWeight.bold : FontWeight.normal,
          color: isKey
              ? AppTheme.success
              : (isHeader ? AppTheme.textSecondary : AppTheme.text),
        ),
      ),
    );
  }

  Widget _buildBadge(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: color,
        ),
      ),
    );
  }

  Widget _buildActionBadge(ItemAction action, String label) {
    final color = _getActionColor(action);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            action == ItemAction.retain
                ? Icons.check_circle_outline
                : action == ItemAction.checkKey
                ? Icons.key_off_outlined
                : Icons.edit_note,
            size: 11,
            color: color,
          ),
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color _getDifficultyColor(double p) {
    if (p < 0.20 || p > 0.80) return AppTheme.error;
    if (p >= 0.40 && p <= 0.60) return AppTheme.success;
    return AppTheme.warning;
  }

  Color _getDiscriminationColor(double d) {
    if (d < 0.0) return AppTheme.error;
    if (d >= 0.30) return AppTheme.success;
    if (d >= 0.20) return AppTheme.warning;
    return AppTheme.error;
  }

  Color _getActionColor(ItemAction action) {
    switch (action) {
      case ItemAction.retain:
        return AppTheme.success;
      case ItemAction.reviseDistractor:
      case ItemAction.reviseStem:
        return AppTheme.warning;
      case ItemAction.checkKey:
      case ItemAction.discard:
        return AppTheme.error;
    }
  }

  Color _getActionBgColor(ItemAction action) {
    return _getActionColor(action).withValues(alpha: 0.1);
  }

  Color _getActionBorderColor(ItemAction action) {
    return _getActionColor(action).withValues(alpha: 0.3);
  }

  String _getDifficultySummaryLabel(double meanDiff) {
    if (meanDiff <= 0.20) return 'Very Difficult';
    if (meanDiff <= 0.40) return 'Difficult';
    if (meanDiff <= 0.60) return 'Moderate (Ideal)';
    if (meanDiff <= 0.80) return 'Easy';
    return 'Very Easy';
  }

  Widget _buildExportSummaryRow(
    String label,
    String value, {
    bool isMonospace = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12.5, color: AppTheme.textMuted),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              fontFamily: isMonospace ? 'monospace' : null,
              color: AppTheme.text,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _exportCsvReport(BuildContext context, ItemAnalysisReport report) async {
    final now = DateTime.now();
    final dateStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final safeTitle = report.quizTitle
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final fileName =
        'item_analysis_${safeTitle.isEmpty ? "quiz" : safeTitle}_$dateStr.csv';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.file_download_outlined,
                color: AppTheme.primary,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                'Confirm CSV Export',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.text,
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Are you sure you want to export the DepEd psychometric item analysis matrix for this quiz?',
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Column(
                  children: [
                    _buildExportSummaryRow('Quiz Title', report.quizTitle),
                    const Divider(height: 14),
                    _buildExportSummaryRow(
                      'Subject',
                      '${report.subjectName} (${report.subjectCode})',
                    ),
                    const Divider(height: 14),
                    _buildExportSummaryRow(
                      'Sample Size',
                      '${report.totalAttempts} Submissions',
                    ),
                    const Divider(height: 14),
                    _buildExportSummaryRow(
                      'Total Items',
                      '${report.totalQuestions} Questions',
                    ),
                    const Divider(height: 14),
                    _buildExportSummaryRow(
                      'KR-20 Reliability',
                      '${report.kr20Reliability?.toStringAsFixed(3) ?? "N/A"} (${report.reliabilityRating})',
                    ),
                    const Divider(height: 14),
                    _buildExportSummaryRow(
                      'Target File',
                      fileName,
                      isMonospace: true,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: Text(
              'Cancel',
              style: TextStyle(
                color: AppTheme.textMuted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(dialogCtx, true),
            icon: const Icon(Icons.download_rounded, size: 16),
            label: const Text(
              'Export CSV',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              elevation: 0,
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    final buffer = StringBuffer();
    buffer.writeln('AIRAMP Quiz Item Analysis Report');
    buffer.writeln('Quiz Title,"${report.quizTitle}"');
    buffer.writeln('Subject,"${report.subjectName} (${report.subjectCode})"');
    buffer.writeln('Total Students,${report.totalAttempts}');
    buffer.writeln('Total Questions,${report.totalQuestions}');
    buffer.writeln('Class Mean Score,${report.meanScore.toStringAsFixed(2)}');
    buffer.writeln('Class Pass Rate,${report.passRate.toStringAsFixed(1)}%');
    buffer.writeln(
      'KR-20 Reliability,${report.kr20Reliability?.toStringAsFixed(3) ?? "N/A"} (${report.reliabilityRating})',
    );
    buffer.writeln(
      'Mean Difficulty (p),${report.meanDifficulty.toStringAsFixed(3)}',
    );
    buffer.writeln(
      'Mean Discrimination (D),${report.meanDiscrimination.toStringAsFixed(3)}',
    );
    buffer.writeln('');

    // DepEd standard matrix table
    buffer.writeln(
      'Item #,Question Stem,Key,Difficulty Index (p),Difficulty Interpretation,Discrimination Index (D),Discrimination Interpretation,Action Taken,Option A %,Option B %,Option C %,Option D %,Pedagogical Advice',
    );
    for (final q in report.questions) {
      final cleanStem = q.questionText
          .replaceAll('"', '""')
          .replaceAll('\n', ' ');
      final cleanAdvice = q.pedagogicalAdvice.replaceAll('"', '""');
      buffer.writeln(
        '${q.index},"$cleanStem",${q.correctOption},${q.difficultyIndex.toStringAsFixed(3)},"${q.difficultyLabel}",${q.discriminationIndex.toStringAsFixed(3)},"${q.discriminationLabel}","${q.recommendationLabel}",${(q.selectionPercentages['A'] ?? 0).toStringAsFixed(1)}%,${(q.selectionPercentages['B'] ?? 0).toStringAsFixed(1)}%,${(q.selectionPercentages['C'] ?? 0).toStringAsFixed(1)}%,${(q.selectionPercentages['D'] ?? 0).toStringAsFixed(1)}%,"$cleanAdvice"',
      );
    }

    // Trigger browser/device file download
    downloadCsvFile(buffer.toString(), fileName);

    // Also copy to clipboard for convenience
    await Clipboard.setData(ClipboardData(text: buffer.toString()));

    if (!context.mounted) return;
    AiraActionToast.showSuccess(
      context,
      title: 'Export Complete',
      message: 'Exported item analysis to $fileName and copied matrix to clipboard.',
    );
  }
}
