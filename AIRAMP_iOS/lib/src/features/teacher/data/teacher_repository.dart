import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/database/firestore_service.dart';
import '../../../core/utils/cache_manager.dart';
import '../../admin/data/admin_repository.dart';
import '../../auth/application/auth_provider.dart';
import '../domain/item_analysis_model.dart';

// Teacher Dashboard Stats
final teacherDashboardProvider = NotifierProvider<TeacherDashboardNotifier, Map<String, dynamic>>(() {
  return TeacherDashboardNotifier();
});

class TeacherDashboardNotifier extends Notifier<Map<String, dynamic>> {
  String? _section;
  String? _studentId;
  String? _lastTeacherId;

  String? get currentSection => _section;
  String? get currentStudentId => _studentId;

  @override
  Map<String, dynamic> build() {
    final user = ref.watch(authProvider);
    if (user?.id != _lastTeacherId) {
      _section = null;
      _studentId = null;
      _lastTeacherId = user?.id;
    }
    if (user != null && user.id.isNotEmpty) {
      Future.microtask(() => _load());
    }
    return {};
  }

  String? _getTeacherId() {
    final user = ref.read(authProvider);
    return user?.id;
  }

  Future<void> _load({String? section, String? studentId, bool forceRefresh = false}) async {
    if (section != null) _section = section;
    if (studentId != null) _studentId = studentId;

    final teacherId = _getTeacherId();
    if (teacherId == null) {
      if (ref.mounted) state = {};
      return;
    }

    try {
      await Future.wait([
        DatabaseHelper().syncCloudQuizzesToLocal(force: forceRefresh || kIsWeb),
        DatabaseHelper().syncCloudSubmissionsToLocal(force: forceRefresh || kIsWeb),
        DatabaseHelper().syncCloudAssignmentsToLocal(force: forceRefresh || kIsWeb),
      ]);
    } catch (_) {}

    final sFilter = (_section == null ||
            _section == 'All' ||
            _section == 'All Handled Sections' ||
            _section == 'All Sections')
        ? null
        : _section;
    final stFilter = (_studentId == null ||
            _studentId == 'All' ||
            _studentId == 'All Students')
        ? null
        : _studentId;

    final cacheKey = 'teacher_dashboard_${teacherId}_${sFilter ?? "all"}_${stFilter ?? "all"}';
    final stats = await AppCacheManager.instance.getOrFetch(
      cacheKey,
      () => DatabaseHelper().getTeacherDashboardStats(
        teacherId,
        section: sFilter,
        studentId: stFilter,
      ),
      ttl: const Duration(minutes: 2),
      forceRefresh: forceRefresh,
    );
    if (!ref.mounted) return;
    state = stats;
  }

  Future<void> reload({String? section, String? studentId, bool resetFilters = false}) async {
    if (resetFilters) {
      _section = null;
      _studentId = null;
    }
    AppCacheManager.instance.invalidatePrefix('teacher_dashboard_');
    ref.invalidate(teacherHandledSectionsProvider);
    ref.invalidate(teacherHandledSectionsDetailsProvider);
    await _load(section: section, studentId: studentId, forceRefresh: true);
  }
}

// Teacher Students
class TeacherStudentsLoadingNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  @override
  set state(bool val) => super.state = val;
}

final isTeacherStudentsLoadingProvider =
    NotifierProvider<TeacherStudentsLoadingNotifier, bool>(() {
  return TeacherStudentsLoadingNotifier();
});

final teacherStudentsProvider = NotifierProvider<TeacherStudentsNotifier, List<Map<String, dynamic>>>(() {
  return TeacherStudentsNotifier();
});

class TeacherStudentsNotifier extends Notifier<List<Map<String, dynamic>>> {
  @override
  List<Map<String, dynamic>> build() {
    final user = ref.watch(authProvider);
    if (user != null && user.id.isNotEmpty) {
      Future.microtask(() => _load());
    }
    return [];
  }

  String? _getTeacherId() {
    final user = ref.read(authProvider);
    return user?.id;
  }

  Future<void> _load({String? section, String? query, bool forceRefresh = false}) async {
    final teacherId = _getTeacherId();
    if (teacherId == null) {
      if (ref.mounted) state = [];
      return;
    }
    Future.microtask(() {
      if (ref.mounted) {
        ref.read(isTeacherStudentsLoadingProvider.notifier).state = true;
      }
    });
    try {
      final cacheKey = 'teacher_students_${teacherId}_${section ?? "all"}_${query ?? ""}';
      final results = await AppCacheManager.instance.getOrFetch(
        cacheKey,
        () => DatabaseHelper().getStudentsForTeacher(teacherId, section: section, query: query),
        ttl: const Duration(minutes: 2),
        forceRefresh: forceRefresh,
      );
      if (!ref.mounted) return;
      state = results;
    } finally {
      if (ref.mounted) {
        ref.read(isTeacherStudentsLoadingProvider.notifier).state = false;
      }
    }
  }

