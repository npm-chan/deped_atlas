import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../auth/application/auth_provider.dart';
import '../../application/chat_provider.dart';
import '../../domain/chat_models.dart';
import 'chat_avatar.dart';

/// Meta Messenger-inspired Thread Info / Details panel.
/// Renders as a collapsible right sidebar on desktop (`>= 1200px`) or a modal
/// bottom sheet on mobile/tablet.
class ChatDetailsPanel extends ConsumerStatefulWidget {
  final String conversationId;
  final VoidCallback? onClose;
  final VoidCallback? onSearchInChat;
  final VoidCallback? onDeleted;

  const ChatDetailsPanel({
    super.key,
    required this.conversationId,
    this.onClose,
    this.onSearchInChat,
    this.onDeleted,
  });

  @override
  ConsumerState<ChatDetailsPanel> createState() => _ChatDetailsPanelState();
}

class _ChatDetailsPanelState extends ConsumerState<ChatDetailsPanel> {
  bool _membersExpanded = true;

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(chatProvider);
    final currentUser = ref.watch(authProvider);
    final convo = chatState.conversations
        .where((c) => c.id == widget.conversationId)
        .firstOrNull;

    if (convo == null) {
      return const Center(child: Text('Conversation unavailable'));
    }

    final isGroup = convo.isGroup;
    final myId = currentUser?.id ?? '';
    final canModerateGroup = isGroup &&
        (currentUser?.role == 'super_admin' ||
            currentUser?.role == 'admin' ||
            currentUser?.role == 'teacher' ||
            convo.roomAdminId == myId);

    ChatUser? otherUser;
    if (!isGroup) {
      otherUser = convo.participants
              .where((p) => p.id != myId)
              .firstOrNull ??
          convo.participants.firstOrNull;
      if (otherUser != null) {
        otherUser = chatState.resolveUser(otherUser.id) ?? otherUser;
      }
    }

    // Resolve full member roster for group chats from userDirectory
    final List<ChatUser> groupMembers = [];
    if (isGroup) {
      final seen = <String>{};
      for (final pid in convo.participantIds) {
        if (pid.isEmpty || seen.contains(pid)) continue;
        seen.add(pid);
        final resolved = chatState.resolveUser(pid);
        if (resolved != null) {
          groupMembers.add(resolved);
        } else {
          groupMembers.add(
            ChatUser(
              id: pid,
              fullName: pid == convo.roomAdminId
                  ? (convo.roomAdminName ?? 'Room Admin')
                  : pid,
              email: '',
              role: pid == convo.roomAdminId ? 'teacher' : 'student',
              isOnline: chatState.isUserOnline(pid),
            ),
          );
        }
      }
      groupMembers.sort((a, b) {
        if (a.id == convo.roomAdminId) return -1;
        if (b.id == convo.roomAdminId) return 1;
        if (a.isStaff != b.isStaff) return a.isStaff ? -1 : 1;
        return a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
      });
    }

    final displayName = isGroup
        ? (convo.name ?? 'Group Chat')
        : (otherUser?.fullName ?? convo.name ?? 'Direct Chat');

