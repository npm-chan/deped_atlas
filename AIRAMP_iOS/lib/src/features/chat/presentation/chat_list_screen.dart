import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/animations/app_transitions.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/theme_provider.dart';
import '../../auth/application/auth_provider.dart';
import '../application/chat_provider.dart';
import '../domain/chat_models.dart';
import 'chat_room_screen.dart';
import 'components/chat_avatar.dart';
import 'components/chat_details_panel.dart';
import 'new_conversation_modal.dart';

class ChatListScreen extends ConsumerStatefulWidget {
  final String? initialConversationId;

  const ChatListScreen({super.key, this.initialConversationId});

  @override
  ConsumerState<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends ConsumerState<ChatListScreen> {
  int _selectedTab = 0; // 0 = Chats, 1 = Contacts
  String? _activeConversationId;
  bool _showDetailsPanel = false;

  final TextEditingController _convoSearchController = TextEditingController();
  final TextEditingController _contactSearchController =
      TextEditingController();

  String _convoSearchQuery = '';
  String _contactSearchQuery = '';
  String _chatFilter =
      'all'; // 'all' | 'unread' | 'groups' | 'direct' | 'archived'
  String _selectedRole = 'all'; // 'all' | 'teacher' | 'admin' | 'student'
  String _selectedSection = 'All';
  String _selectedCampus = 'All';

  @override
  void initState() {
    super.initState();
    _activeConversationId = widget.initialConversationId;
    Future.microtask(() async {
      if (!mounted) return;
      await ref.read(chatProvider.notifier).loadAvailableUsers();
      if (!mounted) return;
      await ref.read(chatProvider.notifier).loadLocalConversations();
    });
  }

  @override
  void dispose() {
    _convoSearchController.dispose();
    _contactSearchController.dispose();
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

  List<String> _getDynamicCampusOptions(
    List<ChatConversation> convos,
    List<ChatUser> users,
  ) {
    final set = <String>{'All'};
    for (final c in convos) {
      if (c.schoolId != null && c.schoolId!.trim().isNotEmpty) {
        set.add(c.schoolId!.trim());
      }
    }
    for (final u in users) {
      if (u.schoolId != null && u.schoolId!.trim().isNotEmpty) {
        set.add(u.schoolId!.trim());
      }
    }
    final list = set.toList()..sort();
    return list;
  }

  void _openConversation(String conversationId) {
    if (MediaQuery.of(context).size.width >= 900) {
      setState(() {
        _activeConversationId = conversationId;
        _selectedTab = 0;
      });
    } else {
      context.push('/chat/$conversationId');
    }
  }

  Future<void> _openNewConversationModal(
    BuildContext context, {
    int initialTab = 0,
  }) async {
    final conv = await showNewConversationModal(
      context,
      initialTab: initialTab,
    );
    if (conv != null && mounted) {
      _openConversation(conv.id);
    }
  }

  Future<void> _startDirectChat(ChatUser user) async {
    final conv = await ref
        .read(chatProvider.notifier)
        .getOrCreateConversation(user.id);
    if (conv != null && mounted) {
      _openConversation(conv.id);
    }
  }

  List<ChatUser> _getFilteredContacts(List<ChatUser> allUsers) {
    var list = allUsers;

    if (_selectedRole == 'teacher') {
      list = list.where((u) => u.role == 'teacher').toList();
    } else if (_selectedRole == 'admin') {
      list = list
          .where((u) => u.role == 'admin' || u.role == 'super_admin')
          .toList();
    } else if (_selectedRole == 'student') {
      list = list.where((u) => u.role == 'student').toList();
    }

    if (_selectedCampus != 'All') {
      list = list
          .where(
            (u) =>
                u.role == 'super_admin' ||
                (u.schoolId ?? 'sch_main') == _selectedCampus,
          )
          .toList();
    }

    if (_selectedSection != 'All') {
      final target = _selectedSection.toLowerCase().trim();
      list = list.where((u) {
        final clean = u.cleanSection.toLowerCase();
        return clean == target ||
            (u.section?.toLowerCase().contains(target) ?? false);
      }).toList();
    }

    if (_contactSearchQuery.trim().isNotEmpty) {
      final q = _contactSearchQuery.toLowerCase().trim();
      list = list.where((u) {
        return u.fullName.toLowerCase().contains(q) ||
            u.email.toLowerCase().contains(q) ||
            (u.section?.toLowerCase().contains(q) ?? false) ||
            (u.grade?.toLowerCase().contains(q) ?? false) ||
            u.roleLabel.toLowerCase().contains(q);
      }).toList();
    }

    // Online contacts bubble to top naturally
    list = List<ChatUser>.from(list)
      ..sort((a, b) {
        if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
        return a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
      });

    return list;
  }

  List<ChatConversation> _getFilteredConversations(
    List<ChatConversation> conversations,
  ) {
    var list = conversations.where((c) {
      if (_chatFilter == 'archived') return c.isArchived;
      if (c.isArchived) return false;
      if (_chatFilter == 'unread') return c.unreadCount > 0;
      if (_chatFilter == 'groups') return c.isGroup;
      if (_chatFilter == 'direct') return !c.isGroup;
      return true;
    }).toList();

    if (_selectedCampus != 'All') {
      list = list
          .where((c) => (c.schoolId ?? 'sch_main') == _selectedCampus)
          .toList();
    }

    if (_convoSearchQuery.trim().isNotEmpty) {
      final q = _convoSearchQuery.toLowerCase().trim();
      list = list.where((c) {
        final nameMatch = (c.name ?? '').toLowerCase().contains(q);
        final lastMsgMatch = c.previewSnippet.toLowerCase().contains(q);
        final secMatch = (c.sectionKey ?? '').toLowerCase().contains(q);
        return nameMatch || lastMsgMatch || secMatch;
      }).toList();
    }

    return list;
  }

  String _formatRelativeTime(ChatConversation convo) {
    final raw = convo.lastMessage?.createdAt ?? convo.lastMessageAt;
    return ChatTime.formatRelativeInboxPht(
      raw,
      messageId: convo.lastMessage?.id,
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(themeProvider);
    final chatState = ref.watch(chatProvider);
    final currentUser = ref.watch(authProvider);

    // Guard against ghost deleted active conversation on desktop
    if (_activeConversationId != null &&
        !chatState.conversations.any((c) => c.id == _activeConversationId)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _activeConversationId = null;
            _showDetailsPanel = false;
          });
        }
      });
    }

    final filteredConversations = _getFilteredConversations(
      chatState.conversations,
    );
    final filteredContacts = _getFilteredContacts(chatState.availableUsers);

    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth >= 900;
    final canDockDetails = screenWidth >= 1220;
    final sidebarWidth = (screenWidth * 0.28).clamp(330.0, 395.0);

    final listPane = _buildListPane(
      context,
      filteredConversations,
      filteredContacts,
      chatState,
      currentUser,
      isDesktop: isDesktop,
    );

    if (isDesktop) {
      return Scaffold(
        backgroundColor: AppTheme.background,
        body: SafeArea(
          child: Row(
            children: [
              // ── Pane 1: Messenger Inbox / Contacts Sidebar ──
              SizedBox(
                width: sidebarWidth,
                child: Container(
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    border: Border(right: BorderSide(color: AppTheme.border)),
                  ),
                  child: listPane,
                ),
              ),

              // ── Pane 2: Active Chat Room ──
              Expanded(
                child: _activeConversationId != null
                    ? ChatRoomScreen(
                        key: ValueKey(_activeConversationId),
                        conversationId: _activeConversationId!,
                        isEmbedded: true,
                        isDetailsOpen: canDockDetails && _showDetailsPanel,
                        onToggleDetails: canDockDetails
                            ? () => setState(
                                () => _showDetailsPanel = !_showDetailsPanel,
                              )
                            : null,
                        onConversationDeleted: () {
                          setState(() {
                            _activeConversationId = null;
                            _showDetailsPanel = false;
                          });
                        },
                      )
                    : _buildDesktopChatPlaceholder(context, currentUser),
              ),

              // ── Pane 3: Collapsible Messenger Details Drawer ──
              if (canDockDetails &&
                  _showDetailsPanel &&
                  _activeConversationId != null)
                SizedBox(
                  width: 300,
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      border: Border(left: BorderSide(color: AppTheme.border)),
                    ),
                    child: ChatDetailsPanel(
                      key: ValueKey('details_$_activeConversationId'),
                      conversationId: _activeConversationId!,
                      onClose: () => setState(() => _showDetailsPanel = false),
                      onDeleted: () {
                        setState(() {
                          _activeConversationId = null;
                          _showDetailsPanel = false;
                        });
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(child: listPane),
    );
  }

  Widget _buildDesktopChatPlaceholder(BuildContext context, User? currentUser) {
    final canCreateGroup = currentUser != null && currentUser.role != 'student';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.forum_rounded,
                size: 50,
                color: AppTheme.primary,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Select a Conversation',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: AppTheme.text,
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Text(
                'Choose a thread from the left or start a new direct message or group chat across your school.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  color: AppTheme.textSecondary,
                  height: 1.45,
                ),
              ),
            ),
            const SizedBox(height: 22),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () =>
                      _openNewConversationModal(context, initialTab: 0),
                  icon: const Icon(Icons.edit_square, size: 17),
                  label: const Text(
                    'New Message',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                if (canCreateGroup)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () =>
                        _openNewConversationModal(context, initialTab: 1),
                    icon: const Icon(Icons.group_add_rounded, size: 18),
                    label: const Text(
                      'New Group Chat',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildListPane(
    BuildContext context,
    List<ChatConversation> filteredConversations,
    List<ChatUser> filteredContacts,
    ChatState chatState,
    User? currentUser, {
    required bool isDesktop,
  }) {
    final canCreateGroup = currentUser != null && currentUser.role != 'student';
    final activeConvoCount = chatState.conversations
        .where((c) => !c.isArchived)
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Messenger Header ──
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 14, 0),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Messages & Contacts',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Compact live status dot
                    Tooltip(
                      message: chatState.isConnected
                          ? 'Real-time connected'
                          : 'Offline mode (syncs on reconnect)',
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: chatState.isConnected
                              ? AppTheme.success.withValues(alpha: 0.12)
                              : AppTheme.textMuted.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: chatState.isConnected
                                    ? AppTheme.success
                                    : AppTheme.textMuted,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              chatState.isConnected ? 'Live' : 'Offline',
                              style: TextStyle(
                                color: chatState.isConnected
                                    ? AppTheme.success
                                    : AppTheme.textMuted,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (canCreateGroup)
                IconButton(
                  tooltip: 'Create Group Chat',
                  onPressed: () =>
                      _openNewConversationModal(context, initialTab: 1),
                  icon: Icon(
                    Icons.group_add_outlined,
                    color: AppTheme.primary,
                    size: 20,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () =>
                      _openNewConversationModal(context, initialTab: 0),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppTheme.primary.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Icon(
                      Icons.edit_square,
                      color: AppTheme.primary,
                      size: 18,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── Segmented Switcher: Chats | Contacts ──
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16),
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xFF1E293B)
                : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppTheme.border.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              Expanded(
                child: _buildMainSegmentTab(
                  key: const Key('tab_chats'),
                  icon: Icons.chat_bubble_outline_rounded,
                  label: 'Chats',
                  count: activeConvoCount,
                  isActive: _selectedTab == 0,
                  onTap: () => setState(() => _selectedTab = 0),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _buildMainSegmentTab(
                  key: const Key('tab_contacts'),
                  icon: Icons.people_alt_outlined,
                  label: 'Contacts',
                  count: chatState.availableUsers.length,
                  isActive: _selectedTab == 1,
                  onTap: () => setState(() => _selectedTab = 1),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // ── Active Tab Body ──
        Expanded(
          child: _selectedTab == 0
              ? _buildChatsView(filteredConversations, chatState, currentUser)
              : _buildContactsView(filteredContacts, chatState, currentUser),
        ),
      ],
    );
  }

  Widget _buildMainSegmentTab({
    required Key key,
    required IconData icon,
    required String label,
    required int count,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(vertical: 7.5),
        decoration: BoxDecoration(
          color: isActive
              ? (isDark ? const Color(0xFF334155) : Colors.white)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: isActive
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 15,
              color: isActive
                  ? (isDark ? Colors.white : const Color(0xFF0F172A))
                  : AppTheme.textMuted,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                fontSize: 13,
                color: isActive
                    ? (isDark ? Colors.white : const Color(0xFF0F172A))
                    : AppTheme.textMuted,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: isActive
                    ? (isDark
                          ? const Color(0xFF1E293B)
                          : const Color(0xFFE2E8F0))
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isActive
                      ? (isDark ? Colors.white70 : const Color(0xFF475569))
                      : AppTheme.textMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Chats Inbox View ────────────────────────────────────────────────────

  Widget _buildChatsView(
    List<ChatConversation> conversations,
    ChatState chatState,
    User? currentUser,
  ) {
    final archivedCount = chatState.conversations
        .where((c) => c.isArchived)
        .length;
    final unreadThreadsCount = chatState.conversations
        .where((c) => !c.isArchived && c.unreadCount > 0)
        .length;
    final campuses = _getDynamicCampusOptions(
      chatState.conversations,
      chatState.availableUsers,
    );

    // Active Now / Quick Contacts Rail (online users first, up to 14 contacts)
    final railContacts = List<ChatUser>.from(chatState.availableUsers)
      ..sort((a, b) {
        if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
        return a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
      });

    return Column(
      children: [
        // ── Messenger Pill Search Bar ──
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _convoSearchController,
            maxLength: 60,
            buildCounter:
                (
                  context, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
            style: TextStyle(color: AppTheme.text, fontSize: 13.5),
            onChanged: (val) => setState(() => _convoSearchQuery = val),
            decoration: InputDecoration(
              hintText: 'Search Messenger...',
              counterText: '',
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 19,
                color: AppTheme.textMuted,
              ),
              suffixIcon: _convoSearchQuery.isNotEmpty
                  ? IconButton(
                      icon: Icon(
                        Icons.clear,
                        color: AppTheme.textMuted,
                        size: 17,
                      ),
                      onPressed: () {
                        _convoSearchController.clear();
                        setState(() => _convoSearchQuery = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: AppTheme.background,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(
                  color: AppTheme.border.withValues(alpha: 0.6),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(
                  color: AppTheme.border.withValues(alpha: 0.6),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(color: AppTheme.primary, width: 1.1),
              ),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // ── Active Now / Quick Contacts Rail ──
        if (railContacts.isNotEmpty && _convoSearchQuery.isEmpty) ...[
          SizedBox(
            height: 76,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: railContacts.take(14).length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, i) {
                final u = railContacts[i];
                final firstName = u.fullName.trim().split(' ').first;
                return InkWell(
                  onTap: () => _startDirectChat(u),
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 58,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ChatAvatar.fromUser(u, size: 46),
                        const SizedBox(height: 4),
                        Text(
                          firstName,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: u.isOnline
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: AppTheme.text,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 4),
        ],

        // ── Messenger Filter Pills ──
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              _buildInboxFilterPill('all', 'All'),
              const SizedBox(width: 6),
              _buildInboxFilterPill(
                'unread',
                unreadThreadsCount > 0
                    ? 'Unread ($unreadThreadsCount)'
                    : 'Unread',
              ),
              const SizedBox(width: 6),
              _buildInboxFilterPill('groups', 'Groups'),
              const SizedBox(width: 6),
              _buildInboxFilterPill('direct', 'Direct'),
              if (archivedCount > 0 || _chatFilter == 'archived') ...[
                const SizedBox(width: 6),
                _buildInboxFilterPill(
                  'archived',
                  'Archived ($archivedCount)',
                  accentAmber: true,
                ),
              ],
              if (currentUser?.role == 'super_admin' &&
                  campuses.length > 2) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.background,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: campuses.contains(_selectedCampus)
                          ? _selectedCampus
                          : 'All',
                      isDense: true,
                      style: TextStyle(fontSize: 11.5, color: AppTheme.text),
                      items: campuses
                          .map(
                            (c) => DropdownMenuItem(
                              value: c,
                              child: Text(
                                c == 'All' ? 'All Campuses' : 'Campus: $c',
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _selectedCampus = v);
                      },
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // ── Conversations List ──
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              await ref.read(chatProvider.notifier).loadAvailableUsers();
              await ref
                  .read(chatProvider.notifier)
                  .loadLocalConversations(force: true);
            },
            child: conversations.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      SizedBox(
                        height: MediaQuery.of(context).size.height * 0.44,
                        child: _buildEmptyInboxState(context, archivedCount),
                      ),
                    ],
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    itemCount: conversations.length,
                    itemBuilder: (context, index) {
                      final convo = conversations[index];
                      return _buildConversationTile(
                        context,
                        convo,
                        chatState,
                        currentUser?.id,
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildInboxFilterPill(
    String keyVal,
    String label, {
    bool accentAmber = false,
  }) {
    final isSelected = _chatFilter == keyVal;
    final activeColor = accentAmber ? Colors.amber.shade700 : AppTheme.primary;
    return GestureDetector(
      onTap: () => setState(() => _chatFilter = keyVal),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5.5),
        decoration: BoxDecoration(
          color: isSelected
              ? activeColor.withValues(alpha: 0.16)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isSelected
                ? activeColor.withValues(alpha: 0.45)
                : AppTheme.border.withValues(alpha: 0.8),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? activeColor : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildConversationTile(
    BuildContext context,
    ChatConversation convo,
    ChatState chatState,
    String? myId,
  ) {
    final isGroup = convo.isGroup;
    ChatUser? otherUser;
    if (!isGroup) {
      final candidate =
          convo.participants.where((p) => p.id != myId).firstOrNull ??
          convo.participants.firstOrNull;
      otherUser = candidate != null
          ? (chatState.resolveUser(candidate.id) ?? candidate)
          : null;
    }

    final isDesktop = MediaQuery.of(context).size.width >= 900;
    final isSelected = isDesktop && _activeConversationId == convo.id;
    final hasUnread = convo.unreadCount > 0;
    final isTyping = convo.typingUserNames.isNotEmpty;
    final timeStr = _formatRelativeTime(convo);

    // Format Messenger-style preview ("You: ..." or "Maria: ...")
    String preview = convo.previewSnippet;
    if (!isTyping &&
        convo.lastMessage != null &&
        !convo.lastMessage!.isSystem) {
      final lm = convo.lastMessage!;
      if (lm.senderId == myId) {
        preview = 'You: ${lm.previewText}';
      } else if (isGroup) {
        final senderName =
            lm.senderName ?? chatState.resolveUser(lm.senderId)?.fullName ?? '';
        if (senderName.isNotEmpty) {
          preview = '${senderName.split(' ').first}: ${lm.previewText}';
        }
      }
    }

    return Dismissible(
      key: Key('convo_${convo.id}'),
      direction: DismissDirection.horizontal,
      background: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: Colors.blue.shade600,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Row(
          children: [
            Icon(Icons.edit, color: Colors.white, size: 19),
            SizedBox(width: 8),
            Text(
              'Edit Name',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
      secondaryBackground: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: convo.isArchived
              ? Colors.teal.shade600
              : Colors.amber.shade700,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(
              convo.isArchived ? 'Unarchive' : 'More / Archive',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              convo.isArchived ? Icons.unarchive : Icons.archive,
              color: Colors.white,
              size: 19,
            ),
          ],
        ),
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          _showEditChatDialog(convo);
        } else {
          _showChatOptionsSheet(convo);
        }
        return false;
      },
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        decoration: BoxDecoration(
          color: isSelected
              ? AppTheme.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 4,
          ),
          leading: ChatAvatar(
            name: convo.name ?? 'Chat',
            role: isGroup ? 'group' : (otherUser?.role ?? 'student'),
            isGroup: isGroup,
            size: 48,
            imageSource: otherUser?.profileImage ?? convo.avatarUrl,
            isOnline: !isGroup && (otherUser?.isOnline ?? false),
          ),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  convo.name ?? 'Chat',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: hasUnread ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 14.5,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (convo.isPinned) ...[
                const SizedBox(width: 4),
                Icon(Icons.push_pin_rounded, size: 13, color: AppTheme.primary),
              ],
              if (convo.isMuted) ...[
                const SizedBox(width: 4),
                Icon(
                  Icons.notifications_off_outlined,
                  size: 13,
                  color: AppTheme.textMuted,
                ),
              ],
              if (timeStr.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  timeStr,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: hasUnread ? FontWeight.w700 : FontWeight.w400,
                    color: hasUnread ? AppTheme.primary : AppTheme.textMuted,
                  ),
                ),
              ],
            ],
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Row(
              children: [
                if (isGroup && convo.sectionKey != null) ...[
                  Container(
                    margin: const EdgeInsets.only(right: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      convo.sectionKey!,
                      style: TextStyle(
                        color: AppTheme.primary,
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
                Expanded(
                  child: Text(
                    preview,
                    style: TextStyle(
                      color: isTyping
                          ? AppTheme.primary
                          : (hasUnread
                                ? AppTheme.text
                                : AppTheme.textSecondary),
                      fontSize: 12.5,
                      fontWeight: hasUnread ? FontWeight.w700 : FontWeight.w400,
                      fontStyle: isTyping ? FontStyle.italic : FontStyle.normal,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (hasUnread)
                  Container(
                    margin: const EdgeInsets.only(left: 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6.5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.primary,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      convo.unreadCount > 99 ? '99+' : '${convo.unreadCount}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  )
                else if (isDesktop)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 26,
                      minHeight: 26,
                    ),
                    icon: Icon(
                      Icons.more_horiz_rounded,
                      size: 18,
                      color: AppTheme.textMuted,
                    ),
                    tooltip: 'Options',
                    onPressed: () => _showChatOptionsSheet(convo),
                  ),
              ],
            ),
          ),
          onTap: () => _openConversation(convo.id),
          onLongPress: () => _showChatOptionsSheet(convo),
        ),
      ),
    );
  }

  // ── Contacts / People Directory View ────────────────────────────────────

  Widget _buildContactsView(
    List<ChatUser> contacts,
    ChatState chatState,
    User? currentUser,
  ) {
    final isStudent = currentUser?.role == 'student';
    final dynamicSections = _getDynamicSectionOptions(chatState.availableUsers);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _contactSearchController,
            maxLength: 60,
            buildCounter:
                (
                  context, {
                  required currentLength,
                  required isFocused,
                  maxLength,
                }) => null,
            style: TextStyle(color: AppTheme.text, fontSize: 13.5),
            onChanged: (val) => setState(() => _contactSearchQuery = val),
            decoration: InputDecoration(
              hintText: 'Search by name, email, role, or section...',
              counterText: '',
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 19,
                color: AppTheme.textMuted,
              ),
              suffixIcon: _contactSearchQuery.isNotEmpty
                  ? IconButton(
                      icon: Icon(
                        Icons.clear,
                        color: AppTheme.textMuted,
                        size: 17,
                      ),
                      onPressed: () {
                        _contactSearchController.clear();
                        setState(() => _contactSearchQuery = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: AppTheme.background,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(
                  color: AppTheme.border.withValues(alpha: 0.6),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(
                  color: AppTheme.border.withValues(alpha: 0.6),
                ),
              ),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
            ),
          ),
        ),
        const SizedBox(height: 10),

        if (isStudent) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _buildContactRoleChip('all', 'All Contacts'),
                const SizedBox(width: 6),
                _buildContactRoleChip('teacher', 'My Teachers'),
                const SizedBox(width: 6),
                _buildContactRoleChip('student', 'Classmates'),
              ],
            ),
          ),
        ] else ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _buildContactRoleChip('all', 'All Contacts'),
                const SizedBox(width: 6),
                _buildContactRoleChip('teacher', 'Teachers'),
                const SizedBox(width: 6),
                _buildContactRoleChip('admin', 'Admins'),
                const SizedBox(width: 6),
                _buildContactRoleChip('student', 'Students'),
                if (_selectedRole != 'teacher' &&
                    _selectedRole != 'admin' &&
                    dynamicSections.length > 1) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.background,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: dynamicSections.contains(_selectedSection)
                            ? _selectedSection
                            : 'All',
                        isDense: true,
                        style: TextStyle(fontSize: 12, color: AppTheme.text),
                        items: dynamicSections
                            .map(
                              (opt) => DropdownMenuItem(
                                value: opt,
                                child: Text(
                                  opt == 'All' ? 'Section: All' : 'Sec. $opt',
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _selectedSection = val);
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              Text(
                '${contacts.length} DIRECTORY CONTACTS',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                  color: AppTheme.textMuted,
                ),
              ),
              const Spacer(),
              Text(
                '${contacts.where((u) => u.isOnline).length} online',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF16A34A),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),

        Expanded(
          child: RefreshIndicator(
            onRefresh: () =>
                ref.read(chatProvider.notifier).loadAvailableUsers(),
            child: contacts.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      SizedBox(
                        height: MediaQuery.of(context).size.height * 0.42,
                        child: _buildEmptyContactsState(),
                      ),
                    ],
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    itemCount: contacts.length,
                    separatorBuilder: (_, _) => Divider(
                      color: AppTheme.border.withValues(alpha: 0.5),
                      height: 1,
                    ),
                    itemBuilder: (context, index) {
                      final user = contacts[index];
                      final List<String> academicParts = [];
                      if (!user.isStaff) {
                        if (user.grade != null && user.grade!.isNotEmpty) {
                          academicParts.add(user.grade!);
                        }
                        if (user.cleanSection.isNotEmpty) {
                          academicParts.add('Sec. ${user.cleanSection}');
                        }
                      }

                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 2,
                          horizontal: 6,
                        ),
                        leading: ChatAvatar.fromUser(user, size: 42),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                user.fullName,
                                style: TextStyle(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurface,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            ChatRoleBadge(role: user.role, compact: true),
                          ],
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (academicParts.isNotEmpty)
                                Text(
                                  academicParts.join(' • '),
                                  style: TextStyle(
                                    color: AppTheme.textSecondary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              if (user.email.isNotEmpty)
                                Text(
                                  user.email,
                                  style: TextStyle(
                                    color: AppTheme.textMuted,
                                    fontSize: 11.5,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: Icon(
                                Icons.info_outline_rounded,
                                size: 19,
                                color: AppTheme.textMuted,
                              ),
                              tooltip: 'Profile Details',
                              onPressed: () => _showUserProfileModal(user),
                            ),
                            IconButton(
                              icon: Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 19,
                                color: AppTheme.primary,
                              ),
                              tooltip: 'Message',
                              onPressed: () => _startDirectChat(user),
                            ),
                          ],
                        ),
                        onTap: () => _showUserProfileModal(user),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildContactRoleChip(String roleKey, String label) {
    final isSelected = _selectedRole == roleKey;
    return GestureDetector(
      onTap: () => setState(() => _selectedRole = roleKey),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primary : AppTheme.background,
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

  // ── Empty States ────────────────────────────────────────────────────────

  Widget _buildEmptyContactsState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.person_search_rounded,
              size: 48,
              color: AppTheme.textMuted.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 12),
            Text(
              'No contacts found',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppTheme.text,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Try adjusting your search or filter selections.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
            ),
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: () {
                setState(() {
                  _contactSearchController.clear();
                  _contactSearchQuery = '';
                  _selectedRole = 'all';
                  _selectedSection = 'All';
                  _selectedCampus = 'All';
                });
              },
              child: const Text('Reset Filters'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyInboxState(BuildContext context, int archivedCount) {
    final isArchivedView = _chatFilter == 'archived';
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isArchivedView
                  ? Icons.archive_outlined
                  : Icons.chat_bubble_outline_rounded,
              size: 54,
              color: AppTheme.textMuted.withValues(alpha: 0.4),
            ),
            const SizedBox(height: 14),
            Text(
              isArchivedView
                  ? 'No archived chats'
                  : (archivedCount > 0
                        ? 'No active conversations yet'
                        : 'No conversations yet'),
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: AppTheme.text,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isArchivedView
                  ? 'Long-press or swipe a chat to archive it.'
                  : 'Select a contact or tap Compose to start messaging.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 18),
            if (isArchivedView)
              OutlinedButton(
                onPressed: () => setState(() => _chatFilter = 'all'),
                child: const Text('Back to Active Chats'),
              )
            else
              ElevatedButton.icon(
                onPressed: () => setState(() => _selectedTab = 1),
                icon: const Icon(Icons.contacts_outlined, size: 18),
                label: const Text('Browse Contacts'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ── User Profile & Conversation Options Modals ──────────────────────────

  void _showUserProfileModal(ChatUser user) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),
              ChatAvatar.fromUser(user, size: 76),
              const SizedBox(height: 14),
              Text(
                user.fullName,
                style: TextStyle(
                  color: AppTheme.text,
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              ChatRoleBadge(role: user.role),
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.background,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppTheme.border.withValues(alpha: 0.7),
                  ),
                ),
                child: Column(
                  children: [
                    _buildProfileRow(
                      Icons.mail_outline_rounded,
                      'Email',
                      user.email.isNotEmpty ? user.email : 'Not set',
                    ),
                    if (user.grade != null && user.grade!.isNotEmpty) ...[
                      const Divider(height: 16),
                      _buildProfileRow(
                        Icons.school_outlined,
                        'Grade Level',
                        user.grade!,
                      ),
                    ],
                    if (user.section != null && user.section!.isNotEmpty) ...[
                      const Divider(height: 16),
                      _buildProfileRow(
                        Icons.meeting_room_outlined,
                        'Section',
                        user.section!,
                      ),
                    ],
                    const Divider(height: 16),
                    _buildProfileRow(
                      Icons.badge_outlined,
                      'Account Role',
                      user.isStaff ? user.roleLabel : 'Learner',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _startDirectChat(user);
                  },
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 19),
                  label: Text(
                    'Message ${user.fullName.split(' ').first}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProfileRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 17, color: AppTheme.textSecondary),
        const SizedBox(width: 10),
        Text(
          label,
          style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              color: AppTheme.text,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  void _showChatOptionsSheet(ChatConversation convo) {
    final isDesktop = MediaQuery.of(context).size.width >= 900;

    Widget buildContent(BuildContext ctx) {
      return Material(
        color: AppTheme.surface,
        borderRadius: isDesktop
            ? BorderRadius.circular(16)
            : const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isDesktop) ...[
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppTheme.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      ChatAvatar(
                        name: convo.name ?? 'Chat',
                        isGroup: convo.isGroup,
                        size: 38,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              convo.name ?? 'Chat',
                              style: TextStyle(
                                color: AppTheme.text,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              convo.isGroup ? 'Group Chat' : 'Direct Message',
                              style: TextStyle(
                                color: AppTheme.textMuted,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Divider(height: 1, color: AppTheme.border),
                ListTile(
                  leading: Icon(
                    convo.isPinned
                        ? Icons.push_pin_rounded
                        : Icons.push_pin_outlined,
                    size: 20,
                    color: AppTheme.textSecondary,
                  ),
                  title: Text(convo.isPinned ? 'Unpin Chat' : 'Pin Chat'),
                  onTap: () {
                    Navigator.pop(ctx);
                    ref
                        .read(chatProvider.notifier)
                        .togglePinConversation(convo.id);
                  },
                ),
                ListTile(
                  leading: Icon(
                    convo.isMuted
                        ? Icons.notifications_active_outlined
                        : Icons.notifications_off_outlined,
                    size: 20,
                    color: AppTheme.textSecondary,
                  ),
                  title: Text(
                    convo.isMuted
                        ? 'Unmute Notifications'
                        : 'Mute Notifications',
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    ref
                        .read(chatProvider.notifier)
                        .toggleMuteConversation(convo.id);
                  },
                ),
                if (convo.unreadCount > 0)
                  ListTile(
                    leading: Icon(
                      Icons.mark_chat_read_outlined,
                      size: 20,
                      color: AppTheme.textSecondary,
                    ),
                    title: const Text('Mark as Read'),
                    onTap: () {
                      Navigator.pop(ctx);
                      ref
                          .read(chatProvider.notifier)
                          .markConversationAsRead(convo.id);
                    },
                  ),
                ListTile(
                  leading: Icon(
                    Icons.edit_outlined,
                    size: 20,
                    color: AppTheme.textSecondary,
                  ),
                  title: const Text('Edit Name'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showEditChatDialog(convo);
                  },
                ),
                ListTile(
                  leading: Icon(
                    convo.isArchived
                        ? Icons.unarchive_outlined
                        : Icons.archive_outlined,
                    size: 20,
                    color: AppTheme.textSecondary,
                  ),
                  title: Text(
                    convo.isArchived ? 'Unarchive Chat' : 'Archive Chat',
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final wasArchived = convo.isArchived;
                    await ref
                        .read(chatProvider.notifier)
                        .archiveConversation(convo.id, archive: !wasArchived);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            wasArchived
                                ? 'Chat unarchived'
                                : 'Chat moved to archive',
                          ),
                          action: SnackBarAction(
                            label: 'Undo',
                            onPressed: () {
                              ref
                                  .read(chatProvider.notifier)
                                  .archiveConversation(
                                    convo.id,
                                    archive: wasArchived,
                                  );
                            },
                          ),
                        ),
                      );
                    }
                  },
                ),
                ListTile(
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    size: 20,
                    color: AppTheme.error,
                  ),
                  title: Text(
                    'Delete Chat',
                    style: TextStyle(
                      color: AppTheme.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showDeleteChatConfirm(convo);
                  },
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (isDesktop) {
      AppModalTransitions.showSmoothDialog(
        context: context,
        barrierDismissible: true,
        builder: (dialogCtx) => Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 370),
            child: buildContent(dialogCtx),
          ),
        ),
      );
    } else {
      showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (sheetCtx) => buildContent(sheetCtx),
      );
    }
  }

  void _showEditChatDialog(ChatConversation convo) {
    final controller = TextEditingController(text: convo.name ?? '');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Chat Name'),
        content: TextField(
          controller: controller,
          maxLength: 50,
          buildCounter:
              (
                context, {
                required currentLength,
                required isFocused,
                maxLength,
              }) => null,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Chat Name',
            hintText: 'Enter new name',
            counterText: '',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final newName = controller.text.trim();
              if (newName.isNotEmpty) {
                await ref
                    .read(chatProvider.notifier)
                    .editConversationName(convo.id, newName);
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showDeleteChatConfirm(ChatConversation convo) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.red),
            SizedBox(width: 8),
            Text('Delete Conversation?'),
          ],
        ),
        content: Text(
          'Are you sure you want to delete "${convo.name ?? 'this chat'}"? It will be removed from your inbox.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.error),
            onPressed: () async {
              await ref
                  .read(chatProvider.notifier)
                  .deleteConversation(convo.id);
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                if (_activeConversationId == convo.id) {
                  setState(() {
                    _activeConversationId = null;
                    _showDetailsPanel = false;
                  });
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Conversation deleted')),
                );
              }
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}
