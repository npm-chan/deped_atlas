import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/theme/app_theme.dart';
import '../application/chat_provider.dart';
import '../data/chat_service.dart';
import '../domain/chat_models.dart';
import '../../auth/application/auth_provider.dart';
import 'components/chat_avatar.dart';
import 'components/chat_details_panel.dart';

class ChatRoomScreen extends ConsumerStatefulWidget {
  final String conversationId;
  final bool isEmbedded;
  final VoidCallback? onToggleDetails;
  final bool isDetailsOpen;
  final VoidCallback? onConversationDeleted;

  const ChatRoomScreen({
    super.key,
    required this.conversationId,
    this.isEmbedded = false,
    this.onToggleDetails,
    this.isDetailsOpen = false,
    this.onConversationDeleted,
  });

  @override
  ConsumerState<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends ConsumerState<ChatRoomScreen> {
  static const List<String> _quickEmojis = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

  final TextEditingController _controller = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _composerFocusNode = FocusNode();

  ChatMessage? _replyingTo;
  bool _isSearching = false;
  String _searchQuery = '';
  bool _hasText = false;
  Timer? _typingIdleTimer;
  ChatNotifier? _chatNotifier;

  @override
  void initState() {
    super.initState();
    _chatNotifier = ref.read(chatProvider.notifier);
    _controller.addListener(_onTextChanged);
    Future.microtask(() async {
      if (!mounted) return;
      ref
          .read(chatProvider.notifier)
          .subscribeToConversation(widget.conversationId);
      await ref
          .read(chatProvider.notifier)
          .markConversationAsRead(widget.conversationId);
    });
  }

  @override
  void didUpdateWidget(ChatRoomScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversationId != widget.conversationId) {
      _controller.clear();
      _searchController.clear();
      _typingIdleTimer?.cancel();
      setState(() {
        _replyingTo = null;
        _isSearching = false;
        _searchQuery = '';
        _hasText = false;
      });
      Future.microtask(() async {
        if (!mounted) return;
        ref
            .read(chatProvider.notifier)
            .subscribeToConversation(widget.conversationId);
        await ref
            .read(chatProvider.notifier)
            .markConversationAsRead(widget.conversationId);
      });
    }
  }

  @override
  void dispose() {
    _typingIdleTimer?.cancel();
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    _searchController.dispose();
    _composerFocusNode.dispose();
    _chatNotifier?.unsubscribeFromConversation(widget.conversationId);
    super.dispose();
  }

