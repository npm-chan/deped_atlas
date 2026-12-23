import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/database/firestore_service.dart';
import '../../../core/utils/cache_manager.dart';
import '../../auth/application/auth_provider.dart';
import '../../admin/data/admin_repository.dart';
import '../../teacher/data/teacher_repository.dart';
import '../../notifications/application/notification_provider.dart';

// --- Student Section Details ---
final studentSectionDetailsProvider = FutureProvider<Map<String, dynamic>?>((
  ref,
) async {
  final user = ref.watch(authProvider);
  if (user == null) return null;
  return await DatabaseHelper().getSectionDetailsForStudent(user.id);
});

// --- Student Enrolled Courses ---
final studentCoursesProvider =
    NotifierProvider<StudentCoursesNotifier, List<Map<String, dynamic>>>(() {
      return StudentCoursesNotifier();
    });

class StudentCoursesNotifier extends Notifier<List<Map<String, dynamic>>> {
  @override
  List<Map<String, dynamic>> build() {
    ref.watch(authProvider);
    _loadCourses();
    return [];
  }

  String? _getStudentId() {
    final user = ref.read(authProvider);
    return user?.id;
  }

  Future<void> _loadCourses() async {
    final studentId = _getStudentId();
    if (studentId == null) {
      if (ref.mounted) state = [];
      return;
    }
    final user = ref.read(authProvider);
    final sec = user?.section?.trim();
    if (sec != null && sec.isNotEmpty) {
      try {
        await FirestoreService().syncCloudSubjectsToLocal();
        await FirestoreService().syncCloudSectionsToLocal();
        await DatabaseHelper().ensureStudentEnrolledInSectionSubjects(
          studentId,
          sec,
        );
      } catch (e) {
        debugPrint('[StudentCourses] Auto-sync enroll error: $e');
      }
    }
    final results = await DatabaseHelper().getEnrolledSubjects(studentId);
    if (!ref.mounted) return;
    state = results;
  }

  Future<void> reload() async {
    final studentId = _getStudentId();
    if (studentId != null) {
      final user = ref.read(authProvider);
      final sec = user?.section?.trim();
      if (sec != null && sec.isNotEmpty) {
        try {
          await FirestoreService().syncCloudSubjectsToLocal(force: true);
          await FirestoreService().syncCloudSectionsToLocal(force: true);
          await DatabaseHelper().ensureStudentEnrolledInSectionSubjects(
            studentId,
            sec,
          );
        } catch (e) {
          debugPrint('[StudentCourses] Reload sync error: $e');
        }
      }
    }
    await _loadCourses();
  }

  /// Verify an admin-provided section key and get curriculum preview
  Future<Map<String, dynamic>?> verifyKey(String key) async {
    return await DatabaseHelper().verifySectionKey(key);
  }

  /// Enroll in a section and all its assigned curriculum subjects using an admin key
  Future<bool> enrollBySectionKey(String key) async {
    final studentId = _getStudentId();
    if (studentId == null) return false;

    final success = await DatabaseHelper().enrollStudentBySectionKey(
      studentId,
      key,
    );
    if (!success) return false;

    // Retrieve updated section info and update in-memory auth user
    final secDetails = await DatabaseHelper().getSectionDetailsForStudent(
      studentId,
    );
    if (secDetails != null) {
      final secName = secDetails['name']?.toString() ?? '';
      final grade = secDetails['grade']?.toString() ?? '';
      ref
          .read(authProvider.notifier)
          .updateUserSection(section: secName, grade: grade);
    }

    await _loadCourses();
    ref.invalidate(studentSectionDetailsProvider);
    ref.invalidate(availableCoursesProvider);
    ref.invalidate(studentProgressProvider);
    ref.invalidate(studentQuizAssignmentsProvider);
    return true;
  }

  /// Leave the current section curriculum
  Future<void> leaveSection() async {
    final studentId = _getStudentId();
    if (studentId == null) return;
    await DatabaseHelper().leaveSectionForStudent(studentId);
    ref.read(authProvider.notifier).clearUserSection();
    await _loadCourses();
    ref.invalidate(studentSectionDetailsProvider);
    ref.invalidate(availableCoursesProvider);
    ref.invalidate(studentProgressProvider);
    ref.invalidate(studentQuizAssignmentsProvider);
  }

