import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/animations/app_page_transitions.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../auth/application/auth_provider.dart';
import '../../../chat/application/chat_provider.dart';
import '../../data/admin_repository.dart';
import 'components/admin_command_palette.dart';
import '../../../../core/components/offline_sync_status_pill.dart';
import '../../../../core/components/user_avatar_widget.dart';
import '../../../../core/components/app_logo.dart';

class AdminWebScaffold extends ConsumerStatefulWidget {
  final StatefulNavigationShell navigationShell;

  const AdminWebScaffold({
    super.key,
    required this.navigationShell,
  });

  @override
  ConsumerState<AdminWebScaffold> createState() => _AdminWebScaffoldState();
}

class _AdminWebScaffoldState extends ConsumerState<AdminWebScaffold> {
  bool _isSidebarCollapsed = false;

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  final List<AdminNavItem> _navItems = const [
    AdminNavItem(
      label: 'Analytics & Overview',
      icon: Icons.analytics_outlined,
      activeIcon: Icons.analytics,
      route: '/admin/dashboard',
      branchIndex: 0,
    ),
    AdminNavItem(
      label: 'Student Directory',
      icon: Icons.people_outline,
      activeIcon: Icons.people,
      route: '/admin/students',
      branchIndex: 1,
    ),
    AdminNavItem(
      label: 'Faculty & Teachers',
      icon: Icons.badge_outlined,
      activeIcon: Icons.badge,
      route: '/admin/teachers',
      branchIndex: 2,
    ),
    AdminNavItem(
      label: 'Subjects & Courses',
      icon: Icons.menu_book_outlined,
      activeIcon: Icons.menu_book,
      route: '/admin/subjects',
      branchIndex: 3,
    ),
    AdminNavItem(
      label: 'Enrollment Keys',
      icon: Icons.key_outlined,
      activeIcon: Icons.key,
      route: '/admin/keys',
      branchIndex: 4,
    ),
    AdminNavItem(
      label: 'Announcements & Inquiries',
      icon: Icons.campaign_outlined,
      activeIcon: Icons.campaign,
      route: '/admin/announcements',
      branchIndex: 5,
    ),
    AdminNavItem(
      label: 'Messages & Chat',
      icon: Icons.chat_bubble_outline_rounded,
      activeIcon: Icons.chat_bubble_rounded,
      route: '/admin/chat',
      branchIndex: 10,
      isChat: true,
    ),
    AdminNavItem(
      label: 'Quiz Scores & Results',
      icon: Icons.assignment_turned_in_outlined,
      activeIcon: Icons.assignment_turned_in,
      route: '/admin/scores',
      branchIndex: 6,
    ),
    AdminNavItem(
      label: 'Class Sections',
      icon: Icons.groups_outlined,
      activeIcon: Icons.groups,
      route: '/admin/sections',
      branchIndex: 7,
    ),
    AdminNavItem(
      label: 'Class Schedules',
      icon: Icons.calendar_month_outlined,
      activeIcon: Icons.calendar_month,
      route: '/admin/schedules',
      branchIndex: 8,
    ),
  ];