    return Container(
      color: AppTheme.surface,
      child: Column(
        children: [
          // Top Close Row
          if (widget.onClose != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
              child: Row(
                children: [
                  Text(
                    'Chat Details',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.text,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: AppTheme.textSecondary,
                    ),
                    onPressed: widget.onClose,
                    tooltip: 'Close details',
                  ),
                ],
              ),
            ),

          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                // ── Profile / Group Hero ──
                Center(
                  child: ChatAvatar(
                    name: displayName,
                    role: isGroup ? 'group' : (otherUser?.role ?? 'student'),
                    isGroup: isGroup,
                    size: 74,
                    imageSource: otherUser?.profileImage ?? convo.avatarUrl,
                    isOnline: !isGroup && (otherUser?.isOnline ?? false),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  displayName,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.text,
                  ),
                ),
                const SizedBox(height: 6),
                if (!isGroup && otherUser != null)
                  Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ChatRoleBadge(role: otherUser.role),
                        if (otherUser.isOnline) ...[
                          const SizedBox(width: 8),
                          const Text(
                            '● Active now',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF22C55E),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                else if (isGroup)
                  Center(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      alignment: WrapAlignment.center,
                      children: [
                        if (convo.sectionKey != null &&
                            convo.sectionKey!.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.primary.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Key: ${convo.sectionKey}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.primary,
                              ),
                            ),
                          ),
                        Text(
                          '${groupMembers.isNotEmpty ? groupMembers.length : convo.participantIds.length} members',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),

                const SizedBox(height: 18),

                // ── Messenger Quick Action Buttons ──
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _QuickCircleAction(
                      icon: convo.isMuted
                          ? Icons.notifications_off_rounded
                          : Icons.notifications_none_rounded,
                      label: convo.isMuted ? 'Unmute' : 'Mute',
                      active: convo.isMuted,
                      onTap: () => ref
                          .read(chatProvider.notifier)
                          .toggleMuteConversation(convo.id),
                    ),
                    _QuickCircleAction(
                      icon: convo.isPinned
                          ? Icons.push_pin_rounded
                          : Icons.push_pin_outlined,
                      label: convo.isPinned ? 'Unpin' : 'Pin',
                      active: convo.isPinned,
                      onTap: () => ref
                          .read(chatProvider.notifier)
                          .togglePinConversation(convo.id),
                    ),
                    if (widget.onSearchInChat != null)
                      _QuickCircleAction(
                        icon: Icons.search_rounded,
                        label: 'Search',
                        onTap: () {
                          widget.onSearchInChat?.call();
                        },
                      ),
                    _QuickCircleAction(
                      icon: convo.isArchived
                          ? Icons.unarchive_outlined
                          : Icons.archive_outlined,
                      label: convo.isArchived ? 'Unarchive' : 'Archive',
                      active: convo.isArchived,
                      onTap: () => ref
                          .read(chatProvider.notifier)
                          .archiveConversation(
                            convo.id,
                            archive: !convo.isArchived,
                          ),
                    ),
                  ],
                ),

                const SizedBox(height: 18),
                Divider(height: 1, color: AppTheme.border),
                const SizedBox(height: 12),

                // ── Direct Profile Metadata Card ──
                if (!isGroup && otherUser != null) ...[
                  Text(
                    'ABOUT',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: AppTheme.textMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppTheme.border.withValues(alpha: 0.7),
                      ),
                    ),
                    child: Column(
                      children: [
                        if (otherUser.email.isNotEmpty)
                          _InfoLine(
                            icon: Icons.mail_outline_rounded,
                            label: 'Email',
                            value: otherUser.email,
                          ),
                        if (otherUser.grade != null &&
                            otherUser.grade!.isNotEmpty) ...[
                          const Divider(height: 14),
                          _InfoLine(
                            icon: Icons.school_outlined,
                            label: 'Grade',
                            value: otherUser.grade!,
                          ),
                        ],
                        if (otherUser.cleanSection.isNotEmpty) ...[
                          const Divider(height: 14),
                          _InfoLine(
                            icon: Icons.meeting_room_outlined,
                            label: 'Section',
                            value: otherUser.cleanSection,
                          ),
                        ],
                        const Divider(height: 14),
                        _InfoLine(
                          icon: Icons.badge_outlined,
                          label: 'Role',
                          value: otherUser.roleLabel,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // ── Group Settings & Members Roster ──
                if (isGroup) ...[
                  if (canModerateGroup)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.edit_outlined,
                        size: 18,
                        color: AppTheme.primary,
                      ),
                      title: Text(
                        'Rename Group',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.text,
                        ),
                      ),
                      onTap: () => _showRenameGroupDialog(context, convo),
                    ),
                  InkWell(
                    onTap: () =>
                        setState(() => _membersExpanded = !_membersExpanded),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Text(
                            'CHAT MEMBERS (${groupMembers.length})',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.7,
                              color: AppTheme.textMuted,
                            ),
                          ),
                          const Spacer(),
                          if (canModerateGroup)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () =>
                                  _showAddMembersDialog(context, convo),
                              icon: const Icon(Icons.person_add_alt_1, size: 14),
                              label: const Text(
                                'Add',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                          Icon(
                            _membersExpanded
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 18,
                            color: AppTheme.textMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_membersExpanded)
                    ...groupMembers.map((member) {
                      final isAdminMember = member.id == convo.roomAdminId;
                      return ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 2),
                        leading: ChatAvatar.fromUser(member, size: 34),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                member.id == myId
                                    ? '${member.fullName} (You)'
                                    : member.fullName,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.text,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (isAdminMember)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.primary.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'Admin',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.primary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        subtitle: Text(
                          member.roleLabel,
                          style: TextStyle(
                            fontSize: 11,
                            color: AppTheme.textMuted,
                          ),
                        ),
                        trailing: (canModerateGroup &&
                                member.id != myId &&
                                !isAdminMember)
                            ? IconButton(
                                icon: Icon(
                                  Icons.remove_circle_outline,
                                  size: 17,
                                  color: AppTheme.error,
                                ),
                                tooltip: 'Remove from group',
                                onPressed: () => ref
                                    .read(chatProvider.notifier)
                                    .removeGroupMember(convo.id, member.id),
                              )
                            : null,
                      );
                    }),
                  const SizedBox(height: 12),
                  Divider(height: 1, color: AppTheme.border),
                  const SizedBox(height: 10),
                ],