  Future<void> enrollCourse(int subjectId) async {
    final studentId = _getStudentId();
    if (studentId == null) return;
    await DatabaseHelper().enrollSubject(studentId, subjectId);
    await _loadCourses();
    ref.invalidate(availableCoursesProvider);
    ref.invalidate(studentProgressProvider);
  }

  Future<void> unenrollCourse(int subjectId) async {
    final studentId = _getStudentId();
    if (studentId == null) return;
    await DatabaseHelper().unenrollSubject(studentId, subjectId);
    await _loadCourses();
    ref.invalidate(availableCoursesProvider);
    ref.invalidate(studentProgressProvider);
  }
}

// --- Available Courses for Student ---
final availableCoursesProvider =
    NotifierProvider<AvailableCoursesNotifier, List<Map<String, dynamic>>>(() {
      return AvailableCoursesNotifier();
    });

class AvailableCoursesNotifier extends Notifier<List<Map<String, dynamic>>> {
  @override
  List<Map<String, dynamic>> build() {
    ref.watch(authProvider);
    _loadAvailable();
    return [];
  }

  String? _getStudentId() {
    final user = ref.read(authProvider);
    return user?.id;
  }

  Future<void> _loadAvailable() async {
    final studentId = _getStudentId();
    if (studentId == null) {
      if (ref.mounted) state = [];
      return;
    }
    final results = await DatabaseHelper().getAvailableSubjects(studentId);
    if (!ref.mounted) return;
    state = results;
  }

  Future<void> reload() async {
    await _loadAvailable();
  }
}

// --- Student Progress Summary ---
final studentProgressProvider =
    NotifierProvider<StudentProgressNotifier, Map<String, dynamic>>(() {
      return StudentProgressNotifier();
    });

class StudentProgressNotifier extends Notifier<Map<String, dynamic>> {
  @override
  Map<String, dynamic> build() {
    ref.watch(authProvider);
    loadProgress();
    return {
      'activeCourses': 0,
      'completed': 0,
      'total': 0,
      'pending': 0,
      'average': 0.0,
      'best': 0.0,
      'totalAttempts': 0,
      'passedAttempts': 0,
    };
  }

  String? _getStudentId() {
    final user = ref.read(authProvider);
    return user?.id;
  }

  Future<void> loadProgress({int? subjectId}) async {
    final studentId = _getStudentId();
    if (studentId == null) {
      if (ref.mounted) {
        state = {
          'activeCourses': 0,
          'completed': 0,
          'total': 0,
          'pending': 0,
          'average': 0.0,
          'best': 0.0,
          'totalAttempts': 0,
          'passedAttempts': 0,
        };
      }
      return;
    }
    final summary = await DatabaseHelper().getStudentProgressSummary(
      studentId,
      subjectId: subjectId,
    );
    if (!ref.mounted) return;
    state = summary;
  }
}

// --- Student 4-Tier Analytics Provider ---
final studentFourTierAnalyticsProvider =
    NotifierProvider<StudentFourTierAnalyticsNotifier, Map<String, dynamic>>(() {
  return StudentFourTierAnalyticsNotifier();
});

class StudentFourTierAnalyticsNotifier extends Notifier<Map<String, dynamic>> {
  @override
  Map<String, dynamic> build() {
    final user = ref.watch(authProvider);
    if (user != null && user.id.isNotEmpty) {
      Future.microtask(() => loadAnalytics(user.id, user.section));
    }
    return _buildDefaultState();
  }