  Future<void> reload({String? section, String? query}) async {
    AppCacheManager.instance.invalidatePrefix('teacher_students_');
    await _load(section: section, query: query, forceRefresh: true);
  }
}

// Teacher Subjects
final teacherSubjectsProvider = NotifierProvider<TeacherSubjectsNotifier, List<Map<String, dynamic>>>(() {
  return TeacherSubjectsNotifier();
});

class TeacherSubjectsNotifier extends Notifier<List<Map<String, dynamic>>> {
  @override
  List<Map<String, dynamic>> build() {
    final user = ref.watch(authProvider);
    if (user != null && user.id.isNotEmpty) {
      Future.microtask(() => _load());
    }
    return [];
  }

  String? _getTeacherId() {
    final user = ref.read(authProvider);
    return user?.id;
  }

  Future<void> _load() async {
    final teacherId = _getTeacherId();
    if (teacherId == null) {
      if (ref.mounted) state = [];
      return;
    }
    if (kIsWeb) {
      try {
        await FirestoreService().syncCloudSubjectsToLocal(force: true);
      } catch (_) {}
    }
    final results = await DatabaseHelper().getSubjectsForTeacher(teacherId);
    if (!ref.mounted) return;
    state = results;
  }

  Future<void> reload() async => _load();

  Future<Map<String, dynamic>?> getSubjectById(int id) async {
    final teacherId = _getTeacherId();
    if (teacherId == null) return null;
    if (kIsWeb) {
      try {
        await FirestoreService().syncCloudSubjectsToLocal(force: true);
      } catch (_) {}
    }
    final db = await DatabaseHelper().database;
    final results = await db
        .query('subjects', where: 'id = ? AND teacher_id = ?', whereArgs: [id, teacherId]);
    if (results.isNotEmpty) return results.first;
    final fallback = await db.query('subjects', where: 'id = ?', whereArgs: [id]);
    if (fallback.isNotEmpty) return fallback.first;
    return null;
  }
}

// Subject Quizzes Provider
final subjectQuizzesProvider = FutureProvider.family<List<Map<String, dynamic>>, int>((ref, subjectId) async {
  try {
    await DatabaseHelper().syncCloudQuizzesToLocal(force: true);
  } catch (e) {
    debugPrint('[subjectQuizzesProvider] syncCloudQuizzesToLocal note: $e');
  }
  return await DatabaseHelper().getQuizzesForSubject(subjectId);
});

// Quiz Roster Provider
final quizRosterProvider = FutureProvider.family<List<Map<String, dynamic>>, int>((ref, quizId) async {
  try {
    await DatabaseHelper().syncCloudQuizzesToLocal(force: true);
  } catch (e) {
    debugPrint('[quizRosterProvider] syncCloudQuizzesToLocal note: $e');
  }
  return await DatabaseHelper().getQuizAssignmentRoster(quizId);
});

// Teacher Handled Sections Provider
final teacherHandledSectionsProvider = FutureProvider<List<String>>((ref) async {
  final user = ref.watch(authProvider);
  final teacherId = user?.id;
  if (teacherId == null) return [];
  final sections = await DatabaseHelper().getSectionsForTeacher(teacherId);
  if (sections.isNotEmpty) return sections;

  // Resilient fallback: use section names from handled sections details
  final details = await DatabaseHelper().getHandledSectionsWithDetails(teacherId);
  final detailNames = details
      .map((d) => d['name']?.toString().trim() ?? '')
      .where((n) => n.isNotEmpty)
      .toSet()
      .toList();
  if (detailNames.isNotEmpty) return detailNames;

  return await DatabaseHelper().getAvailableSectionsList();
});

// Teacher Handled Sections For Specific Subject Provider
final subjectHandledSectionsProvider = FutureProvider.family<List<String>, int?>((ref, subjectId) async {
  if (subjectId != null && subjectId > 0) {
    final subjectSections = await DatabaseHelper().getSectionsForSubject(subjectId);
    if (subjectSections.isNotEmpty) {
      return subjectSections;
    }
  }
  // Fallback to all sections for teacher if subject has no enrolled sections yet
  final user = ref.watch(authProvider);
  final teacherId = user?.id;
  if (teacherId == null) return [];
  return await DatabaseHelper().getSectionsForTeacher(teacherId);
});

// Teacher Handled Sections Details Provider (counts, subjects, rooms)
final teacherHandledSectionsDetailsProvider = FutureProvider<List<Map<String, dynamic>>>((ref) async {
  final user = ref.watch(authProvider);
  final teacherId = user?.id;
  if (teacherId == null) return [];
  return await DatabaseHelper().getHandledSectionsWithDetails(teacherId);
});

