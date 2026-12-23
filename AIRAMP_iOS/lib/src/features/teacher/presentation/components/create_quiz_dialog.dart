import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/animations/app_transitions.dart';
import '../../../../core/components/app_toast.dart';
import '../../../../core/database/database_helper.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/services/session_draft_service.dart';
import '../../../auth/application/auth_provider.dart';
import '../../../student/data/student_repository.dart';
import '../../data/teacher_repository.dart';
import '../../../../core/components/user_avatar_widget.dart';
import 'quiz_parser.dart';

class CreateQuizDialog extends ConsumerStatefulWidget {
  final int? initialSubjectId;
  final String subjectName;
  final int? quizId; // For editing existing quizzes

  const CreateQuizDialog({
    super.key,
    int? subjectId,
    int? initialSubjectId,
    required this.subjectName,
    this.quizId,
  }) : initialSubjectId = initialSubjectId ?? subjectId;

  @override
  ConsumerState<CreateQuizDialog> createState() => _CreateQuizDialogState();
}

class _CreateQuizDialogState extends ConsumerState<CreateQuizDialog> {
  int _currentStep = 0; // 0: Details, 1: Questions, 2: Students Assignment

  // Step 1: Details
  final _titleController = TextEditingController();
  final _descController = TextEditingController();
  int _timeLimitMinutes = 15;
  int _passingScore = 75;
  DateTime? _scheduleStart;
  DateTime? _scheduleEnd;
  String _quizStatus = 'published'; // 'published' or 'draft'