  Map<String, dynamic> _buildDefaultState() {
    return {
      'activeCourses': 0,
      'totalLos': 0,
      'completedLos': 0,
      'loCompletionRate': 0,
      'totalAttempts': 0,
      'passedAttempts': 0,
      'passRate': 0,
      'avgScore': 0,
      'totalSubmissions': 0,
      'onTimeSubmissions': 0,
      'lateSubmissions': 0,
      'avgSubmissionScore': 0,
      'subjectAttainments': <Map<String, dynamic>>[],
      'weakestSubject': null,
      'strongestSubject': null,
      'bloomsProfile': <Map<String, dynamic>>[
        {'label': 'Remember', 'value': 0.0},
        {'label': 'Understand', 'value': 0.0},
        {'label': 'Apply', 'value': 0.0},
        {'label': 'Analyze', 'value': 0.0},
        {'label': 'Evaluate', 'value': 0.0},
        {'label': 'Create', 'value': 0.0},
      ],
      'rapidAttemptCount': 0,
      'projectedScore': 0,
      'gradeLetter': 'N/A',
      'riskLevel': 'No Data',
      'trajectoryPoints': <Map<String, dynamic>>[],
      'recommendations': <Map<String, dynamic>>[],
    };
  }

  Future<void> loadAnalytics([String? studentId, String? section]) async {
    final uid = studentId ?? ref.read(authProvider)?.id;
    if (uid == null || uid.isEmpty) return;
    final sec = section ?? ref.read(authProvider)?.section?.trim();
    if (sec != null && sec.isNotEmpty) {
      try {
        await DatabaseHelper().ensureStudentEnrolledInSectionSubjects(uid, sec);
      } catch (_) {}
    }
    final data = await DatabaseHelper().getStudentFourTierAnalytics(uid);
    if (!ref.mounted) return;
    state = data;
  }
}

// --- Student Quiz Assignments (Active / Pending Quizzes) ---
final studentQuizAssignmentsProvider =
    NotifierProvider<
      StudentQuizAssignmentsNotifier,
      List<Map<String, dynamic>>
    >(() {
      return StudentQuizAssignmentsNotifier();
    });

class StudentQuizAssignmentsNotifier
    extends Notifier<List<Map<String, dynamic>>> {
  int? _activeSubjectFilter;

  @override
  List<Map<String, dynamic>> build() {
    ref.watch(authProvider);
    loadAssignedQuizzes();
    return [];
  }

  String? _getStudentId() {
    final user = ref.read(authProvider);
    return user?.id;
  }

  Future<void> loadAssignedQuizzes({int? subjectId}) async {
    _activeSubjectFilter = subjectId;
    final studentId = _getStudentId();
    if (studentId == null) {
      if (ref.mounted) state = [];
      return;
    }
    final results = await DatabaseHelper().getAssignedQuizzesForStudent(
      studentId,
      subjectId: subjectId,
    );
    if (!ref.mounted) return;
    state = results;
  }

  Future<void> reload() async =>
      loadAssignedQuizzes(subjectId: _activeSubjectFilter);
}

// --- Student Quiz Attempts & History ---
final studentQuizAttemptsProvider =
    NotifierProvider<StudentQuizAttemptsNotifier, List<Map<String, dynamic>>>(
      () {
        return StudentQuizAttemptsNotifier();
      },
    );

class StudentQuizAttemptsNotifier extends Notifier<List<Map<String, dynamic>>> {
  int? _activeSubjectFilter;

  @override
  List<Map<String, dynamic>> build() {
    ref.watch(authProvider);
    loadAttempts();
    return [];
  }

  String? _getStudentId() {
    final user = ref.read(authProvider);
    return user?.id;
  }

  Future<void> loadAttempts({int? subjectId}) async {
    _activeSubjectFilter = subjectId;
    final studentId = _getStudentId();
    if (studentId == null) {
      if (ref.mounted) state = [];
      return;
    }
    final results = await DatabaseHelper().getStudentQuizAttempts(
      studentId,
      subjectId: subjectId,
    );
    if (!ref.mounted) return;
    state = results;
  }