// Teacher Announcements Provider
final teacherAnnouncementsProvider = NotifierProvider<TeacherAnnouncementsNotifier, List<Map<String, dynamic>>>(() {
  return TeacherAnnouncementsNotifier();
});

class TeacherAnnouncementsNotifier extends Notifier<List<Map<String, dynamic>>> {
  String _selectedSection = 'All Handled Sections';
  String? _lastTeacherId;
  String get selectedSection => _selectedSection;

  @override
  List<Map<String, dynamic>> build() {
    final user = ref.watch(authProvider);
    if (user?.id != _lastTeacherId) {
      _selectedSection = 'All Handled Sections';
      _lastTeacherId = user?.id;
    }
    if (user != null && user.id.isNotEmpty) {
      Future.microtask(() => _load());
    }
    return [];
  }

  String? _getTeacherId() {
    final user = ref.read(authProvider);
    return user?.id;
  }

  Future<void> _load({String? sectionFilter}) async {
    if (sectionFilter != null) {
      _selectedSection = sectionFilter;
    }
    final teacherId = _getTeacherId();
    if (teacherId == null) {
      if (ref.mounted) state = [];
      return;
    }
    final results = await DatabaseHelper().getAnnouncementsForTeacher(
      teacherId,
      section: _selectedSection,
    );
    if (!ref.mounted) return;
    state = results;
  }

  Future<void> reload({String? sectionFilter}) async => _load(sectionFilter: sectionFilter);

  Future<int> createAnnouncement({
    required String title,
    required String message,
    required String priority,
    required String targetSection,
    String targetAudience = 'students',
  }) async {
    final user = ref.read(authProvider);
    if (user == null || user.id.isEmpty) {
      throw StateError('You must be logged in as a teacher to post announcements.');
    }
    final teacherId = user.id;
    final teacherName = user.fullName;

    final db = await DatabaseHelper().database;
    final id = await db.insert('announcements', {
      'title': title.trim(),
      'message': message.trim(),
      'priority': priority.toLowerCase(),
      'target_audience': targetAudience.toLowerCase(),
      'section': targetSection,
      'author_id': teacherId,
      'author_name': teacherName,
      'author_role': 'teacher',
      'created_at': DateTime.now().toIso8601String(),
    });

    ref.invalidate(announcementsProvider);
    await _load();
    return id;
  }

  Future<void> updateAnnouncement(int id, Map<String, dynamic> data) async {
    final db = await DatabaseHelper().database;
    await db.update('announcements', data, where: 'id = ?', whereArgs: [id]);
    ref.invalidate(announcementsProvider);
    await _load();
  }

  Future<void> deleteAnnouncement(int id) async {
    final db = await DatabaseHelper().database;
    await db.delete('announcements', where: 'id = ?', whereArgs: [id]);
    ref.invalidate(announcementsProvider);
    await _load();
  }
}

// --- Item Analysis Providers ---

/// Returns quizzes available for Item Analysis (optionally filtered by subject)
final teacherQuizzesForAnalysisProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, int?>((ref, subjectId) async {
  try {
    await DatabaseHelper().syncCloudQuizzesToLocal(force: true);
  } catch (e) {
    debugPrint('[teacherQuizzesForAnalysisProvider] syncCloudQuizzesToLocal note: $e');
  }
  final user = ref.watch(authProvider);
  final teacherId = user?.role == 'teacher' ? user?.id : null;
  return await DatabaseHelper().getQuizzesAvailableForAnalysis(
    teacherId: teacherId,
    subjectId: subjectId,
  );
});

/// Computes psychometric Item Analysis for a specified quiz
final quizItemAnalysisProvider = FutureProvider.autoDispose.family<ItemAnalysisReport, int>((ref, quizId) async {
  return await DatabaseHelper().calculateQuizItemAnalysis(quizId);
});

// --- Competency Mastery Heatmap Providers ---

class CompetencyHeatmapParams {
  final String? teacherId;
  final int? subjectId;
  final String? section;
  final String? studentId;

  const CompetencyHeatmapParams({
    this.teacherId,
    this.subjectId,
    this.section,
    this.studentId,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CompetencyHeatmapParams &&
          runtimeType == other.runtimeType &&
          teacherId == other.teacherId &&
          subjectId == other.subjectId &&
          section == other.section &&
          studentId == other.studentId;

  @override
  int get hashCode =>
      teacherId.hashCode ^
      subjectId.hashCode ^
      section.hashCode ^
      studentId.hashCode;
}

final competencyHeatmapProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, CompetencyHeatmapParams>((ref, params) async {
  return await DatabaseHelper().getCompetencyMasteryHeatmapData(
    teacherId: params.teacherId,
    subjectId: params.subjectId,
    section: params.section,
    studentId: params.studentId,
  );
});