                const SizedBox(height: 10),

                // ── Privacy & Destructive Actions ──
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.delete_outline_rounded,
                    color: AppTheme.error,
                    size: 20,
                  ),
                  title: Text(
                    'Delete Chat',
                    style: TextStyle(
                      color: AppTheme.error,
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  subtitle: Text(
                    'Removes thread from your inbox only',
                    style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                  ),
                  onTap: () => _confirmDelete(context, convo),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showRenameGroupDialog(BuildContext context, ChatConversation convo) {
    final ctrl = TextEditingController(text: convo.name ?? '');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Group Chat'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 50,
          decoration: const InputDecoration(
            labelText: 'Group Name',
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
              final next = ctrl.text.trim();
              if (next.isNotEmpty) {
                await ref
                    .read(chatProvider.notifier)
                    .editConversationName(convo.id, next);
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showAddMembersDialog(BuildContext context, ChatConversation convo) {
    final available = ref
        .read(chatProvider)
        .availableUsers
        .where((u) => !convo.participantIds.contains(u.id))
        .toList();
    final selected = <String>{};

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: const Text('Add Members'),
          content: SizedBox(
            width: 360,
            height: 320,
            child: available.isEmpty
                ? const Center(
                    child: Text('All reachable contacts are already in this group.'),
                  )
                : ListView.builder(
                    itemCount: available.length,
                    itemBuilder: (_, i) {
                      final u = available[i];
                      final checked = selected.contains(u.id);
                      return CheckboxListTile(
                        value: checked,
                        onChanged: (v) {
                          setModalState(() {
                            if (v == true) {
                              selected.add(u.id);
                            } else {
                              selected.remove(u.id);
                            }
                          });
                        },
                        secondary: ChatAvatar.fromUser(u, size: 32),
                        title: Text(u.fullName, style: const TextStyle(fontSize: 13.5)),
                        subtitle: Text(
                          u.roleLabel,
                          style: const TextStyle(fontSize: 11),
                        ),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: selected.isEmpty
                  ? null
                  : () async {
                      await ref
                          .read(chatProvider.notifier)
                          .addGroupMembers(convo.id, selected.toList());
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
              child: Text('Add (${selected.length})'),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDelete(BuildContext context, ChatConversation convo) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Conversation?'),
        content: Text(
          'This removes "${convo.name ?? 'this chat'}" and clears its history from your inbox. Other participants keep their copy.',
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
              widget.onDeleted?.call();
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}

class _QuickCircleAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _QuickCircleAction({
    required this.icon,
    required this.label,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: active
                    ? AppTheme.primary.withValues(alpha: 0.16)
                    : AppTheme.background,
                shape: BoxShape.circle,
                border: Border.all(
                  color: active
                      ? AppTheme.primary.withValues(alpha: 0.4)
                      : AppTheme.border,
                ),
              ),
              child: Icon(
                icon,
                size: 18,
                color: active ? AppTheme.primary : AppTheme.text,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: active ? AppTheme.primary : AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoLine({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 15, color: AppTheme.textMuted),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppTheme.text,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