  Future<void> resetQuizAttempt({
    required int quizId,
    String? targetStudentId,
    int? loId,
    int? subjectId,
  }) async {
    final user = ref.read(authProvider);
    if (user == null ||
        (user.role != 'teacher' &&
            user.role != 'admin' &&
            user.role != 'super_admin')) {
      throw Exception(
        'Only instructors or administrators are permitted to reset quiz attempts.',
      );
    }

    final studentId =
        (targetStudentId != null && targetStudentId.trim().isNotEmpty)
            ? targetStudentId.trim()
            : _getStudentId();
    if (studentId == null || studentId == user.id) {
      throw ArgumentError(
        'targetStudentId is required when resetting a student quiz attempt.',
      );
    }

    if (quizId > 0) {
      await DatabaseHelper().resetStudentQuizAttempt(
        quizId: quizId,
        studentId: studentId,
      );
    } else if (loId != null && loId > 0) {
      await DatabaseHelper().resetStudentLoQuizAttempt(
        loId: loId,
        studentId: studentId,
      );
    }

    if (!ref.mounted) return;
    await loadAttempts(subjectId: _activeSubjectFilter);
    if (!ref.mounted) return;
    ref.invalidate(studentQuizAssignmentsProvider);
    ref.invalidate(studentCoursesProvider);
    ref.invalidate(studentProgressProvider);
    ref.invalidate(studentFourTierAnalyticsProvider);
    ref.invalidate(teacherScoresProvider);
    ref.invalidate(teacherDashboardProvider);
    ref.invalidate(adminAnalyticsProvider);
    if (quizId > 0) {
      ref.invalidate(quizRosterProvider(quizId));
    }
    if (subjectId != null && subjectId > 0) {
      ref.invalidate(subjectQuizzesProvider(subjectId));
    }
  }

  Future<void> recordAttemptWithValidation({
    required int loId,
    int? quizId,
    required int subjectId,
    required int score,
    required int totalQuestions,
    required double percentage,
    required bool isPassed,
    int durationSeconds = 0,
    Map<int, String>? selectedAnswers,
  }) async {
    final studentId = _getStudentId();
    if (studentId == null) return;

    // Validate quiz attempt - check if student already completed
    if (quizId != null && quizId > 0) {
      final canAttempt = await DatabaseHelper().hasStudentCompletedQuiz(
        studentId: studentId,
        quizId: quizId,
      );
      if (!canAttempt) {
        throw Exception(
          'You have already completed this quiz. Contact your teacher for a reset if needed.',
        );
      }
    } else if (loId > 0) {
      final canAttempt = await DatabaseHelper().hasStudentCompletedLoQuiz(
        studentId: studentId,
        loId: loId,
      );
      if (!canAttempt) {
        throw Exception(
          'You have already completed this assessment. Contact your teacher for a reset if needed.',
        );
      }
    }

    await DatabaseHelper().recordQuizAttempt(
      studentId: studentId,
      loId: loId,
      quizId: quizId,
      subjectId: subjectId,
      score: score,
      totalQuestions: totalQuestions,
      percentage: percentage,
      isPassed: isPassed,
      durationSeconds: durationSeconds,
      selectedAnswers: selectedAnswers,
    );

    // Notify student of completed quiz
    ref
        .read(notificationsProvider.notifier)
        .addNotification(
          userId: studentId,
          type: 'quiz',
          title: isPassed ? 'Quiz Passed! 🎉' : 'Quiz Submitted',
          message:
              'You scored $score / $totalQuestions (${percentage.toStringAsFixed(0)}%) on your quiz.',
          targetRoute: '/student/history',
          relatedId: quizId?.toString(),
          showBanner: true,
        );

    await loadAttempts(subjectId: _activeSubjectFilter);
    if (!ref.mounted) return;
    ref.invalidate(studentQuizAssignmentsProvider);
    ref.invalidate(studentCoursesProvider);
    ref.invalidate(studentProgressProvider);
    ref.invalidate(studentFourTierAnalyticsProvider);
    ref.invalidate(teacherScoresProvider);
    ref.invalidate(teacherDashboardProvider);
    ref.invalidate(adminAnalyticsProvider);
    if (quizId != null && quizId > 0) {
      ref.invalidate(quizRosterProvider(quizId));
      ref.invalidate(quizItemAnalysisProvider(quizId));
    }
    ref.invalidate(teacherQuizzesForAnalysisProvider);
    if (subjectId > 0) {
      ref.invalidate(subjectQuizzesProvider(subjectId));
    }
  }

