import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/components/user_avatar_widget.dart';

class StudentProfileScreen extends StatefulWidget {
  final Map<String, dynamic> student;
  final String sectionName;

  const StudentProfileScreen({
    super.key,
    required this.student,
    required this.sectionName,
  });

  @override
  State<StudentProfileScreen> createState() => _StudentProfileScreenState();
}

class _StudentProfileScreenState extends State<StudentProfileScreen> {
  bool _isLoading = true;
  int _masteredLos = 0;
  int _totalLos = 0;
  int _uploadCount = 0;
  int _quizAttemptCount = 0;
  int _violationCount = 0;
  List<Map<String, dynamic>> _subjects = [];

  @override
  void initState() {
    super.initState();
    _loadStudentMetrics();
  }

  Future<void> _loadStudentMetrics() async {
    final studentId = widget.student['id']?.toString() ?? '';
    if (studentId.isEmpty) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    try {
      final dbHelper = DatabaseHelper();
      final db = await dbHelper.database;
      final courses = await dbHelper.getEnrolledSubjects(studentId);
      final attempts = await db.query(
        'quiz_attempts',
        where: 'student_id = ?',
        whereArgs: [studentId],
      );
      final uploads = await db.query(
        'assignment_submissions',
        where: 'student_id = ?',
        whereArgs: [studentId],
      );

      int mastered = 0;
      int total = 0;
      int violations = 0;
      final subjectStats = <Map<String, dynamic>>[];

      for (final c in courses) {
        final subjId = c['id'];
        final los = await db.query(
          'learning_outcomes',
          where: 'subject_id = ?',
          whereArgs: [subjId],
        );
        total += los.length;
        final loIds = los.map((l) => l['id']).toSet();

        final subjAttempts = attempts.where((a) {
          final aSubj = a['subject_id']?.toString();
          return aSubj == subjId?.toString();
        }).toList();

        double avg = 0;
        if (subjAttempts.isNotEmpty) {
          double sum = 0;
          for (final a in subjAttempts) {
            final pct =
                (a['score_percentage'] as num?)?.toDouble() ??
                (((a['total_items'] as num?)?.toDouble() ?? 0) > 0
                    ? (((a['score'] as num?)?.toDouble() ?? 0) /
                              ((a['total_items'] as num?)?.toDouble() ?? 1)) *
                          100.0
                    : 0.0);
            sum += pct;
          }
          avg = sum / subjAttempts.length;
          if (avg >= 75.0) {
            mastered += loIds.length;
          }
        }

        subjectStats.add({
          'name': c['name']?.toString() ?? 'Subject',
          'code': c['code']?.toString() ?? '',
          'attempts': subjAttempts.length,
          'avgScore': avg,
        });
      }

      for (final a in attempts) {
        violations += (a['tab_switches'] as num?)?.toInt() ?? 0;
      }

      if (mounted) {
        setState(() {
          _subjects = subjectStats;
          _masteredLos = mastered;
          _totalLos = total;
          _uploadCount = uploads.length;
          _quizAttemptCount = attempts.length;
          _violationCount = violations;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _confirmAndResetPassword() async {
    final studentId = widget.student['id']?.toString() ?? '';
    final studentName = widget.student['name']?.toString() ?? 'Student';
    if (studentId.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset Student Password'),
        content: Text(
          'Generate a new temporary password for $studentName? They will be prompted to change it on next sign-in.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset Password'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final rng = Random.secure();
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final tempPass =
        'AIRA-${List.generate(6, (_) => chars[rng.nextInt(chars.length)]).join()}';

    try {
      final db = await DatabaseHelper().database;
      final salt = DatabaseHelper.generateSalt();
      await db.update(
        'users',
        {
          'password': DatabaseHelper.hashPassword(tempPass, salt),
          'password_salt': salt,
          'must_change_password': 1,
        },
        where: 'id = ?',
        whereArgs: [studentId],
      );

      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Temporary Password Created'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('New temporary password for $studentName:'),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.primarySoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  tempPass,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: AppTheme.primary,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: tempPass));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Temporary password copied')),
                );
              },
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: const Text('Copy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to reset password: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final student = widget.student;
    final name = student['name']?.toString() ?? 'Student';
    final email = student['email']?.toString() ?? '';
    final grade = student['grade']?.toString() ?? 'Unassigned';
    final masteryPct = _totalLos > 0
        ? ((_masteredLos / _totalLos) * 100).round()
        : 0;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(name),
        backgroundColor: Theme.of(context).colorScheme.surface,
        elevation: 0,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Profile Card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Column(
                  children: [
                    UserAvatarWidget(
                      imageSource:
                          (student['profile_image'] ?? student['profileImage'])
                              as String?,
                      fallbackInitial: (name.isNotEmpty ? name[0] : 'S')
                          .toUpperCase(),
                      size: 80,
                      backgroundColor: const Color(0xFF63B3ED),
                      textColor: Colors.white,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      email,
                      style: TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.primarySoft,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.school_outlined,
                                size: 14,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                grade,
                                style: TextStyle(
                                  color: AppTheme.primary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.primarySoft,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.book_outlined,
                                size: 14,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                widget.sectionName,
                                style: TextStyle(
                                  color: AppTheme.primary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Divider(color: AppTheme.border),
                    const SizedBox(height: 16),
                    Text(
                      _isLoading
                          ? 'Loading competency progress...'
                          : 'Overall: $_masteredLos/$_totalLos LOs ($masteryPct%)',
                      style: TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _buildStatItem('${_subjects.length}', 'Subjects'),
                        _buildDivider(),
                        _buildStatItem('$_uploadCount', 'Uploads'),
                        _buildDivider(),
                        _buildStatItem('$_quizAttemptCount', 'Quiz Attempts'),
                        _buildDivider(),
                        _buildStatItem('$_violationCount', 'Violations'),
                      ],
                    ),
                    const SizedBox(height: 24),
                    OutlinedButton.icon(
                      onPressed: _confirmAndResetPassword,
                      icon: const Icon(Icons.vpn_key_outlined, size: 16),
                      label: const Text('Reset Password'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.primary,
                        side: BorderSide(color: AppTheme.primarySoft),
                        backgroundColor: AppTheme.primarySoft.withValues(
                          alpha: 0.1,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),

              // Subjects & Scores
              Text(
                'Subjects & Scores',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.text,
                ),
              ),
              const SizedBox(height: 16),
              if (_isLoading)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (_subjects.isEmpty)
                Center(
                  child: Column(
                    children: [
                      const SizedBox(height: 32),
                      Icon(
                        Icons.menu_book_outlined,
                        size: 48,
                        color: AppTheme.textSecondary.withValues(alpha: 0.5),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'No subjects enrolled',
                        style: TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                )
              else
                ..._subjects.map((s) {
                  final avg = (s['avgScore'] as num?)?.toDouble() ?? 0.0;
                  final attempts = (s['attempts'] as num?)?.toInt() ?? 0;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.menu_book_rounded,
                          size: 20,
                          color: AppTheme.primary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s['name']?.toString() ?? 'Subject',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.text,
                                  fontSize: 14,
                                ),
                              ),
                              Text(
                                attempts == 0
                                    ? 'No quiz attempts yet'
                                    : '$attempts ${attempts == 1 ? 'attempt' : 'attempts'}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: attempts == 0
                                ? AppTheme.border.withValues(alpha: 0.35)
                                : (avg >= 75
                                      ? AppTheme.success.withValues(alpha: 0.14)
                                      : AppTheme.danger.withValues(
                                          alpha: 0.14,
                                        )),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            attempts == 0 ? '—' : '${avg.toStringAsFixed(0)}%',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: attempts == 0
                                  ? AppTheme.textSecondary
                                  : (avg >= 75
                                        ? AppTheme.success
                                        : AppTheme.danger),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatItem(String value, String label) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: AppTheme.text,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(fontSize: 10, color: AppTheme.textSecondary),
        ),
      ],
    );
  }

  Widget _buildDivider() {
    return Container(height: 30, width: 1, color: AppTheme.border);
  }
}
