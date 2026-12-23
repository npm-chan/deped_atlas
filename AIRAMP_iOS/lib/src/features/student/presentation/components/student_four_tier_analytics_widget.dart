import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/components/analytics/analytics_components.dart';
import '../../data/student_repository.dart';

class StudentFourTierAnalyticsWidget extends ConsumerStatefulWidget {
  const StudentFourTierAnalyticsWidget({super.key});

  @override
  ConsumerState<StudentFourTierAnalyticsWidget> createState() =>
      _StudentFourTierAnalyticsWidgetState();
}

class _StudentFourTierAnalyticsWidgetState
    extends ConsumerState<StudentFourTierAnalyticsWidget> {
  int _diagnosticView =
      0; // 0: Subject Attainment Lollipop Bars, 1: Cognitive Bloom Radar
  bool _showAllSubjects = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final analytics = ref.watch(studentFourTierAnalyticsProvider);

    final passRate = (analytics['passRate'] as num?)?.toDouble() ?? 0.0;
    final avgScore = (analytics['avgScore'] as num?)?.toDouble() ?? 0.0;
    final totalAttempts = (analytics['totalAttempts'] as num?)?.toInt() ?? 0;
    final passedAttempts = (analytics['passedAttempts'] as num?)?.toInt() ?? 0;
    final totalLos = (analytics['totalLos'] as num?)?.toInt() ?? 0;
    final completedLos = (analytics['completedLos'] as num?)?.toInt() ?? 0;
    final loCompletionRate =
        (analytics['loCompletionRate'] as num?)?.toInt() ??
        (totalLos > 0 ? ((completedLos / totalLos) * 100).round() : 0);
    final onTimeSubs = (analytics['onTimeSubmissions'] as num?)?.toInt() ?? 0;
    final totalSubs = (analytics['totalSubmissions'] as num?)?.toInt() ?? 0;

    final subjectAttainments =
        (analytics['subjectAttainments'] as List<dynamic>?)
            ?.cast<Map<String, dynamic>>() ??
        [];
    final bloomsProfile =
        (analytics['bloomsProfile'] as List<dynamic>?)
            ?.cast<Map<String, dynamic>>() ??
        [];
    final trajectoryPoints =
        (analytics['trajectoryPoints'] as List<dynamic>?)
            ?.cast<Map<String, dynamic>>() ??
        [];
    final rawRecommendations =
        (analytics['recommendations'] as List<dynamic>?)
            ?.cast<Map<String, dynamic>>() ??
        [];

    final projectedScore = (analytics['projectedScore'] as num?)?.toDouble() ?? 0.0;
    final gradeLetter = analytics['gradeLetter'] as String? ??
        (totalAttempts == 0
            ? 'N/A'
            : (projectedScore >= 90
                ? 'A'
                : (projectedScore >= 80
                    ? 'B'
                    : (projectedScore >= 75 ? 'C' : 'D'))));
    final riskLevel = analytics['riskLevel'] as String? ??
        (totalAttempts == 0
            ? 'No Data'
            : (projectedScore >= 75 ? 'Low Risk' : 'High Risk'));

    final surfaceColor = isDark ? AppTheme.darkSurface : Colors.white;
    final borderColor = isDark ? AppTheme.darkBorder : AppTheme.lightBorder;

    // DepEd institutional palette from AppChartPalette
    final tier1Color = AppChartPalette.series1(isDark);
    final tier2Color = AppChartPalette.series2(isDark);
    final tier3Color = AppChartPalette.series4(isDark);
    final tier4Color = AppChartPalette.mastery(isDark);

    final masteryColor = AppChartPalette.mastery(isDark);
    final passingColor = AppChartPalette.passing(isDark);
    final needsReviewColor = AppChartPalette.needsReview(isDark);
    final atRiskColor = AppChartPalette.atRisk(isDark);

    final screenWidth = MediaQuery.of(context).size.width;
    final isCompactScreen = screenWidth < 480;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(isCompactScreen ? 12 : 20),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Header ──
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(isCompactScreen ? 6 : 8),
                decoration: BoxDecoration(
                  color: tier1Color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.insights_rounded,
                  color: tier1Color,
                  size: isCompactScreen ? 18 : 20,
                ),
              ),
              SizedBox(width: isCompactScreen ? 10 : 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'My Learning Progress & Scores',
                      style: TextStyle(
                        fontSize: isCompactScreen ? 14.5 : 16,
                        fontWeight: FontWeight.bold,
                        color: isDark
                            ? AppTheme.darkTextBright
                            : AppTheme.lightTextBright,
                        letterSpacing: -0.2,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Check your quiz scores, subject strengths, expected final grade, and study tips',
                      style: TextStyle(
                        fontSize: isCompactScreen ? 11 : 12,
                        color: isDark
                            ? AppTheme.darkTextSecondary
                            : AppTheme.lightTextSecondary,
                      ),
                      maxLines: isCompactScreen ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: isCompactScreen ? 14 : 20),

          // Student Study Streak & Upcoming Milestone Callout
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: tier1Color.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tier1Color.withValues(alpha: 0.25)),
            ),
            child: Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.local_fire_department_rounded,
                      size: 17,
                      color: needsReviewColor,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        totalAttempts > 0
                            ? '$passedAttempts of $totalAttempts Quizzes Passed'
                            : 'Ready to Learn',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: isDark ? AppTheme.darkTextBright : AppTheme.lightTextBright,
                        ),
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.calendar_month_outlined,
                      size: 15,
                      color: tier1Color,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        totalAttempts > 0
                            ? 'Quiz Average: ${avgScore.round()}% • Projected: ${projectedScore.round()}%'
                            : 'Take your first quiz to track your mastery pace',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // ── 4-Tier Grid ──
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 780;

              // ── TIER 1: DESCRIPTIVE ──
              final tier1Card = _buildTierCard(
                isDark: isDark,
                isWide: isWide,
                tierBadge: 'Step 1: My Record',
                tierColor: tier1Color,
                title: 'How I\'m Doing So Far',
                icon: Icons.history_edu_rounded,
                child: AnalyticsConcentricDonut(
                  outerValue: passRate,
                  innerValue: loCompletionRate.toDouble(),
                  outerColor: tier1Color,
                  innerColor: tier2Color,
                  centerValue: '${passRate.round()}%',
                  centerLabel: 'Overall',
                  size: isWide ? 150 : 105,
                  isDark: isDark,
                  stats: [
                    ConcentricStat(
                      label: 'Quizzes Passed',
                      value: '${passRate.round()}%',
                      color: tier1Color,
                      subtitle: '$passedAttempts of $totalAttempts passed',
                    ),
                    ConcentricStat(
                      label: 'Quiz Average',
                      value: '${avgScore.round()}%',
                      color: tier2Color,
                      subtitle: 'Average quiz score',
                    ),
                    ConcentricStat(
                      label: 'Lessons Done',
                      value: '$completedLos/$totalLos',
                      color: needsReviewColor,
                      subtitle: '$completedLos of $totalLos mastered',
                    ),
                    ConcentricStat(
                      label: 'On-Time Work',
                      value: '$onTimeSubs/${totalSubs > 0 ? totalSubs : 0}',
                      color: masteryColor,
                      subtitle: 'Submitted on time',
                    ),
                  ],
                ),
              );

              // ── TIER 2: DIAGNOSTIC ──
              final lollipopColors = [
                AppChartPalette.series1(isDark),
                AppChartPalette.series2(isDark),
                AppChartPalette.series3(isDark),
                AppChartPalette.series4(isDark),
                AppChartPalette.series5(isDark),
              ];

              final lollipopItems = subjectAttainments
                  .asMap()
                  .entries
                  .map((entry) {
                    final idx = entry.key;
                    final s = entry.value;
                    final name = (s['name'] as String? ?? 'Subject').trim();
                    final code = (s['code'] as String? ?? '').trim();
                    final score =
                        (s['avgScore'] as num?)?.toDouble() ?? 0.0;
                    final color =
                        lollipopColors[idx % lollipopColors.length];
                    final compL = s['completedLos'] ?? 0;
                    final totL = s['totalLos'] ?? 0;
                    final badge = score >= 85
                        ? 'Mastered'
                        : (score >= 75 ? 'Passing' : 'Needs Practice');

                    return LollipopItem(
                      label: code.isNotEmpty ? '$code • $name' : name,
                      subtitle: totL > 0
                          ? '$compL of $totL Lessons completed'
                          : 'No lessons tracked',
                      value: score,
                      color: color,
                      badgeText: badge,
                    );
                  })
                  .toList();

              final radarDims = (bloomsProfile.isNotEmpty
                      ? bloomsProfile
                      : [
                          {'label': 'Recalling Facts', 'value': 0.0},
                          {'label': 'Understanding Lessons', 'value': 0.0},
                          {'label': 'Solving Problems', 'value': 0.0},
                          {'label': 'Connecting Ideas', 'value': 0.0},
                          {'label': 'Checking & Judging', 'value': 0.0},
                          {'label': 'Creative Projects', 'value': 0.0},
                        ])
                  .map((b) {
                    return RadarDimension(
                      label: b['label'] as String? ?? '',
                      value: (b['value'] as num?)?.toDouble() ?? 0.0,
                    );
                  })
                  .toList();

              final tier2Card = _buildTierCard(
                isDark: isDark,
                isWide: isWide,
                tierBadge: 'Step 2: Strengths',
                tierColor: tier2Color,
                title: 'Subject Strengths & Skills Check',
                icon: Icons.troubleshoot_rounded,
                action: Container(
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF1E293B)
                        : const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  padding: const EdgeInsets.all(2),
                  child: Wrap(
                    spacing: 2,
                    runSpacing: 2,
                    children: [
                      InkWell(
                        onTap: () => setState(() => _diagnosticView = 0),
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _diagnosticView == 0
                                ? (isDark
                                      ? const Color(0xFF334155)
                                      : Colors.white)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(4),
                            boxShadow: _diagnosticView == 0
                                ? [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.1,
                                      ),
                                      blurRadius: 2,
                                    ),
                                  ]
                                : null,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.auto_stories_outlined,
                                size: 12,
                                color: _diagnosticView == 0
                                    ? (isDark
                                          ? Colors.white
                                          : AppTheme.lightTextBright)
                                    : (isDark
                                          ? AppTheme.darkTextMuted
                                          : AppTheme.lightTextMuted),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  'Subjects',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                    color: _diagnosticView == 0
                                        ? (isDark
                                              ? Colors.white
                                              : AppTheme.lightTextBright)
                                        : (isDark
                                              ? AppTheme.darkTextMuted
                                              : AppTheme.lightTextMuted),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () => setState(() => _diagnosticView = 1),
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _diagnosticView == 1
                                ? (isDark
                                      ? const Color(0xFF334155)
                                      : Colors.white)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(4),
                            boxShadow: _diagnosticView == 1
                                ? [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.1,
                                      ),
                                      blurRadius: 2,
                                    ),
                                  ]
                                : null,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.psychology_outlined,
                                size: 13,
                                color: _diagnosticView == 1
                                    ? (isDark
                                          ? Colors.white
                                          : AppTheme.lightTextBright)
                                    : (isDark
                                          ? AppTheme.darkTextMuted
                                          : AppTheme.lightTextMuted),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  'Thinking Skills',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                    color: _diagnosticView == 1
                                        ? (isDark
                                              ? Colors.white
                                              : AppTheme.lightTextBright)
                                        : (isDark
                                              ? AppTheme.darkTextMuted
                                              : AppTheme.lightTextMuted),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                child: _diagnosticView == 0
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          AnalyticsLollipopChart(
                            items: _showAllSubjects
                                ? lollipopItems
                                : lollipopItems.take(isWide ? 5 : 3).toList(),
                            maxValue: 100.0,
                            baselineValue: 75.0,
                            baselineLabel: 'Passing Mark (75%)',
                            isDark: isDark,
                          ),
                          if (lollipopItems.length > (isWide ? 5 : 3))
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: () => setState(
                                  () => _showAllSubjects = !_showAllSubjects,
                                ),
                                icon: Icon(
                                  _showAllSubjects
                                      ? Icons.expand_less_rounded
                                      : Icons.expand_more_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  _showAllSubjects
                                      ? 'Show top ${isWide ? 5 : 3}'
                                      : 'All ${lollipopItems.length} subjects',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  minimumSize: const Size(0, 28),
                                ),
                              ),
                            ),
                        ],
                      )
                    : AnalyticsRadarChart(
                        dimensions: radarDims,
                        secondaryDimensions: const [
                          RadarDimension(label: 'Recalling Facts', value: 75.0),
                          RadarDimension(label: 'Understanding Lessons', value: 75.0),
                          RadarDimension(label: 'Solving Problems', value: 75.0),
                          RadarDimension(label: 'Connecting Ideas', value: 75.0),
                          RadarDimension(label: 'Checking & Judging', value: 75.0),
                          RadarDimension(label: 'Creative Projects', value: 75.0),
                        ],
                        size: isWide ? 210 : 160,
                        isDark: isDark,
                        color: tier2Color,
                        secondaryColor: AppChartPalette.benchmarkLine(isDark),
                        showBreakdownList: isWide,
                        primaryLegend: 'My Score',
                        secondaryLegend: 'Passing Mark (75%)',
                      ),
              );

              // ── TIER 3: PREDICTIVE ──
              final trendPoints = trajectoryPoints
                  .map((tp) {
                    return TrendPoint(
                      label: tp['label'] as String? ?? '',
                      value: (tp['value'] as num?)?.toDouble() ?? 0.0,
                    );
                  })
                  .toList();

              final friendlyRiskStatus = totalAttempts == 0
                  ? 'No Data Yet'
                  : (riskLevel.contains('Low')
                      ? 'Safe to Pass'
                      : (riskLevel.contains('Moderate')
                          ? 'Needs Attention'
                          : 'At Risk of Failing'));

              final gaugeColor = totalAttempts == 0
                  ? (isDark ? AppTheme.darkTextMuted : AppTheme.lightTextMuted)
                  : (projectedScore >= 85
                      ? masteryColor
                      : (projectedScore >= 75
                          ? passingColor
                          : (projectedScore >= 60 ? needsReviewColor : atRiskColor)));

              final termOutlookStatus = totalAttempts == 0
                  ? 'No Assessment History'
                  : (projectedScore >= 75
                      ? 'On Track to Pass (75%+)'
                      : 'Needs Improvement (<75%)');

              final termOutlookColor = totalAttempts == 0
                  ? (isDark ? AppTheme.darkTextMuted : AppTheme.lightTextMuted)
                  : (projectedScore >= 75 ? tier1Color : needsReviewColor);

              final tier3Card = _buildTierCard(
                isDark: isDark,
                isWide: isWide,
                tierBadge: 'Step 3: Expected Grade',
                tierColor: tier3Color,
                title: 'Expected Final Grade & Passing Outlook',
                icon: Icons.trending_up_rounded,
                child: isWide
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              AnalyticsGaugeMeter(
                                value: projectedScore,
                                label: 'Expected: $gradeLetter',
                                statusText: friendlyRiskStatus,
                                size: 155,
                                isDark: isDark,
                                customColor: gaugeColor,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: AnalyticsTrendChart(
                                  points: trendPoints,
                                  height: 190,
                                  baselineY: 75.0,
                                  baselineLabel: 'Passing Mark (75%)',
                                  isDark: isDark,
                                  lineColor: tier1Color,
                                  showDots: true,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              _buildMetricChip(
                                isDark,
                                'Expected Grade',
                                totalAttempts == 0
                                    ? 'N/A'
                                    : '${projectedScore.round()}% ($gradeLetter)',
                                gaugeColor,
                              ),
                              _buildMetricChip(
                                isDark,
                                'Passing Status',
                                friendlyRiskStatus,
                                totalAttempts == 0
                                    ? (isDark ? AppTheme.darkTextMuted : AppTheme.lightTextMuted)
                                    : (riskLevel.contains('Low') ? masteryColor : atRiskColor),
                              ),
                              _buildMetricChip(
                                isDark,
                                'Term Outlook',
                                termOutlookStatus,
                                termOutlookColor,
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          _buildMasteryPaceBanner(isDark, projectedScore, tier1Color),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Mobile Layout: Gauge on left, 3 compact metric rows on right
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              AnalyticsGaugeMeter(
                                value: projectedScore,
                                label: 'Expected: $gradeLetter',
                                statusText: friendlyRiskStatus,
                                size: 105,
                                isDark: isDark,
                                customColor: gaugeColor,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    _buildCompactMetricRow(
                                      isDark: isDark,
                                      label: 'Expected Grade',
                                      value: totalAttempts == 0
                                          ? 'N/A'
                                          : '${projectedScore.round()}% ($gradeLetter)',
                                      color: gaugeColor,
                                    ),
                                    const SizedBox(height: 5),
                                    _buildCompactMetricRow(
                                      isDark: isDark,
                                      label: 'Passing Status',
                                      value: friendlyRiskStatus,
                                      color: totalAttempts == 0
                                          ? (isDark ? AppTheme.darkTextMuted : AppTheme.lightTextMuted)
                                          : (riskLevel.contains('Low') ? masteryColor : atRiskColor),
                                    ),
                                    const SizedBox(height: 5),
                                    _buildCompactMetricRow(
                                      isDark: isDark,
                                      label: 'Term Outlook',
                                      value: termOutlookStatus,
                                      color: termOutlookColor,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          // Full-Width Trend Chart: curves have full card width, 0 collision, 0 overflow
                          AnalyticsTrendChart(
                            points: trendPoints,
                            height: 125,
                            baselineY: 75.0,
                            baselineLabel: 'Passing Mark (75%)',
                            isDark: isDark,
                            lineColor: tier1Color,
                            showDots: true,
                          ),
                          const SizedBox(height: 10),
                          _buildMasteryPaceBanner(isDark, projectedScore, tier1Color, isCompact: true),
                        ],
                      ),
              );

              // ── TIER 4: PRESCRIPTIVE ──
              final fallbackDirectives = totalAttempts == 0
                  ? [
                      {
                        'title': 'Start Course Assessments',
                        'description':
                            'Take your first quiz to generate live performance diagnostics and recommendations.',
                        'badge': 'Get Started',
                        'priority': 'critical',
                        'actionLabel': 'View Quizzes',
                        'actionType': 'start_quiz',
                        'icon': Icons.quiz_outlined,
                      },
                      {
                        'title': 'Read Learning Modules',
                        'description':
                            'Explore subject modules and study materials to prepare for class discussions.',
                        'badge': 'Modules',
                        'priority': 'recommended',
                        'actionLabel': 'Open Modules',
                        'actionType': 'open_modules',
                        'icon': Icons.menu_book_outlined,
                      },
                    ]
                  : (projectedScore < 75
                      ? [
                          {
                            'title': 'Urgent: Retake Assessment',
                            'description':
                                'Your average is below the 75% passing threshold. Take the remedial quiz window to lift your standing.',
                            'badge': 'High Priority',
                            'priority': 'critical',
                            'actionLabel': 'Start Retake',
                            'actionType': 'start_quiz',
                            'icon': Icons.assignment_late_outlined,
                          },
                          {
                            'title': 'Review Lesson Flashcards & Modules',
                            'description':
                                'Study the module summary flashcards and review key course concepts.',
                            'badge': 'Flashcards',
                            'priority': 'warning',
                            'actionLabel': 'Open Flashcards',
                            'actionType': 'open_modules',
                            'icon': Icons.menu_book_outlined,
                          },
                          {
                            'title': 'Review Course Materials',
                            'description':
                                'Review lesson summaries and practice questions on your device so you can study anytime.',
                            'badge': 'Study Review',
                            'priority': 'routine',
                            'actionLabel': 'Open Lessons',
                            'actionType': 'open_modules',
                            'icon': Icons.menu_book_outlined,
                          },
                        ]
                      : [
                          {
                            'title': 'Take Pending Quiz',
                            'description':
                                'You have quizzes ready in your class section. Complete them now to raise your expected grade!',
                            'badge': 'Due Soon',
                            'priority': 'critical',
                            'actionLabel': 'Start Quiz',
                            'actionType': 'start_quiz',
                            'icon': Icons.quiz_outlined,
                          },
                          {
                            'title': 'Read Next Lesson Modules',
                            'description':
                                'Advance your lesson topics to prepare for upcoming tests and quarterly exams.',
                            'badge': 'Lessons',
                            'priority': 'recommended',
                            'actionLabel': 'Open Lessons',
                            'actionType': 'open_modules',
                            'icon': Icons.menu_book_outlined,
                          },
                          {
                            'title': 'Review Course Materials',
                            'description':
                                'Review lesson summaries and study flashcards on your device so you can study anytime.',
                            'badge': 'Study Review',
                            'priority': 'routine',
                            'actionLabel': 'Open Lessons',
                            'actionType': 'open_modules',
                            'icon': Icons.menu_book_outlined,
                          },
                        ]);

              final effectiveRecommendations = rawRecommendations.isNotEmpty
                  ? rawRecommendations
                  : fallbackDirectives;

              final tier4Card = _buildTierCard(
                isDark: isDark,
                isWide: isWide,
                tierBadge: 'Step 4: What To Do Next',
                tierColor: tier4Color,
                title: 'Recommended Steps to Improve',
                icon: Icons.lightbulb_outline_rounded,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: effectiveRecommendations.take(3).map((rec) {
                    final priorityStr =
                        rec['priority'] as String? ?? 'recommended';
                    PrescriptionPriority priority = PrescriptionPriority.recommended;
                    if (priorityStr == 'warning') {
                      priority = PrescriptionPriority.warning;
                    } else if (priorityStr == 'critical') {
                      priority = PrescriptionPriority.critical;
                    } else if (priorityStr == 'routine') {
                      priority = PrescriptionPriority.routine;
                    }

                    IconData icon = Icons.lightbulb_outline_rounded;
                    final iconVal = rec['icon'];
                    if (iconVal is IconData) {
                      icon = iconVal;
                    } else if (iconVal is String) {
                      if (iconVal == 'assignment_late_outlined') {
                        icon = Icons.assignment_late_outlined;
                      } else if (iconVal == 'menu_book_outlined') {
                        icon = Icons.menu_book_outlined;
                      } else if (iconVal == 'download_for_offline_outlined') {
                        icon = Icons.download_for_offline_outlined;
                      } else if (iconVal == 'quiz_outlined') {
                        icon = Icons.quiz_outlined;
                      }
                    } else {
                      final type = rec['actionType'] as String?;
                      if (type == 'start_quiz') {
                        icon = Icons.quiz_outlined;
                      } else if (type == 'open_modules' || type == 'open_course') {
                        icon = Icons.menu_book_outlined;
                      } else if (type == 'open_hub') {
                        icon = Icons.download_for_offline_outlined;
                      }
                    }

                    // Clean any stray emojis in title and badge
                    final rawTitle = rec['title'] as String? ?? 'Action Directive';
                    final cleanTitle = rawTitle.replaceAll(RegExp(r'[^\x00-\x7F]+'), '').trim();
                    final rawBadge = rec['badge'] as String? ?? 'Directive';
                    final cleanBadge = rawBadge.replaceAll(RegExp(r'[^\x00-\x7F]+'), '').trim();

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: PrescriptiveActionCard(
                        title: cleanTitle.isNotEmpty ? cleanTitle : rawTitle,
                        description: rec['description'] as String? ?? '',
                        badgeText: cleanBadge.isNotEmpty ? cleanBadge : rawBadge,
                        actionLabel: rec['actionLabel'] as String? ?? 'Open',
                        icon: icon,
                        priority: priority,
                        isDark: isDark,
                        onAction: () {
                          final type = rec['actionType'] as String?;
                          if (type == 'start_quiz') {
                            context.go('/student/quizzes');
                          } else if (type == 'open_course') {
                            final sId = rec['subjectId'];
                            if (sId != null) {
                              context.go('/student/course/$sId');
                            } else {
                              context.go('/student/courses');
                            }
                          } else if (type == 'open_modules' || type == 'open_hub') {
                            context.go('/student/courses');
                          } else {
                            context.go('/student/courses');
                          }
                        },
                      ),
                    );
                  }).toList(),
                ),
              );

              if (isWide) {
                return Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: tier1Card),
                        const SizedBox(width: 16),
                        Expanded(child: tier2Card),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: tier3Card),
                        const SizedBox(width: 16),
                        Expanded(child: tier4Card),
                      ],
                    ),
                  ],
                );
              }

              return Column(
                children: [
                  tier1Card,
                  const SizedBox(height: 14),
                  tier2Card,
                  const SizedBox(height: 14),
                  tier3Card,
                  const SizedBox(height: 14),
                  tier4Card,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTierCard({
    required bool isDark,
    required bool isWide,
    required String tierBadge,
    required Color tierColor,
    required String title,
    required IconData icon,
    Widget? action,
    required Widget child,
  }) {
    final cardBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final cardBorder = isDark ? const Color(0xFF1E293B) : AppTheme.lightBorder;

    return Container(
      width: double.infinity,
      constraints: BoxConstraints(minHeight: isWide ? 250 : 130),
      padding: EdgeInsets.all(isWide ? 16 : 12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cardBorder),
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
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: tierColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          tierBadge.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: tierColor,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(icon, size: 16, color: tierColor),
                  ],
                ),
                ?action,
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            style: TextStyle(
              fontSize: isWide ? 13.5 : 12.5,
              fontWeight: FontWeight.bold,
              color: isDark
                  ? AppTheme.darkTextBright
                  : AppTheme.lightTextBright,
            ),
          ),
          SizedBox(height: isWide ? 12 : 10),
          child,
        ],
      ),
    );
  }

  Widget _buildCompactMetricRow({
    required bool isDark,
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.12 : 0.07),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.20)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w500,
                color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            flex: 2,
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMasteryPaceBanner(bool isDark, double projectedScore, Color accentColor, {bool isCompact = false}) {
    if (projectedScore <= 0) {
      return Container(
        padding: EdgeInsets.symmetric(horizontal: isCompact ? 10 : 12, vertical: isCompact ? 7 : 8),
        decoration: BoxDecoration(
          color: accentColor.withValues(alpha: isDark ? 0.12 : 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: accentColor.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            Icon(Icons.auto_graph_rounded, size: isCompact ? 15 : 16, color: accentColor),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Complete your course quizzes to establish your pace relative to the 75% passing mark.',
                style: TextStyle(
                  fontSize: isCompact ? 10.5 : 11,
                  fontWeight: FontWeight.w500,
                  color: isDark ? Colors.white70 : AppTheme.lightTextSecondary,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
    }
    final diff = projectedScore - 75;
    final isPassing = diff >= 0;
    final diffStr = isPassing
        ? '+${diff.toStringAsFixed(1)}%'
        : '${diff.abs().toStringAsFixed(1)}%';
    return Container(
      padding: EdgeInsets.symmetric(horizontal: isCompact ? 10 : 12, vertical: isCompact ? 7 : 8),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: isDark ? 0.12 : 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: accentColor.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(
            isPassing
                ? Icons.trending_up_rounded
                : Icons.warning_amber_rounded,
            size: isCompact ? 15 : 16,
            color: accentColor,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isPassing
                  ? (isCompact
                        ? 'On track ($diffStr above 75% passing)'
                        : 'On track — $diffStr above the 75% passing mark.')
                  : (isCompact
                        ? '$diffStr below 75% — review key topics'
                        : '$diffStr below the 75% passing mark — focus on weak subjects next.'),
              style: TextStyle(
                fontSize: isCompact ? 10.5 : 11,
                fontWeight: FontWeight.w500,
                color: isDark ? Colors.white70 : AppTheme.lightTextSecondary,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetricChip(
    bool isDark,
    String label,
    String value,
    Color color,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
              color: isDark
                  ? AppTheme.darkTextSecondary
                  : AppTheme.lightTextSecondary,
            ),
          ),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