  String _formatDateTimeDisplay(DateTime dt) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final m = months[dt.month - 1];
    final d = dt.day.toString().padLeft(2, '0');
    final y = dt.year;
    final h = dt.hour == 0 ? 12 : (dt.hour > 12 ? dt.hour - 12 : dt.hour);
    final min = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour >= 12 ? 'PM' : 'AM';
    return '$m $d, $y at $h:$min $ampm';
  }

  Future<DateTime?> _pickDateTime({
    required BuildContext context,
    DateTime? initialDateTime,
    required DateTime firstDate,
    required DateTime lastDate,
  }) async {
    final base = initialDateTime ?? DateTime.now();
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: base.isBefore(firstDate) ? firstDate : base,
      firstDate: firstDate,
      lastDate: lastDate,
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: ColorScheme.dark(
            primary: AppTheme.primary,
            onPrimary: Colors.black,
            surface: AppTheme.surface,
            onSurface: AppTheme.text,
          ),
        ),
        child: child!,
      ),
    );

    if (pickedDate == null || !context.mounted) return null;

    final initialTime = initialDateTime != null
        ? TimeOfDay(hour: initialDateTime.hour, minute: initialDateTime.minute)
        : TimeOfDay(hour: DateTime.now().hour, minute: 0);

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: initialTime,
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: ColorScheme.dark(
            primary: AppTheme.primary,
            onPrimary: Colors.black,
            surface: AppTheme.surface,
            onSurface: AppTheme.text,
          ),
        ),
        child: child!,
      ),
    );

    final time = pickedTime ?? initialTime;
    return DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      time.hour,
      time.minute,
    );
  }

  // Step 2: Questions
  int _questionInputMode = 0; // 0: Bulk Paste / Upload, 1: Manual
  final _bulkTextController = TextEditingController();
  List<ParsedQuestion> _parsedQuestions = [];
  List<String> _parserErrors = [];

  // Manual Question
  final _qTextController = TextEditingController();
  final _optAController = TextEditingController();
  final _optBController = TextEditingController();
  final _optCController = TextEditingController();
  final _optDController = TextEditingController();
  String _manualCorrectOption = 'A';

  // Step 3: Students & Bulk Assignment
  List<Map<String, dynamic>> _availableStudents = [];
  final Set<String> _selectedStudentIds = {};
  bool _loadingStudents = true;
  String _activeSectionFilter = 'All Sections';
  List<String> _sections = ['All Sections'];
  String _studentSearchQuery = '';
  int _subjectId = 0;

  bool _isSubmitting = false;
  final SessionDraftDisposer _draftDisposer = SessionDraftDisposer();

  String get _formId => 'teacher_create_quiz_${widget.initialSubjectId ?? 0}';

  @override
  void initState() {
    super.initState();
    if (widget.initialSubjectId != null) {
      _subjectId = widget.initialSubjectId!;
    }
    // Load existing quiz data if editing
    if (widget.quizId != null) {
      _loadExistingQuiz();
    } else {
      _draftDisposer.add(_titleController.bindSessionDraft(formId: _formId, fieldKey: 'title'));
      _draftDisposer.add(_descController.bindSessionDraft(formId: _formId, fieldKey: 'desc'));
      _draftDisposer.add(_bulkTextController.bindSessionDraft(formId: _formId, fieldKey: 'bulk_text'));
      _draftDisposer.add(_qTextController.bindSessionDraft(formId: _formId, fieldKey: 'q_text'));
      _draftDisposer.add(_optAController.bindSessionDraft(formId: _formId, fieldKey: 'opt_a'));
      _draftDisposer.add(_optBController.bindSessionDraft(formId: _formId, fieldKey: 'opt_b'));
      _draftDisposer.add(_optCController.bindSessionDraft(formId: _formId, fieldKey: 'opt_c'));
      _draftDisposer.add(_optDController.bindSessionDraft(formId: _formId, fieldKey: 'opt_d'));

      _loadStudents();
      _initSampleBulkText();
    }
  }

  Future<void> _loadExistingQuiz() async {
    final quizData = await DatabaseHelper().getQuizForEditing(widget.quizId!);
    if (quizData != null && mounted) {
      final qSubjectId = quizData['subject_id'];
      if (qSubjectId is int && qSubjectId > 0) {
        _subjectId = qSubjectId;
      }
      setState(() {
        // Load quiz details into controllers
        _titleController.text = quizData['title']?.toString() ?? '';
        _descController.text = quizData['description']?.toString() ?? '';
        _timeLimitMinutes = (quizData['time_limit_minutes'] as int?) ?? 15;
        _passingScore = (quizData['passing_score'] as num?)?.toInt() ?? 75;
        _quizStatus = (quizData['status']?.toString() ?? 'published');
        _scheduleStart = quizData['schedule_start'] != null
            ? DateTime.tryParse(quizData['schedule_start'].toString())
            : null;
        _scheduleEnd = quizData['schedule_end'] != null
            ? DateTime.tryParse(quizData['schedule_end'].toString())
            : (quizData['due_date'] != null ? DateTime.tryParse(quizData['due_date'].toString()) : null);

        // Load questions from database
        final questions = quizData['questions'] as List<dynamic>? ?? [];
        _parsedQuestions = questions.map((q) => ParsedQuestion.fromJson(q)).toList();

        // Load assigned student IDs for selection
        final assignedIds = quizData['assigned_student_ids'] as List<dynamic>? ?? [];
        _selectedStudentIds.addAll(assignedIds.map((id) => id.toString()));

        // Update bulk text controller with existing questions
        _updateBulkTextFromQuestions();
      });
    }
    await _loadStudents();
  }

  void _updateBulkTextFromQuestions() {
    final text = _parsedQuestions.map((q) {
      return '${q.questionText}\nA) ${q.optionA}\nB) ${q.optionB}\nC) ${q.optionC}\nD) ${q.optionD}\nAnswer: ${q.correctOption}';
    }).join('\n\n');
    _bulkTextController.text = text;
  }

  void _initSampleBulkText() {
    if (_bulkTextController.text.trim().isNotEmpty) {
      _parseBulkQuestions(notify: false);
    }
  }

  Future<void> _loadStudents() async {
    try {
      final students = await DatabaseHelper().getStudentsForSubjectOrAll(_subjectId);
      final secSet = <String>{'All Sections'};
      for (final s in students) {
        final sec = s['section']?.toString();
        if (sec != null && sec.isNotEmpty) {
          secSet.add(sec);
        }
      }

      if (mounted) {
        setState(() {
          _availableStudents = students;
          _sections = secSet.toList();
          // If editing an existing quiz, preserve current selection;
          // if no students were previously selected, select all available students by default
          if (widget.quizId == null || _selectedStudentIds.isEmpty) {
            _selectedStudentIds.addAll(
              students.map((s) => s['id']?.toString() ?? '').where((id) => id.isNotEmpty),
            );
          }
          _loadingStudents = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadingStudents = false;
        });
      }
    }
  }

  void _parseBulkQuestions({bool notify = true}) {
    final res = QuizParser.parse(_bulkTextController.text);
    if (notify && mounted) {
      setState(() {
        _parsedQuestions = res.questions;
        _parserErrors = res.errors;
      });
    } else {
      _parsedQuestions = res.questions;
      _parserErrors = res.errors;
    }
  }

  void _addManualQuestion() {
    final qText = _qTextController.text.trim();
    final a = _optAController.text.trim();
    final b = _optBController.text.trim();
    final c = _optCController.text.trim();
    final d = _optDController.text.trim();

    if (qText.isEmpty || a.isEmpty || b.isEmpty || c.isEmpty || d.isEmpty) {
      AppToast.showWarning(context, 'Please fill out question text and all 4 options');
      return;
    }

    setState(() {
      _parsedQuestions.add(ParsedQuestion(
        questionText: qText,
        optionA: a,
        optionB: b,
        optionC: c,
        optionD: d,
        correctOption: _manualCorrectOption,
      ));
      _qTextController.clear();
      _optAController.clear();
      _optBController.clear();
      _optCController.clear();
      _optDController.clear();
      _manualCorrectOption = 'A';
    });

    AppToast.showSuccess(context, 'Added question #${_parsedQuestions.length}');
  }

  Future<void> _submitQuiz() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _currentStep = 0);
      AppToast.showWarning(context, 'Please provide a quiz title');
      return;
    }

    if (_parsedQuestions.isEmpty) {
      setState(() => _currentStep = 1);
      AppToast.showWarning(context, 'Please add at least one question');
      return;
    }

    if (_selectedStudentIds.isEmpty) {
      setState(() => _currentStep = 2);
      AppToast.showWarning(context, 'Please select at least one student to assign the quiz');
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final user = ref.read(authProvider);
      if (user == null || user.id.isEmpty) {
        setState(() => _isSubmitting = false);
        AppToast.showError(context, 'You must be logged in as a teacher to create quizzes.');
        return;
      }
      final teacherId = user.id;
      final teacherName = user.fullName;
      final effectiveDueDate = (_scheduleEnd ?? _scheduleStart ?? DateTime.now().add(const Duration(days: 7))).toIso8601String();

      if (widget.quizId != null) {
        // Update existing quiz
        await DatabaseHelper().updateQuiz(
          quizId: widget.quizId!,
          title: title,
          description: _descController.text.trim(),
          subjectId: _subjectId,
          timeLimitMinutes: _timeLimitMinutes,
          passingScore: _passingScore,
          status: _quizStatus,
          dueDate: effectiveDueDate,
          scheduleStart: _scheduleStart?.toIso8601String(),
          scheduleEnd: _scheduleEnd?.toIso8601String(),
          questions: _parsedQuestions.map((q) => q.toMap()).toList(),
        );

        // Update assignments
        await DatabaseHelper().updateQuizAssignments(
          quizId: widget.quizId!,
          studentIds: _selectedStudentIds.toList(),
          dueDate: effectiveDueDate,
        );

        ref.invalidate(subjectQuizzesProvider(_subjectId));
        ref.invalidate(teacherDashboardProvider);
        ref.invalidate(studentQuizAssignmentsProvider);
        ref.invalidate(studentQuizAttemptsProvider);
        ref.invalidate(studentCoursesProvider);
        ref.invalidate(studentProgressProvider);

        if (mounted) {
          AppToast.showSuccess(context, 'Quiz "$title" updated successfully!');
          Navigator.pop(context, true);
        }
      } else {
        // Create new quiz
        final quizId = await DatabaseHelper().createQuiz(
          title: title,
          description: _descController.text.trim(),
          subjectId: _subjectId,
          teacherId: teacherId,
          teacherName: teacherName,
          timeLimitMinutes: _timeLimitMinutes,
          passingScore: _passingScore,
          dueDate: effectiveDueDate,
          scheduleStart: _scheduleStart?.toIso8601String(),
          scheduleEnd: _scheduleEnd?.toIso8601String(),
          status: _quizStatus,
          questions: _parsedQuestions.map((q) => q.toMap()).toList(),
        );

        final assignedCount = await DatabaseHelper().assignQuizToStudents(
          quizId: quizId,
          studentIds: _selectedStudentIds.toList(),
          dueDate: effectiveDueDate,
        );

        ref.invalidate(subjectQuizzesProvider(_subjectId));
        ref.invalidate(teacherDashboardProvider);
        ref.invalidate(studentQuizAssignmentsProvider);
        ref.invalidate(studentQuizAttemptsProvider);

        SessionDraftService.instance.clearForm(_formId);

        if (mounted) {
          AppToast.showSuccess(context, 'Quiz "$title" created and assigned to $assignedCount students!');
          Navigator.pop(context, true);
        }
      }
    } catch (e) {
      debugPrint('Error saving quiz: $e');
      if (mounted) {
        String msg = e.toString().replaceFirst("Exception: ", "");
        if (msg.contains('DatabaseException') || msg.contains('SQLITE_ERROR')) {
          msg = 'Unable to save quiz. Please verify your inputs and try again.';
        } else if (msg.contains('DioException') || msg.contains('429') || msg.contains('RESOURCE_EXHAUSTED')) {
          msg = 'Cloud server is temporarily busy. Your quiz has been saved locally.';
        }
        AppToast.showError(context, msg);
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  void dispose() {
    _draftDisposer.dispose();
    _titleController.dispose();
    _descController.dispose();
    _bulkTextController.dispose();
    _qTextController.dispose();
    _optAController.dispose();
    _optBController.dispose();
    _optCController.dispose();
    _optDController.dispose();
    super.dispose();
  }

  bool get _hasUnsavedChanges {
    final title = _titleController.text.trim();
    final desc = _descController.text.trim();
    final manualQ = _qTextController.text.trim();
    if (title.isNotEmpty || desc.isNotEmpty || manualQ.isNotEmpty) {
      return true;
    }
    return false;
  }

  Future<void> _handleCancel() async {
    if (_isSubmitting) return;
    if (!_hasUnsavedChanges) {
      Navigator.of(context).pop();
      return;
    }
    final shouldDiscard = await AppModalTransitions.confirmDiscardChanges(
      context: context,
      title: 'Discard Quiz Draft?',
      message: 'You have unsaved changes to this quiz. Are you sure you want to discard them?',
    );
    if (shouldDiscard && mounted) {
      SessionDraftService.instance.clearForm(_formId);
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(themeProvider);

    return PopScope(
      canPop: !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final shouldDiscard = await AppModalTransitions.confirmDiscardChanges(
          context: context,
          title: 'Discard Quiz Draft?',
          message: 'You have unsaved changes to this quiz. Are you sure you want to discard them?',
        );
        if (shouldDiscard && context.mounted) {
          SessionDraftService.instance.clearForm(_formId);
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          backgroundColor: AppTheme.surface,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Close',
            onPressed: _handleCancel,
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Create & Assign Quiz',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppTheme.text),
              ),
              Text(
                widget.subjectName,
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
            ],
          ),
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 800),
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  children: [
                    // Stepper Indicator
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      child: Row(
                        children: [
                          _buildStepPill(0, '1. Details'),
                          const SizedBox(width: 8),
                          _buildStepPill(1, '2. Questions (${_parsedQuestions.length})'),
                          const SizedBox(width: 8),
                          _buildStepPill(2, '3. Assign (${_selectedStudentIds.length})'),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: AppTheme.border),

                    // Body content per step
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        child: _buildCurrentStepView(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: AppTheme.surface,
            border: Border(top: BorderSide(color: AppTheme.border)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                offset: const Offset(0, -2),
                blurRadius: 6,
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (_currentStep > 0)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.text,
                        side: BorderSide(color: AppTheme.border),
                      ),
                      onPressed: () => setState(() => _currentStep--),
                      icon: const Icon(Icons.arrow_back, size: 16),
                      label: const Text('Back'),
                    )
                  else
                    TextButton(
                      onPressed: _handleCancel,
                      child: Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
                    ),
                  Row(
                    children: [
                      if (_currentStep < 2)
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primary,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                            minimumSize: const Size(0, 44),
                          ),
                          onPressed: () {
                            if (_currentStep == 0 && _titleController.text.trim().isEmpty) {
                              AppToast.showWarning(context, 'Please enter a quiz title');
                              return;
                            }
                            if (_currentStep == 0 && _scheduleStart != null && _scheduleEnd != null && _scheduleEnd!.isBefore(_scheduleStart!)) {
                              AppToast.showWarning(context, 'End time must be after start time (e.g. 9:00 AM to 10:00 AM)');
                              return;
                            }
                            if (_currentStep == 1 && _parsedQuestions.isEmpty) {
                              AppToast.showWarning(context, 'Please add at least one question');
                              return;
                            }
                            setState(() => _currentStep++);
                          },
                          icon: const Icon(Icons.arrow_forward, size: 16),
                          label: const Text('Next Step', style: TextStyle(fontWeight: FontWeight.bold)),
                        )
                      else
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primary,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                            minimumSize: const Size(0, 44),
                          ),
                          onPressed: _isSubmitting ? null : _submitQuiz,
                          icon: _isSubmitting
                              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.check, size: 18),
                          label: Text(
                            _isSubmitting
                                ? 'Saving...'
                                : _quizStatus == 'draft'
                                    ? 'Save Draft (${_selectedStudentIds.length})'
                                    : 'Publish & Assign (${_selectedStudentIds.length})',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStepPill(int index, String label) {
    final isActive = _currentStep == index;
    final isDone = _currentStep > index;

    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _currentStep = index),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            color: isActive
                ? AppTheme.primary
                : (isDone ? AppTheme.primary.withValues(alpha: 0.15) : AppTheme.surface),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isActive ? AppTheme.primary : AppTheme.border,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: isActive ? Colors.black : (isDone ? AppTheme.primary : AppTheme.textSecondary),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentStepView() {
    try {
      switch (_currentStep) {
        case 0:
          return _buildStep1Details();
        case 1:
          return _buildStep2Questions();
        case 2:
          return _buildStep3Students();
        default:
          return const SizedBox.shrink();
      }
    } catch (e, stack) {
      debugPrint('Error rendering step $_currentStep: $e\n$stack');
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: AppTheme.error, size: 36),
              const SizedBox(height: 8),
              Text('Unable to display step content', style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text('$e', style: TextStyle(color: AppTheme.textMuted, fontSize: 12), textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    }
  }

  // --- STEP 1: Quiz Details ---
  Widget _buildStep1Details() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Quiz Title', style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.text, fontSize: 13)),
          const SizedBox(height: 6),
          TextField(
            controller: _titleController,
            maxLength: 80,
            style: TextStyle(color: AppTheme.text, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'e.g., CS101: Midterm Knowledge Check',
              hintStyle: TextStyle(color: AppTheme.textMuted),
              filled: true,
              fillColor: AppTheme.surface,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AppTheme.border)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AppTheme.border)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AppTheme.primary, width: 1.5)),
            ),
          ),
          const SizedBox(height: 14),

          Text('Description (Optional)', style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.text, fontSize: 13)),
          const SizedBox(height: 6),
          TextField(
            controller: _descController,
            maxLength: 500,
            maxLines: 2,
            style: TextStyle(color: AppTheme.text, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Instructions, topics covered, or notes for students...',
              hintStyle: TextStyle(color: AppTheme.textMuted),
              filled: true,
              fillColor: AppTheme.surface,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AppTheme.border)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AppTheme.border)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AppTheme.primary, width: 1.5)),
            ),
          ),
          const SizedBox(height: 16),

          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Time Limit (Minutes)', style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.text, fontSize: 13)),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<int>(
                      isExpanded: true,
                      initialValue: _timeLimitMinutes,
                      dropdownColor: AppTheme.surface,
                      style: TextStyle(color: AppTheme.text, fontSize: 13),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: AppTheme.surface,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AppTheme.border)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AppTheme.border)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AppTheme.primary, width: 1.5)),
                      ),
                      items: const [
                        DropdownMenuItem(value: 0, child: Text('No Limit', overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 5, child: Text('5 Minutes', overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 10, child: Text('10 Minutes', overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 15, child: Text('15 Minutes', overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 20, child: Text('20 Minutes', overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 30, child: Text('30 Minutes', overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 45, child: Text('45 Minutes', overflow: TextOverflow.ellipsis)),
                        DropdownMenuItem(value: 60, child: Text('60 Minutes', overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (val) {
                        if (val != null) setState(() => _timeLimitMinutes = val);
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text('Passing Score', style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.text, fontSize: 13)),
                        const SizedBox(width: 6),
                        Icon(Icons.lock, size: 13, color: AppTheme.textMuted),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceElevated,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.verified_outlined, size: 16, color: AppTheme.primary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '$_passingScore% (Fixed Standard)',
                              style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.bold, fontSize: 12),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppTheme.primary.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'LOCKED',
                              style: TextStyle(color: AppTheme.primary, fontWeight: FontWeight.w800, fontSize: 8.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // 2 SET TIME: Start Time & End Time
          Row(
            children: [
              Icon(Icons.access_time_filled, size: 16, color: AppTheme.primary),
              const SizedBox(width: 8),
              Text(
                'Quiz Schedule (Start & End Time)',
                style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.text, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Set the exact start time and end time when students are allowed to take the quiz.',
            style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
          ),
          const SizedBox(height: 12),

          // SET 1: Quiz Start Time & Date (Time need to start)
          Text('1. Quiz Start (Date & Time)', style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.text, fontSize: 13)),
          const SizedBox(height: 6),
          InkWell(
            onTap: () async {
              final picked = await _pickDateTime(
                context: context,
                initialDateTime: _scheduleStart ?? DateTime.now(),
                firstDate: DateTime.now().subtract(const Duration(days: 1)),
                lastDate: DateTime.now().add(const Duration(days: 365)),
              );
              if (picked != null) {
                setState(() => _scheduleStart = picked);
              }
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.play_circle_outline, size: 20, color: AppTheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _scheduleStart != null
                              ? 'Starts: ${_formatDateTimeDisplay(_scheduleStart!)}'
                              : 'Select Start Date & Time (e.g. 9:00 AM)',
                          style: TextStyle(
                            color: _scheduleStart != null ? AppTheme.text : AppTheme.textMuted,
                            fontWeight: _scheduleStart != null ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                        Text(
                          _scheduleStart != null
                              ? 'Tap to change start date & time'
                              : 'Tap to set when quiz opens for students',
                          style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  if (_scheduleStart != null)
                    GestureDetector(
                      onTap: () => setState(() => _scheduleStart = null),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.close, size: 18, color: AppTheme.textMuted),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // SET 2: Quiz End Time & Date (Time until it ends the quiz)
          Text('2. Quiz End (Date & Time)', style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.text, fontSize: 13)),
          const SizedBox(height: 6),
          InkWell(
            onTap: () async {
              final picked = await _pickDateTime(
                context: context,
                initialDateTime: _scheduleEnd ?? (_scheduleStart?.add(const Duration(hours: 1)) ?? DateTime.now().add(const Duration(hours: 1))),
                firstDate: DateTime.now().subtract(const Duration(days: 1)),
                lastDate: DateTime.now().add(const Duration(days: 365)),
              );
              if (picked != null) {
                setState(() {
                  _scheduleEnd = picked;
                });
              }
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: (_scheduleStart != null && _scheduleEnd != null && _scheduleEnd!.isBefore(_scheduleStart!))
                      ? AppTheme.error
                      : AppTheme.border,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.stop_circle_outlined,
                    size: 20,
                    color: (_scheduleStart != null && _scheduleEnd != null && _scheduleEnd!.isBefore(_scheduleStart!))
                        ? AppTheme.error
                        : AppTheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _scheduleEnd != null
                              ? 'Ends: ${_formatDateTimeDisplay(_scheduleEnd!)}'
                              : 'Select End Date & Time (e.g. 10:00 AM)',
                          style: TextStyle(
                            color: (_scheduleStart != null && _scheduleEnd != null && _scheduleEnd!.isBefore(_scheduleStart!))
                                ? AppTheme.error
                                : (_scheduleEnd != null ? AppTheme.text : AppTheme.textMuted),
                            fontWeight: _scheduleEnd != null ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                        Text(
                          _scheduleEnd != null
                              ? 'Tap to change end date & time'
                              : 'Quiz automatically closes & marks missed after this time',
                          style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  if (_scheduleEnd != null)
                    GestureDetector(
                      onTap: () => setState(() {
                        _scheduleEnd = null;
                      }),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.close, size: 18, color: AppTheme.textMuted),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_scheduleStart != null && _scheduleEnd != null && _scheduleEnd!.isBefore(_scheduleStart!))
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.error.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.error.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  Icon(Icons.warning_amber_rounded, size: 16, color: AppTheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'End time must be after start time (e.g. 9:00 AM to 10:00 AM)',
                      style: TextStyle(color: AppTheme.error, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),

          // Status Selector
          Text('Quiz Status', style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.text, fontSize: 13)),
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _quizStatus,
            dropdownColor: AppTheme.surface,
            style: TextStyle(color: AppTheme.text, fontSize: 13),
            decoration: InputDecoration(
              filled: true,
              fillColor: AppTheme.surface,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              prefixIcon: Icon(
                _quizStatus == 'published' ? Icons.check_circle_outline : Icons.edit_note,
                color: _quizStatus == 'published' ? AppTheme.success : Colors.orange,
              ),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AppTheme.border)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AppTheme.border)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AppTheme.primary, width: 1.5)),
            ),
            items: const [
              DropdownMenuItem(
                value: 'published',
                child: Text(
                  'Published — Active for assigned students',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              DropdownMenuItem(
                value: 'draft',
                child: Text(
                  'Draft — Saved as draft, hidden from students',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
            onChanged: (val) {
              if (val != null) setState(() => _quizStatus = val);
            },
          ),
          const SizedBox(height: 6),
          Text(
            _quizStatus == 'published'
                ? 'Assigned students can view and take this quiz once created in Step 3.'
                : 'Quiz will be saved as draft and kept hidden until you publish it.',
            style: TextStyle(fontSize: 12, color: AppTheme.textMuted),
          ),
        ],
      ),
    );
  }

  // --- STEP 2: Questions (Bulk + Manual) ---
  Widget _buildStep2Questions() {
    return Column(
      children: [
        // Mode Selector
        Container(
          decoration: BoxDecoration(
            color: AppTheme.background,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _questionInputMode = 0),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: _questionInputMode == 0 ? AppTheme.primary : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Bulk Upload / Quick-Paste',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: _questionInputMode == 0 ? Colors.black : AppTheme.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _questionInputMode = 1),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: _questionInputMode == 1 ? AppTheme.primary : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      'Manual Entry (${_parsedQuestions.length})',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: _questionInputMode == 1 ? Colors.black : AppTheme.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        Expanded(
          child: _questionInputMode == 0 ? _buildBulkInputTab() : _buildManualInputTab(),
        ),
      ],
    );
  }

  Widget _buildBulkInputTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Paste questions (Text or JSON)',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.textSecondary),
            ),
            Row(
              children: [
                TextButton(
                  onPressed: _initSampleBulkText,
                  child: Text('Load Sample', style: TextStyle(fontSize: 11, color: AppTheme.primary)),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: const Size(0, 36),
                  ),
                  onPressed: _parseBulkQuestions,
                  icon: const Icon(Icons.sync, size: 14),
                  label: const Text('Parse & Preview', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 6),
        Expanded(
          flex: 3,
          child: TextField(
            controller: _bulkTextController,
            maxLength: 25000,
            maxLines: null,
            expands: true,
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            decoration: InputDecoration(
              hintText: '1. What is...\nA) ...\nB) ...\nC) ...\nD) ...\nAnswer: A',
              filled: true,
              fillColor: AppTheme.background,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AppTheme.border)),
            ),
            onChanged: (_) => _parseBulkQuestions(),
          ),
        ),
        const SizedBox(height: 8),

        // Status / Preview badge
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _parsedQuestions.isNotEmpty ? AppTheme.success.withValues(alpha: 0.15) : AppTheme.border,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${_parsedQuestions.length} valid questions ready',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: _parsedQuestions.isNotEmpty ? AppTheme.success : AppTheme.textSecondary,
                ),
              ),
            ),
            if (_parserErrors.isNotEmpty) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.error.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${_parserErrors.length} format warning(s)',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.error),
                ),
              ),
            ],
          ],
        ),
        if (_parserErrors.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            _parserErrors.first,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10, color: AppTheme.error),
          ),
        ],
      ],
    );
  }

  Widget _buildManualInputTab() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _qTextController,
            maxLength: 500,
            decoration: InputDecoration(
              labelText: 'Question Text',
              filled: true,
              fillColor: AppTheme.background,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _optAController,
            maxLength: 120,
            buildCounter: (context, {required currentLength, required isFocused, maxLength}) => null,
            decoration: InputDecoration(
              labelText: 'Option A',
              counterText: '',
              filled: true,
              fillColor: AppTheme.background,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _optBController,
            maxLength: 120,
            buildCounter: (context, {required currentLength, required isFocused, maxLength}) => null,
            decoration: InputDecoration(
              labelText: 'Option B',
              counterText: '',
              filled: true,
              fillColor: AppTheme.background,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _optCController,
            maxLength: 120,
            buildCounter: (context, {required currentLength, required isFocused, maxLength}) => null,
            decoration: InputDecoration(
              labelText: 'Option C',
              counterText: '',
              filled: true,
              fillColor: AppTheme.background,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _optDController,
            maxLength: 120,
            buildCounter: (context, {required currentLength, required isFocused, maxLength}) => null,
            decoration: InputDecoration(
              labelText: 'Option D',
              counterText: '',
              filled: true,
              fillColor: AppTheme.background,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
          const SizedBox(height: 8),

          Row(
            children: [
              Text('Correct Answer:', style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.text, fontSize: 12)),
              const SizedBox(width: 8),
              ...['A', 'B', 'C', 'D'].map((letter) {
                final isSel = _manualCorrectOption == letter;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(letter),
                    selected: isSel,
                    selectedColor: AppTheme.primary,
                    labelStyle: TextStyle(color: isSel ? Colors.black : AppTheme.text),
                    onSelected: (_) => setState(() => _manualCorrectOption = letter),
                  ),
                );
              }),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.black,
                minimumSize: const Size(0, 40),
              ),
              onPressed: _addManualQuestion,
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Add Question'),
            ),
          ),
          const Divider(height: 20),

          // List of current questions
          if (_parsedQuestions.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text('No questions added yet.', style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
              ),
            )
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _parsedQuestions.length,
              itemBuilder: (context, i) {
                final q = _parsedQuestions[i];
                return Card(
                  color: AppTheme.background,
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    title: Text('${i + 1}. ${q.questionText}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    subtitle: Text('Correct: Option ${q.correctOption}', style: TextStyle(color: AppTheme.primary, fontSize: 11)),
                    trailing: IconButton(
                      icon: Icon(Icons.delete_outline, color: AppTheme.error, size: 18),
                      onPressed: () {
                        setState(() => _parsedQuestions.removeAt(i));
                      },
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  // --- STEP 3: Student Selection & Bulk Choosing ---
  Widget _buildStep3Students() {
    if (_loadingStudents) {
      return Center(child: CircularProgressIndicator(color: AppTheme.primary));
    }

    if (_availableStudents.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.people_outline, size: 48, color: AppTheme.textMuted),
              const SizedBox(height: 12),
              Text(
                'No students found',
                style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 6),
              Text(
                'No students are currently registered in this subject or system.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.black,
                  minimumSize: const Size(0, 44),
                ),
                onPressed: () {
                  setState(() => _loadingStudents = true);
                  _loadStudents();
                },
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Reload Students'),
              ),
            ],
          ),
        ),
      );
    }

    // Filter students by section and search query
    final filtered = _activeSectionFilter == 'All Sections'
        ? _availableStudents
        : _availableStudents.where((s) => s['section'] == _activeSectionFilter).toList();

    // Apply name search filter
    final searchedStudents = _studentSearchQuery.isEmpty
        ? filtered
        : filtered.where((s) {
            final name = s['full_name']?.toString().toLowerCase() ?? '';
            final email = s['email']?.toString().toLowerCase() ?? '';
            final query = _studentSearchQuery.toLowerCase();
            return name.contains(query) || email.contains(query);
          }).toList();

    final allFilteredSelected = filtered.isNotEmpty && filtered.every((s) => _selectedStudentIds.contains(s['id']));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Bulk Select Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppTheme.background,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppTheme.border),
          ),
          child: Row(
            children: [
              Checkbox(
                value: allFilteredSelected,
                activeColor: AppTheme.primary,
                checkColor: Colors.black,
                tristate: true,
                onChanged: (val) {
                  setState(() {
                    if (allFilteredSelected) {
                      // Deselect all filtered
                      for (final s in filtered) {
                        final id = s['id']?.toString();
                        if (id != null) _selectedStudentIds.remove(id);
                      }
                    } else {
                      // Select all filtered
                      for (final s in filtered) {
                        final id = s['id']?.toString();
                        if (id != null && id.isNotEmpty) _selectedStudentIds.add(id);
                      }
                    }
                  });
                },
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Select All (${filtered.length} students)',
                      style: TextStyle(fontWeight: FontWeight.bold, color: AppTheme.text, fontSize: 13),
                    ),
                    Text(
                      '${_selectedStudentIds.length} of ${searchedStudents.length} shown selected',
                      style: TextStyle(fontSize: 11, color: AppTheme.primary),
                    ),
                  ],
                ),
              ),
              // Fast Bulk Action Button
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: AppTheme.primary),
                onPressed: () {
                  setState(() {
                    if (_selectedStudentIds.length == searchedStudents.length) {
                      _selectedStudentIds.clear();
                    } else {
                      _selectedStudentIds.clear();
                      _selectedStudentIds.addAll(
                        searchedStudents.map((s) => s['id']?.toString() ?? '').where((id) => id.isNotEmpty),
                      );
                    }
                  });
                },
                icon: Icon(
                  _selectedStudentIds.length == searchedStudents.length ? Icons.clear_all : Icons.done_all,
                  size: 16,
                ),
                label: Text(
                  _selectedStudentIds.length == _availableStudents.length ? 'Clear All' : 'Select All Students',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Student Name Search
        TextField(
          maxLength: 60,
          buildCounter: (context, {required currentLength, required isFocused, maxLength}) => null,
          onChanged: (val) => setState(() => _studentSearchQuery = val),
          style: TextStyle(color: AppTheme.text, fontSize: 13),
          decoration: InputDecoration(
            hintText: 'Search students by name or email...',
            hintStyle: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            counterText: '',
            prefixIcon: Icon(Icons.search, size: 18, color: AppTheme.textMuted),
            filled: true,
            fillColor: AppTheme.background,
            contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AppTheme.border)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AppTheme.border)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AppTheme.primary, width: 1.5)),
          ),
        ),
        const SizedBox(height: 8),

        // Section Filter Chips
        if (_sections.length > 1)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _sections.map((sec) {
                final isSelected = _activeSectionFilter == sec;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: Text(sec),
                    selected: isSelected,
                    selectedColor: AppTheme.primary,
                    labelStyle: TextStyle(
                      color: isSelected ? Colors.black : AppTheme.textSecondary,
                      fontSize: 11,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    ),
                    onSelected: (_) => setState(() => _activeSectionFilter = sec),
                  ),
                );
              }).toList(),
            ),
          ),
        const SizedBox(height: 8),

        // Student checklist
        Expanded(
          child: searchedStudents.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.search_off, size: 48, color: AppTheme.textMuted),
                      const SizedBox(height: 12),
                      Text(
                        _studentSearchQuery.isNotEmpty
                            ? 'No students matching $_studentSearchQuery'
                            : 'No students found in this section.',
                        style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  itemCount: searchedStudents.length,
                  itemBuilder: (context, index) {
                    final s = searchedStudents[index];
                    final sid = s['id']?.toString() ?? '';
                    final isChecked = _selectedStudentIds.contains(sid);
                    final name = s['full_name']?.toString() ?? 'Student';
                    final email = s['email']?.toString() ?? '';
                    final sec = s['section']?.toString() ?? 'No Section';

                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isChecked ? AppTheme.primary.withValues(alpha: 0.4) : AppTheme.border,
                        ),
                      ),
                      child: Material(
                        color: isChecked ? AppTheme.primary.withValues(alpha: 0.08) : AppTheme.background,
                        borderRadius: BorderRadius.circular(8),
                        child: CheckboxListTile(
                          value: isChecked,
                          activeColor: AppTheme.primary,
                          checkColor: Colors.black,
                          dense: true,
                        title: Text(
                          name,
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.text),
                        ),
                        subtitle: Text(
                          '$email · Section: $sec',
                          style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                        ),
                        secondary: UserAvatarWidget(
                          imageSource: (s['profile_image'] ?? s['profileImage']) as String?,
                          fallbackInitial: name.isNotEmpty ? name[0].toUpperCase() : 'S',
                          size: 32,
                          backgroundColor: AppTheme.primary.withValues(alpha: 0.2),
                          textColor: AppTheme.primary,
                        ),
                        onChanged: (bool? val) {
                          setState(() {
                            if (val == true) {
                              _selectedStudentIds.add(sid);
                            } else {
                              _selectedStudentIds.remove(sid);
                            }
                          });
                        },
                      ),
                    ),
                  );
                },
                ),
        ),
      ],
    );
  }
}
