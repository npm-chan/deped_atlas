import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/application/auth_provider.dart';
import '../application/chat_provider.dart';
import '../domain/chat_models.dart';
import 'components/chat_avatar.dart';

/// Meta Messenger-style compose modal supporting:
/// 1. Direct Message (all 4 roles, scoped by institutional policy)
/// 2. Create Group Chat (Teacher, Campus Admin, Super Admin)
class NewConversationModal extends ConsumerStatefulWidget {
  final int initialTab;

  const NewConversationModal({super.key, this.initialTab = 0});

  @override
  ConsumerState<NewConversationModal> createState() =>
      _NewConversationModalState();
}

class _NewConversationModalState extends ConsumerState<NewConversationModal>
    with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _groupNameController = TextEditingController();
  String _searchQuery = '';
  int _activeTabIndex = 0; // 0 = Direct Message, 1 = New Group
  String? _creatingChatUserId;
  bool _creatingGroup = false;
  late TabController _tabController;

  String _selectedRole = 'all'; // 'all', 'teacher', 'admin', 'student'
  String _selectedSection = 'All';
  final Set<String> _selectedGroupMemberIds = {};

  @override
  void initState() {
    super.initState();
    _activeTabIndex = widget.initialTab;
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab,
    );
    _tabController.addListener(() {
      if (_tabController.indexIsChanging) return;
      setState(() => _activeTabIndex = _tabController.index);
    });
    Future.microtask(() {
      if (mounted) {
        ref.read(chatProvider.notifier).loadAvailableUsers();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _groupNameController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  List<String> _getDynamicSectionOptions(List<ChatUser> availableUsers) {
    final set = <String>{'All'};
    for (final u in availableUsers) {
      final clean = u.cleanSection;
      if (clean.isNotEmpty) set.add(clean);
    }
    final list = set.toList()..sort();
    return list;
  }

  List<ChatUser> _filterUsers(List<ChatUser> users, String query) {
    var list = users;

    if (_selectedRole == 'teacher') {
      list = list.where((u) => u.role == 'teacher').toList();
    } else if (_selectedRole == 'admin') {
      list = list
          .where((u) => u.role == 'admin' || u.role == 'super_admin')
          .toList();
    } else if (_selectedRole == 'student') {
      list = list.where((u) => u.role == 'student').toList();
    }

    if (_selectedSection != 'All') {
      final target = _selectedSection.toLowerCase().trim();
      list = list.where((u) {
        final clean = u.cleanSection.toLowerCase();
        return clean == target ||
            (u.section?.toLowerCase().contains(target) ?? false);
      }).toList();
    }

    if (query.trim().isNotEmpty) {
      final lower = query.toLowerCase().trim();
      list = list.where((u) {
        return u.fullName.toLowerCase().contains(lower) ||
            u.email.toLowerCase().contains(lower) ||
            (u.section?.toLowerCase().contains(lower) ?? false) ||
            (u.grade?.toLowerCase().contains(lower) ?? false) ||
            u.roleLabel.toLowerCase().contains(lower);
      }).toList();
    }

    return list;
  }

  Future<void> _handleStartDirectChat(ChatUser user) async {
    setState(() => _creatingChatUserId = user.id);
    final conv = await ref
        .read(chatProvider.notifier)
        .getOrCreateConversation(user.id);
    if (!mounted) return;
    setState(() => _creatingChatUserId = null);
    if (conv != null) {
      Navigator.of(context).pop(conv);
    }
  }

  Future<void> _handleCreateGroup() async {
    final name = _groupNameController.text.trim();
    if (name.isEmpty || _selectedGroupMemberIds.isEmpty) return;

    setState(() => _creatingGroup = true);
    final conv = await ref
        .read(chatProvider.notifier)
        .createGroupConversation(
          name: name,
          memberIds: _selectedGroupMemberIds.toList(),
        );
    if (!mounted) return;
    setState(() => _creatingGroup = false);
    if (conv != null) {
      Navigator.of(context).pop(conv);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(chatProvider);
    final currentUser = ref.watch(authProvider);
    final canCreateGroup = currentUser != null && currentUser.role != 'student';
    final allUsers = chatState.availableUsers;
    final filteredUsers = _filterUsers(allUsers, _searchQuery);
    final screenHeight = MediaQuery.of(context).size.height;

    return Container(
      constraints: BoxConstraints(maxHeight: screenHeight * 0.90),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 24,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: Scaffold(
          backgroundColor: AppTheme.background,
          resizeToAvoidBottomInset: true,
          body: SafeArea(
            top: true,
            bottom: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── Drag Handle Pill ──
                Center(
                  child: Container(
                    margin: const EdgeInsets.only(top: 10, bottom: 8),
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppTheme.border.withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),

                // ── Header ──
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'New Conversation',
                              style: TextStyle(
                                color: AppTheme.text,
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              canCreateGroup
                                  ? 'Message a person or create a group chat'
                                  : 'Message your subject teachers or classmates',
                              style: TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Material(
                        color: AppTheme.surfaceLight,
                        shape: const CircleBorder(),
                        child: InkWell(
                          key: const Key('modal_close_button'),
                          customBorder: const CircleBorder(),
                          onTap: () => Navigator.of(context).pop(),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppTheme.border.withValues(alpha: 0.8),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.close_rounded,
                              color: AppTheme.text,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Segmented Tabs: Direct Message | New Group ──
                if (canCreateGroup) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceLight,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppTheme.border.withValues(alpha: 0.6),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _buildSegmentedTab(
                              title: 'Direct Message',
                              count: allUsers.length,
                              isActive: _activeTabIndex == 0,
                              onTap: () {
                                _tabController.animateTo(0);
                                setState(() => _activeTabIndex = 0);
                              },
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: _buildSegmentedTab(
                              title: 'New Group',
                              count: _selectedGroupMemberIds.isNotEmpty
                                  ? _selectedGroupMemberIds.length
                                  : null,
                              isActive: _activeTabIndex == 1,
                              onTap: () {
                                _tabController.animateTo(1);
                                setState(() => _activeTabIndex = 1);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],

                // ── Group Name Input (when on New Group tab) ──
                if (canCreateGroup && _activeTabIndex == 1) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      controller: _groupNameController,
                      maxLength: 50,
                      buildCounter:
                          (
                            context, {
                            required currentLength,
                            required isFocused,
                            maxLength,
                          }) => null,
                      style: TextStyle(
                        color: AppTheme.text,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Group Name (e.g. Grade 12 Faculty Room)',
                        hintStyle: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 13,
                        ),
                        prefixIcon: Icon(
                          Icons.groups_rounded,
                          color: AppTheme.primary,
                          size: 20,
                        ),
                        filled: true,
                        fillColor: AppTheme.surface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: AppTheme.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: AppTheme.border),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 11,
                          horizontal: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],

                // ── Search Bar ──
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppTheme.border.withValues(alpha: 0.8),
                      ),
                    ),
                    child: Row(
                      children: [
                        const SizedBox(width: 12),
                        Icon(
                          Icons.search_rounded,
                          color: AppTheme.textMuted,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            maxLength: 60,
                            buildCounter:
                                (
                                  context, {
                                  required currentLength,
                                  required isFocused,
                                  maxLength,
                                }) => null,
                            style: TextStyle(
                              color: AppTheme.text,
                              fontSize: 14,
                            ),
                            decoration: InputDecoration(
                              hintText:
                                  'Search name, email, role, or section...',
                              hintStyle: TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 13,
                              ),
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 11,
                              ),
                              isDense: true,
                            ),
                            onChanged: (v) => setState(() => _searchQuery = v),
                          ),
                        ),
                        if (_searchQuery.isNotEmpty)
                          IconButton(
                            icon: Icon(
                              Icons.clear_rounded,
                              color: AppTheme.textMuted,
                              size: 18,
                            ),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // ── Filter Chips ──
                _buildFilterStrip(
                  allUsers,
                  isStudent: currentUser?.role == 'student',
                ),
                const SizedBox(height: 8),

                // ── Content Body ──
                Expanded(
                  child: canCreateGroup
                      ? TabBarView(
                          controller: _tabController,
                          children: [
                            _buildDirectUsersList(filteredUsers),
                            _buildGroupMembersPicker(filteredUsers),
                          ],
                        )
                      : _buildDirectUsersList(filteredUsers),
                ),

                // ── Create Group Footer CTA ──
                if (canCreateGroup && _activeTabIndex == 1)
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      border: Border(top: BorderSide(color: AppTheme.border)),
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed:
                            (_creatingGroup ||
                                _groupNameController.text.trim().isEmpty ||
                                _selectedGroupMemberIds.isEmpty)
                            ? null
                            : _handleCreateGroup,
                        icon: _creatingGroup
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.group_add_rounded, size: 19),
                        label: Text(
                          _creatingGroup
                              ? 'Creating Group...'
                              : 'Create Group (${_selectedGroupMemberIds.length} selected)',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFilterStrip(List<ChatUser> allUsers, {required bool isStudent}) {
    final sections = _getDynamicSectionOptions(allUsers);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          _buildRoleChip('all', 'All'),
          const SizedBox(width: 6),
          _buildRoleChip('teacher', isStudent ? 'My Teachers' : 'Teachers'),
          if (!isStudent) ...[
            const SizedBox(width: 6),
            _buildRoleChip('admin', 'Admins'),
          ],
          const SizedBox(width: 6),
          _buildRoleChip('student', isStudent ? 'Classmates' : 'Students'),
          if (!isStudent &&
              _selectedRole != 'teacher' &&
              sections.length > 1) ...[
            const SizedBox(width: 8),
            Container(height: 16, width: 1, color: AppTheme.border),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.border),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: sections.contains(_selectedSection)
                      ? _selectedSection
                      : 'All',
                  isDense: true,
                  dropdownColor: AppTheme.surface,
                  style: TextStyle(fontSize: 12, color: AppTheme.text),
                  items: sections
                      .map(
                        (s) => DropdownMenuItem(
                          value: s,
                          child: Text(s == 'All' ? 'Section: All' : 'Sec. $s'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _selectedSection = v);
                  },
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDirectUsersList(List<ChatUser> users) {
    if (users.isEmpty) {
      return _buildEmptyUsersState();
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      itemCount: users.length,
      separatorBuilder: (_, _) =>
          Divider(color: AppTheme.border.withValues(alpha: 0.5), height: 1),
      itemBuilder: (context, index) {
        final user = users[index];
        final isCreating = _creatingChatUserId == user.id;
        return InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: isCreating ? null : () => _handleStartDirectChat(user),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Row(
              children: [
                ChatAvatar.fromUser(user, size: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              user.fullName,
                              style: TextStyle(
                                color: AppTheme.text,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          ChatRoleBadge(role: user.role, compact: true),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _userSubtitle(user),
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 12,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (isCreating)
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppTheme.primary,
                    ),
                  )
                else
                  Icon(
                    Icons.chevron_right_rounded,
                    color: AppTheme.textMuted.withValues(alpha: 0.7),
                    size: 20,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildGroupMembersPicker(List<ChatUser> users) {
    if (users.isEmpty) {
      return _buildEmptyUsersState();
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      itemCount: users.length,
      separatorBuilder: (_, _) =>
          Divider(color: AppTheme.border.withValues(alpha: 0.5), height: 1),
      itemBuilder: (context, index) {
        final user = users[index];
        final selected = _selectedGroupMemberIds.contains(user.id);
        return CheckboxListTile(
          value: selected,
          activeColor: AppTheme.primary,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 4,
            vertical: 2,
          ),
          secondary: ChatAvatar.fromUser(user, size: 40),
          title: Row(
            children: [
              Flexible(
                child: Text(
                  user.fullName,
                  style: TextStyle(
                    color: AppTheme.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              ChatRoleBadge(role: user.role, compact: true),
            ],
          ),
          subtitle: Text(
            _userSubtitle(user),
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onChanged: (val) {
            setState(() {
              if (val == true) {
                _selectedGroupMemberIds.add(user.id);
              } else {
                _selectedGroupMemberIds.remove(user.id);
              }
            });
          },
        );
      },
    );
  }

  String _userSubtitle(ChatUser user) {
    final parts = <String>[];
    if (user.isStaff) {
      if (user.email.isNotEmpty) parts.add(user.email);
    } else {
      if (user.grade != null && user.grade!.isNotEmpty) parts.add(user.grade!);
      if (user.cleanSection.isNotEmpty) parts.add('Sec. ${user.cleanSection}');
      if (parts.isEmpty && user.email.isNotEmpty) parts.add(user.email);
    }
    return parts.join(' • ');
  }

  Widget _buildEmptyUsersState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 30),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.people_outline_rounded,
              size: 40,
              color: AppTheme.textMuted.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 12),
            Text(
              'No contacts match',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: AppTheme.text,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Try adjusting your search query or filters.',
              style: TextStyle(fontSize: 12.5, color: AppTheme.textMuted),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSegmentedTab({
    required String title,
    int? count,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: isActive ? AppTheme.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: isActive
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                color: isActive ? AppTheme.primary : AppTheme.textMuted,
              ),
            ),
            if (count != null && count > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 1.5,
                ),
                decoration: BoxDecoration(
                  color: isActive
                      ? AppTheme.primary.withValues(alpha: 0.14)
                      : AppTheme.border.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: isActive ? AppTheme.primary : AppTheme.textMuted,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRoleChip(String roleKey, String label) {
    final isSelected = _selectedRole == roleKey;
    return GestureDetector(
      onTap: () => setState(() => _selectedRole = roleKey),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primary : AppTheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isSelected ? AppTheme.primary : AppTheme.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? Colors.white : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// Helper function to show the New Conversation / New Group modal.
Future<ChatConversation?> showNewConversationModal(
  BuildContext context, {
  int initialTab = 0,
}) {
  return showModalBottomSheet<ChatConversation>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (context) => NewConversationModal(initialTab: initialTab),
  );
}