  void _onTextChanged() {
    final nonEmpty = _controller.text.trim().isNotEmpty;
    if (nonEmpty != _hasText) {
      setState(() => _hasText = nonEmpty);
    }
    if (nonEmpty) {
      ref
          .read(chatProvider.notifier)
          .sendTypingIndicator(widget.conversationId, true);
      _typingIdleTimer?.cancel();
      _typingIdleTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) {
          ref
              .read(chatProvider.notifier)
              .sendTypingIndicator(widget.conversationId, false);
        }
      });
    } else {
      _typingIdleTimer?.cancel();
      ref
          .read(chatProvider.notifier)
          .sendTypingIndicator(widget.conversationId, false);
    }
  }

  void _sendMessage() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    final reply = _replyingTo;
    _controller.clear();
    _typingIdleTimer?.cancel();
    setState(() {
      _replyingTo = null;
      _hasText = false;
    });
    ref
        .read(chatProvider.notifier)
        .sendMessage(widget.conversationId, text, replyTo: reply);
    _composerFocusNode.requestFocus();
  }

  void _sendQuickThumbsUp() {
    final reply = _replyingTo;
    setState(() => _replyingTo = null);
    ref
        .read(chatProvider.notifier)
        .sendMessage(widget.conversationId, '👍', replyTo: reply);
  }

  void _openDetailsModal() {
    if (widget.onToggleDetails != null) {
      widget.onToggleDetails!();
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.88,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          child: ChatDetailsPanel(
            conversationId: widget.conversationId,
            onClose: () => Navigator.pop(ctx),
            onSearchInChat: () {
              Navigator.pop(ctx);
              setState(() => _isSearching = true);
            },
            onDeleted: () {
              Navigator.pop(ctx);
              if (!widget.isEmbedded && mounted) {
                Navigator.of(context).maybePop();
              } else {
                widget.onConversationDeleted?.call();
              }
            },
          ),
        ),
      ),
    );
  }

  String _formatPhilippinesTime(ChatMessage msg) {
    return ChatTime.formatClockPht(msg.createdAt, messageId: msg.id);
  }

  String _formatDateLabel(DateTime phtDate) {
    return ChatTime.formatDateDividerPht(phtDate);
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final chatState = ref.watch(chatProvider);
    final user = ref.watch(authProvider);
    final myId = user?.id ?? '';
    final allMessages = chatState.messages[widget.conversationId] ?? const [];

    final messages = (_isSearching && _searchQuery.trim().isNotEmpty)
        ? allMessages
              .where(
                (m) =>
                    !m.isDeleted &&
                    (m.text.toLowerCase().contains(
                          _searchQuery.toLowerCase().trim(),
                        ) ||
                        (m.attachmentName ?? '').toLowerCase().contains(
                          _searchQuery.toLowerCase().trim(),
                        )),
              )
              .toList()
        : allMessages;

    final convo = chatState.conversations
        .where((c) => c.id == widget.conversationId)
        .firstOrNull;
    final isGroup = convo?.isGroup ?? !widget.conversationId.startsWith('dm_');
    final typingNames = chatState.typingNamesFor(widget.conversationId);

    // Resolve other user accurately for DM header & Seen receipt
    ChatUser? otherUser;
    if (!isGroup && convo != null) {
      final candidate =
          convo.participants.where((p) => p.id != myId).firstOrNull ??
          convo.participants.firstOrNull;
      if (candidate != null) {
        otherUser = chatState.resolveUser(candidate.id) ?? candidate;
      } else if (convo.participantIds.isNotEmpty) {
        final otherId = convo.participantIds
            .where((id) => id != myId)
            .firstOrNull;
        if (otherId != null) {
          otherUser = chatState.resolveUser(otherId);
        }
      }
    }

    String displayName = convo?.name ?? 'Chat';
    String? subtitle;
    bool isOtherOnline = false;

    if (!isGroup && otherUser != null) {
      displayName = otherUser.fullName;
      isOtherOnline = otherUser.isOnline;
      if (typingNames.isNotEmpty) {
        subtitle = 'Typing...';
      } else if (isOtherOnline) {
        subtitle = 'Active now · ${otherUser.roleLabel}';
      } else if (otherUser.role == 'student') {
        final parts = [
          'Student',
          if (otherUser.grade != null && otherUser.grade!.isNotEmpty)
            otherUser.grade!,
          if (otherUser.cleanSection.isNotEmpty)
            'Sec. ${otherUser.cleanSection}',
        ];
        subtitle = parts.join(' · ');
      } else {
        subtitle = otherUser.roleLabel;
      }
    } else if (convo != null && isGroup) {
      if (typingNames.isNotEmpty) {
        subtitle = typingNames.length == 1
            ? '${typingNames.first} is typing...'
            : '${typingNames.length} people are typing...';
      } else {
        final memberCount = convo.participantIds.isNotEmpty
            ? convo.participantIds.length
            : (convo.participants.length + 1);
        final parts = [
          if (convo.sectionKey != null && convo.sectionKey!.isNotEmpty)
            'Key: ${convo.sectionKey}',
          if (convo.roomAdminName != null && convo.roomAdminName!.isNotEmpty)
            'Admin: ${convo.roomAdminName}',
          '$memberCount members',
        ];
        subtitle = parts.join(' · ');
      }
    }

    // Determine which sent message gets the Messenger "Seen" mini-indicator
    final otherLastReadUtc = ChatTime.tryParseUtc(convo?.otherLastReadAt);
    String? latestMyMsgId;
    for (int i = messages.length - 1; i >= 0; i--) {
      if (messages[i].senderId == myId && !messages[i].isSystem) {
        latestMyMsgId = messages[i].id;
        break;
      }
    }

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        automaticallyImplyLeading: !widget.isEmbedded,
        backgroundColor: Theme.of(context).colorScheme.surface,
        iconTheme: IconThemeData(color: AppTheme.text),
        elevation: 0,
        scrolledUnderElevation: 0.5,
        titleSpacing: widget.isEmbedded ? 16 : 0,
        title: InkWell(
          onTap: _openDetailsModal,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
            child: Row(
              children: [
                ChatAvatar(
                  name: displayName,
                  role: isGroup ? 'group' : (otherUser?.role ?? 'student'),
                  isGroup: isGroup,
                  size: 38,
                  imageSource: otherUser?.profileImage ?? convo?.avatarUrl,
                  isOnline: isOtherOnline,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              displayName,
                              style: TextStyle(
                                color: AppTheme.text,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (convo?.isMuted == true) ...[
                            const SizedBox(width: 5),
                            Icon(
                              Icons.notifications_off_outlined,
                              size: 14,
                              color: AppTheme.textMuted,
                            ),
                          ],
                        ],
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle,
                          style: TextStyle(
                            color: typingNames.isNotEmpty
                                ? AppTheme.primary
                                : (isOtherOnline
                                      ? const Color(0xFF16A34A)
                                      : AppTheme.textSecondary),
                            fontSize: 11.5,
                            fontWeight: typingNames.isNotEmpty || isOtherOnline
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Search in conversation',
            icon: Icon(
              _isSearching ? Icons.search_off_rounded : Icons.search_rounded,
              color: _isSearching ? AppTheme.primary : AppTheme.textSecondary,
              size: 21,
            ),
            onPressed: () {
              setState(() {
                _isSearching = !_isSearching;
                if (!_isSearching) {
                  _searchController.clear();
                  _searchQuery = '';
                }
              });
            },
          ),
          IconButton(
            tooltip: 'Conversation info',
            icon: Icon(
              widget.isDetailsOpen
                  ? Icons.info_rounded
                  : Icons.info_outline_rounded,
              color: widget.isDetailsOpen
                  ? AppTheme.primary
                  : AppTheme.textSecondary,
              size: 21,
            ),
            onPressed: _openDetailsModal,
          ),
          const SizedBox(width: 6),
        ],
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(_isSearching ? 54 : 1),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Divider(height: 1, color: AppTheme.border.withValues(alpha: 0.7)),
              if (_isSearching)
                Container(
                  color: Theme.of(context).colorScheme.surface,
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          autofocus: true,
                          style: TextStyle(
                            color: AppTheme.text,
                            fontSize: 13.5,
                          ),
                          onChanged: (v) => setState(() => _searchQuery = v),
                          decoration: InputDecoration(
                            hintText: 'Search messages in this chat...',
                            hintStyle: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 13,
                            ),
                            isDense: true,
                            prefixIcon: Icon(
                              Icons.search_rounded,
                              size: 18,
                              color: AppTheme.textMuted,
                            ),
                            filled: true,
                            fillColor: AppTheme.background,
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 8,
                              horizontal: 12,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(20),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${messages.length} found',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.textMuted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          // ── Message Feed ──
          Expanded(
            child: messages.isEmpty
                ? _buildEmptyChatState(displayName, isGroup, otherUser)
                : ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                    itemCount:
                        messages.length + (typingNames.isNotEmpty ? 1 : 0),
                    itemBuilder: (context, revIndex) {
                      if (typingNames.isNotEmpty && revIndex == 0) {
                        return _buildTypingIndicatorBubble(typingNames);
                      }

                      final msgIdx =
                          messages.length -
                          1 -
                          (typingNames.isNotEmpty ? revIndex - 1 : revIndex);
                      final msg = messages[msgIdx];
                      final prevMsg = msgIdx > 0 ? messages[msgIdx - 1] : null;
                      final nextMsg = msgIdx < messages.length - 1
                          ? messages[msgIdx + 1]
                          : null;

                      final msgPht = msg.createdAtPhilippines;
                      final prevPht = prevMsg?.createdAtPhilippines;
                      final showDateDivider =
                          prevPht == null || !_isSameDay(msgPht, prevPht);

                      final sameAsPrev =
                          prevMsg != null &&
                          !prevMsg.isSystem &&
                          !msg.isSystem &&
                          prevMsg.senderId == msg.senderId &&
                          msg.createdAtUtc
                                  .difference(prevMsg.createdAtUtc)
                                  .inMinutes
                                  .abs() <=
                              2 &&
                          !showDateDivider;

                      final sameAsNext =
                          nextMsg != null &&
                          !nextMsg.isSystem &&
                          !msg.isSystem &&
                          nextMsg.senderId == msg.senderId &&
                          nextMsg.createdAtUtc
                                  .difference(msg.createdAtUtc)
                                  .inMinutes
                                  .abs() <=
                              2 &&
                          _isSameDay(msgPht, nextMsg.createdAtPhilippines);

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (showDateDivider) _buildDateDivider(msgPht),
                          if (msg.isSystem)
                            _buildSystemPill(msg.text)
                          else
                            _buildMessageRow(
                              msg: msg,
                              isMe: msg.senderId == myId,
                              isGroup: isGroup,
                              convo: convo,
                              chatState: chatState,
                              sameAsPrev: sameAsPrev,
                              sameAsNext: sameAsNext,
                              isLatestMyMessage: msg.id == latestMyMsgId,
                              otherUser: otherUser,
                              otherLastReadUtc: otherLastReadUtc,
                            ),
                        ],
                      );
                    },
                  ),
          ),

          // ── Reply Preview Strip ──
          if (_replyingTo != null) _buildReplyBanner(_replyingTo!, chatState),

          // ── Messenger Composer Bar ──
          _buildComposerBar(context),
        ],
      ),
    );
  }

  Widget _buildEmptyChatState(
    String displayName,
    bool isGroup,
    ChatUser? otherUser,
  ) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ChatAvatar(
              name: displayName,
              role: isGroup ? 'group' : (otherUser?.role ?? 'student'),
              isGroup: isGroup,
              size: 68,
              imageSource: otherUser?.profileImage,
              isOnline: otherUser?.isOnline ?? false,
            ),
            const SizedBox(height: 14),
            Text(
              displayName,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppTheme.text,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              _isSearching && _searchQuery.isNotEmpty
                  ? 'No messages match "$_searchQuery"'
                  : (isGroup
                        ? 'Start the group discussion below.'
                        : 'Say hello to $displayName to start your conversation.'),
              style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDateDivider(DateTime localDt) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.border.withValues(alpha: 0.6)),
          ),
          child: Text(
            _formatDateLabel(localDt),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppTheme.textMuted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSystemPill(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 24),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: AppTheme.surface.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11.5,
              color: AppTheme.textMuted,
              fontStyle: FontStyle.italic,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMessageRow({
    required ChatMessage msg,
    required bool isMe,
    required bool isGroup,
    required ChatConversation? convo,
    required ChatState chatState,
    required bool sameAsPrev,
    required bool sameAsNext,
    required bool isLatestMyMessage,
    required ChatUser? otherUser,
    required DateTime? otherLastReadUtc,
  }) {
    final senderUser = chatState.resolveUser(msg.senderId);
    final senderName = (msg.senderName != null && msg.senderName!.isNotEmpty)
        ? msg.senderName!
        : (senderUser?.fullName ??
              (msg.senderId == convo?.roomAdminId
                  ? (convo?.roomAdminName ?? 'Teacher')
                  : 'AIRA User'));

    final isRoomAdmin =
        msg.senderId == convo?.roomAdminId ||
        senderUser?.isStaff == true ||
        msg.senderRole == 'teacher' ||
        msg.senderRole == 'admin' ||
        msg.senderRole == 'super_admin';

    final timeStr = _formatPhilippinesTime(msg);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final maxBubbleWidth =
        (MediaQuery.of(context).size.width * (widget.isEmbedded ? 0.42 : 0.74))
            .clamp(220.0, 520.0);

    // Messenger clustered border radii
    final BorderRadius bubbleRadius = BorderRadius.only(
      topLeft: Radius.circular(!isMe && sameAsPrev ? 5 : 18),
      topRight: Radius.circular(isMe && sameAsPrev ? 5 : 18),
      bottomLeft: Radius.circular(!isMe && sameAsNext ? 5 : (isMe ? 18 : 4)),
      bottomRight: Radius.circular(isMe && sameAsNext ? 5 : (isMe ? 4 : 18)),
    );

    final isSeenByOther =
        isMe &&
        !msg.isDeleted &&
        msg.status == ChatMessageStatus.sent &&
        (msg.isRead ||
            (otherLastReadUtc != null &&
                !msg.createdAtUtc.isAfter(otherLastReadUtc)));

    final bubble = GestureDetector(
      onLongPress: msg.isDeleted ? null : () => _showMessageOptions(msg, isMe),
      child: Container(
        constraints: BoxConstraints(maxWidth: maxBubbleWidth),
        padding: msg.isImage && msg.text.isEmpty
            ? const EdgeInsets.all(4)
            : const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: msg.isDeleted
            ? BoxDecoration(
                color: Colors.transparent,
                borderRadius: bubbleRadius,
                border: Border.all(
                  color: AppTheme.border.withValues(alpha: 0.9),
                  width: 1,
                ),
              )
            : BoxDecoration(
                gradient: isMe
                    ? LinearGradient(
                        colors: [AppTheme.primary, AppTheme.primaryDark],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      )
                    : null,
                color: !isMe
                    ? (isDark
                          ? const Color(0xFF1E293B)
                          : Theme.of(context).colorScheme.surface)
                    : null,
                borderRadius: bubbleRadius,
                border: !isMe
                    ? Border.all(color: AppTheme.border.withValues(alpha: 0.7))
                    : null,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
        child: Column(
          crossAxisAlignment: isMe
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Quoted Reply Preview
            if (!msg.isDeleted &&
                msg.replyPreviewText != null &&
                msg.replyPreviewText!.isNotEmpty) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: isMe
                      ? Colors.white.withValues(alpha: 0.16)
                      : AppTheme.background.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(10),
                  border: Border(
                    left: BorderSide(
                      color: isMe ? Colors.white70 : AppTheme.primary,
                      width: 3,
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      msg.replySenderName ?? 'Reply',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: isMe ? Colors.white : AppTheme.primary,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      msg.replyPreviewText!,
                      style: TextStyle(
                        fontSize: 12,
                        color: isMe
                            ? Colors.white.withValues(alpha: 0.85)
                            : AppTheme.textSecondary,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],

            // Unsent Tombstone
            if (msg.isDeleted)
              Text(
                isMe ? 'You unsent a message' : '$senderName unsent a message',
                style: TextStyle(
                  fontSize: 13,
                  fontStyle: FontStyle.italic,
                  color: AppTheme.textMuted,
                ),
              )
            else ...[
              // Image Attachment
              if (msg.isImage) _buildImageAttachment(msg),

              // File Attachment
              if (msg.isFile) _buildFileAttachment(msg, isMe),

              // Text Content
              if (msg.text.isNotEmpty) ...[
                if (msg.hasAttachment) const SizedBox(height: 6),
                Text(
                  msg.text,
                  style: TextStyle(
                    color: isMe ? Colors.white : AppTheme.text,
                    fontSize: msg.text == '👍' ? 30 : 14.5,
                    height: 1.32,
                  ),
                ),
              ],

              // Timestamp + Edited Tag
              if (timeStr.isNotEmpty) ...[
                const SizedBox(height: 3),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (msg.isEdited) ...[
                      Text(
                        'Edited · ',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontStyle: FontStyle.italic,
                          color: isMe
                              ? Colors.white.withValues(alpha: 0.7)
                              : AppTheme.textMuted,
                        ),
                      ),
                    ],
                    Text(
                      timeStr,
                      style: TextStyle(
                        color: isMe
                            ? Colors.white.withValues(alpha: 0.72)
                            : AppTheme.textMuted,
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (isMe && msg.status == ChatMessageStatus.sending) ...[
                      const SizedBox(width: 4),
                      SizedBox(
                        width: 9,
                        height: 9,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.4,
                          color: Colors.white.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.only(bottom: sameAsNext ? 2 : 10),
      child: Column(
        crossAxisAlignment: isMe
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          // Group Sender Header (shown above first bubble in cluster)
          if (!isMe && isGroup && !sameAsPrev)
            Padding(
              padding: const EdgeInsets.only(left: 42, bottom: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    senderName,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: isRoomAdmin
                          ? AppTheme.primary
                          : AppTheme.textSecondary,
                    ),
                  ),
                  if (isRoomAdmin) ...[
                    const SizedBox(width: 5),
                    ChatRoleBadge(
                      role: senderUser?.role ?? msg.senderRole ?? 'teacher',
                      compact: true,
                    ),
                  ],
                ],
              ),
            ),

          Row(
            mainAxisAlignment: isMe
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // Other User Avatar on bottom of cluster (Messenger style)
              if (!isMe) ...[
                SizedBox(
                  width: 32,
                  child: !sameAsNext
                      ? ChatAvatar(
                          name: senderName,
                          role: senderUser?.role ?? msg.senderRole ?? 'student',
                          size: 28,
                          imageSource: senderUser?.profileImage,
                          isOnline: false,
                          showOnlineDot: false,
                        )
                      : const SizedBox.shrink(),
                ),
                const SizedBox(width: 8),
              ],

              // Desktop quick action buttons (left of my bubble)
              if (isMe && !msg.isDeleted && kIsWeb)
                _buildQuickActionTrigger(msg, isMe),

              Flexible(child: bubble),

              // Desktop quick action buttons (right of other bubble)
              if (!isMe && !msg.isDeleted && kIsWeb)
                _buildQuickActionTrigger(msg, isMe),
            ],
          ),

          // Emoji Reactions Pill Bar
          if (msg.reactions.isNotEmpty && !msg.isDeleted)
            Padding(
              padding: EdgeInsets.only(top: 3, left: isMe ? 0 : 42),
              child: Wrap(
                spacing: 4,
                children: msg.reactions.entries.map((entry) {
                  final emoji = entry.key;
                  final userIds = entry.value;
                  final myId = ref.read(authProvider)?.id;
                  final iReacted = myId != null && userIds.contains(myId);
                  return InkWell(
                    onTap: () => ref
                        .read(chatProvider.notifier)
                        .toggleReaction(widget.conversationId, msg.id, emoji),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: iReacted
                            ? AppTheme.primary.withValues(alpha: 0.16)
                            : AppTheme.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: iReacted
                              ? AppTheme.primary.withValues(alpha: 0.5)
                              : AppTheme.border,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(emoji, style: const TextStyle(fontSize: 12)),
                          if (userIds.length > 1) ...[
                            const SizedBox(width: 3),
                            Text(
                              '${userIds.length}',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: iReacted
                                    ? AppTheme.primary
                                    : AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),

          // Failed Delivery Retry Strip
          if (isMe && msg.status == ChatMessageStatus.failed)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: InkWell(
                onTap: () => ref
                    .read(chatProvider.notifier)
                    .retryFailedMessage(widget.conversationId, msg.id),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.error_outline, size: 13, color: AppTheme.error),
                    const SizedBox(width: 4),
                    Text(
                      'Failed to send · Tap to retry',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppTheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Messenger-style Seen / Sent receipt under latest message from me
          if (isLatestMyMessage && msg.status != ChatMessageStatus.failed)
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isSeenByOther && !isGroup && otherUser != null) ...[
                    ChatAvatar(
                      name: otherUser.fullName,
                      role: otherUser.role,
                      size: 14,
                      imageSource: otherUser.profileImage,
                      showOnlineDot: false,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Seen',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppTheme.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ] else if (isSeenByOther) ...[
                    Icon(
                      Icons.done_all_rounded,
                      size: 13,
                      color: AppTheme.primary,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      'Seen',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppTheme.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ] else if (msg.status == ChatMessageStatus.sending) ...[
                    Text(
                      'Sending...',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppTheme.textMuted,
                      ),
                    ),
                  ] else ...[
                    Icon(
                      Icons.check_circle_outline_rounded,
                      size: 12,
                      color: AppTheme.textMuted,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      'Sent',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AppTheme.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildQuickActionTrigger(ChatMessage msg, bool isMe) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          tooltip: 'Reply',
          icon: Icon(
            Icons.reply_rounded,
            size: 16,
            color: AppTheme.textMuted.withValues(alpha: 0.75),
          ),
          onPressed: () {
            setState(() => _replyingTo = msg);
            _composerFocusNode.requestFocus();
          },
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          tooltip: 'React or More',
          icon: Icon(
            Icons.add_reaction_outlined,
            size: 16,
            color: AppTheme.textMuted.withValues(alpha: 0.75),
          ),
          onPressed: () => _showMessageOptions(msg, isMe),
        ),
      ],
    );
  }

  Widget _buildImageAttachment(ChatMessage msg) {
    final url = ChatService.instance.resolveAttachmentUrl(msg.attachmentUrl);
    return InkWell(
      onTap: () => _showImageLightbox(url, msg.attachmentName),
      borderRadius: BorderRadius.circular(14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 240, maxWidth: 260),
          child: Image.network(
            url,
            fit: BoxFit.cover,
            loadingBuilder: (context, child, progress) {
              if (progress == null) return child;
              return Container(
                width: 200,
                height: 150,
                color: Colors.black12,
                alignment: Alignment.center,
                child: const CircularProgressIndicator(strokeWidth: 2),
              );
            },
            errorBuilder: (_, _, _) => Container(
              width: 180,
              height: 100,
              color: Colors.black12,
              alignment: Alignment.center,
              child: const Icon(Icons.broken_image_outlined),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFileAttachment(ChatMessage msg, bool isMe) {
    final url = ChatService.instance.resolveAttachmentUrl(msg.attachmentUrl);
    final sizeKb = msg.attachmentSize != null
        ? '${(msg.attachmentSize! / 1024).ceil()} KB'
        : null;
    return InkWell(
      onTap: () async {
        final uri = Uri.tryParse(url);
        if (uri != null) {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isMe
              ? Colors.white.withValues(alpha: 0.16)
              : AppTheme.background,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.insert_drive_file_rounded,
              size: 22,
              color: isMe ? Colors.white : AppTheme.primary,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    msg.attachmentName ?? 'Document',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isMe ? Colors.white : AppTheme.text,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (sizeKb != null)
                    Text(
                      sizeKb,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: isMe
                            ? Colors.white.withValues(alpha: 0.75)
                            : AppTheme.textMuted,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.download_rounded,
              size: 16,
              color: isMe ? Colors.white70 : AppTheme.textMuted,
            ),
          ],
        ),
      ),
    );
  }

  void _showImageLightbox(String url, String? title) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black87,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          children: [
            InteractiveViewer(
              child: Center(child: Image.network(url, fit: BoxFit.contain)),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.open_in_new, color: Colors.white),
                    tooltip: 'Open original',
                    onPressed: () async {
                      final uri = Uri.tryParse(url);
                      if (uri != null) {
                        await launchUrl(
                          uri,
                          mode: LaunchMode.externalApplication,
                        );
                      }
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTypingIndicatorBubble(List<String> names) {
    final label = names.length == 1
        ? '${names.first} is typing...'
        : '${names.length} people are typing...';
    return Padding(
      padding: const EdgeInsets.only(left: 40, top: 4, bottom: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppTheme.border.withValues(alpha: 0.7)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _PulsingDots(),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.textSecondary,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReplyBanner(ChatMessage target, ChatState chatState) {
    final myId = ref.read(authProvider)?.id;
    final senderName = target.senderId == myId
        ? 'yourself'
        : (target.senderName ??
              chatState.resolveUser(target.senderId)?.fullName ??
              'Member');

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(color: AppTheme.border.withValues(alpha: 0.7)),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 32,
            decoration: BoxDecoration(
              color: AppTheme.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Replying to $senderName',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primary,
                  ),
                ),
                Text(
                  target.previewText,
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.close_rounded,
              size: 18,
              color: AppTheme.textMuted,
            ),
            onPressed: () => setState(() => _replyingTo = null),
          ),
        ],
      ),
    );
  }

  Widget _buildComposerBar(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        12,
        10,
        10,
        10,
      ).copyWith(bottom: MediaQuery.of(context).padding.bottom + 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(
            color: Theme.of(context).dividerColor.withValues(alpha: 0.6),
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.enter): _sendMessage,
              },
              child: TextField(
                controller: _controller,
                focusNode: _composerFocusNode,
                minLines: 1,
                maxLines: 5,
                maxLength: 2000,
                buildCounter:
                    (
                      context, {
                      required currentLength,
                      required isFocused,
                      maxLength,
                    }) => null,
                style: TextStyle(color: AppTheme.text, fontSize: 14.5),
                textInputAction: kIsWeb
                    ? TextInputAction.newline
                    : TextInputAction.send,
                onSubmitted: kIsWeb ? null : (_) => _sendMessage(),
                decoration: InputDecoration(
                  hintText: 'Aa',
                  counterText: '',
                  hintStyle: TextStyle(color: AppTheme.textMuted),
                  filled: true,
                  fillColor: AppTheme.background,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22),
                    borderSide: BorderSide(
                      color: AppTheme.border.withValues(alpha: 0.5),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22),
                    borderSide: BorderSide(
                      color: AppTheme.border.withValues(alpha: 0.5),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22),
                    borderSide: BorderSide(color: AppTheme.primary, width: 1.2),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _hasText ? _sendMessage : _sendQuickThumbsUp,
              borderRadius: BorderRadius.circular(22),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: _hasText
                      ? AppTheme.primary
                      : AppTheme.primary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: _hasText
                    ? const Icon(
                        Icons.send_rounded,
                        color: Colors.white,
                        size: 20,
                      )
                    : const Text('👍', style: TextStyle(fontSize: 19)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showMessageOptions(ChatMessage msg, bool isMe) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 14),
              // Quick Messenger Emoji Reaction Strip
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: _quickEmojis.map((emoji) {
                    final myId = ref.read(authProvider)?.id;
                    final reacted =
                        myId != null &&
                        (msg.reactions[emoji]?.contains(myId) ?? false);
                    return InkWell(
                      onTap: () {
                        Navigator.pop(ctx);
                        ref
                            .read(chatProvider.notifier)
                            .toggleReaction(
                              widget.conversationId,
                              msg.id,
                              emoji,
                            );
                      },
                      borderRadius: BorderRadius.circular(24),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: reacted
                              ? AppTheme.primary.withValues(alpha: 0.16)
                              : AppTheme.background,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          emoji,
                          style: const TextStyle(fontSize: 22),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 10),
              Divider(height: 1, color: AppTheme.border),
              ListTile(
                leading: Icon(
                  Icons.reply_rounded,
                  color: AppTheme.textSecondary,
                  size: 20,
                ),
                title: Text(
                  'Reply',
                  style: TextStyle(
                    color: AppTheme.text,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _replyingTo = msg);
                  _composerFocusNode.requestFocus();
                },
              ),
              if (msg.text.isNotEmpty)
                ListTile(
                  leading: Icon(
                    Icons.copy_outlined,
                    color: AppTheme.textSecondary,
                    size: 20,
                  ),
                  title: Text(
                    'Copy Message',
                    style: TextStyle(
                      color: AppTheme.text,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await Clipboard.setData(ClipboardData(text: msg.text));
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Message copied to clipboard'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                ),
              if (isMe && msg.text.isNotEmpty)
                ListTile(
                  leading: Icon(
                    Icons.edit_outlined,
                    color: AppTheme.textSecondary,
                    size: 20,
                  ),
                  title: Text(
                    'Edit Message',
                    style: TextStyle(
                      color: AppTheme.text,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showEditMessageDialog(msg);
                  },
                ),
              if (isMe)
                ListTile(
                  leading: Icon(
                    Icons.undo_rounded,
                    color: AppTheme.error,
                    size: 20,
                  ),
                  title: Text(
                    'Unsend Message',
                    style: TextStyle(
                      color: AppTheme.error,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showDeleteMessageConfirm(msg);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showEditMessageDialog(ChatMessage msg) {
    final controller = TextEditingController(text: msg.text);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit Message'),
        content: TextField(
          controller: controller,
          maxLength: 2000,
          autofocus: true,
          maxLines: null,
          decoration: const InputDecoration(
            hintText: 'Edit your message',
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
              final newText = controller.text.trim();
              if (newText.isNotEmpty && newText != msg.text) {
                await ref
                    .read(chatProvider.notifier)
                    .editMessage(widget.conversationId, msg.id, newText);
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showDeleteMessageConfirm(ChatMessage msg) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unsend Message?'),
        content: const Text(
          'This message will be unsent for everyone in the conversation.',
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
                  .deleteMessage(widget.conversationId, msg.id);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Unsend', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}

class _PulsingDots extends StatefulWidget {
  const _PulsingDots();

  @override
  State<_PulsingDots> createState() => _PulsingDotsState();
}

class _PulsingDotsState extends State<_PulsingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final phase = ((_ctrl.value * 3) - i) % 3;
            final opacity = phase < 1.0 ? (0.35 + 0.65 * (1.0 - phase)) : 0.35;
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 1.5),
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: opacity),
                shape: BoxShape.circle,
              ),
            );
          }),
        );
      },
    );
  }
}