  Future<void> recordAttempt({
    required int loId,
    int? quizId,
    required int subjectId,
    required int score,
    required int totalQuestions,
    required double percentage,
    required bool isPassed,
    int durationSeconds = 0,
    Map<int, String>? selectedAnswers,
  }) async {
    final studentId = _getStudentId();
    if (studentId == null) return;

    // Legacy method - direct record attempt without validation
    await DatabaseHelper().recordQuizAttempt(
      studentId: studentId,
      loId: loId,
      quizId: quizId,
      subjectId: subjectId,
      score: score,
      totalQuestions: totalQuestions,
      percentage: percentage,
      isPassed: isPassed,
      durationSeconds: durationSeconds,
      selectedAnswers: selectedAnswers,
    );

    // Notify student of completed quiz
    ref
        .read(notificationsProvider.notifier)
        .addNotification(
          userId: studentId,
          type: 'quiz',
          title: isPassed ? 'Quiz Passed! 🎉' : 'Quiz Submitted',
          message:
              'You scored $score / $totalQuestions (${percentage.toStringAsFixed(0)}%) on your quiz.',
          targetRoute: '/student/history',
          relatedId: quizId?.toString(),
          showBanner: true,
        );

    await loadAttempts(subjectId: _activeSubjectFilter);
    if (!ref.mounted) return;
    ref.invalidate(studentQuizAssignmentsProvider);
    ref.invalidate(studentCoursesProvider);
    ref.invalidate(studentProgressProvider);
    ref.invalidate(studentFourTierAnalyticsProvider);
    ref.invalidate(teacherScoresProvider);
    ref.invalidate(teacherDashboardProvider);
    ref.invalidate(adminAnalyticsProvider);
    if (quizId != null && quizId > 0) {
      ref.invalidate(quizRosterProvider(quizId));
      ref.invalidate(quizItemAnalysisProvider(quizId));
    }
    ref.invalidate(teacherQuizzesForAnalysisProvider);
    if (subjectId > 0) {
      ref.invalidate(subjectQuizzesProvider(subjectId));
    }
  }
}

// --- Teacher Scores Provider ---
final teacherScoresProvider =
    NotifierProvider<TeacherScoresNotifier, List<Map<String, dynamic>>>(() {
      return TeacherScoresNotifier();
    });

class TeacherScoresNotifier extends Notifier<List<Map<String, dynamic>>> {
  String _selectedSection = 'All Sections';
  String _searchQuery = '';
  String? _schoolId;

  @override
  List<Map<String, dynamic>> build() {
    _schoolId =
        ref.watch(activeAdminCampusProvider) ??
        ref.watch(authProvider)?.schoolId;
    loadScores();
    return [];
  }

  Future<void> loadScores({
    String? section,
    String? query,
    String? schoolId,
    bool forceRefresh = false,
  }) async {
    if (section != null) _selectedSection = section;
    if (query != null) _searchQuery = query;
    final targetSchool =
        schoolId ??
        _schoolId ??
        ref.read(activeAdminCampusProvider) ??
        ref.read(authProvider)?.schoolId;

    AppCacheManager.instance.invalidatePrefix('teacher_scores_');
    try {
      if (kIsWeb || forceRefresh) {
        await FirestoreService().syncCloudUsersToLocal(force: true);
        await FirestoreService().syncCloudSubjectsToLocal(force: true);
      }
      await DatabaseHelper().syncCloudQuizzesToLocal(
        force: forceRefresh || kIsWeb,
      );
    } catch (_) {}

    final cacheKey =
        'teacher_scores_${targetSchool}_${_selectedSection}_$_searchQuery';
    final results = await AppCacheManager.instance.getOrFetch(
      cacheKey,
      () => DatabaseHelper().getAllQuizScores(
        section: _selectedSection,
        query: _searchQuery,
        schoolId: targetSchool,
      ),
      ttl: const Duration(minutes: 2),
      forceRefresh: true,
    );
    if (!ref.mounted) return;
    state = results;
  }
}

// --- Specific LO Quiz Provider ---
final loQuizProvider = FutureProvider.family<Map<String, dynamic>?, int>((
  ref,
  loId,
) async {
  return await DatabaseHelper().getLoQuiz(loId);
});
