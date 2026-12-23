import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../admin/data/admin_repository.dart';
import '../../../auth/application/auth_provider.dart';
import '../../data/super_admin_repository.dart';
import '../super_admin_theme.dart';
import '../../../../core/components/analytics/analytics_components.dart';

class SuperAdminOverviewTab extends ConsumerWidget {
  final void Function(int tabIndex) onNavigateTab;
  final VoidCallback onOpenAddCampusDialog;
  final VoidCallback onOpenAddAdminDialog;

  const SuperAdminOverviewTab({
    super.key,
    required this.onNavigateTab,
    required this.onOpenAddCampusDialog,
    required this.onOpenAddAdminDialog,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeState = ref.watch(themeProvider);
    final gTheme = GovernanceTheme(themeState.isDark);
    final statsAsync = ref.watch(superAdminStatsProvider);
    final campusComparisonAsync = ref.watch(superAdminCampusComparisonProvider);
    final trajectoryAsync = ref.watch(superAdminEnrollmentTrajectoryProvider);
    final schools = ref.watch(schoolsListProvider);
    final admins = ref.watch(schoolAdminsProvider);
    final currentUser = ref.watch(authProvider);

    final screenWidth = MediaQuery.sizeOf(context).width;
    final isMobile = screenWidth < 600;

    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 16 : 24,
        vertical: isMobile ? 16 : 24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
              // ── Formal Institutional Header ──
              _buildExecutiveBanner(context, gTheme, currentUser),
              const SizedBox(height: 18),

              // ── Key Governance Metrics (4 Cards) ──
              statsAsync.when(
                loading: () => Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(
                    child: CircularProgressIndicator(color: gTheme.primary),
                  ),
                ),
                error: (e, _) => Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: gTheme.dangerBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: gTheme.dangerBorder),
                  ),
                  child: Text(
                    'Error loading governance metrics: $e',
                    style: TextStyle(color: gTheme.dangerText),
                  ),
                ),
                data: (stats) => _buildMetricsGrid(
                  context,
                  gTheme,
                  stats,
                  trajectoryAsync.value ?? [],
                ),
              ),
              const SizedBox(height: 24),

              // ── Quick Governance Action Strip ──
              _buildQuickActionsStrip(context, gTheme),
              const SizedBox(height: 28),

              // ── Multi-Campus 4-Tier Governance Analytics Framework ──
              statsAsync.maybeWhen(
                data: (stats) => Column(
                  children: [
                    _buildDivisionFourTierCard(
                      context,
                      gTheme,
                      stats,
                      schools,
                      campusComparisonAsync.value ?? [],
                      trajectoryAsync.value ?? [],
                    ),
                    const SizedBox(height: 28),
                  ],
                ),
                orElse: () => const SizedBox.shrink(),
              ),

              // ── Multi-Tenant Campuses Fleet Overview ──
              LayoutBuilder(
                builder: (context, fleetConstraints) {
                  final isCompact = fleetConstraints.maxWidth < 620;
                  final titleCol = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.account_balance_outlined,
                            size: 20,
                            color: gTheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Institutional Campuses & Scopes',
                              style: TextStyle(
                                fontSize: isCompact ? 16 : 18,
                                fontWeight: FontWeight.bold,
                                color: gTheme.textPrimary,
                                letterSpacing: -0.2,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'All registered school campuses. Click any school to view its classrooms and teachers.',
                        style: TextStyle(
                          fontSize: 13,
                          color: gTheme.textSecondary,
                        ),
                      ),
                    ],
                  );

                  final viewAllBtn = TextButton.icon(
                    onPressed: () => onNavigateTab(1), // Go to Campuses tab
                    icon: Icon(
                      Icons.arrow_forward_rounded,
                      size: 16,
                      color: gTheme.primary,
                    ),
                    label: Text(
                      'View All Campuses',
                      style: TextStyle(
                        color: gTheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );

                  if (isCompact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titleCol,
                        const SizedBox(height: 8),
                        viewAllBtn,
                      ],
                    );
                  }

                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(child: titleCol),
                      const SizedBox(width: 12),
                      viewAllBtn,
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),

              // Campuses Preview Grid
              if (schools.isEmpty)
                _buildEmptyState(
                  gTheme,
                  'No institutional campuses registered yet.',
                )
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 760;
                    final itemWidth = isWide
                        ? (constraints.maxWidth - 16) / 2
                        : constraints.maxWidth;

                    return Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      children: schools.take(4).map((school) {
                        return SizedBox(
                          width: itemWidth,
                          child: _buildCampusSummaryCard(
                            context,
                            ref,
                            gTheme,
                            school,
                            admins,
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
              const SizedBox(height: 28),

              // ── Campus Administrative Governance & Access Distribution ──
              _buildAccessGovernanceSection(context, gTheme, schools, admins),
            ],
          ),
    );
  }

  Widget _buildExecutiveBanner(
    BuildContext context,
    GovernanceTheme gTheme,
    User? currentUser,
  ) {
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 14 : 24,
        vertical: isMobile ? 16 : 22,
      ),
      decoration: BoxDecoration(
        color: gTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: gTheme.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: gTheme.isDark ? 0.2 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 700;

          final headerText = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: gTheme.primarySubtle,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: gTheme.primaryBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.shield_outlined,
                      size: 12,
                      color: gTheme.primary,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        'INSTITUTIONAL GOVERNANCE',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: gTheme.primary,
                          letterSpacing: 0.8,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'System Governance & Multi-Tenant Administration',
                style: TextStyle(
                  color: gTheme.textPrimary,
                  fontSize: isNarrow ? 18 : 22,
                  fontWeight: FontWeight.bold,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Active Session: ${currentUser?.fullName ?? "Super Administrator"} (${currentUser?.email ?? "admin@airamp.edu"}) • Master Institutional Scope',
                style: TextStyle(color: gTheme.textSecondary, fontSize: 13),
              ),
            ],
          );

          final addBtns = Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                onPressed: onOpenAddCampusDialog,
                icon: const Icon(Icons.add_business_outlined, size: 16),
                label: const Text('Register Campus'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: gTheme.primary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  textStyle: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: onOpenAddAdminDialog,
                icon: Icon(
                  Icons.person_add_outlined,
                  size: 16,
                  color: gTheme.textPrimary,
                ),
                label: Text(
                  'Provision Admin',
                  style: TextStyle(color: gTheme.textPrimary),
                ),
                style: OutlinedButton.styleFrom(
                  backgroundColor: gTheme.surfaceSubtle,
                  side: BorderSide(color: gTheme.border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  textStyle: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          );

          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [headerText, const SizedBox(height: 16), addBtns],
            );
          }

          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(child: headerText),
              const SizedBox(width: 20),
              addBtns,
            ],
          );
        },
      ),
    );
  }

  Widget _buildMetricsGrid(
    BuildContext context,
    GovernanceTheme gTheme,
    Map<String, dynamic> stats,
    List<Map<String, dynamic>> trajectory,
  ) {
    final totalSchools = (stats['total_schools'] as num?)?.toInt() ?? 0;
    final totalAdmins = (stats['total_admins'] as num?)?.toInt() ?? 0;
    final schoolAdmins = (stats['school_admins'] as num?)?.toInt() ?? 0;
    final superAdmins = (stats['super_admins'] as num?)?.toInt() ?? 0;
    final totalTeachers = (stats['total_teachers'] as num?)?.toInt() ?? 0;
    final totalStudents = (stats['total_students'] as num?)?.toInt() ?? 0;
    final totalSections = (stats['total_sections'] as num?)?.toInt() ?? 0;

    final studentSparkline = trajectory.length >= 2
        ? trajectory
            .map((t) => (t['cumulativeStudents'] as num?)?.toDouble() ?? 0.0)
            .toList()
        : null;

    final items = [
      _MetricTileData(
        label: 'Registered Campuses',
        value: '$totalSchools',
        icon: Icons.account_balance_outlined,
        tag: 'Active Campuses',
        color: gTheme.primary,
        sparkline: null,
        progress: null,
      ),
      _MetricTileData(
        label: 'Administrator Accounts',
        value: '$totalAdmins',
        icon: Icons.admin_panel_settings_outlined,
        tag: '$schoolAdmins School • $superAdmins Super',
        color: const Color(0xFF4F46E5),
        sparkline: null,
        progress: null,
      ),
      _MetricTileData(
        label: 'Active Faculty Teachers',
        value: '$totalTeachers',
        icon: Icons.badge_outlined,
        tag: 'Across All Campuses',
        color: AppChartPalette.series2(gTheme.isDark),
        sparkline: null,
        progress: null,
      ),
      _MetricTileData(
        label: 'Enrolled Students',
        value: '$totalStudents',
        icon: Icons.people_outline_rounded,
        tag: '$totalSections Class Sections',
        color: gTheme.successText,
        sparkline: studentSparkline,
        progress: null,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width >= 960) {
          return Row(
            children: items.map((tile) {
              final isLast = items.last == tile;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: isLast ? 0 : 12),
                  child: _buildMetricTile(gTheme, tile),
                ),
              );
            }).toList(),
          );
        }

        final cardWidth = width < 540 ? width : (width - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: items
              .map(
                (tile) => SizedBox(
                  width: cardWidth,
                  child: _buildMetricTile(gTheme, tile),
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _buildMetricTile(GovernanceTheme gTheme, _MetricTileData data) {
    final tileColor = data.color ?? gTheme.primary;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: gTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: gTheme.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: gTheme.isDark ? 0.15 : 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: tileColor.withValues(alpha: gTheme.isDark ? 0.2 : 0.1),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: tileColor.withValues(alpha: 0.3)),
                ),
                child: Icon(data.icon, color: tileColor, size: 20),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: gTheme.surfaceSubtle,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    data.tag,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: gTheme.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data.value,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        color: gTheme.textPrimary,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      data.label,
                      style: TextStyle(
                        fontSize: 12,
                        color: gTheme.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (data.sparkline != null && data.sparkline!.length >= 2) ...[
                const SizedBox(width: 8),
                SizedBox(
                  width: 58,
                  height: 32,
                  child: CustomPaint(
                    painter: _MiniSparklinePainter(
                      values: data.sparkline!,
                      color: tileColor,
                      isDark: gTheme.isDark,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (data.progress != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: data.progress!.clamp(0.0, 1.0),
                backgroundColor: gTheme.border,
                valueColor: AlwaysStoppedAnimation<Color>(tileColor),
                minHeight: 4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildQuickActionsStrip(BuildContext context, GovernanceTheme gTheme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: gTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: gTheme.border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 580;
          final pills = SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildQuickPill(
                  gTheme: gTheme,
                  icon: Icons.account_balance_outlined,
                  label: 'Campuses',
                  onTap: () => onNavigateTab(1),
                ),
                const SizedBox(width: 8),
                _buildQuickPill(
                  gTheme: gTheme,
                  icon: Icons.admin_panel_settings_outlined,
                  label: 'Administrators',
                  onTap: () => onNavigateTab(2),
                ),
                const SizedBox(width: 8),
                _buildQuickPill(
                  gTheme: gTheme,
                  icon: Icons.verified_user_outlined,
                  label: 'Security & Activity Log',
                  onTap: () => onNavigateTab(3),
                ),
              ],
            ),
          );

          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.explore_outlined,
                      size: 18,
                      color: gTheme.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Quick Navigation:',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: gTheme.textPrimary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                pills,
              ],
            );
          }

          return Row(
            children: [
              Icon(
                Icons.explore_outlined,
                size: 18,
                color: gTheme.textSecondary,
              ),
              const SizedBox(width: 8),
              Text(
                'Quick Navigation:',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: gTheme.textPrimary,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(child: pills),
            ],
          );
        },
      ),
    );
  }

  Widget _buildQuickPill({
    required GovernanceTheme gTheme,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: gTheme.surfaceSubtle,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: gTheme.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: gTheme.textSecondary),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: gTheme.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCampusSummaryCard(
    BuildContext context,
    WidgetRef ref,
    GovernanceTheme gTheme,
    Map<String, dynamic> school,
    List<Map<String, dynamic>> admins,
  ) {
    final schoolId = school['id'] as String;
    final name = school['name'] as String? ?? 'Campus';
    final code = school['code'] as String? ?? 'N/A';
    final address = school['address'] as String? ?? 'Address not specified';
    final status = school['status'] as String? ?? 'active';
    final adminId = school['admin_id'] as String?;

    final assignedAdmin = admins.firstWhere(
      (a) => a['id'] == adminId,
      orElse: () => <String, dynamic>{},
    );
    final adminName =
        assignedAdmin['full_name'] as String? ??
        (adminId != null ? 'Admin $adminId' : 'Unassigned');

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: gTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: gTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                flex: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: gTheme.surfaceSubtle,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: gTheme.border),
                  ),
                  child: Text(
                    code,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                      color: gTheme.primary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  name,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: gTheme.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                flex: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: status == 'active'
                        ? gTheme.successBg
                        : gTheme.surfaceSubtle,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: status == 'active'
                          ? gTheme.successBorder
                          : gTheme.border,
                    ),
                  ),
                  child: Text(
                    status.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: status == 'active'
                          ? gTheme.successText
                          : gTheme.textMuted,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.location_on_outlined,
                size: 14,
                color: gTheme.textMuted,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  address,
                  style: TextStyle(fontSize: 12, color: gTheme.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(
                Icons.manage_accounts_outlined,
                size: 14,
                color: gTheme.textMuted,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'Campus Admin: ',
                        style: TextStyle(fontSize: 12, color: gTheme.textMuted),
                      ),
                      TextSpan(
                        text: adminName,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: gTheme.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: gTheme.border),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, cardActionConstraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1.0);
              final isCardNarrow = cardActionConstraints.maxWidth < 280 * textScale;
              final scopeWidget = Text(
                'Scope: $schoolId',
                style: TextStyle(
                  fontSize: 11,
                  color: gTheme.textMuted,
                  fontFamily: 'monospace',
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              );
              final enterBtn = OutlinedButton.icon(
                onPressed: () {
                  ref.read(superAdminSelectedSchoolProvider.notifier).state =
                      schoolId;
                  context.go('/admin/dashboard');
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 13),
                label: const Text(
                  'Enter Campus View',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: gTheme.primary,
                  side: BorderSide(color: gTheme.primaryBorder),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: const Size(0, 32),
                  textStyle: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              );

              if (isCardNarrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    scopeWidget,
                    const SizedBox(height: 8),
                    enterBtn,
                  ],
                );
              }

              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(child: scopeWidget),
                  const SizedBox(width: 8),
                  Flexible(flex: 0, child: enterBtn),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildAccessGovernanceSection(
    BuildContext context,
    GovernanceTheme gTheme,
    List<Map<String, dynamic>> schools,
    List<Map<String, dynamic>> admins,
  ) {
    final schoolAdmins = admins.where((a) => a['role'] == 'admin').toList();
    final superAdmins = admins
        .where((a) => a['role'] == 'super_admin')
        .toList();
    final validSchoolIds = schools.map((s) => s['id']).toSet();
    final assignedSchoolIds = schoolAdmins
        .map((a) => a['school_id'])
        .where(validSchoolIds.contains)
        .toSet();
    final unassignedSchools = schools
        .where((s) => !assignedSchoolIds.contains(s['id']))
        .toList();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: gTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: gTheme.border),
      ),
      child: LayoutBuilder(
        builder: (context, accessConstraints) {
          final isNarrow = accessConstraints.maxWidth < 680;

          final titleSection = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: gTheme.surfaceSubtle,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: gTheme.border),
                ),
                child: Icon(
                  Icons.shield_outlined,
                  color: gTheme.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Campus Governance & Administrator Scoping',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: gTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Campus overview: Each school campus is managed by its own assigned school administrator.',
                      style: TextStyle(
                        fontSize: 12,
                        color: gTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );

          final manageBtn = ElevatedButton.icon(
            onPressed: () => onNavigateTab(2), // Navigate to Admins tab
            icon: const Icon(Icons.manage_accounts_outlined, size: 16),
            label: const Text('Manage Accounts & Roles'),
            style: ElevatedButton.styleFrom(
              backgroundColor: gTheme.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              textStyle: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          );

          final statItem1 = _buildAccessStatItem(
            gTheme: gTheme,
            icon: Icons.domain_rounded,
            value: '${assignedSchoolIds.length} / ${schools.length}',
            label: 'Campuses with Dedicated Admin',
          );

          final statItem2 = _buildAccessStatItem(
            gTheme: gTheme,
            icon: Icons.admin_panel_settings_outlined,
            value: '${superAdmins.length}',
            label: 'Root Super Admins (Master Scope)',
          );

          final statItem3 = _buildAccessStatItem(
            gTheme: gTheme,
            icon: Icons.help_outline_rounded,
            value: '${unassignedSchools.length}',
            label: 'Unassigned Campuses',
            isWarning: unassignedSchools.isNotEmpty,
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isNarrow) ...[
                titleSection,
                const SizedBox(height: 12),
                manageBtn,
              ] else ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(child: titleSection),
                    const SizedBox(width: 16),
                    manageBtn,
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Divider(height: 1, color: gTheme.border),
              const SizedBox(height: 16),
              if (isNarrow)
                Column(
                  children: [
                    statItem1,
                    const SizedBox(height: 10),
                    statItem2,
                    const SizedBox(height: 10),
                    statItem3,
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(child: statItem1),
                    const SizedBox(width: 12),
                    Expanded(child: statItem2),
                    const SizedBox(width: 12),
                    Expanded(child: statItem3),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }

  // ── Multi-Campus 4-Tier Governance Analytics Framework ──
  Widget _buildDivisionFourTierCard(
    BuildContext context,
    GovernanceTheme gTheme,
    Map<String, dynamic> stats,
    List<Map<String, dynamic>> schools,
    List<Map<String, dynamic>> campusComparison,
    List<Map<String, dynamic>> trajectory,
  ) {
    final rawSchools = (stats['total_schools'] as num?)?.toInt() ?? schools.length;
    final totalSchools = rawSchools > 0 ? rawSchools : schools.length;
    final totalStudents = (stats['total_students'] as num?)?.toInt() ?? 0;
    final totalTeachers = (stats['total_teachers'] as num?)?.toInt() ?? 0;
    final totalSubjects = (stats['total_subjects'] as num?)?.toInt() ?? 0;
    final totalAdmins = (stats['total_admins'] as num?)?.toInt() ?? 0;
    final totalAttempts = (stats['total_attempts'] as num?)?.toInt() ?? (stats['totalAttempts'] as num?)?.toInt() ?? 0;
    final overallPassRate = (stats['overall_pass_rate'] as num?)?.toInt() ?? (stats['overallPassRate'] as num?)?.toInt() ?? 0;
    final averageScore = (stats['average_score'] as num?)?.toInt() ?? (stats['averageScore'] as num?)?.toInt() ?? 0;

    Map<String, dynamic>? topCampus;
    if (campusComparison.isNotEmpty) {
      final sortedCampuses = List<Map<String, dynamic>>.from(campusComparison)
        ..sort((a, b) => ((b['passRate'] as num?) ?? 0).compareTo((a['passRate'] as num?) ?? 0));
      if (((sortedCampuses.first['passRate'] as num?) ?? 0) > 0) {
        topCampus = sortedCampuses.first;
      }
    }
    final topHonorsText = topCampus != null
        ? '${topCampus['name']} (${topCampus['passRate']}% Passing Average)'
        : (overallPassRate > 0 ? 'Division Average ($overallPassRate% Passing)' : 'No Assessment Data Recorded Yet');

    final avgStudentsPerTeacher = totalTeachers > 0
        ? (totalStudents / totalTeachers).round()
        : 0;
    final complianceText = totalTeachers == 0
        ? (totalStudents > 0
            ? 'No faculty assigned yet ($totalStudents enrolled students)'
            : 'No student-faculty ratio recorded yet')
        : (avgStudentsPerTeacher <= 25 && avgStudentsPerTeacher > 0
            ? 'Compliant with DepEd standard ($avgStudentsPerTeacher students / teacher)'
            : (avgStudentsPerTeacher > 25
                ? 'Above DepEd ceiling: $avgStudentsPerTeacher students / teacher (max 25)'
                : 'No student-faculty ratio recorded yet'));

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: gTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: gTheme.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: gTheme.isDark ? 0.2 : 0.03),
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
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: gTheme.primarySubtle,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: gTheme.primaryBorder),
                ),
                child: Icon(Icons.schema_rounded, color: gTheme.primary, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'All-Campuses Performance Overview',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: gTheme.textPrimary,
                        letterSpacing: -0.2,
                      ),
                    ),
                    Text(
                      'Compare student counts, teacher numbers, passing rates, and needed support across all your schools.',
                      style: TextStyle(
                        fontSize: 12,
                        color: gTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // At-a-Glance Executive Summary Banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: gTheme.surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: gTheme.border),
            ),
            child: Wrap(
              spacing: 20,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.emoji_events_outlined, size: 14, color: Color(0xFF10B981)),
                          SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'TOP ACADEMIC HONORS',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF10B981)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      topHonorsText,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: gTheme.textPrimary),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0284C7).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: 0.3)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.groups_outlined, size: 14, color: Color(0xFF0284C7)),
                          SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'CLASSROOM CAPACITY',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF0284C7)),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      complianceText,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: gTheme.textPrimary),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // 4-Tier Responsive Grid
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 850;

              final campusBars = campusComparison.isNotEmpty
                  ? campusComparison.map((c) {
                      final label = (c['code'] as String? ?? c['name'] as String? ?? 'Campus').trim();
                      final stCount = (c['students'] as num?)?.toDouble() ?? 0.0;
                      final tcCount = (c['teachers'] as num?)?.toDouble() ?? 0.0;
                      final adCount = (c['admins'] as num?)?.toDouble() ?? 0.0;
                      return BarChartItem(
                        label: label.length > 9 ? label.substring(0, 9) : label,
                        value: stCount,
                        secondaryValue: tcCount,
                        tertiaryValue: adCount,
                        tooltip: '${c['name']}: ${stCount.round()} Learners, ${tcCount.round()} Faculty, ${adCount.round()} Staff',
                      );
                    }).toList()
                  : <BarChartItem>[];

              final tier1 = _buildSuperTierTile(
                gTheme: gTheme,
                tierBadge: 'Enrollment & Campuses',
                tierColor: gTheme.primary,
                friendlyTitle: 'Campus Population & Enrollment Breakdown',
                icon: Icons.domain_verification_rounded,
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _buildSuperMetricChip(gTheme, 'Campuses', '$totalSchools'),
                        _buildSuperMetricChip(gTheme, 'Courses', '$totalSubjects'),
                        _buildSuperMetricChip(gTheme, 'Learners', '$totalStudents'),
                        _buildSuperMetricChip(gTheme, 'Faculty', '$totalTeachers'),
                        _buildSuperMetricChip(gTheme, 'Admins', '$totalAdmins'),
                        _buildSuperMetricChip(gTheme, 'Avg Passing', '$overallPassRate%'),
                      ],
                    ),
                    const SizedBox(height: 14),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isCompact = constraints.maxWidth < 450;
                        final barChart = AnalyticsBarChart(
                          items: campusBars,
                          legend: 'Learners',
                          secondaryLegend: 'Faculty',
                          tertiaryLegend: 'Staff',
                          valueSuffix: '',
                          height: 210,
                          isDark: gTheme.isDark,
                        );

                        final donutChart = AnalyticsDonutChart(
                          segments: [
                            DonutSegment(
                              label: 'Students',
                              value: totalStudents.toDouble(),
                              color: gTheme.primary,
                            ),
                            DonutSegment(
                              label: 'Faculty',
                              value: totalTeachers.toDouble(),
                              color: const Color(0xFF0284C7),
                            ),
                            DonutSegment(
                              label: 'Admins',
                              value: totalAdmins.toDouble(),
                              color: const Color(0xFF7C3AED),
                            ),
                          ],
                          centerText: '${totalStudents + totalTeachers + totalAdmins}',
                          centerSubtext: 'Total Users',
                          size: 155,
                          isDark: gTheme.isDark,
                        );

                        if (isCompact) {
                          return Column(
                            children: [
                              barChart,
                              const SizedBox(height: 14),
                              donutChart,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(flex: 3, child: barChart),
                            const SizedBox(width: 14),
                            Expanded(flex: 2, child: donutChart),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 20),

                    // Multi-Line Time-Series Chart for Network Growth Over Time
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: gTheme.isDark ? const Color(0xFF0F172A).withValues(alpha: 0.6) : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: gTheme.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.show_chart_rounded, size: 16, color: gTheme.primary),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Monthly Student Count & Quizzes Taken Over Time',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: gTheme.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Track how student enrollment and quiz attempts grow month-by-month.',
                            style: TextStyle(
                              fontSize: 11,
                              color: gTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              _buildSuperMetricChip(gTheme, 'Enrolled Students', '$totalStudents Total'),
                              _buildSuperMetricChip(gTheme, 'Quizzes Taken', '$totalAttempts Completed'),
                              _buildSuperMetricChip(gTheme, 'Average Score', '$averageScore%'),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _DivisionGrowthChartWidget(
                            gTheme: gTheme,
                            trajectory: trajectory,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );

              final tier2 = _buildSuperTierTile(
                gTheme: gTheme,
                tierBadge: 'Faculty & Workload',
                tierColor: AppChartPalette.series2(gTheme.isDark),
                friendlyTitle: 'Classroom Sizes & Faculty Capacity',
                icon: Icons.groups_rounded,
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _buildSuperMetricChip(
                          gTheme,
                          'Average Class Size',
                          totalTeachers == 0
                              ? (totalStudents > 0 ? 'No Faculty' : 'No Data')
                              : '$avgStudentsPerTeacher / Teacher',
                        ),
                        _buildSuperMetricChip(gTheme, 'DepEd Ceiling', 'Max 25 / Teacher'),
                        _buildSuperMetricChip(
                          gTheme,
                          'Classroom Health',
                          totalTeachers == 0 || avgStudentsPerTeacher == 0
                              ? 'No Data'
                              : (avgStudentsPerTeacher <= 25 ? 'Optimal Capacity' : 'Overburdened'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isCompact = constraints.maxWidth < 450;
                        final ratioBars = AnalyticsBarChart(
                          items: campusComparison.isNotEmpty
                              ? campusComparison.map((c) {
                                  final name = (c['code'] as String? ?? c['name'] as String? ?? 'Campus').trim();
                                  final sCount = (c['students'] as num?)?.toDouble() ?? 0.0;
                                  final tCount = (c['teachers'] as num?)?.toDouble() ?? 0.0;
                                  final hasFaculty = tCount > 0;
                                  final val = hasFaculty ? (sCount / tCount) : 0.0;
                                  return BarChartItem(
                                    label: name.length > 9 ? name.substring(0, 9) : name,
                                    value: val,
                                    color: !hasFaculty
                                        ? gTheme.warningText
                                        : (val <= 25.0 ? gTheme.primary : gTheme.dangerText),
                                    tooltip: hasFaculty
                                        ? '${c['name']}: ${val.toStringAsFixed(1)} students / teacher (Max 25)'
                                        : '${c['name']}: ${sCount.round()} students, 0 faculty assigned',
                                  );
                                }).toList()
                              : <BarChartItem>[],
                          baselineValue: 25.0,
                          baselineLabel: 'DepEd Limit (25 max)',
                          valueSuffix: ' students',
                          height: 210,
                          isDark: gTheme.isDark,
                        );

                        final staffingHealth = avgStudentsPerTeacher > 0
                            ? (25.0 / avgStudentsPerTeacher.toDouble() * 100).clamp(0.0, 100.0)
                            : 0.0;
                        final staffingGauge = AnalyticsGaugeMeter(
                          value: staffingHealth,
                          label: 'Classroom Balance',
                          statusText: avgStudentsPerTeacher == 0
                              ? 'No Data'
                              : (staffingHealth >= 85 ? 'Well Balanced' : 'Overcrowded'),
                          customColor: avgStudentsPerTeacher == 0
                              ? gTheme.textMuted
                              : (staffingHealth >= 85 ? gTheme.successText : gTheme.warningText),
                          size: 155,
                          isDark: gTheme.isDark,
                        );

                        if (isCompact) {
                          return Column(
                            children: [
                              ratioBars,
                              const SizedBox(height: 14),
                              staffingGauge,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(flex: 3, child: ratioBars),
                            const SizedBox(width: 14),
                            Expanded(flex: 2, child: staffingGauge),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              );

              final tier3 = _buildSuperTierTile(
                gTheme: gTheme,
                tierBadge: 'Academic Forecast',
                tierColor: gTheme.warningText,
                friendlyTitle: 'Student Passing Rates & Examination Forecast',
                icon: Icons.trending_up_rounded,
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    LayoutBuilder(
                      builder: (context, tier3Constraints) {
                        final isNarrow = tier3Constraints.maxWidth < 380;
                        final gauge = AnalyticsGaugeMeter(
                          value: overallPassRate.toDouble(),
                          label: 'Estimated Pass',
                          statusText: totalAttempts == 0
                              ? 'No Data'
                              : (overallPassRate >= 80
                                  ? 'Optimal'
                                  : (overallPassRate >= 70 ? 'Satisfactory' : 'Needs Support')),
                          size: isNarrow ? 135 : 165,
                          isDark: gTheme.isDark,
                        );
                        final realMonthlyPassPoints = trajectory
                            .where((t) => ((t['attempts'] as num?)?.toInt() ?? 0) > 0 && t['passRate'] != null)
                            .map((t) => TrendPoint(
                                  label: (t['label'] as String?) ?? (t['month'] as String? ?? ''),
                                  value: ((t['passRate'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 100.0),
                                ))
                            .toList();
                        final trend = AnalyticsTrendChart(
                          points: (totalAttempts == 0 || realMonthlyPassPoints.length < 2)
                              ? const []
                              : realMonthlyPassPoints,
                          height: isNarrow ? 170 : 200,
                          baselineY: 75.0,
                          baselineLabel: 'Target 75%',
                          isDark: gTheme.isDark,
                          lineColor: gTheme.primary,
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
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _buildSuperMetricChip(gTheme, 'Estimated Pass Rate', '$overallPassRate%'),
                        _buildSuperMetricChip(gTheme, 'Passing Benchmark', '75% DepEd Target'),
                        _buildSuperMetricChip(gTheme, 'Average Score', '$averageScore%'),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: gTheme.warningText.withValues(alpha: gTheme.isDark ? 0.12 : 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: gTheme.warningText.withValues(alpha: 0.25)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.insights_rounded, size: 16, color: gTheme.warningText),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              overallPassRate >= 75
                                  ? 'Passing Forecast: Division student scores are trending above the DepEd target. Class sections are on track.'
                                  : (overallPassRate > 0
                                      ? 'Passing Forecast: Division pass rate is currently at $overallPassRate%. Review recommended remedial modules below.'
                                      : 'Passing Forecast: No assessment attempts recorded yet across campuses.'),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: gTheme.warningText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );

              final overcrowded = campusComparison.where((c) {
                final s = (c['students'] as num?)?.toDouble() ?? 0.0;
                final t = (c['teachers'] as num?)?.toDouble() ?? 0.0;
                return t > 0 && (s / t) > 25.0;
              }).toList();

              final lowPass = campusComparison.where((c) {
                final att = (c['attempts'] as num?)?.toInt() ?? 0;
                final pr = (c['passRate'] as num?)?.toInt() ?? 0;
                return att > 0 && pr < 75;
              }).toList();

              final tier4 = _buildSuperTierTile(
                gTheme: gTheme,
                tierBadge: 'Action Plan',
                tierColor: gTheme.successText,
                friendlyTitle: 'Recommended Administrative Decisions',
                icon: Icons.checklist_rounded,
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (overcrowded.isNotEmpty)
                      PrescriptiveActionCard(
                        title: 'Balance Teaching Load at ${overcrowded.first['name']}',
                        description: '${overcrowded.first['name']} currently averages ${((overcrowded.first['students'] as num) / (overcrowded.first['teachers'] as num)).toStringAsFixed(1)} students per teacher, exceeding the DepEd 25 ceiling. Assign faculty to prevent overcrowding.',
                        badgeText: 'Teacher Allocation',
                        actionLabel: 'View Campus Faculty',
                        priority: PrescriptionPriority.critical,
                        isDark: gTheme.isDark,
                        onAction: () => onNavigateTab(1),
                      )
                    else
                      PrescriptiveActionCard(
                        title: 'Maintain Faculty Distribution Across Campuses',
                        description: 'All campuses are compliant with the DepEd standard of 25 or fewer learners per teacher.',
                        badgeText: 'Teacher Allocation',
                        actionLabel: 'View Campus Faculty',
                        priority: PrescriptionPriority.routine,
                        isDark: gTheme.isDark,
                        onAction: () => onNavigateTab(1),
                      ),
                    const SizedBox(height: 10),
                    if (lowPass.isNotEmpty)
                      PrescriptiveActionCard(
                        title: 'Deploy Remedial Modules for ${lowPass.first['name']}',
                        description: 'Assessment pass rate at ${lowPass.first['name']} is currently ${lowPass.first['passRate']}%, below the 75% DepEd passing standard. Review learning outcomes and provide targeted support.',
                        badgeText: 'Academic Support',
                        actionLabel: 'Review Campus Scores',
                        priority: PrescriptionPriority.warning,
                        isDark: gTheme.isDark,
                        onAction: () => onNavigateTab(1),
                      )
                    else
                      PrescriptiveActionCard(
                        title: 'Curriculum Alignment & Standard Assessments',
                        description: 'Coordinate standard periodic exam schedules across campus departments to track divisional learning mastery.',
                        badgeText: 'Academic Support',
                        actionLabel: 'Review Campus Scores',
                        priority: PrescriptionPriority.recommended,
                        isDark: gTheme.isDark,
                        onAction: () => onNavigateTab(1),
                      ),
                    const SizedBox(height: 10),
                    PrescriptiveActionCard(
                      title: 'Review Campus Section Schedules & Room Balance',
                      description: 'Confirm teacher advisory assignments and section room allocations across active campuses.',
                      badgeText: 'Operations',
                      actionLabel: 'Manage Campuses',
                      priority: PrescriptionPriority.routine,
                      isDark: gTheme.isDark,
                      onAction: () => onNavigateTab(1),
                    ),
                  ],
                ),
              );

              if (isWide) {
                return Column(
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
                );
              }

              return Column(
                children: [
                  tier1,
                  const SizedBox(height: 16),
                  tier2,
                  const SizedBox(height: 16),
                  tier3,
                  const SizedBox(height: 16),
                  tier4,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSuperTierTile({
    required GovernanceTheme gTheme,
    required String tierBadge,
    required Color tierColor,
    required String friendlyTitle,
    required IconData icon,
    required Widget content,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: gTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: gTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: tierColor.withValues(alpha: gTheme.isDark ? 0.22 : 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    tierBadge,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: tierColor,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(icon, size: 18, color: tierColor),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            friendlyTitle,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: gTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          content,
        ],
      ),
    );
  }

  Widget _buildSuperMetricChip(GovernanceTheme gTheme, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: gTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: gTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 10, color: gTheme.textMuted),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: gTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccessStatItem({
    required GovernanceTheme gTheme,
    required IconData icon,
    required String value,
    required String label,
    bool isWarning = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isWarning ? gTheme.warningBg : gTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isWarning ? gTheme.warningBorder : gTheme.border,
        ),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            color: isWarning ? gTheme.warningText : gTheme.primary,
            size: 24,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: isWarning ? gTheme.warningText : gTheme.textPrimary,
                  ),
                ),
                Text(
                  label,
                  style: TextStyle(fontSize: 11.5, color: gTheme.textSecondary),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(GovernanceTheme gTheme, String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: gTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: gTheme.border),
      ),
      child: Center(
        child: Text(
          message,
          style: TextStyle(color: gTheme.textMuted, fontSize: 13),
        ),
      ),
    );
  }
}

class _MetricTileData {
  final String label;
  final String value;
  final IconData icon;
  final String tag;
  final List<double>? sparkline;
  final double? progress;
  final Color? color;

  _MetricTileData({
    required this.label,
    required this.value,
    required this.icon,
    required this.tag,
    this.sparkline,
    this.progress,
    this.color,
  });
}

class _MiniSparklinePainter extends CustomPainter {
  final List<double> values;
  final Color color;
  final bool isDark;

  _MiniSparklinePainter({
    required this.values,
    required this.color,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final minVal = values.reduce((a, b) => a < b ? a : b);
    final maxVal = values.reduce((a, b) => a > b ? a : b);
    final range = (maxVal - minVal) <= 0.001 ? 1.0 : (maxVal - minVal);

    final path = Path();
    final fillPath = Path();

    final dx = size.width / (values.length - 1);
    for (int i = 0; i < values.length; i++) {
      final normalized = (values[i] - minVal) / range;
      final y = size.height - (normalized * (size.height - 8)) - 4;
      final x = i * dx;
      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath.lineTo(size.width, size.height);
    fillPath.close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          color.withValues(alpha: isDark ? 0.35 : 0.22),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    final strokePaint = Paint()
      ..color = color
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, strokePaint);

    // Terminal point dot
    final lastNormalized = (values.last - minVal) / range;
    final lastY = size.height - (lastNormalized * (size.height - 8)) - 4;
    final dotPaint = Paint()..color = color;
    canvas.drawCircle(Offset(size.width, lastY), 2.5, dotPaint);
  }

  @override
  bool shouldRepaint(covariant _MiniSparklinePainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.color != color ||
      oldDelegate.isDark != isDark;
}

/// Interactive division growth chart with Students / Quizzes metric switcher
/// so high student totals never flatten smaller quiz counts onto the zero line.
class _DivisionGrowthChartWidget extends StatefulWidget {
  final GovernanceTheme gTheme;
  final List<Map<String, dynamic>> trajectory;

  const _DivisionGrowthChartWidget({
    required this.gTheme,
    required this.trajectory,
  });

  @override
  State<_DivisionGrowthChartWidget> createState() =>
      _DivisionGrowthChartWidgetState();
}

class _DivisionGrowthChartWidgetState
    extends State<_DivisionGrowthChartWidget> {
  int _metricIndex = 0; // 0: Students, 1: Quizzes Taken

  @override
  Widget build(BuildContext context) {
    final gTheme = widget.gTheme;
    final quizzesColor = AppChartPalette.series2(gTheme.isDark);
    final activeSeries = _metricIndex == 0
        ? LineSeries(
            name: 'Enrolled Students',
            color: gTheme.primary,
            showArea: true,
            points: widget.trajectory
                .map(
                  (t) => TrendPoint(
                    label: t['label'] as String? ?? '',
                    value: (t['cumulativeStudents'] as num?)?.toDouble() ?? 0.0,
                  ),
                )
                .toList(),
          )
        : LineSeries(
            name: 'Quizzes Taken',
            color: quizzesColor,
            showArea: true,
            points: widget.trajectory
                .map(
                  (t) => TrendPoint(
                    label: t['label'] as String? ?? '',
                    value: (t['attempts'] as num?)?.toDouble() ?? 0.0,
                  ),
                )
                .toList(),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _buildTogglePill(
              index: 0,
              icon: Icons.people_outline_rounded,
              label: 'Students',
              color: gTheme.primary,
            ),
            _buildTogglePill(
              index: 1,
              icon: Icons.quiz_outlined,
              label: 'Quizzes',
              color: quizzesColor,
            ),
          ],
        ),
        const SizedBox(height: 8),
        AnalyticsMultiLineChart(
          series: [activeSeries],
          height: 170,
          isDark: gTheme.isDark,
        ),
      ],
    );
  }

  Widget _buildTogglePill({
    required int index,
    required IconData icon,
    required String label,
    required Color color,
  }) {
    final isSelected = _metricIndex == index;
    return InkWell(
      onTap: () => setState(() => _metricIndex = index),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected
              ? color.withValues(alpha: widget.gTheme.isDark ? 0.22 : 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? color : widget.gTheme.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: isSelected ? color : widget.gTheme.textMuted,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: isSelected ? color : widget.gTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