  void _onSelectTab(int index) {
    // Enforce first-login mandatory password change lock on Campus Admin sidebar/palette
    if (ref.read(authProvider)?.mustChangePassword == true && index != 9) {
      widget.navigationShell.goBranch(9, initialLocation: false);
      return;
    }
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  void _openCommandPalette() {
    AdminCommandPalette.show(context, onSelectTab: _onSelectTab);
  }

  void _showMoreHubModal(BuildContext context) {
    final currentIdx = widget.navigationShell.currentIndex;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return Material(
          color: AppTheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              border: Border.all(color: AppTheme.border),
            ),
            child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppTheme.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Administrative Modules',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.text,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Access institutional tools and configuration',
                              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        color: AppTheme.textSecondary,
                        onPressed: () => Navigator.pop(sheetCtx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(height: 1, color: AppTheme.border),
                  const SizedBox(height: 8),
                  _buildHubTile(
                    icon: Icons.key_outlined,
                    activeIcon: Icons.key,
                    title: 'Enrollment Keys',
                    subtitle: 'Class section access keys & usage limits',
                    isSelected: currentIdx == 4,
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      _onSelectTab(4);
                    },
                  ),
                  _buildHubTile(
                    icon: Icons.campaign_outlined,
                    activeIcon: Icons.campaign,
                    title: 'Announcements & Inquiries',
                    subtitle: 'Broadcast alerts and communications',
                    isSelected: currentIdx == 5,
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      _onSelectTab(5);
                    },
                  ),
                  _buildHubTile(
                    icon: Icons.chat_bubble_outline_rounded,
                    activeIcon: Icons.chat_bubble_rounded,
                    title: 'Messages & Chat',
                    subtitle: 'Direct & section group messaging across campus',
                    isSelected: currentIdx == 10,
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      _onSelectTab(10);
                    },
                  ),
                  _buildHubTile(
                    icon: Icons.assignment_turned_in_outlined,
                    activeIcon: Icons.assignment_turned_in,
                    title: 'Quiz Scores & Results',
                    subtitle: 'Academic assessment performance & grading',
                    isSelected: currentIdx == 6,
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      _onSelectTab(6);
                    },
                  ),
                  _buildHubTile(
                    icon: Icons.groups_outlined,
                    activeIcon: Icons.groups,
                    title: 'Class Sections',
                    subtitle: 'Section allocations, year levels & rooms',
                    isSelected: currentIdx == 7,
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      _onSelectTab(7);
                    },
                  ),
                  _buildHubTile(
                    icon: Icons.calendar_month_outlined,
                    activeIcon: Icons.calendar_month,
                    title: 'Class Schedules',
                    subtitle: 'Master timetable & teaching allocations',
                    isSelected: currentIdx == 8,
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      _onSelectTab(8);
                    },
                  ),
                  _buildHubTile(
                    icon: Icons.person_outline,
                    activeIcon: Icons.person,
                    title: 'Admin Profile & Settings',
                    subtitle: 'Credentials, personal details & preferences',
                    isSelected: currentIdx == 9,
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      context.go('/admin/profile');
                    },
                  ),
                  const SizedBox(height: 8),
                  Divider(height: 1, color: AppTheme.border),
                  const SizedBox(height: 6),
                  ListTile(
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.background,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(Icons.menu_open_rounded, size: 20, color: AppTheme.primary),
                    ),
                    title: Text(
                      'Open Full Navigation Drawer',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.text),
                    ),
                    trailing: const Icon(Icons.chevron_right, size: 18),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      _scaffoldKey.currentState?.openDrawer();
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

  Widget _buildHubTile({
    required IconData icon,
    required IconData activeIcon,
    required String title,
    required String subtitle,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primary.withValues(alpha: 0.12) : AppTheme.background,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          isSelected ? activeIcon : icon,
          size: 20,
          color: isSelected ? AppTheme.primary : AppTheme.textSecondary,
        ),
      ),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 14,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
          color: isSelected ? AppTheme.primary : AppTheme.text,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
      ),
      trailing: isSelected
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'ACTIVE',
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppTheme.primary),
              ),
            )
          : const Icon(Icons.chevron_right, size: 18),
      dense: true,
      contentPadding: const EdgeInsets.symmetric(vertical: 2),
      onTap: onTap,
    );
  }

  String _getPageTitle() {
    final currentIndex = widget.navigationShell.currentIndex;
    for (final item in _navItems) {
      if (item.branchIndex == currentIndex) return item.label;
    }
    if (currentIndex == 9) {
      return 'Admin Profile & Settings';
    }
    return 'Admin Management';
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(themeProvider);
    final isDark = AppTheme.isDark;
    final currentUser = ref.watch(authProvider);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _openCommandPalette,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _openCommandPalette,
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= 1024;
            final isTablet = constraints.maxWidth >= 720 && constraints.maxWidth < 1024;
            final isMobile = constraints.maxWidth < 720;

            final effectiveCollapsed = isTablet || _isSidebarCollapsed;

            if (isMobile) {
              final currentIdx = widget.navigationShell.currentIndex;
              final bottomNavIndex = currentIdx < 4 ? currentIdx : 4;

              return Scaffold(
                key: _scaffoldKey,
                backgroundColor: AppTheme.background,
                appBar: AppBar(
                  backgroundColor: AppTheme.surface,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  leading: IconButton(
                    icon: Icon(Icons.menu_rounded, color: AppTheme.text),
                    tooltip: 'Navigation Menu',
                    onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                  ),
                  title: Text(
                    _getPageTitle(),
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppTheme.text),
                    overflow: TextOverflow.ellipsis,
                  ),
                  actions: [
                    if (!kIsWeb)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: OfflineSyncStatusPill(compact: true),
                      ),
                    IconButton(
                      tooltip: 'Messages & Chat',
                      icon: Builder(
                        builder: (context) {
                          final unread = ref.watch(chatProvider).totalUnreadCount;
                          final icon = Icon(
                            Icons.chat_bubble_outline_rounded,
                            color: AppTheme.text,
                          );
                          return unread > 0
                              ? Badge.count(count: unread, child: icon)
                              : icon;
                        },
                      ),
                      onPressed: () => _onSelectTab(10),
                    ),
                    IconButton(
                      tooltip: 'Search (Ctrl+K)',
                      icon: Icon(Icons.search, color: AppTheme.text),
                      onPressed: _openCommandPalette,
                    ),
                    IconButton(
                      tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
                      icon: Icon(isDark ? Icons.light_mode : Icons.dark_mode, color: isDark ? AppTheme.warning : AppTheme.primary),
                      onPressed: () => ref.read(themeProvider.notifier).toggleTheme(),
                    ),
                  ],
                ),
                drawer: Drawer(
                  backgroundColor: AppTheme.surface,
                  child: _buildSidebarContent(
                    isCollapsed: false,
                    isDrawer: true,
                    currentUser: currentUser,
                    isDark: isDark,
                  ),
                ),
                body: widget.navigationShell,
                bottomNavigationBar: Container(
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    border: Border(top: BorderSide(color: AppTheme.border, width: 1)),
                  ),
                  child: SafeArea(
                    top: false,
                    child: BottomNavigationBar(
                      backgroundColor: AppTheme.surface,
                      type: BottomNavigationBarType.fixed,
                      selectedItemColor: AppTheme.primary,
                      unselectedItemColor: AppTheme.textMuted,
                      showUnselectedLabels: true,
                      selectedFontSize: 10,
                      unselectedFontSize: 10,
                      currentIndex: bottomNavIndex,
                      onTap: (tabIndex) {
                        if (tabIndex == 4) {
                          _showMoreHubModal(context);
                        } else {
                          _onSelectTab(tabIndex);
                        }
                      },
                      items: const [
                        BottomNavigationBarItem(
                          icon: Icon(Icons.analytics_outlined),
                          activeIcon: Icon(Icons.analytics),
                          label: 'Analytics',
                        ),
                        BottomNavigationBarItem(
                          icon: Icon(Icons.people_outline),
                          activeIcon: Icon(Icons.people),
                          label: 'Students',
                        ),
                        BottomNavigationBarItem(
                          icon: Icon(Icons.badge_outlined),
                          activeIcon: Icon(Icons.badge),
                          label: 'Faculty',
                        ),
                        BottomNavigationBarItem(
                          icon: Icon(Icons.menu_book_outlined),
                          activeIcon: Icon(Icons.menu_book),
                          label: 'Subjects',
                        ),
                        BottomNavigationBarItem(
                          icon: Icon(Icons.grid_view_outlined),
                          activeIcon: Icon(Icons.grid_view_rounded),
                          label: 'More',
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

        return Scaffold(
          backgroundColor: AppTheme.background,
          body: Row(
            children: [
              // Persistent Responsive Sidebar with Smooth Hardware-Accelerated Clipping
              RepaintBoundary(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  width: effectiveCollapsed ? 76 : 260,
                  clipBehavior: Clip.hardEdge,
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    border: Border(right: BorderSide(color: AppTheme.border, width: 1)),
                  ),
                  child: OverflowBox(
                    minWidth: 76,
                    maxWidth: 260,
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: 260,
                      child: _buildSidebarContent(
                        isCollapsed: effectiveCollapsed,
                        isDrawer: false,
                        currentUser: currentUser,
                        isDark: isDark,
                      ),
                    ),
                  ),
                ),
              ),

              // Main Content Area with Isolated RepaintBoundary
              Expanded(
                child: RepaintBoundary(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Top Navigation Bar (Stretches full width, pushing theme toggle and role badge to far right)
                      _buildTopBar(context, isDark, currentUser, isDesktop, constraints.maxWidth),
                      // Super Admin Campus Oversight Notification Banner
                      if (currentUser?.role == 'super_admin')
                        _buildSuperAdminInspectBanner(context),
                      // Main View Content
                      Expanded(
                        child: AppBranchTransition(
                          currentIndex: widget.navigationShell.currentIndex,
                          child: widget.navigationShell,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  ),
);
  }

  Widget _buildTopBar(BuildContext context, bool isDark, dynamic currentUser, bool isDesktop, double screenWidth) {
    return Container(
      height: 64,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(bottom: BorderSide(color: AppTheme.border, width: 1)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Sidebar Toggle Button
          IconButton(
            tooltip: _isSidebarCollapsed ? 'Expand sidebar' : 'Collapse sidebar',
            icon: Icon(
              _isSidebarCollapsed ? Icons.menu_open : Icons.menu,
              color: AppTheme.textSecondary,
            ),
            onPressed: () {
              setState(() => _isSidebarCollapsed = !_isSidebarCollapsed);
            },
          ),
          const SizedBox(width: 8),
          if (_isSidebarCollapsed || !isDesktop) ...[
            AppLogo.mark(size: 32, isDark: isDark),
            const SizedBox(width: 10),
          ],

          // Breadcrumb Title (scrollable/flexible so it never overflows when space is tight)
          Flexible(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Portal',
                    style: TextStyle(fontSize: 14, color: AppTheme.textMuted),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(Icons.chevron_right, size: 16, color: AppTheme.textMuted),
                  ),
                  Text(
                    _getPageTitle(),
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.text),
                  ),
                ],
              ),
            ),
          ),

          // Command Palette Quick Search Pill
          if (isDesktop) ...[
            const SizedBox(width: 16),
            InkWell(
              onTap: _openCommandPalette,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.background,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.search, size: 16, color: AppTheme.textMuted),
                    if (screenWidth >= 1400) ...[
                      const SizedBox(width: 8),
                      Text(
                        'Search or jump to...',
                        style: TextStyle(fontSize: 13, color: AppTheme.textMuted),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Text(
                        'Ctrl K',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppTheme.textMuted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          // Spacer pushes theme toggle and role badge to the absolute far right
          const Spacer(),

          // Persistent Offline-Sync Status Indicator (Mobile Only)
          if (!kIsWeb) ...[
            const OfflineSyncStatusPill(),
            const SizedBox(width: 12),
          ],

          // Campus Switcher for Super Admin or School Badge for Admin
          _buildCampusSwitcher(currentUser),
          const SizedBox(width: 12),

          // Theme Toggle Icon
          Container(
            decoration: BoxDecoration(
              color: AppTheme.background,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.border),
            ),
            child: IconButton(
              iconSize: 20,
              tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
              icon: Icon(isDark ? Icons.light_mode : Icons.dark_mode, color: isDark ? AppTheme.warning : AppTheme.primary),
              onPressed: () => ref.read(themeProvider.notifier).toggleTheme(),
            ),
          ),
          const SizedBox(width: 12),

          // Return to Super Admin Hub (Only shown when Super Admin is inspecting campus)
          if (currentUser?.role == 'super_admin') ...[
            ElevatedButton.icon(
              onPressed: () => context.go('/super-admin'),
              icon: const Icon(Icons.shield_rounded, size: 14),
              label: const Text('Super Admin Hub'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF7C3AED),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: const Size(0, 32),
                textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
            const SizedBox(width: 12),
          ],

          // Role & Profile Badge (Clickable to jump to /admin/profile)
          Tooltip(
            message: 'View & Edit Profile (${currentUser?.fullName ?? "Admin"})',
            child: InkWell(
              onTap: () => context.go('/admin/profile'),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: isDark ? AppTheme.darkSurfaceLight : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: widget.navigationShell.currentIndex == 9
                        ? AppTheme.primary
                        : (isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
                    width: widget.navigationShell.currentIndex == 9 ? 1.5 : 1.0,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    UserAvatarWidget(
                      imageSource: currentUser?.profileImage,
                      fallbackInitial: (currentUser?.fullName.isNotEmpty == true) ? currentUser!.fullName[0].toUpperCase() : 'A',
                      size: 18,
                      backgroundColor: AppTheme.primarySoft,
                      textColor: AppTheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      currentUser?.role == 'super_admin' ? 'SUPER ADMIN' : 'ADMINISTRATOR',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6,
                        color: widget.navigationShell.currentIndex == 9
                            ? AppTheme.primary
                            : (isDark ? AppTheme.darkText : AppTheme.lightText),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCampusSwitcher(dynamic currentUser) {
    final schools = ref.watch(schoolsListProvider);
    final selectedSchoolId = ref.watch(superAdminSelectedSchoolProvider);
    final isSuperAdmin = currentUser?.role == 'super_admin';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (!isSuperAdmin) {
      final userSchoolId = currentUser?.schoolId ?? 'sch_main';
      final matchedSchool = schools.firstWhere(
        (s) => s['id'] == userSchoolId,
        orElse: () => {'name': 'Main Campus', 'code': 'ADM-01'},
      );
      final schoolDisplayName = matchedSchool['code'] != null && matchedSchool['code'].toString().isNotEmpty
          ? '${matchedSchool['code']}'
          : 'ADM-01';

      return Tooltip(
        message: matchedSchool['name'] != null && matchedSchool['name'].toString().isNotEmpty
            ? '${matchedSchool['name']} (${matchedSchool['code']})'
            : 'School Campus',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: isDark ? AppTheme.darkSurfaceLight : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.school_outlined, size: 14, color: isDark ? AppTheme.darkTextSecondary : AppTheme.lightTextSecondary),
              const SizedBox(width: 6),
              Text(
                schoolDisplayName,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: isDark ? AppTheme.darkText : AppTheme.lightText,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final currentSchoolName = selectedSchoolId == null
        ? 'All Campuses'
        : (schools.firstWhere(
            (s) => s['id'] == selectedSchoolId,
            orElse: () => {'name': 'Campus', 'code': selectedSchoolId},
          )['code'] ?? selectedSchoolId);

    return PopupMenuButton<String?>(
      tooltip: 'Filter or Switch Campus Scope',
      initialValue: selectedSchoolId,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      color: AppTheme.surface,
      elevation: 6,
      onSelected: (val) {
        ref.read(superAdminSelectedSchoolProvider.notifier).state = val;
      },
      itemBuilder: (context) {
        return [
          PopupMenuItem<String?>(
            value: null,
            child: Row(
              children: [
                Icon(
                  Icons.public_rounded,
                  size: 16,
                  color: selectedSchoolId == null ? AppTheme.primary : AppTheme.textSecondary,
                ),
                const SizedBox(width: 10),
                Text(
                  'All Campuses (Global View)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selectedSchoolId == null ? FontWeight.bold : FontWeight.normal,
                    color: selectedSchoolId == null ? AppTheme.primary : AppTheme.text,
                  ),
                ),
              ],
            ),
          ),
          const PopupMenuDivider(),
          ...schools.map((s) {
            final sId = s['id'] as String;
            final isSelected = sId == selectedSchoolId;
            return PopupMenuItem<String?>(
              value: sId,
              child: Row(
                children: [
                    Icon(
                    Icons.account_balance_rounded,
                    size: 16,
                    color: isSelected ? AppTheme.primary : AppTheme.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${s['name']} (${s['code']})',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        color: isSelected ? AppTheme.primary : AppTheme.text,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            );
          }),
        ];
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selectedSchoolId == null
              ? AppTheme.background
              : AppTheme.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selectedSchoolId == null
                ? AppTheme.border
                : AppTheme.primary.withValues(alpha: 0.25),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selectedSchoolId == null ? Icons.public_rounded : Icons.account_balance_rounded,
              size: 14,
              color: selectedSchoolId == null ? AppTheme.textSecondary : AppTheme.primary,
            ),
            const SizedBox(width: 6),
            Text(
              currentSchoolName,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: selectedSchoolId == null ? AppTheme.text : AppTheme.primary,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.arrow_drop_down, size: 16, color: AppTheme.textSecondary),
          ],
        ),
      ),
    );
  }

  Widget _buildSidebarContent({
    required bool isCollapsed,
    required bool isDrawer,
    required dynamic currentUser,
    required bool isDark,
  }) {
    final activeIndex = widget.navigationShell.currentIndex;

    return Column(
      children: [
        // App Brand Header
        Container(
          height: 72,
          padding: const EdgeInsets.symmetric(horizontal: 19),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: AppTheme.border, width: 1)),
          ),
          child: Row(
            children: [
              // Logo: 38px width
              AppLogo.mark(
                size: 38,
                isDark: isDark,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Opacity(
                  opacity: isCollapsed ? 0.0 : 1.0,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AIRAMP',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppTheme.text, letterSpacing: 0.5),
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                      ),
                      Text(
                        'Web Admin Portal',
                        style: TextStyle(fontSize: 11, color: AppTheme.textMuted, fontWeight: FontWeight.w500),
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // Navigation Items + Bottom Section — all in one scrollable area
        // so the bottom user card / sign-out never gets clipped on short viewports
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // ── Navigation Items ──
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
                        child: Column(
                          children: List.generate(_navItems.length, (index) {
                            final item = _navItems[index];
                            final isSelected = activeIndex == item.branchIndex;
                            final unreadChatCount = item.isChat
                                ? ref.watch(chatProvider).totalUnreadCount
                                : 0;

                            final iconWidget = Icon(
                              isSelected ? item.activeIcon : item.icon,
                              color: isSelected
                                  ? (isDark ? AppTheme.primaryLight : AppTheme.primary)
                                  : AppTheme.textSecondary,
                              size: 20,
                            );

                            final navItemWidget = InkWell(
                              onTap: () {
                                if (isDrawer) Navigator.pop(context);
                                _onSelectTab(item.branchIndex);
                              },
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                height: 42,
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? (isDark ? AppTheme.darkSurfaceLight : const Color(0xFFF1F5F9))
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                  border: isSelected
                                      ? Border.all(color: isDark ? AppTheme.darkBorder : const Color(0xFFE2E8F0))
                                      : Border.all(color: Colors.transparent),
                                ),
                                child: Row(
                                  children: [
                                    // Fixed Leading Icon Box (56px width): With 10px list margin, icon center is at 10 + 28 = 38px
                                    SizedBox(
                                      width: 56,
                                      child: Center(
                                        child: (isCollapsed && unreadChatCount > 0)
                                            ? Badge.count(
                                                count: unreadChatCount,
                                                child: iconWidget,
                                              )
                                            : iconWidget,
                                      ),
                                    ),
                                    // Label
                                    Expanded(
                                      child: Opacity(
                                        opacity: isCollapsed ? 0.0 : 1.0,
                                        child: Text(
                                          item.label,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                                            color: isSelected ? AppTheme.text : AppTheme.textSecondary,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                    if (!isCollapsed && unreadChatCount > 0)
                                      Container(
                                        margin: const EdgeInsets.only(right: 10),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppTheme.primary,
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          unreadChatCount > 99
                                              ? '99+'
                                              : '$unreadChatCount',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: isCollapsed
                                  ? Tooltip(
                                      message: item.label,
                                      preferBelow: false,
                                      waitDuration: const Duration(milliseconds: 250),
                                      child: navItemWidget,
                                    )
                                  : navItemWidget,
                            );
                          }),
                        ),
                      ),

                      // ── Bottom User Card & Sign Out ──
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          border: Border(top: BorderSide(color: AppTheme.border, width: 1)),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // User Profile Section (Clickable to /admin/profile)
                            Tooltip(
                              message: isCollapsed ? 'Profile & Settings (${currentUser?.fullName ?? "Admin"})' : 'Click to view & edit profile',
                              child: InkWell(
                                onTap: () {
                                  if (isDrawer) Navigator.pop(context);
                                  context.go('/admin/profile');
                                },
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  height: 48,
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: activeIndex == 9
                                        ? (isDark ? AppTheme.darkSurfaceLight : const Color(0xFFF1F5F9))
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: activeIndex == 9
                                          ? (isDark ? AppTheme.darkBorder : const Color(0xFFE2E8F0))
                                          : Colors.transparent,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 48,
                                        child: Center(
                                          child: UserAvatarWidget(
                                            imageSource: currentUser?.profileImage,
                                            fallbackInitial: currentUser?.fullName.isNotEmpty == true ? currentUser!.fullName[0].toUpperCase() : 'A',
                                            size: 36,
                                            backgroundColor: AppTheme.primarySoft,
                                            textColor: AppTheme.primary,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: Opacity(
                                          opacity: isCollapsed ? 0.0 : 1.0,
                                          child: Padding(
                                            padding: const EdgeInsets.only(left: 8),
                                            child: Column(
                                              mainAxisAlignment: MainAxisAlignment.center,
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        currentUser?.fullName ?? 'Administrator',
                                                        style: TextStyle(
                                                          fontSize: 13,
                                                          fontWeight: FontWeight.bold,
                                                          color: activeIndex == 9 ? AppTheme.primary : AppTheme.text,
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ),
                                                    Icon(Icons.edit_outlined, size: 13, color: activeIndex == 9 ? AppTheme.primary : AppTheme.textMuted),
                                                  ],
                                                ),
                                                Text(
                                                  currentUser?.email ?? 'admin@airamp.edu',
                                                  style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),

                            // Logout Action
                            InkWell(
                              onTap: () => _confirmLogout(context),
                              borderRadius: BorderRadius.circular(10),
                              child: Container(
                                height: 40,
                                decoration: BoxDecoration(
                                  color: isDark ? AppTheme.darkSurfaceLight.withValues(alpha: 0.5) : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                                  ),
                                ),
                                child: isCollapsed
                                    ? Tooltip(
                                        message: 'Sign Out',
                                        preferBelow: false,
                                        waitDuration: const Duration(milliseconds: 250),
                                        child: Center(
                                          child: Icon(Icons.logout, size: 18, color: AppTheme.textSecondary),
                                        ),
                                      )
                                    : Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Icon(Icons.logout, size: 16, color: AppTheme.textSecondary),
                                          const SizedBox(width: 8),
                                          Text(
                                            'Sign Out',
                                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.textSecondary),
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _confirmLogout(BuildContext context) {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.error.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.logout_rounded, color: AppTheme.error, size: 20),
            ),
            const SizedBox(width: 12),
            Text(
              'Sign Out',
              style: TextStyle(color: AppTheme.text, fontWeight: FontWeight.bold, fontSize: 18),
            ),
          ],
        ),
        content: Text(
          'Are you sure you want to sign out of the Admin Console?',
          style: TextStyle(color: AppTheme.textSecondary, fontSize: 14, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: Text(
              'Cancel',
              style: TextStyle(color: AppTheme.textMuted, fontWeight: FontWeight.w600),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(dialogCtx).pop();
              await ref.read(authProvider.notifier).logout();
              if (context.mounted) {
                context.go('/login');
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.error,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            ),
            child: const Text('Sign Out', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildSuperAdminInspectBanner(BuildContext context) {
    final selectedSchoolId = ref.watch(superAdminSelectedSchoolProvider);
    final schools = ref.watch(schoolsListProvider);
    final currentSchool = schools.firstWhere(
      (s) => s['id'] == selectedSchoolId,
      orElse: () => {'name': 'All Campuses (Global View)', 'code': selectedSchoolId ?? 'GLOBAL'},
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF5B21B6), Color(0xFF2E1065)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.shield_rounded, size: 16, color: Colors.amber),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Super Admin Oversight: Currently inspecting campus [${currentSchool['name']} (${currentSchool['code']})]. Changes apply to this campus scope.',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            onPressed: () => context.go('/super-admin'),
            icon: const Icon(Icons.arrow_back_rounded, size: 13),
            label: const Text('Return to Super Admin Hub'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white60),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: const Size(0, 30),
              textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
            ),
          ),
        ],
      ),
    );
  }
}

class AdminNavItem {
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final String route;
  final int branchIndex;
  final bool isChat;

  const AdminNavItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.route,
    required this.branchIndex,
    this.isChat = false,
  });
}
