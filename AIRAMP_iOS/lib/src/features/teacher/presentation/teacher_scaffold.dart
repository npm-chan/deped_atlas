import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../auth/application/auth_provider.dart';
import '../../chat/application/chat_provider.dart';
import '../../../core/components/swipeable_nav_scaffold.dart';
import 'web/teacher_web_scaffold.dart';

class TeacherScaffold extends ConsumerWidget {
  final StatefulNavigationShell navigationShell;

  const TeacherScaffold({super.key, required this.navigationShell});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentUser = ref.watch(authProvider);
    final unreadChatCount = ref.watch(chatProvider).totalUnreadCount;
    if (currentUser?.mustChangePassword == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        context.go('/teacher/profile');
      });
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final screenWidth = MediaQuery.of(context).size.width;

    // Responsive Desktop Web layout with Collapsible Sidebar (Screens >= 900px)
    if (screenWidth >= 900) {
      return TeacherWebScaffold(navigationShell: navigationShell);
    }

    // Mobile / Tablet layout with Swipeable and Auto-hiding Bottom Navigation Bar
    return SwipeableNavScaffold(
      navigationShell: navigationShell,
      // Chat is index 4: disable tab swipe on Chat so conversation dismissibles work cleanly
      swipeDisabledIndices: const {4},
      selectedFontSize: 11,
      unselectedFontSize: 11,
      items: [
        const BottomNavigationBarItem(
          icon: Icon(Icons.dashboard_outlined),
          activeIcon: Icon(Icons.dashboard),
          label: 'Dashboard',
        ),
        const BottomNavigationBarItem(
          icon: Icon(Icons.menu_book_outlined),
          activeIcon: Icon(Icons.menu_book),
          label: 'Subjects',
        ),
        const BottomNavigationBarItem(
          icon: Icon(Icons.calendar_month_outlined),
          activeIcon: Icon(Icons.calendar_month),
          label: 'Schedule',
        ),
        const BottomNavigationBarItem(
          icon: Icon(Icons.people_alt_outlined),
          activeIcon: Icon(Icons.people_alt),
          label: 'Students',
        ),
        BottomNavigationBarItem(
          icon: unreadChatCount > 0
              ? Badge.count(
                  count: unreadChatCount,
                  child: const Icon(Icons.chat_bubble_outline),
                )
              : const Icon(Icons.chat_bubble_outline),
          activeIcon: unreadChatCount > 0
              ? Badge.count(
                  count: unreadChatCount,
                  child: const Icon(Icons.chat_bubble),
                )
              : const Icon(Icons.chat_bubble),
          label: 'Chat',
        ),
      ],
    );
  }
}
