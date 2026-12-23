import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide User;
import '../data/chat_service.dart';
import '../domain/chat_models.dart';
import '../../auth/application/auth_provider.dart';
import '../../../core/database/database_helper.dart';
import '../../notifications/application/notification_provider.dart';

final chatServiceProvider = Provider<ChatService>((ref) {
  return ChatService.instance;
});

class ChatState {
  final bool isConnected;
  final bool isLoading;
  final List<ChatConversation> conversations;
  final Map<String, List<ChatMessage>> messages; // conversationId -> messages
  final List<ChatUser> availableUsers; // DM-permitted contacts for current role
  final Map<String, ChatUser> userDirectory; // All users by ID (for group names)
  final Set<String> onlineUserIds; // Live Active Now users via Realtime Presence
  final Map<String, Map<String, String>> typingUsersByConv; // convId -> {uid: name}
  final String? activeConversationId;

  const ChatState({
    this.isConnected = false,
    this.isLoading = false,
    this.conversations = const [],
    this.messages = const {},
    this.availableUsers = const [],
    this.userDirectory = const {},
    this.onlineUserIds = const {},
    this.typingUsersByConv = const {},
    this.activeConversationId,
  });

  int get totalUnreadCount => conversations
      .where((c) => !c.isArchived && c.hiddenAt == null)
      .fold<int>(0, (sum, c) => sum + c.unreadCount);

  ChatUser? resolveUser(String userId) => userDirectory[userId];

  bool isUserOnline(String userId) => onlineUserIds.contains(userId);

  List<String> typingNamesFor(String conversationId) {
    final map = typingUsersByConv[conversationId];
    if (map == null || map.isEmpty) return const [];
    return map.values.toList();
  }

  ChatState copyWith({
    bool? isConnected,
    bool? isLoading,
    List<ChatConversation>? conversations,
    Map<String, List<ChatMessage>>? messages,
    List<ChatUser>? availableUsers,
    Map<String, ChatUser>? userDirectory,
    Set<String>? onlineUserIds,
    Map<String, Map<String, String>>? typingUsersByConv,
    String? activeConversationId,
    bool clearActiveConversationId = false,
  }) {
    return ChatState(
      isConnected: isConnected ?? this.isConnected,
      isLoading: isLoading ?? this.isLoading,
      conversations: conversations ?? this.conversations,
      messages: messages ?? this.messages,
      availableUsers: availableUsers ?? this.availableUsers,
      userDirectory: userDirectory ?? this.userDirectory,
      onlineUserIds: onlineUserIds ?? this.onlineUserIds,
      typingUsersByConv: typingUsersByConv ?? this.typingUsersByConv,
      activeConversationId: clearActiveConversationId
          ? null
          : (activeConversationId ?? this.activeConversationId),
    );
  }
}

class ChatNotifier extends Notifier<ChatState> {
  static final Random _rng = Random.secure();

  RealtimeChannel? _inboxChannel;
  RealtimeChannel? _liveBusChannel;
  RealtimeChannel? _roomChannel;
  RealtimeChannel? _presenceChannel;
  String? _currentSubscribedConversationId;
  Timer? _fallbackSyncTimer;
  Timer? _inboxDebounceTimer;
  final Map<String, Timer> _typingExpiryTimers = {};
  final Set<String> _notifiedMessageIds = {};
  DateTime? _lastTypingBroadcastAt;
  bool _disposed = false;
  int _loadConvosEpoch = 0;
  int _completedConvosEpoch = 0;
  ChatService _chatService = ChatService.instance;

  /// Parses per-user `my_last_read_at` stored in SQLite (either JSON map
  /// `{userId: isoString}` for multi-account device isolation, or legacy ISO string).
  static String? _extractUserReadAt(String? raw, String userId) {
    if (raw == null || raw.trim().isEmpty) return null;
    final trimmed = raw.trim();
    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) {
          return decoded[userId]?.toString();
        }
      } catch (_) {}
      return null;
    }
    return trimmed;
  }

  /// Updates the JSON per-user read map for [userId] without clobbering other local users.
  Future<String> _mergeLocalUserReadAt(
    String conversationId,
    String userId,
    String readAtIso,
  ) async {
    final Map<String, String> readMap = {};
    try {
      final db = await DatabaseHelper().database;
      final rows = await db.query(
        'conversations',
        columns: ['my_last_read_at'],
        where: 'id = ?',
        whereArgs: [conversationId],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final existing = rows.first['my_last_read_at']?.toString().trim();
        if (existing != null && existing.startsWith('{')) {
          final decoded = jsonDecode(existing);
          if (decoded is Map) {
            decoded.forEach((k, v) {
              if (v != null) readMap[k.toString()] = v.toString();
            });
          }
        }
      }
    } catch (_) {}
    readMap[userId] = readAtIso;
    return jsonEncode(readMap);
  }

  String _generateMessageId([DateTime? utcNow]) {
    final ts = (utcNow ?? DateTime.now().toUtc()).millisecondsSinceEpoch;
    final rand = _rng.nextInt(0xFFFFFF).toRadixString(16).padLeft(6, '0');
    return 'msg_${ts}_$rand';
  }

  static String canonicalDirectId(String userId1, String userId2) {
    final sorted = [userId1.trim(), userId2.trim()]..sort();
    return 'dm_${sorted[0]}_${sorted[1]}';
  }

  static String _normalizeSection(String? raw) {
    var s = (raw ?? '').trim().toLowerCase();
    if (s.startsWith('grade')) {
      final idx = s.indexOf('-');
      if (idx != -1) s = s.substring(idx + 1).trim();
    }
    return s;
  }

  static String _effectiveSchoolId(String? raw) {
    final s = (raw ?? '').trim();
    return s.isEmpty ? 'sch_main' : s;
  }

  /// Safely resolves the OTHER participant ID of a 1-on-1 direct conversation
  /// without ever splitting on underscores (which breaks IDs like `student_1`).
  static String? _resolveOtherDirectUserId({
    required String convId,
    required String myId,
    required List<String> participantIds,
    required Iterable<String> knownUserIds,
  }) {
    // 1. Explicit participant roster is always authoritative
    if (participantIds.contains(myId)) {
      for (final pid in participantIds) {
        if (pid != myId && pid.isNotEmpty) return pid;
      }
    }
    // 2. Exact canonical / legacy ID prefix-suffix match against known users
    for (final uid in knownUserIds) {
      if (uid == myId || uid.isEmpty) continue;
      if (convId == canonicalDirectId(myId, uid) ||
          convId == 'dm_${myId}_$uid' ||
          convId == 'dm_${uid}_$myId') {
        return uid;
      }
    }
    // 3. Exact prefix/suffix stripping of `myId` when target isn't in local DB yet
    if (convId.startsWith('dm_${myId}_')) {
      final remainder = convId.substring('dm_${myId}_'.length);
      if (remainder.isNotEmpty && remainder != myId) return remainder;
    }
    if (convId.startsWith('dm_') && convId.endsWith('_$myId')) {
      final remainder = convId.substring(
        3,
        convId.length - ('_$myId'.length),
      );
      if (remainder.isNotEmpty && remainder != myId) return remainder;
    }
    return null;
  }

  static List<ChatConversation> _sortConversations(
    List<ChatConversation> list,
  ) {
    final sorted = List<ChatConversation>.from(list);
    sorted.sort((a, b) {
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      return b.sortTimestamp.compareTo(a.sortTimestamp);
    });
    return sorted;
  }

  static List<ChatMessage> _dedupeAndSortMessages(List<ChatMessage> input) {
    final Map<String, ChatMessage> byId = {};
    bool hasSeenWelcome = false;
    // Sort first by UTC time so earliest welcome announcement wins deterministically
    final prelim = List<ChatMessage>.from(input)
      ..sort(ChatTime.compareMessages);

    for (final m in prelim) {
      if (m.id.isEmpty) continue;
      final isWelcome =
          m.text.startsWith('Welcome to the official group chat for ');
      if (isWelcome) {
        if (hasSeenWelcome) continue;
        hasSeenWelcome = true;
      }
      byId[m.id] = m;
    }
    return byId.values.toList()..sort(ChatTime.compareMessages);
  }

  @override
  ChatState build() {
    _disposed = false;
    _chatService = ref.read(chatServiceProvider);
    ref.onDispose(() {
      _disposed = true;
      _teardownRealtime();
    });

    // React cleanly whenever user logs in, switches role, or logs out
    ref.listen<User?>(authProvider, (prev, next) {
      if (next != null) {
        if (prev?.id != next.id || prev?.role != next.role) {
          _notifiedMessageIds.clear();
          _teardownRealtime();
          Future.microtask(() async {
            if (_disposed) return;
            await _bootstrapForUser(next);
          });
        }
      } else if (prev != null) {
        _notifiedMessageIds.clear();
        _teardownRealtime();
        state = const ChatState();
      }
    });

    final user = ref.read(authProvider);
    Future.microtask(() async {
      if (_disposed) return;
      if (user != null) {
        await _bootstrapForUser(user);
      } else {
        await loadAvailableUsers();
      }
    });

    // Lightweight 6-second reconciliation safety net (zero Firestore quota burn;
    // primary updates arrive instantaneously via Supabase Realtime Broadcast +
    // Postgres Changes, while this guarantees live inbox previews even across
    // legacy clients or temporary mobile Wi-Fi drops)
    _fallbackSyncTimer = Timer.periodic(const Duration(seconds: 6), (_) async {
      if (_disposed) return;
      final curUser = ref.read(authProvider);
      if (curUser != null && _chatService.isAvailable) {
        await loadLocalConversations(force: false);
        if (_currentSubscribedConversationId != null && !_disposed) {
          await reloadMessages(_currentSubscribedConversationId!);
        }
      }
    });

    return const ChatState();
  }

  Future<void> _bootstrapForUser(User user) async {
    if (_disposed) return;
    state = state.copyWith(isLoading: true);

    // Ensure current user profile is synced to Supabase users directory
    unawaited(
      _chatService.upsertUser(
        ChatUser(
          id: user.id,
          fullName: user.fullName,
          email: user.email,
          role: user.role,
          section: user.section,
          grade: user.grade,
          profileImage: user.profileImage,
          schoolId: user.schoolId ?? 'sch_main',
        ),
      ),
    );

    await loadAvailableUsers();
    if (_disposed) return;
    await loadLocalConversations(force: true);
    if (_disposed) return;

    _attachGlobalRealtime(user);
    if (!_disposed) {
      state = state.copyWith(
        isLoading: false,
        isConnected: _chatService.isAvailable,
      );
    }
  }

  void _teardownRealtime() {
    _inboxDebounceTimer?.cancel();
    _inboxDebounceTimer = null;
    _fallbackSyncTimer?.cancel();
    for (final t in _typingExpiryTimers.values) {
      t.cancel();
    }
    _typingExpiryTimers.clear();

    final inbox = _inboxChannel;
    final liveBus = _liveBusChannel;
    final room = _roomChannel;
    final presence = _presenceChannel;
    _inboxChannel = null;
    _liveBusChannel = null;
    _roomChannel = null;
    _presenceChannel = null;
    _currentSubscribedConversationId = null;

    unawaited(_chatService.removeChannel(inbox));
    unawaited(_chatService.removeChannel(liveBus));
    unawaited(_chatService.removeChannel(room));
    unawaited(_chatService.removeChannel(presence));
  }

  void _attachGlobalRealtime(User user) {
    if (!_chatService.isAvailable || _disposed) return;

    // 1. Inbox Realtime Channel (new messages across all threads + conversation updates)
    final oldInbox = _inboxChannel;
    if (oldInbox != null) {
      unawaited(_chatService.removeChannel(oldInbox));
    }
    _inboxChannel = _chatService.subscribeToInbox(
      userId: user.id,
      onAnyNewMessage: (row) => _handleGlobalIncomingMessage(row),
      onConversationChanged: () => _scheduleInboxRefresh(),
      onStatus: (status) {
        if (_disposed) return;
        if (status == RealtimeSubscribeStatus.subscribed) {
          state = state.copyWith(isConnected: true);
        } else if (status == RealtimeSubscribeStatus.closed ||
            status == RealtimeSubscribeStatus.channelError) {
          state = state.copyWith(isConnected: false);
        }
      },
    );

    // 1b. Shared Broadcast Live Bus (sub-100ms live inbox & room updates on
    //     Web and Mobile even before Postgres Realtime publications are enabled)
    final oldBus = _liveBusChannel;
    if (oldBus != null) {
      unawaited(_chatService.removeChannel(oldBus));
    }
    _liveBusChannel = _chatService.subscribeToLiveBus(
      onNewMessage: (row) => _handleGlobalIncomingMessage(row),
      onMessageUpdated: (row) => _handleGlobalMessageUpdate(row),
      onReactionChanged: (convId) {
        if (!_disposed && convId == _currentSubscribedConversationId) {
          unawaited(reloadMessages(convId));
        }
      },
      onStatus: (status) {
        if (_disposed) return;
        if (status == RealtimeSubscribeStatus.subscribed) {
          state = state.copyWith(isConnected: true);
        }
      },
    );

    // 2. Global Presence Channel (Active Now green dots)
    final oldPresence = _presenceChannel;
    if (oldPresence != null) {
      unawaited(_chatService.removeChannel(oldPresence));
    }
    _presenceChannel = _chatService.subscribeToPresence(
      userId: user.id,
      fullName: user.fullName,
      role: user.role,
      onPresenceChanged: (onlineIds) {
        if (_disposed) return;
        final updatedDir = <String, ChatUser>{};
        state.userDirectory.forEach((k, u) {
          updatedDir[k] = u.copyWith(isOnline: onlineIds.contains(k));
        });
        final updatedAvailable = state.availableUsers
            .map((u) => u.copyWith(isOnline: onlineIds.contains(u.id)))
            .toList();
        state = state.copyWith(
          onlineUserIds: onlineIds,
          userDirectory: updatedDir,
          availableUsers: updatedAvailable,
        );
      },
    );
  }

  void _scheduleInboxRefresh() {
    if (_disposed) return;
    _inboxDebounceTimer?.cancel();
    _inboxDebounceTimer = Timer(const Duration(milliseconds: 350), () {
      if (!_disposed) {
        unawaited(loadLocalConversations(force: false));
      }
    });
  }

  Future<void> _handleGlobalIncomingMessage(Map<String, dynamic> row) async {
    if (_disposed) return;
    final currentUser = ref.read(authProvider);
    if (currentUser == null) return;

    final msg = ChatMessage.fromJson(row);
    if (msg.id.isEmpty || msg.conversationId.isEmpty) return;

    // Check if this conversation belongs to the current user
    final existingConvo = state.conversations
        .where((c) => c.id == msg.conversationId)
        .firstOrNull;

    final belongsToMe = existingConvo != null ||
        (msg.conversationId.startsWith('dm_') &&
            _resolveOtherDirectUserId(
                  convId: msg.conversationId,
                  myId: currentUser.id,
                  participantIds: const [],
                  knownUserIds: state.userDirectory.keys,
                ) !=
                null);

    if (!belongsToMe) {
      // Could be a newly created group chat the user was just added to
      _scheduleInboxRefresh();
      return;
    }

    final isMyMessage = msg.senderId == currentUser.id;
    final isCurrentlyViewing =
        state.activeConversationId == msg.conversationId ||
        _currentSubscribedConversationId == msg.conversationId;

    // Persist locally
    final db = DatabaseHelper();
    await db.saveMessage(
      msg.copyWith(isRead: isMyMessage || isCurrentlyViewing).toSqliteMap(),
    );
    await db.updateConversationSummary(
      msg.conversationId,
      lastMessageId: msg.id,
      lastMessageText: msg.previewText,
      lastMessageSenderId: msg.senderId,
      lastMessageSenderName:
          msg.senderName ?? state.resolveUser(msg.senderId)?.fullName,
      lastMessageAt: msg.createdAt,
    );

    if (_disposed) return;

    if (existingConvo == null) {
      // Brand new DM from someone else: reload full conversations so it appears in inbox
      await loadLocalConversations(force: true);
    } else {
      // Merge message into state & bump conversation to top (duplicate-safe so
      // receiving both Broadcast and PostgresChanges never double-counts unread)
      final messagesMap = Map<String, List<ChatMessage>>.from(state.messages);
      final currentList = messagesMap[msg.conversationId] ?? [];
      final alreadyExists = currentList.any((m) => m.id == msg.id);
      final merged = _dedupeAndSortMessages([
        ...currentList,
        msg.copyWith(isRead: isMyMessage || isCurrentlyViewing),
      ]);
      messagesMap[msg.conversationId] = merged;

      final updatedConvos = _sortConversations(
        state.conversations.map((c) {
          if (c.id != msg.conversationId) return c;
          final nextUnread = (alreadyExists ||
                  isMyMessage ||
                  isCurrentlyViewing ||
                  msg.isSystem)
              ? c.unreadCount
              : c.unreadCount + 1;
          return c.copyWith(
            lastMessage: merged.last,
            lastMessageText: merged.last.previewText,
            lastMessageSenderId: merged.last.senderId,
            lastMessageSenderName: merged.last.senderName,
            lastMessageAt: merged.last.createdAt,
            unreadCount: nextUnread,
            clearHiddenAt: true,
          );
        }).toList(),
      );

      state = state.copyWith(
        messages: messagesMap,
        conversations: updatedConvos,
      );
    }

    // Auto mark read if actively viewing this room
    if (isCurrentlyViewing && !isMyMessage) {
      unawaited(markConversationAsRead(msg.conversationId));
    }

    // Trigger in-app banner ONLY for new incoming messages when NOT viewing that room and NOT muted
    if (!isMyMessage &&
        !isCurrentlyViewing &&
        existingConvo?.isMuted != true &&
        !_notifiedMessageIds.contains(msg.id)) {
      _notifiedMessageIds.add(msg.id);
      _notifyIncomingMessage(msg);
    }
  }

  /// Test hook to simulate an incoming Realtime Broadcast / PostgresChanges message.
  @visibleForTesting
  Future<void> debugHandleIncomingMessage(Map<String, dynamic> row) =>
      _handleGlobalIncomingMessage(row);

  /// Applies live edit / unsend broadcasts immediately to both inbox preview
  /// and open chat rooms without waiting for a full reload.
  Future<void> _handleGlobalMessageUpdate(Map<String, dynamic> row) async {
    if (_disposed) return;
    final msg = ChatMessage.fromJson(row);
    if (msg.id.isEmpty || msg.conversationId.isEmpty) return;

    await DatabaseHelper().saveMessage(msg.toSqliteMap());
    if (_disposed) return;

    final currentList = state.messages[msg.conversationId];
    if (currentList == null) return;

    final updatedList = _dedupeAndSortMessages(
      currentList.map((m) => m.id == msg.id ? msg : m).toList(),
    );
    final updatedMap = Map<String, List<ChatMessage>>.from(state.messages);
    updatedMap[msg.conversationId] = updatedList;

    final updatedConvos = state.conversations.map((c) {
      if (c.id == msg.conversationId && updatedList.isNotEmpty) {
        final last = updatedList.last;
        return c.copyWith(
          lastMessage: last,
          lastMessageText: last.previewText,
          lastMessageSenderId: last.senderId,
          lastMessageSenderName: last.senderName,
          lastMessageAt: last.createdAt,
        );
      }
      return c;
    }).toList();

    state = state.copyWith(messages: updatedMap, conversations: updatedConvos);
  }

  // ── Active Conversation / Room Subscription ─────────────────────────────

  void setActiveConversation(String? conversationId) {
    if (_disposed) return;
    final clean = conversationId?.trim();
    if (clean == null || clean.isEmpty) {
      state = state.copyWith(clearActiveConversationId: true);
    } else {
      state = state.copyWith(activeConversationId: clean);
    }
  }

  void subscribeToConversation(String conversationId) {
    final cleanConvId = conversationId.trim();
    if (cleanConvId.isEmpty || _disposed) return;

    state = state.copyWith(activeConversationId: cleanConvId);

    if (_currentSubscribedConversationId == cleanConvId &&
        _roomChannel != null) {
      unawaited(reloadMessages(cleanConvId));
      return;
    }

    // Tear down previous room channel
    final prevRoom = _roomChannel;
    _roomChannel = null;
    _currentSubscribedConversationId = cleanConvId;
    if (prevRoom != null) {
      unawaited(_chatService.removeChannel(prevRoom));
    }

    // Load cached + cloud history immediately
    unawaited(reloadMessages(cleanConvId));

    // Attach Realtime channel for messages, reactions, read receipts, and typing
    _roomChannel = _chatService.subscribeToRoom(
      conversationId: cleanConvId,
      onMessageEvent: (row, eventType) {
        if (_disposed) return;
        unawaited(_handleRoomMessageEvent(cleanConvId, row, eventType));
      },
      onReactionChange: () {
        if (_disposed) return;
        unawaited(_refreshReactionsAndReadStatus(cleanConvId));
      },
      onTypingEvent: (uid, name, isTyping) {
        if (_disposed) return;
        _handleTypingBroadcast(cleanConvId, uid, name, isTyping);
      },
      onStatus: (status) {
        if (_disposed) return;
        if (status == RealtimeSubscribeStatus.subscribed) {
          state = state.copyWith(isConnected: true);
        }
      },
    );
  }

  void unsubscribeFromConversation([String? conversationId]) {
    if (conversationId == null ||
        _currentSubscribedConversationId == conversationId) {
      final prev = _roomChannel;
      _roomChannel = null;
      _currentSubscribedConversationId = null;
      if (prev != null) {
        unawaited(_chatService.removeChannel(prev));
      }
      if (!_disposed &&
          (conversationId == null ||
              state.activeConversationId == conversationId)) {
        state = state.copyWith(clearActiveConversationId: true);
      }
    }
  }

  Future<void> _handleRoomMessageEvent(
    String conversationId,
    Map<String, dynamic> row,
    PostgresChangeEvent eventType,
  ) async {
    if (_disposed) return;
    final currentUser = ref.read(authProvider);
    final myId = currentUser?.id;
    final db = DatabaseHelper();

    if (eventType == PostgresChangeEvent.delete) {
      final deletedId = row['id']?.toString() ?? '';
      if (deletedId.isEmpty) return;
      await db.deleteMessage(deletedId);
      if (_disposed) return;
      final existing = state.messages[conversationId] ?? [];
      final updated = existing.where((m) => m.id != deletedId).toList();
      final messagesMap = Map<String, List<ChatMessage>>.from(state.messages);
      messagesMap[conversationId] = updated;
      state = state.copyWith(messages: messagesMap);
      return;
    }

    final incoming = ChatMessage.fromJson(row);
    if (incoming.id.isEmpty) return;

    // Preserve any existing reactions already hydrated on this message
    final existingList = state.messages[conversationId] ?? [];
    final prevMsg =
        existingList.where((m) => m.id == incoming.id).firstOrNull;
    final mergedMsg = incoming.copyWith(
      isRead: incoming.senderId == myId ||
          _currentSubscribedConversationId == conversationId ||
          (prevMsg?.isRead ?? false),
      reactions: incoming.reactions.isNotEmpty
          ? incoming.reactions
          : (prevMsg?.reactions ?? const {}),
      status: ChatMessageStatus.sent,
    );

    await db.saveMessage(mergedMsg.toSqliteMap());
    if (_disposed) return;

    final merged = _dedupeAndSortMessages([...existingList, mergedMsg]);
    final messagesMap = Map<String, List<ChatMessage>>.from(state.messages);
    messagesMap[conversationId] = merged;

    final lastMsg = merged.isNotEmpty ? merged.last : null;
    final updatedConvos = _sortConversations(
      state.conversations.map((c) {
        if (c.id != conversationId) return c;
        return c.copyWith(
          lastMessage: lastMsg,
          lastMessageText: lastMsg?.previewText,
          lastMessageSenderId: lastMsg?.senderId,
          lastMessageSenderName: lastMsg?.senderName,
          lastMessageAt: lastMsg?.createdAt,
        );
      }).toList(),
    );

    state = state.copyWith(
      messages: messagesMap,
      conversations: updatedConvos,
      isConnected: true,
    );

    // Clear sender's typing indicator immediately when their message arrives
    if (incoming.senderId.isNotEmpty && incoming.senderId != myId) {
      _clearTypingUser(conversationId, incoming.senderId);
      unawaited(markConversationAsRead(conversationId));
    }
  }

  Future<void> _refreshReactionsAndReadStatus(String conversationId) async {
    if (_disposed || !_chatService.isAvailable) return;
    final currentUser = ref.read(authProvider);
    final myId = currentUser?.id;

    final reactionsByMsg = await _chatService.fetchReactions(conversationId);
    if (_disposed) return;

    final currentMsgs = state.messages[conversationId];
    if (currentMsgs != null) {
      final updatedMsgs = currentMsgs.map((m) {
        final rx = reactionsByMsg[m.id] ?? const {};
        return m.copyWith(reactions: rx);
      }).toList();
      final messagesMap = Map<String, List<ChatMessage>>.from(state.messages);
      messagesMap[conversationId] = updatedMsgs;
      state = state.copyWith(messages: messagesMap);
    }

    // Also refresh other participant's last_read_at for Seen indicator
    if (myId != null) {
      final bundles = await _chatService.fetchConversationsBundle(myId);
      if (_disposed) return;
      final match =
          bundles.where((b) => b['id']?.toString() == conversationId).firstOrNull;
      final otherReadIso = match?['other_last_read_at']?.toString();
      if (otherReadIso != null && otherReadIso.isNotEmpty) {
        await DatabaseHelper().updateConversationPrefs(
          conversationId,
          otherLastReadAt: otherReadIso,
        );
        if (_disposed) return;
        final updatedConvos = state.conversations.map((c) {
          if (c.id == conversationId) {
            return c.copyWith(otherLastReadAt: otherReadIso);
          }
          return c;
        }).toList();
        state = state.copyWith(conversations: updatedConvos);
      }
    }
  }

  // ── Typing Indicators (Supabase Realtime Broadcast) ─────────────────────

  void sendTypingIndicator(String conversationId, bool isTyping) {
    final user = ref.read(authProvider);
    if (user == null || _roomChannel == null) return;
    if (_currentSubscribedConversationId != conversationId) return;

    if (isTyping) {
      final now = DateTime.now();
      if (_lastTypingBroadcastAt != null &&
          now.difference(_lastTypingBroadcastAt!) <
              const Duration(milliseconds: 1200)) {
        return;
      }
      _lastTypingBroadcastAt = now;
    }

    unawaited(
      _chatService.broadcastTyping(
        _roomChannel,
        userId: user.id,
        userName: user.fullName,
        isTyping: isTyping,
      ),
    );
  }

  void _handleTypingBroadcast(
    String conversationId,
    String userId,
    String userName,
    bool isTyping,
  ) {
    final myId = ref.read(authProvider)?.id;
    if (userId == myId || _disposed) return;

    final timerKey = '$conversationId::$userId';
    _typingExpiryTimers[timerKey]?.cancel();

    final map = Map<String, Map<String, String>>.from(
      state.typingUsersByConv.map(
        (k, v) => MapEntry(k, Map<String, String>.from(v)),
      ),
    );
    final convTypers = map.putIfAbsent(conversationId, () => {});

    if (isTyping) {
      convTypers[userId] = userName;
      _typingExpiryTimers[timerKey] = Timer(const Duration(seconds: 4), () {
        _clearTypingUser(conversationId, userId);
      });
    } else {
      convTypers.remove(userId);
    }

    _applyTypingMap(map, conversationId);
  }

  void _clearTypingUser(String conversationId, String userId) {
    if (_disposed) return;
    final timerKey = '$conversationId::$userId';
    _typingExpiryTimers.remove(timerKey)?.cancel();

    final map = Map<String, Map<String, String>>.from(
      state.typingUsersByConv.map(
        (k, v) => MapEntry(k, Map<String, String>.from(v)),
      ),
    );
    map[conversationId]?.remove(userId);
    _applyTypingMap(map, conversationId);
  }

  void _applyTypingMap(
    Map<String, Map<String, String>> map,
    String conversationId,
  ) {
    final typers = map[conversationId]?.values.toList() ?? const [];
    final updatedConvos = state.conversations.map((c) {
      if (c.id == conversationId) {
        return c.copyWith(typingUserNames: typers);
      }
      return c;
    }).toList();
    state = state.copyWith(
      typingUsersByConv: map,
      conversations: updatedConvos,
    );
  }

  // ── Reload Messages & Local Hydration ───────────────────────────────────

  Future<void> reloadMessages(String conversationId) async {
    try {
      if (_disposed) return;
      final db = DatabaseHelper();

      // 1. Apply local SQLite cache immediately for instant UI responsiveness
      await _applyLocalMessages(conversationId);
      if (_disposed) return;

      // 2. Sync latest messages & reactions from Supabase
      if (_chatService.isAvailable) {
        final cloudRows = await _chatService.fetchMessages(conversationId);
        final reactionsByMsg =
            await _chatService.fetchReactions(conversationId);
        if (_disposed) return;

        for (final row in cloudRows) {
          final parsed = ChatMessage.fromJson(row);
          if (parsed.id.isEmpty) continue;
          final withRx = parsed.copyWith(
            reactions: reactionsByMsg[parsed.id] ?? parsed.reactions,
            status: ChatMessageStatus.sent,
          );
          await db.saveMessage(withRx.toSqliteMap());
        }
        if (_disposed) return;
        await _applyLocalMessages(conversationId);
      }
    } catch (e) {
      debugPrint('[ChatNotifier] Error refreshing messages: $e');
    }
  }

  Future<void> _applyLocalMessages(String conversationId) async {
    if (_disposed) return;
    final db = DatabaseHelper();
    final rawMessages = await db.getMessages(conversationId);
    if (_disposed) return;

    final convo =
        state.conversations.where((c) => c.id == conversationId).firstOrNull;
    final clearedAtUtc = ChatTime.tryParseUtc(convo?.clearedAt);

    final parsed = rawMessages
        .map((m) => ChatMessage.fromJson(m))
        .where((m) {
          if (clearedAtUtc != null && !m.createdAtUtc.isAfter(clearedAtUtc)) {
            return false;
          }
          return true;
        })
        .toList();

    final deduped = _dedupeAndSortMessages(parsed);

    final messagesMap = Map<String, List<ChatMessage>>.from(state.messages);
    messagesMap[conversationId] = deduped;

    final lastMsg = deduped.isNotEmpty ? deduped.last : null;
    final updatedConvos = _sortConversations(
      state.conversations.map((c) {
        if (c.id == conversationId) {
          return c.copyWith(
            lastMessage: lastMsg,
            clearLastMessage: lastMsg == null,
            lastMessageText: lastMsg?.previewText ?? c.lastMessageText,
            lastMessageSenderId: lastMsg?.senderId ?? c.lastMessageSenderId,
            lastMessageAt: lastMsg?.createdAt ?? c.lastMessageAt,
          );
        }
        return c;
      }).toList(),
    );

    if (_disposed) return;
    state = state.copyWith(messages: messagesMap, conversations: updatedConvos);
  }

  // ── Read Receipts ───────────────────────────────────────────────────────

  Future<void> markConversationAsRead(String conversationId) async {
    try {
      if (_disposed) return;
      final user = ref.read(authProvider);
      if (user == null) return;
      final myId = user.id;

      final currentMsgs = state.messages[conversationId] ?? [];
      DateTime readTs = DateTime.now().toUtc();
      if (currentMsgs.isNotEmpty) {
        final lastUtc = currentMsgs.last.createdAtUtc;
        if (lastUtc.isAfter(readTs)) {
          readTs = lastUtc.add(const Duration(milliseconds: 1));
        }
      }
      final readAtIso = readTs.toIso8601String();

      final db = DatabaseHelper();
      await db.markMessagesAsRead(conversationId, excludeSenderId: myId);
      final encodedReadMap =
          await _mergeLocalUserReadAt(conversationId, myId, readAtIso);
      await db.updateConversationPrefs(
        conversationId,
        myLastReadAt: encodedReadMap,
      );
      if (_disposed) return;

      // Sync read receipt to Supabase conversation_participants
      unawaited(
        _chatService.markConversationRead(
          conversationId: conversationId,
          userId: myId,
          readAtIso: readAtIso,
        ),
      );

      final updatedMsgs = currentMsgs.map((m) {
        if (m.senderId != myId && !m.isRead) {
          return m.copyWith(isRead: true);
        }
        return m;
      }).toList();

      final messagesMap = Map<String, List<ChatMessage>>.from(state.messages);
      if (currentMsgs.isNotEmpty) {
        messagesMap[conversationId] = updatedMsgs;
      }

      final updatedConvos = state.conversations.map((c) {
        if (c.id == conversationId) {
          return c.copyWith(unreadCount: 0, myLastReadAt: readAtIso);
        }
        return c;
      }).toList();

      if (_disposed) return;
      state = state.copyWith(
        messages: messagesMap,
        conversations: updatedConvos,
      );
    } catch (e) {
      debugPrint('[ChatNotifier] Error marking conversation as read: $e');
    }
  }

  // ── Load Conversations (Supabase Primary + Local SQLite Cache) ──────────

  Future<void> loadLocalConversations({bool force = true}) async {
    final myEpoch = ++_loadConvosEpoch;
    try {
      if (_disposed) return;
      final currentUser = ref.read(authProvider);
      if (currentUser == null) {
        if (!_disposed) {
          state = state.copyWith(conversations: [], messages: {});
        }
        return;
      }

      final db = DatabaseHelper();
      final myId = currentUser.id;
      final myRole = currentUser.role;
      final mySchoolId = _effectiveSchoolId(currentUser.schoolId);

      // 1. Sync conversations & participant state from Supabase (Zero Firestore quota!)
      if (_chatService.isAvailable) {
        try {
          final cloudBundles =
              await _chatService.fetchConversationsBundle(myId);
          for (final bundle in cloudBundles) {
            final cid = bundle['id']?.toString() ?? '';
            if (cid.isEmpty) continue;
            final isGroup =
                bundle['is_group'] == true ||
                bundle['type'] == 'group' ||
                !cid.startsWith('dm_');
            final rawParts = bundle['participant_ids'];
            final partList = rawParts is List
                ? rawParts.map((e) => e.toString()).toList()
                : <String>[];

            await db.saveConversation({
              'id': cid,
              'type': isGroup ? 'group' : 'direct',
              'name': (bundle['title'] ??
                      bundle['name'] ??
                      (isGroup ? 'Group Chat' : 'Direct Message'))
                  .toString(),
              'section_key': bundle['section_key']?.toString(),
              'section_id': bundle['section_id'] is int
                  ? bundle['section_id']
                  : int.tryParse(bundle['section_id']?.toString() ?? ''),
              'subject_id': bundle['subject_id'] is int
                  ? bundle['subject_id']
                  : int.tryParse(bundle['subject_id']?.toString() ?? ''),
              'room_admin_id': bundle['room_admin_id']?.toString(),
              'room_admin_name': bundle['room_admin_name']?.toString(),
              'participant_ids':
                  partList.isNotEmpty ? jsonEncode(partList) : null,
              'school_id': bundle['school_id']?.toString() ?? 'sch_main',
              'avatar_url': bundle['avatar_url']?.toString(),
              'last_message_id': bundle['last_message_id']?.toString(),
              'last_message_text': bundle['last_message_text']?.toString(),
              'last_message_sender_id':
                  bundle['last_message_sender_id']?.toString(),
              'last_message_sender_name':
                  bundle['last_message_sender_name']?.toString(),
              'last_message_at': bundle['last_message_at']?.toString(),
              'updated_at':
                  (bundle['updated_at'] ?? bundle['created_at'])?.toString(),
              'my_last_read_at': bundle['my_last_read_at'] != null
                  ? await _mergeLocalUserReadAt(
                      cid,
                      myId,
                      bundle['my_last_read_at'].toString(),
                    )
                  : null,
              'other_last_read_at': bundle['other_last_read_at']?.toString(),
              'is_archived': bundle['is_archived'] == true ? 1 : null,
              'is_muted': bundle['is_muted'] == true ? 1 : null,
              'is_pinned': bundle['is_pinned'] == true ? 1 : null,
              'cleared_at': bundle['cleared_at']?.toString(),
              'hidden_at': bundle['hidden_at']?.toString(),
              'created_at': bundle['created_at']?.toString() ??
                  DateTime.now().toUtc().toIso8601String(),
            });
          }
          // Also sync recent cloud messages for all discovered conversations in
          // one lightweight batch query so the Messages inbox page shows live
          // last-message previews & unread badges BEFORE opening any thread!
          final cloudConvIds = cloudBundles
              .map((b) => b['id']?.toString() ?? '')
              .where((id) => id.isNotEmpty)
              .toSet()
              .toList();
          if (cloudConvIds.isNotEmpty) {
            final recentCloudMsgs = await _chatService
                .fetchRecentMessagesForConversations(cloudConvIds, limit: 120);
            for (final rawMsg in recentCloudMsgs) {
              final parsed = ChatMessage.fromJson(rawMsg);
              if (parsed.id.isEmpty || parsed.conversationId.isEmpty) continue;
              await db.saveMessage(
                parsed
                    .copyWith(isRead: parsed.senderId == myId)
                    .toSqliteMap(),
              );
            }
          }
        } catch (e) {
          debugPrint('[ChatNotifier] Supabase conversation sync note: $e');
        }
      }

      if (_disposed) return;
      await db.normalizeDirectConversations();
      if (_disposed) return;

      // 2. Build full user directory (SQLite + existing directory)
      final allUserRows = await db.getUsers();
      if (_disposed) return;
      final Map<String, ChatUser> directory = Map<String, ChatUser>.from(
        state.userDirectory,
      );
      for (final r in allUserRows) {
        final u = ChatUser.fromJson(r);
        if (u.id.isNotEmpty) {
          directory[u.id] = u.copyWith(
            isOnline: state.onlineUserIds.contains(u.id),
          );
        }
      }

      // 3. Pre-compute teacher scope ONCE outside the loop (eliminating N+1 queries!)
      Set<String> teacherHandledSections = {};
      Set<String> teacherSubjectCodes = {};
      Set<String> teacherEnrolledStudentIds = {};
      if (myRole == 'teacher') {
        final handled = await db.getSectionsForTeacher(myId);
        teacherHandledSections = handled
            .map(_normalizeSection)
            .where(
              (s) =>
                  s.isNotEmpty &&
                  s != 'all handled sections' &&
                  s != 'all sections',
            )
            .toSet();

        final mySubjects = await db.getSubjectsForTeacher(myId);
        teacherSubjectCodes = mySubjects
            .map((s) => (s['subject_code'] ?? '').toString().toUpperCase())
            .where((c) => c.isNotEmpty)
            .toSet();

        final subIds = mySubjects
            .map((s) => s['id'])
            .whereType<int>()
            .toList();
        if (subIds.isNotEmpty) {
          final sqliteDb = await db.database;
          final enrRows = await sqliteDb.query(
            'enrollments',
            columns: ['student_id'],
            where:
                'subject_id IN (${List.filled(subIds.length, '?').join(',')}) AND (status IS NULL OR status = ?)',
            whereArgs: [...subIds, 'active'],
          );
          teacherEnrolledStudentIds = enrRows
              .map((e) => e['student_id']?.toString() ?? '')
              .where((id) => id.isNotEmpty)
              .toSet();
        }
      }

      // Pre-load sections map for fast teacher section-chat checks
      final Map<String, List<String>> sectionSubjectCodesByKey = {};
      if (myRole == 'teacher') {
        final sqliteDb = await db.database;
        final secRows = await sqliteDb.query('sections');
        for (final s in secRows) {
          final key = (s['enrollment_key'] ?? '').toString().trim().toUpperCase();
          if (key.isEmpty || s['subject_ids'] == null) continue;
          try {
            final decoded = jsonDecode(s['subject_ids'].toString());
            if (decoded is List) {
              sectionSubjectCodesByKey[key] = decoded
                  .map((c) => c.toString().trim().toUpperCase())
                  .toList();
            }
          } catch (_) {}
        }
      }

      final rows = await db.getConversations();
      if (_disposed) return;

      final List<ChatConversation> loadedConversations = [];
      final Map<String, List<ChatMessage>> loadedMessages =
          Map<String, List<ChatMessage>>.from(state.messages);

      for (final row in rows) {
        final convId = row['id'] as String;
        final type = row['type'] as String? ?? 'direct';
        final isDirect = type == 'direct' || convId.startsWith('dm_');
        final convSchoolId = _effectiveSchoolId(row['school_id']?.toString());
        final hiddenAt = row['hidden_at']?.toString();
        final clearedAt = row['cleared_at']?.toString();
        final lastMessageAt = row['last_message_at']?.toString();

        // Hide conversations the current user deleted locally/per-user unless a newer message arrived
        if (hiddenAt != null && hiddenAt.isNotEmpty) {
          final hiddenDt = ChatTime.tryParseUtc(hiddenAt);
          final lastDt = ChatTime.tryParseUtc(lastMessageAt);
          if (hiddenDt != null &&
              (lastDt == null || !lastDt.isAfter(hiddenDt))) {
            continue;
          }
        }

        // Parse participant IDs
        List<String> participantIds = [];
        final rawParticipantIds = row['participant_ids'];
        if (rawParticipantIds is String && rawParticipantIds.isNotEmpty) {
          try {
            final decoded = jsonDecode(rawParticipantIds);
            if (decoded is List) {
              participantIds = decoded
                  .map((e) => e.toString().trim())
                  .where((e) => e.isNotEmpty)
                  .toList();
            }
          } catch (_) {
            participantIds = rawParticipantIds
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
          }
        }

        ChatUser? otherParticipant;

        if (isDirect) {
          final otherId = _resolveOtherDirectUserId(
            convId: convId,
            myId: myId,
            participantIds: participantIds,
            knownUserIds: directory.keys,
          );
          if (otherId == null) {
            // Direct conversation between two other users; never show
            continue;
          }

          otherParticipant = directory[otherId] ??
              ChatUser(
                id: otherId,
                fullName: (row['name']?.toString().isNotEmpty == true &&
                        row['name'] != 'Direct Message')
                    ? row['name'].toString()
                    : otherId,
                email: '',
                role: otherId.startsWith('T-')
                    ? 'teacher'
                    : (otherId.startsWith('A-')
                        ? 'admin'
                        : (otherId.startsWith('SA-')
                            ? 'super_admin'
                            : 'student')),
              );

          // Student boundary: students can only message their subject teachers
          // and classmates — never Admin or Super Admin (prevents trolling).
          if (myRole == 'student') {
            if (otherParticipant.role == 'admin' ||
                otherParticipant.role == 'super_admin') {
              continue;
            }
            if (otherParticipant.role == 'student') {
              final myNormSec = _normalizeSection(currentUser.section);
              final otherNormSec = _normalizeSection(otherParticipant.section);
              if (myNormSec.isEmpty ||
                  otherNormSec != myNormSec ||
                  _effectiveSchoolId(otherParticipant.schoolId) != mySchoolId) {
                continue;
              }
            }
          }

          // Teacher DM boundary: staff/admins always ok; students allowed if in
          // handled sections, directly enrolled, or if teacher has no sections configured yet
          if (myRole == 'teacher' && otherParticipant.role == 'student') {
            if (teacherHandledSections.isNotEmpty ||
                teacherEnrolledStudentIds.isNotEmpty) {
              final sSec = _normalizeSection(otherParticipant.section);
              final inHandledSec =
                  sSec.isNotEmpty && teacherHandledSections.contains(sSec);
              final isEnrolled =
                  teacherEnrolledStudentIds.contains(otherParticipant.id);
              if (!inHandledSec && !isEnrolled) {
                continue;
              }
            }
          }

          // Campus Admin multi-tenant boundary: own campus users + super_admins + fellow admins
          if (myRole == 'admin' &&
              otherParticipant.role != 'super_admin' &&
              otherParticipant.schoolId != null &&
              _effectiveSchoolId(otherParticipant.schoolId) != mySchoolId) {
            continue;
          }

          if (participantIds.isEmpty) {
            participantIds = [myId, otherParticipant.id];
          }
        }

        // Group chat access control across all 4 roles
        final secKey = row['section_key']?.toString().trim().toUpperCase();
        final secId = row['section_id'] is int
            ? row['section_id'] as int
            : int.tryParse(row['section_id']?.toString() ?? '');
        final subjectId = row['subject_id'] is int
            ? row['subject_id'] as int
            : int.tryParse(row['subject_id']?.toString() ?? '');
        final roomAdminId = row['room_admin_id']?.toString();
        final roomAdminName = row['room_admin_name']?.toString();

        if (!isDirect) {
          final isMember = participantIds.contains(myId);
          final isRoomAdmin = roomAdminId == myId;

          if (myRole == 'student') {
            if (secKey != null && secKey.isNotEmpty) {
              final mySec = currentUser.section?.trim().toUpperCase() ?? '';
              final keyMatches =
                  mySec.isNotEmpty && (mySec == secKey || mySec.contains(secKey));
              final nameMatches = mySec.isNotEmpty &&
                  row['name']?.toString().toUpperCase().contains(mySec) == true;
              if (!isMember && !keyMatches && !nameMatches) {
                continue;
              }
            } else if (!isMember && participantIds.isNotEmpty) {
              continue;
            }
          } else if (myRole == 'teacher') {
            if (!isRoomAdmin && !isMember) {
              if (secKey != null && secKey.isNotEmpty) {
                final secCodes = sectionSubjectCodesByKey[secKey] ?? const [];
                final teachesInSection =
                    secCodes.any((c) => teacherSubjectCodes.contains(c));
                if (!teachesInSection) continue;
              } else if (participantIds.isNotEmpty) {
                continue;
              }
            }
          } else if (myRole == 'admin') {
            if (!isMember && convSchoolId != mySchoolId) {
              continue;
            }
          }
        }

        // Load local messages for this conversation
        final rawMessages = await db.getMessages(convId);
        if (_disposed) return;

        final clearedDt = ChatTime.tryParseUtc(clearedAt);
        final parsedMessages = rawMessages
            .map((m) => ChatMessage.fromJson(m))
            .where((m) {
              if (clearedDt != null && !m.createdAtUtc.isAfter(clearedDt)) {
                return false;
              }
              return true;
            })
            .toList();

        // Merge with any newer optimistic in-memory messages so background sync never drops them
        final existingInState = state.messages[convId] ?? const [];
        final deduped = _dedupeAndSortMessages([
          ...parsedMessages,
          ...existingInState.where(
            (em) => !parsedMessages.any((pm) => pm.id == em.id),
          ),
        ]);
        loadedMessages[convId] = deduped;

        final lastMsg = deduped.isNotEmpty ? deduped.last : null;
        final myLastReadAt =
            _extractUserReadAt(row['my_last_read_at']?.toString(), myId);
        final myLastReadUtc = ChatTime.tryParseUtc(myLastReadAt);
        final otherLastReadAt = row['other_last_read_at']?.toString();

        // Accurate unread count using participant's last_read_at timestamp
        int unreadCount;
        if (deduped.isNotEmpty) {
          unreadCount = deduped.where((m) {
            if (m.senderId == myId || m.isSystem || m.isDeleted) return false;
            if (myLastReadUtc != null) {
              return m.createdAtUtc.isAfter(myLastReadUtc);
            }
            return !m.isRead;
          }).length;
        } else {
          final lmSender = row['last_message_sender_id']?.toString();
          final lmAt = ChatTime.tryParseUtc(lastMessageAt);
          if (lmSender != null &&
              lmSender.isNotEmpty &&
              lmSender != myId &&
              lmSender != 'system' &&
              lmAt != null &&
              (myLastReadUtc == null || lmAt.isAfter(myLastReadUtc))) {
            unreadCount = 1;
          } else {
            unreadCount = 0;
          }
        }

        // Display name: for direct chats, ALWAYS show the OTHER participant's name
        final displayName = (isDirect && otherParticipant != null)
            ? otherParticipant.fullName
            : (row['name'] as String? ?? 'Group Chat');

        // Resolve participant ChatUser objects for group avatars & member drawer
        final List<ChatUser> resolvedParticipants;
        if (isDirect) {
          resolvedParticipants =
              otherParticipant != null ? [otherParticipant] : const [];
        } else {
          resolvedParticipants = participantIds
              .map((pid) => directory[pid])
              .whereType<ChatUser>()
              .toList();
        }

        loadedConversations.add(
          ChatConversation(
            id: convId,
            type: isDirect ? 'direct' : 'group',
            name: displayName,
            participants: resolvedParticipants,
            lastMessage: lastMsg,
            unreadCount: unreadCount,
            isArchived: (row['is_archived'] as int? ?? 0) == 1,
            isMuted: (row['is_muted'] as int? ?? 0) == 1,
            isPinned: (row['is_pinned'] as int? ?? 0) == 1,
            sectionKey: secKey,
            sectionId: secId,
            subjectId: subjectId,
            roomAdminId: roomAdminId,
            roomAdminName: roomAdminName,
            participantIds: participantIds,
            schoolId: convSchoolId,
            avatarUrl: row['avatar_url']?.toString(),
            lastMessageText:
                lastMsg?.previewText ?? row['last_message_text']?.toString(),
            lastMessageSenderId: lastMsg?.senderId ??
                row['last_message_sender_id']?.toString(),
            lastMessageSenderName: lastMsg?.senderName ??
                row['last_message_sender_name']?.toString(),
            lastMessageAt: lastMsg?.createdAt ?? lastMessageAt,
            createdAt: row['created_at']?.toString(),
            myLastReadAt: myLastReadAt,
            otherLastReadAt: otherLastReadAt,
            clearedAt: clearedAt,
            hiddenAt: hiddenAt,
            typingUserNames: state.typingNamesFor(convId),
          ),
        );
      }

      if (_disposed || myEpoch < _completedConvosEpoch) return;
      _completedConvosEpoch = myEpoch;
      state = state.copyWith(
        conversations: _sortConversations(loadedConversations),
        messages: loadedMessages,
        userDirectory: directory,
      );
    } catch (e) {
      debugPrint('[ChatNotifier] loadLocalConversations error: $e');
    }
  }

  // ── Available Contacts & Full User Directory ────────────────────────────

  Future<void> loadAvailableUsers() async {
    try {
      if (_disposed) return;
      final db = DatabaseHelper();
      final localRows = await db.getUsers();
      if (_disposed) return;

      final Map<String, ChatUser> directory = {};
      for (final r in localRows) {
        final u = ChatUser.fromJson(r);
        if (u.id.isNotEmpty) {
          directory[u.id] = u.copyWith(
            isOnline: state.onlineUserIds.contains(u.id),
          );
        }
      }

      // Merge cloud Supabase users so cross-device contacts resolve even if not yet cached locally
      if (_chatService.isAvailable) {
        try {
          final cloudRows = await _chatService.fetchCloudUsers();
          for (final r in cloudRows) {
            final u = ChatUser.fromJson(r);
            if (u.id.isNotEmpty) {
              final existing = directory[u.id];
              directory[u.id] = existing == null
                  ? u.copyWith(isOnline: state.onlineUserIds.contains(u.id))
                  : existing.copyWith(
                      fullName: u.fullName.isNotEmpty
                          ? u.fullName
                          : existing.fullName,
                      profileImage: u.profileImage ?? existing.profileImage,
                      section: u.section ?? existing.section,
                      grade: u.grade ?? existing.grade,
                      schoolId: u.schoolId ?? existing.schoolId,
                      lastSeenAt: u.lastSeenAt ?? existing.lastSeenAt,
                      isOnline: state.onlineUserIds.contains(u.id),
                    );
            }
          }
        } catch (_) {}
      }

      if (_disposed) return;
      final currentUser = ref.read(authProvider);
      final allUsers = directory.values.toList()
        ..sort((a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()));

      List<ChatUser> filtered = currentUser != null
          ? allUsers.where((u) => u.id != currentUser.id).toList()
          : allUsers;

      if (currentUser != null) {
        final myRole = currentUser.role;
        final mySchoolId = _effectiveSchoolId(currentUser.schoolId);

        if (myRole == 'student') {
          final sqliteDb = await db.database;
          final myNormSec = _normalizeSection(currentUser.section);

          // 1. Teachers from direct subject enrollments
          final teacherRows = await sqliteDb.rawQuery(
            '''
            SELECT DISTINCT s.teacher_id, s.teacher_name
            FROM enrollments e
            JOIN subjects s ON e.subject_id = s.id
            WHERE e.student_id = ? AND (e.status IS NULL OR e.status = 'active')
          ''',
            [currentUser.id],
          );

          final Set<String> allowedTeacherIds = teacherRows
              .map((r) => r['teacher_id']?.toString().trim() ?? '')
              .where((id) => id.isNotEmpty)
              .toSet();
          final Set<String> allowedTeacherNames = teacherRows
              .map((r) => r['teacher_name']?.toString().trim().toLowerCase() ?? '')
              .where((n) => n.isNotEmpty)
              .toSet();

          // 2. Also include teachers of subjects assigned to the student's section
          if (myNormSec.isNotEmpty) {
            try {
              final secRows = await sqliteDb.query('sections');
              final Set<String> sectionSubjectTokens = {};
              for (final s in secRows) {
                final secNameNorm = _normalizeSection(s['name']?.toString());
                final secKeyNorm =
                    (s['enrollment_key']?.toString() ?? '').trim().toLowerCase();
                if (secNameNorm == myNormSec ||
                    (secKeyNorm.isNotEmpty &&
                        (currentUser.section?.toLowerCase().contains(secKeyNorm) ??
                            false))) {
                  final rawSubIds = s['subject_ids']?.toString();
                  if (rawSubIds != null && rawSubIds.isNotEmpty) {
                    try {
                      final decoded = jsonDecode(rawSubIds);
                      if (decoded is List) {
                        for (final item in decoded) {
                          final tok = item.toString().trim().toUpperCase();
                          if (tok.isNotEmpty) sectionSubjectTokens.add(tok);
                        }
                      }
                    } catch (_) {}
                  }
                }
              }

              if (sectionSubjectTokens.isNotEmpty) {
                final allSubjects = await sqliteDb.query('subjects');
                for (final sub in allSubjects) {
                  final sid = sub['id']?.toString().trim().toUpperCase() ?? '';
                  final scode =
                      sub['subject_code']?.toString().trim().toUpperCase() ?? '';
                  if (sectionSubjectTokens.contains(sid) ||
                      (scode.isNotEmpty && sectionSubjectTokens.contains(scode))) {
                    final tid = sub['teacher_id']?.toString().trim() ?? '';
                    final tname =
                        sub['teacher_name']?.toString().trim().toLowerCase() ?? '';
                    if (tid.isNotEmpty) allowedTeacherIds.add(tid);
                    if (tname.isNotEmpty) allowedTeacherNames.add(tname);
                  }
                }
              }
            } catch (_) {}

            // 3. Also include section group chat adviser (room_admin_id) if present
            try {
              final convRows = await sqliteDb.query(
                'conversations',
                where: "type = 'group' AND room_admin_id IS NOT NULL",
              );
              for (final c in convRows) {
                final cname = (c['name']?.toString() ?? '').toLowerCase();
                final parts = (c['participant_ids']?.toString() ?? '');
                if (parts.contains(currentUser.id) ||
                    cname.contains(myNormSec)) {
                  final raid = c['room_admin_id']?.toString().trim() ?? '';
                  final raname =
                      c['room_admin_name']?.toString().trim().toLowerCase() ?? '';
                  if (raid.isNotEmpty) allowedTeacherIds.add(raid);
                  if (raname.isNotEmpty) allowedTeacherNames.add(raname);
                }
              }
            } catch (_) {}
          }

          filtered = filtered.where((u) {
            // Admin & Super Admin are never shown in student contacts (anti-troll)
            if (u.role == 'super_admin' || u.role == 'admin') return false;
            if (_effectiveSchoolId(u.schoolId) != mySchoolId) return false;

            if (u.role == 'teacher') {
              return allowedTeacherIds.contains(u.id) ||
                  allowedTeacherNames.contains(u.fullName.trim().toLowerCase());
            }
            if (u.role == 'student') {
              if (myNormSec.isEmpty) return false;
              return _normalizeSection(u.section) == myNormSec;
            }
            return false;
          }).toList();
        } else if (myRole == 'teacher') {
          final handledSections = await db.getSectionsForTeacher(currentUser.id);
          final cleanHandledSections = handledSections
              .map(_normalizeSection)
              .where(
                (s) =>
                    s.isNotEmpty &&
                    s != 'all handled sections' &&
                    s != 'all sections',
              )
              .toSet();

          final mySubjects = await db.getSubjectsForTeacher(currentUser.id);
          final subIds = mySubjects.map((s) => s['id']).whereType<int>().toList();
          Set<String> enrolledStudentIds = {};
          if (subIds.isNotEmpty) {
            final sqliteDb = await db.database;
            final enr = await sqliteDb.query(
              'enrollments',
              columns: ['student_id'],
              where:
                  'subject_id IN (${List.filled(subIds.length, '?').join(',')}) AND (status IS NULL OR status = ?)',
              whereArgs: [...subIds, 'active'],
            );
            enrolledStudentIds = enr
                .map((e) => e['student_id']?.toString() ?? '')
                .where((id) => id.isNotEmpty)
                .toSet();
          }

          filtered = filtered.where((u) {
            if (u.role == 'super_admin') return true;
            if (u.role == 'teacher' || u.role == 'admin') {
              return _effectiveSchoolId(u.schoolId) == mySchoolId;
            }
            if (u.role == 'student') {
              if (_effectiveSchoolId(u.schoolId) != mySchoolId) return false;
              if (enrolledStudentIds.contains(u.id)) return true;
              if (cleanHandledSections.isEmpty) {
                return true;
              }
              final studentSec = _normalizeSection(u.section);
              return studentSec.isNotEmpty &&
                  cleanHandledSections.contains(studentSec);
            }
            return false;
          }).toList();
        } else if (myRole == 'admin') {
          filtered = filtered.where((u) {
            if (u.role == 'super_admin') return true;
            return _effectiveSchoolId(u.schoolId) == mySchoolId;
          }).toList();
        }
      }

      if (_disposed) return;
      state = state.copyWith(
        availableUsers: filtered,
        userDirectory: directory,
      );
    } catch (e) {
      debugPrint('[ChatNotifier] Error loading available users: $e');
    }
  }

  // ── Sending Messages, Attachments, Replies, Retries ─────────────────────

  Future<void> sendMessage(
    String conversationId,
    String text, {
    ChatMessage? replyTo,
    String messageType = 'text',
    String? attachmentUrl,
    String? attachmentName,
    int? attachmentSize,
  }) async {
    final user = ref.read(authProvider);
    final trimmed = text.trim();
    if (user == null) return;
    if (trimmed.isEmpty && (attachmentUrl == null || attachmentUrl.isEmpty)) {
      return;
    }

    final nowDt = DateTime.now().toUtc();
    final nowUtc = nowDt.toIso8601String();
    final msgId = _generateMessageId(nowDt);

    final replySender = replyTo != null
        ? (replyTo.senderName ??
            state.resolveUser(replyTo.senderId)?.fullName ??
            (replyTo.senderId == user.id ? user.fullName : 'Member'))
        : null;

    final newMsg = ChatMessage(
      id: msgId,
      conversationId: conversationId,
      senderId: user.id,
      senderName: user.fullName,
      senderRole: user.role,
      text: trimmed,
      createdAt: nowUtc,
      isRead: true,
      messageType: messageType,
      attachmentUrl: attachmentUrl,
      attachmentName: attachmentName,
      attachmentSize: attachmentSize,
      replyToId: replyTo?.id,
      replyPreviewText: replyTo?.previewText,
      replySenderName: replySender,
      status: _chatService.isAvailable
          ? ChatMessageStatus.sending
          : ChatMessageStatus.sent,
    );

    sendTypingIndicator(conversationId, false);

    // 1. Optimistic UI update + bump conversation to top
    final messagesMap = Map<String, List<ChatMessage>>.from(state.messages);
    final list = messagesMap[conversationId] ?? [];
    if (!list.any((m) => m.id == msgId)) {
      messagesMap[conversationId] = _dedupeAndSortMessages([...list, newMsg]);
    }

    final existingConvo =
        state.conversations.where((c) => c.id == conversationId).firstOrNull;
    List<ChatConversation> updatedConvos;
    if (existingConvo != null) {
      updatedConvos = _sortConversations(
        state.conversations.map((c) {
          if (c.id == conversationId) {
            return c.copyWith(
              lastMessage: newMsg,
              lastMessageText: newMsg.previewText,
              lastMessageSenderId: user.id,
              lastMessageSenderName: user.fullName,
              lastMessageAt: nowUtc,
              myLastReadAt: nowUtc,
              clearHiddenAt: true,
            );
          }
          return c;
        }).toList(),
      );
    } else {
      final newConvo = ChatConversation(
        id: conversationId,
        type: conversationId.startsWith('dm_') ? 'direct' : 'group',
        name: 'Chat',
        participants: const [],
        lastMessage: newMsg,
        lastMessageText: newMsg.previewText,
        lastMessageSenderId: user.id,
        lastMessageSenderName: user.fullName,
        lastMessageAt: nowUtc,
        createdAt: nowUtc,
        myLastReadAt: nowUtc,
        schoolId: _effectiveSchoolId(user.schoolId),
      );
      updatedConvos = _sortConversations([newConvo, ...state.conversations]);
    }
    state = state.copyWith(messages: messagesMap, conversations: updatedConvos);

    // 2. Persist locally to SQLite immediately (preserve per-user read timestamp isolation)
    final db = DatabaseHelper();
    await db.saveMessage(newMsg.copyWith(isRead: false).toSqliteMap());
    await db.updateConversationSummary(
      conversationId,
      lastMessageId: msgId,
      lastMessageText: newMsg.previewText,
      lastMessageSenderId: user.id,
      lastMessageSenderName: user.fullName,
      lastMessageAt: nowUtc,
    );
    final encodedReadMap =
        await _mergeLocalUserReadAt(conversationId, user.id, nowUtc);
    await db.updateConversationPrefs(
      conversationId,
      myLastReadAt: encodedReadMap,
      clearHidden: true,
    );

    // 3. Determine accurate recipient IDs (NEVER splitting on '_')
    final List<String> recipientIds = _resolveRecipientIds(
      conversationId: conversationId,
      myId: user.id,
      convo: existingConvo,
    );
    final allParticipants = {user.id, ...recipientIds}.toList();

    // 4. Push to Supabase PostgreSQL & Realtime
    if (_chatService.isAvailable) {
      try {
        await _chatService.sendMessage(
          newMsg,
          conversationTitle: existingConvo?.name,
          participantIds: allParticipants,
          schoolId: existingConvo?.schoolId ?? _effectiveSchoolId(user.schoolId),
        );
        unawaited(
          _chatService.broadcastMessageEvent(
            _liveBusChannel,
            event: 'new_message',
            payload: newMsg.toSqliteMap(),
          ),
        );
        unawaited(
          _chatService.markConversationRead(
            conversationId: conversationId,
            userId: user.id,
            readAtIso: nowUtc,
          ),
        );
        _updateMessageStatus(conversationId, msgId, ChatMessageStatus.sent);
      } catch (e) {
        debugPrint('[ChatNotifier] Supabase sendMessage failed: $e');
        _updateMessageStatus(conversationId, msgId, ChatMessageStatus.failed);
      }
    }

    // 5. Dispatch cross-device notifications (Supabase + local DB)
    if (recipientIds.isNotEmpty) {
      final isGroup =
          existingConvo?.isGroup ?? !conversationId.startsWith('dm_');
      final notifTitle = (isGroup && existingConvo?.name != null)
          ? '${user.fullName} in ${existingConvo!.name}'
          : user.fullName;
      final notifBody = newMsg.previewText;

      unawaited(
        _chatService.dispatchChatNotifications(
          recipientIds: recipientIds,
          senderId: user.id,
          senderName: user.fullName,
          conversationId: conversationId,
          title: notifTitle,
          body: notifBody,
          isGroup: isGroup,
        ),
      );

      if (!isGroup && recipientIds.length == 1) {
        unawaited(
          db
              .createNotification(
                userId: recipientIds.first,
                type: 'chat',
                title: notifTitle,
                message: notifBody,
                relatedId: conversationId,
                targetRoute: '/chat/$conversationId',
                actorId: user.id,
                actorName: user.fullName,
              )
              .catchError((_) => ''),
        );
      }
    }
  }

  Future<void> retryFailedMessage(
    String conversationId,
    String messageId,
  ) async {
    final user = ref.read(authProvider);
    if (user == null || !_chatService.isAvailable) return;
    final list = state.messages[conversationId] ?? [];
    final msg = list.where((m) => m.id == messageId).firstOrNull;
    if (msg == null) return;

    _updateMessageStatus(conversationId, messageId, ChatMessageStatus.sending);
    final convo =
        state.conversations.where((c) => c.id == conversationId).firstOrNull;
    final recipients = _resolveRecipientIds(
      conversationId: conversationId,
      myId: user.id,
      convo: convo,
    );
    try {
      await _chatService.sendMessage(
        msg,
        conversationTitle: convo?.name,
        participantIds: {user.id, ...recipients}.toList(),
        schoolId: convo?.schoolId ?? _effectiveSchoolId(user.schoolId),
      );
      _updateMessageStatus(conversationId, messageId, ChatMessageStatus.sent);
    } catch (e) {
      debugPrint('[ChatNotifier] Retry failed for $messageId: $e');
      _updateMessageStatus(conversationId, messageId, ChatMessageStatus.failed);
    }
  }

  Future<bool> sendAttachment({
    required String conversationId,
    required Uint8List bytes,
    required String fileName,
    required String contentType,
    required bool isImage,
    String caption = '',
    ChatMessage? replyTo,
    void Function(double progress)? onProgress,
  }) async {
    final url = await _chatService.uploadAttachment(
      conversationId: conversationId,
      bytes: bytes,
      fileName: fileName,
      contentType: contentType,
      onProgress: onProgress,
    );
    if (url == null || url.isEmpty) return false;
    await sendMessage(
      conversationId,
      caption,
      replyTo: replyTo,
      messageType: isImage ? 'image' : 'file',
      attachmentUrl: url,
      attachmentName: fileName,
      attachmentSize: bytes.length,
    );
    return true;
  }

  void _updateMessageStatus(
    String conversationId,
    String messageId,
    ChatMessageStatus status,
  ) {
    if (_disposed) return;
    final list = state.messages[conversationId];
    if (list == null) return;
    final updated = list
        .map((m) => m.id == messageId ? m.copyWith(status: status) : m)
        .toList();
    final map = Map<String, List<ChatMessage>>.from(state.messages);
    map[conversationId] = updated;
    state = state.copyWith(messages: map);
    unawaited(
      DatabaseHelper().updateMessageFields(messageId, {
        'send_status': status.name,
      }),
    );
  }

  List<String> _resolveRecipientIds({
    required String conversationId,
    required String myId,
    ChatConversation? convo,
  }) {
    if (convo != null && convo.participantIds.isNotEmpty) {
      return convo.participantIds
          .where((id) => id.isNotEmpty && id != myId)
          .toSet()
          .toList();
    }
    if (convo != null && convo.participants.isNotEmpty) {
      return convo.participants
          .map((p) => p.id)
          .where((id) => id.isNotEmpty && id != myId)
          .toSet()
          .toList();
    }
    if (conversationId.startsWith('dm_')) {
      final otherId = _resolveOtherDirectUserId(
        convId: conversationId,
        myId: myId,
        participantIds: const [],
        knownUserIds: state.userDirectory.keys,
      );
      if (otherId != null && otherId.isNotEmpty) return [otherId];
    }
    return const [];
  }

  // ── Direct & Group Conversation Creation ────────────────────────────────

  Future<ChatConversation?> getOrCreateConversation(String targetUserId) async {
    final currentUser = ref.read(authProvider);
    if (currentUser == null || targetUserId.trim().isEmpty) return null;
    final myId = currentUser.id;
    final cleanTargetId = targetUserId.trim();
    if (cleanTargetId == myId) return null;

    final canonicalId = canonicalDirectId(myId, cleanTargetId);
    final legacyId1 = 'dm_${myId}_$cleanTargetId';
    final legacyId2 = 'dm_${cleanTargetId}_$myId';

    ChatUser? targetUser = state.userDirectory[cleanTargetId] ??
        state.availableUsers
            .where((u) => u.id == cleanTargetId)
            .firstOrNull;
    if (targetUser == null) {
      final rows = await DatabaseHelper().getUsers();
      if (_disposed) return null;
      final dbMatch = rows.where((r) => r['id'] == cleanTargetId).firstOrNull;
      if (dbMatch != null) {
        targetUser = ChatUser.fromJson(dbMatch);
      }
    }

    if (currentUser.role == 'student' && targetUser != null) {
      // Students cannot message Admin or Super Admin (prevents trolling)
      if (targetUser.role == 'admin' || targetUser.role == 'super_admin') {
        debugPrint(
          '[ChatNotifier] Blocked student-to-${targetUser.role} DM attempt.',
        );
        return null;
      }
      // Students can only DM classmates from their own section & school
      if (targetUser.role == 'student') {
        final myNormSec = _normalizeSection(currentUser.section);
        final targetNormSec = _normalizeSection(targetUser.section);
        final sameSchool = _effectiveSchoolId(targetUser.schoolId) ==
            _effectiveSchoolId(currentUser.schoolId);
        if (!sameSchool || myNormSec.isEmpty || targetNormSec != myNormSec) {
          debugPrint(
            '[ChatNotifier] Blocked student DM outside own section.',
          );
          return null;
        }
      }
    }

    final targetName = targetUser?.fullName ?? 'Direct Chat';
    final schoolId = _effectiveSchoolId(
      targetUser?.schoolId ?? currentUser.schoolId,
    );

    for (final conv in state.conversations) {
      if (conv.id == canonicalId ||
          conv.id == legacyId1 ||
          conv.id == legacyId2) {
        final refreshed = conv.copyWith(
          name: targetName,
          participants: targetUser != null ? [targetUser] : conv.participants,
          participantIds: [myId, cleanTargetId],
          clearHiddenAt: true,
        );
        unawaited(
          _chatService.upsertDirectConversation(
            conversationId: refreshed.id,
            myId: myId,
            targetId: cleanTargetId,
            title: targetName,
            schoolId: schoolId,
          ),
        );
        return refreshed;
      }
    }

    final dbHelper = DatabaseHelper();
    final existingRow =
        await dbHelper.getDirectConversation(myId, cleanTargetId);
    if (existingRow != null) {
      final existingId = existingRow['id'] as String;
      await dbHelper.updateConversationPrefs(existingId, clearHidden: true);
      final rawMessages = await dbHelper.getMessages(existingId);
      if (_disposed) return null;
      final messages =
          _dedupeAndSortMessages(rawMessages.map(ChatMessage.fromJson).toList());

      final existingConv = ChatConversation(
        id: existingId,
        type: 'direct',
        name: targetName,
        participants: targetUser != null ? [targetUser] : const [],
        participantIds: [myId, cleanTargetId],
        lastMessage: messages.isNotEmpty ? messages.last : null,
        lastMessageText: messages.isNotEmpty ? messages.last.previewText : null,
        lastMessageAt: messages.isNotEmpty ? messages.last.createdAt : null,
        createdAt: existingRow['created_at']?.toString(),
        schoolId: schoolId,
        unreadCount:
            messages.where((m) => m.senderId != myId && !m.isRead).length,
      );

      unawaited(
        _chatService.upsertDirectConversation(
          conversationId: existingId,
          myId: myId,
          targetId: cleanTargetId,
          title: targetName,
          schoolId: schoolId,
        ),
      );

      final updatedMessages = Map<String, List<ChatMessage>>.from(state.messages);
      updatedMessages[existingId] = messages;

      if (_disposed) return existingConv;
      state = state.copyWith(
        conversations: _sortConversations([
          existingConv,
          ...state.conversations.where((c) => c.id != existingId),
        ]),
        messages: updatedMessages,
      );
      return existingConv;
    }

    final nowUtc = DateTime.now().toUtc().toIso8601String();
    await dbHelper.saveConversation({
      'id': canonicalId,
      'type': 'direct',
      'name': targetName,
      'participant_ids': jsonEncode([myId, cleanTargetId]),
      'school_id': schoolId,
      'created_at': nowUtc,
      'updated_at': nowUtc,
    });
    if (_disposed) return null;

    unawaited(
      _chatService.upsertDirectConversation(
        conversationId: canonicalId,
        myId: myId,
        targetId: cleanTargetId,
        title: targetName,
        schoolId: schoolId,
      ),
    );

    final newConv = ChatConversation(
      id: canonicalId,
      type: 'direct',
      name: targetName,
      participants: targetUser != null ? [targetUser] : const [],
      participantIds: [myId, cleanTargetId],
      lastMessage: null,
      unreadCount: 0,
      createdAt: nowUtc,
      schoolId: schoolId,
    );

    if (_disposed) return newConv;
    state = state.copyWith(
      conversations: _sortConversations([
        newConv,
        ...state.conversations.where((c) => c.id != canonicalId),
      ]),
    );

    return newConv;
  }

  /// Creates a custom multi-member group chat (available to Teacher, Campus Admin, Super Admin).
  Future<ChatConversation?> createGroupConversation({
    required String name,
    required List<String> memberIds,
    String? sectionKey,
    int? sectionId,
    int? subjectId,
  }) async {
    final user = ref.read(authProvider);
    final trimmedName = name.trim();
    if (user == null || trimmedName.isEmpty) return null;
    if (user.role == 'student') return null;

    final nowUtc = DateTime.now().toUtc().toIso8601String();
    final ts = DateTime.now().toUtc().millisecondsSinceEpoch;
    final convId = 'group_${ts}_${_rng.nextInt(9999)}';
    final allMemberIds = {user.id, ...memberIds}.toList();
    final schoolId = _effectiveSchoolId(user.schoolId);

    final db = DatabaseHelper();
    await db.saveConversation({
      'id': convId,
      'type': 'group',
      'name': trimmedName,
      'section_key': sectionKey,
      'section_id': sectionId,
      'subject_id': subjectId,
      'room_admin_id': user.id,
      'room_admin_name': user.fullName,
      'participant_ids': jsonEncode(allMemberIds),
      'school_id': schoolId,
      'created_at': nowUtc,
      'updated_at': nowUtc,
    });

    unawaited(
      _chatService.upsertGroupConversation(
        conversationId: convId,
        name: trimmedName,
        participantIds: allMemberIds,
        roomAdminId: user.id,
        roomAdminName: user.fullName,
        sectionKey: sectionKey,
        sectionId: sectionId,
        subjectId: subjectId,
        schoolId: schoolId,
      ),
    );

    final participants = allMemberIds
        .map((id) => state.userDirectory[id])
        .whereType<ChatUser>()
        .toList();

    final created = ChatConversation(
      id: convId,
      type: 'group',
      name: trimmedName,
      participants: participants,
      participantIds: allMemberIds,
      roomAdminId: user.id,
      roomAdminName: user.fullName,
      sectionKey: sectionKey,
      sectionId: sectionId,
      subjectId: subjectId,
      schoolId: schoolId,
      createdAt: nowUtc,
      lastMessageAt: nowUtc,
      myLastReadAt: nowUtc,
    );

    if (!_disposed) {
      state = state.copyWith(
        conversations: _sortConversations([
          created,
          ...state.conversations.where((c) => c.id != convId),
        ]),
      );
    }

    await sendMessage(
      convId,
      '${user.fullName} created the group "$trimmedName".',
      messageType: 'system',
    );

    return state.conversations.where((c) => c.id == convId).firstOrNull ??
        created;
  }

  /// Creates or retrieves a dedicated subject group chat conversation.
  Future<ChatConversation> createSubjectGroupChat({
    required String subjectName,
    String? subjectCode,
    int? subjectId,
  }) async {
    final code = subjectCode?.trim() ?? '';
    final name = subjectName.trim();
    final groupName = code.isNotEmpty ? '$code - $name' : name;

    if (subjectId != null) {
      final existingRow =
          await DatabaseHelper().getConversationBySubjectId(subjectId);
      if (existingRow != null) {
        final existingId = existingRow['id'] as String;
        final match = state.conversations.where((c) => c.id == existingId);
        if (match.isNotEmpty) return match.first;
      }
    }

    final user = ref.read(authProvider);
    if (user == null) {
      throw StateError('User must be logged in to create subject group chat.');
    }

    final convId =
        'group_subject_${subjectId ?? DateTime.now().toUtc().millisecondsSinceEpoch}';
    final nowUtc = DateTime.now().toUtc().toIso8601String();
    final schoolId = _effectiveSchoolId(user.schoolId);

    final creatorUser = ChatUser(
      id: user.id,
      fullName: user.fullName,
      email: user.email,
      role: user.role,
      profileImage: user.profileImage,
      schoolId: schoolId,
    );

    await DatabaseHelper().saveConversation({
      'id': convId,
      'type': 'group',
      'name': groupName,
      'subject_id': subjectId,
      'room_admin_id': user.id,
      'room_admin_name': user.fullName,
      'participant_ids': jsonEncode([user.id]),
      'school_id': schoolId,
      'created_at': nowUtc,
      'updated_at': nowUtc,
    });

    unawaited(
      _chatService.upsertGroupConversation(
        conversationId: convId,
        name: groupName,
        participantIds: [user.id],
        roomAdminId: user.id,
        roomAdminName: user.fullName,
        subjectId: subjectId,
        schoolId: schoolId,
      ),
    );

    final welcomeMsg = ChatMessage(
      id: _generateMessageId(),
      conversationId: convId,
      senderId: user.id,
      senderName: user.fullName,
      senderRole: user.role,
      text:
          'Welcome to the $groupName group chat! Announcements, discussion topics, and questions can be posted here.',
      createdAt: nowUtc,
      isRead: true,
    );

    await DatabaseHelper().saveMessage(welcomeMsg.toSqliteMap());
    if (_chatService.isAvailable) {
      unawaited(
        _chatService.sendMessage(
          welcomeMsg,
          conversationTitle: groupName,
          participantIds: [user.id],
          schoolId: schoolId,
        ),
      );
    }

    final newConversation = ChatConversation(
      id: convId,
      type: 'group',
      name: groupName,
      participants: [creatorUser],
      participantIds: [user.id],
      roomAdminId: user.id,
      roomAdminName: user.fullName,
      subjectId: subjectId,
      schoolId: schoolId,
      lastMessage: welcomeMsg,
      lastMessageText: welcomeMsg.text,
      lastMessageAt: nowUtc,
      createdAt: nowUtc,
      unreadCount: 0,
    );

    final updatedMessages = Map<String, List<ChatMessage>>.from(state.messages);
    updatedMessages[convId] = [welcomeMsg];

    state = state.copyWith(
      conversations: _sortConversations([
        newConversation,
        ...state.conversations.where((c) => c.id != convId),
      ]),
      messages: updatedMessages,
    );

    return newConversation;
  }

  // ── Group Member Management ─────────────────────────────────────────────

  Future<void> addGroupMembers(
    String conversationId,
    List<String> newUserIds,
  ) async {
    if (_disposed || newUserIds.isEmpty) return;
    final convo =
        state.conversations.where((c) => c.id == conversationId).firstOrNull;
    if (convo == null || !convo.isGroup) return;

    final mergedIds = {...convo.participantIds, ...newUserIds}.toList();
    final db = DatabaseHelper();
    await db.saveConversation({
      'id': conversationId,
      'participant_ids': jsonEncode(mergedIds),
    });

    unawaited(_chatService.addParticipants(conversationId, newUserIds));

    final updatedParticipants = mergedIds
        .map((id) => state.userDirectory[id])
        .whereType<ChatUser>()
        .toList();

    if (!_disposed) {
      state = state.copyWith(
        conversations: state.conversations.map((c) {
          if (c.id == conversationId) {
            return c.copyWith(
              participantIds: mergedIds,
              participants: updatedParticipants,
            );
          }
          return c;
        }).toList(),
      );
    }
  }

  Future<void> removeGroupMember(String conversationId, String userId) async {
    if (_disposed) return;
    final convo =
        state.conversations.where((c) => c.id == conversationId).firstOrNull;
    if (convo == null || !convo.isGroup) return;

    final remainingIds =
        convo.participantIds.where((id) => id != userId).toList();
    await DatabaseHelper().saveConversation({
      'id': conversationId,
      'participant_ids': jsonEncode(remainingIds),
    });
    unawaited(_chatService.removeParticipant(conversationId, userId));

    final updatedParticipants = remainingIds
        .map((id) => state.userDirectory[id])
        .whereType<ChatUser>()
        .toList();

    if (!_disposed) {
      state = state.copyWith(
        conversations: state.conversations.map((c) {
          if (c.id == conversationId) {
            return c.copyWith(
              participantIds: remainingIds,
              participants: updatedParticipants,
            );
          }
          return c;
        }).toList(),
      );
    }
  }

  // ── Conversation Preferences (Synced Per-User) ──────────────────────────

  Future<void> editConversationName(
    String conversationId,
    String newName,
  ) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty || _disposed) return;

    await DatabaseHelper().updateConversationName(conversationId, trimmed);
    unawaited(_chatService.renameConversation(conversationId, trimmed));
    if (_disposed) return;

    state = state.copyWith(
      conversations: state.conversations.map((c) {
        if (c.id == conversationId) return c.copyWith(name: trimmed);
        return c;
      }).toList(),
    );
  }

  Future<void> archiveConversation(
    String conversationId, {
    bool archive = true,
  }) async {
    if (_disposed) return;
    final myId = ref.read(authProvider)?.id;
    await DatabaseHelper().setConversationArchived(conversationId, archive);
    if (myId != null) {
      unawaited(
        _chatService.updateParticipantPrefs(
          conversationId: conversationId,
          userId: myId,
          isArchived: archive,
        ),
      );
    }
    if (_disposed) return;

    state = state.copyWith(
      conversations: state.conversations.map((c) {
        if (c.id == conversationId) return c.copyWith(isArchived: archive);
        return c;
      }).toList(),
    );
  }

  Future<void> toggleMuteConversation(String conversationId) async {
    if (_disposed) return;
    final convo =
        state.conversations.where((c) => c.id == conversationId).firstOrNull;
    if (convo == null) return;
    final nextMuted = !convo.isMuted;
    final myId = ref.read(authProvider)?.id;

    await DatabaseHelper().updateConversationPrefs(
      conversationId,
      isMuted: nextMuted,
    );
    if (myId != null) {
      unawaited(
        _chatService.updateParticipantPrefs(
          conversationId: conversationId,
          userId: myId,
          isMuted: nextMuted,
        ),
      );
    }
    if (_disposed) return;

    state = state.copyWith(
      conversations: state.conversations.map((c) {
        if (c.id == conversationId) return c.copyWith(isMuted: nextMuted);
        return c;
      }).toList(),
    );
  }

  Future<void> togglePinConversation(String conversationId) async {
    if (_disposed) return;
    final convo =
        state.conversations.where((c) => c.id == conversationId).firstOrNull;
    if (convo == null) return;
    final nextPinned = !convo.isPinned;
    final myId = ref.read(authProvider)?.id;

    await DatabaseHelper().updateConversationPrefs(
      conversationId,
      isPinned: nextPinned,
    );
    if (myId != null) {
      unawaited(
        _chatService.updateParticipantPrefs(
          conversationId: conversationId,
          userId: myId,
          isPinned: nextPinned,
        ),
      );
    }
    if (_disposed) return;

    state = state.copyWith(
      conversations: _sortConversations(
        state.conversations.map((c) {
          if (c.id == conversationId) return c.copyWith(isPinned: nextPinned);
          return c;
        }).toList(),
      ),
    );
  }

  /// Per-user Delete Chat (hides & clears local history for current user
  /// without destroying the other participant's copy in Supabase!).
  Future<void> deleteConversation(String conversationId) async {
    if (_disposed) return;
    final myId = ref.read(authProvider)?.id;
    final nowUtc = DateTime.now().toUtc().toIso8601String();

    await DatabaseHelper().deleteConversation(conversationId);
    if (myId != null) {
      unawaited(
        _chatService.updateParticipantPrefs(
          conversationId: conversationId,
          userId: myId,
          clearedAt: nowUtc,
          hiddenAt: nowUtc,
        ),
      );
    }
    if (_disposed) return;

    final updatedConversations =
        state.conversations.where((c) => c.id != conversationId).toList();
    final updatedMessages = Map<String, List<ChatMessage>>.from(state.messages)
      ..remove(conversationId);

    state = state.copyWith(
      conversations: updatedConversations,
      messages: updatedMessages,
      clearActiveConversationId: state.activeConversationId == conversationId,
    );
  }

  // ── Message Mutations (Edit, Unsend, Reactions) ─────────────────────────

  Future<void> editMessage(
    String conversationId,
    String messageId,
    String newText,
  ) async {
    final trimmed = newText.trim();
    if (trimmed.isEmpty || _disposed) return;

    final editedAtIso = DateTime.now().toUtc().toIso8601String();
    await DatabaseHelper().updateMessageFields(messageId, {
      'text': trimmed,
      'edited_at': editedAtIso,
    });
    unawaited(
      _chatService.editMessage(
        messageId: messageId,
        newText: trimmed,
        editedAtIso: editedAtIso,
      ),
    );
    if (_disposed) return;

    final currentMsgs = state.messages[conversationId] ?? [];
    final updatedMsgs = currentMsgs.map((m) {
      if (m.id == messageId) {
        return m.copyWith(text: trimmed, editedAt: editedAtIso);
      }
      return m;
    }).toList();

    final updatedMap = Map<String, List<ChatMessage>>.from(state.messages);
    updatedMap[conversationId] = updatedMsgs;

    final editedMsg = updatedMsgs.where((m) => m.id == messageId).firstOrNull;
    if (editedMsg != null) {
      unawaited(
        _chatService.broadcastMessageEvent(
          _liveBusChannel,
          event: 'update_message',
          payload: editedMsg.toSqliteMap(),
        ),
      );
    }

    final updatedConvos = state.conversations.map((c) {
      if (c.id == conversationId && c.lastMessage?.id == messageId) {
        final last = updatedMsgs.last;
        return c.copyWith(lastMessage: last, lastMessageText: last.previewText);
      }
      return c;
    }).toList();

    state = state.copyWith(messages: updatedMap, conversations: updatedConvos);
  }

  /// Messenger-style Unsend: marks message as unsent (`deletedAt`) and syncs to Supabase.
  Future<void> deleteMessage(String conversationId, String messageId) async {
    if (_disposed) return;
    final deletedAtIso = DateTime.now().toUtc().toIso8601String();

    await DatabaseHelper().updateMessageFields(messageId, {
      'text': '',
      'attachment_url': null,
      'deleted_at': deletedAtIso,
    });
    unawaited(
      _chatService.unsendMessage(
        messageId: messageId,
        deletedAtIso: deletedAtIso,
      ),
    );
    if (_disposed) return;

    final currentMsgs = state.messages[conversationId] ?? [];
    final updatedMsgs = currentMsgs.map((m) {
      if (m.id == messageId) {
        return m.copyWith(text: '', deletedAt: deletedAtIso);
      }
      return m;
    }).toList();

    final updatedMap = Map<String, List<ChatMessage>>.from(state.messages);
    updatedMap[conversationId] = updatedMsgs;

    final unsentMsg = updatedMsgs.where((m) => m.id == messageId).firstOrNull;
    if (unsentMsg != null) {
      unawaited(
        _chatService.broadcastMessageEvent(
          _liveBusChannel,
          event: 'update_message',
          payload: unsentMsg.toSqliteMap(),
        ),
      );
    }

    final updatedConvos = state.conversations.map((c) {
      if (c.id == conversationId && c.lastMessage?.id == messageId) {
        final last = updatedMsgs.isNotEmpty ? updatedMsgs.last : null;
        return c.copyWith(
          lastMessage: last,
          clearLastMessage: last == null,
          lastMessageText: last?.previewText ?? 'Message unsent',
        );
      }
      return c;
    }).toList();

    state = state.copyWith(messages: updatedMap, conversations: updatedConvos);
  }

  Future<void> toggleReaction(
    String conversationId,
    String messageId,
    String emoji,
  ) async {
    final user = ref.read(authProvider);
    if (user == null || _disposed) return;
    final myId = user.id;

    final currentMsgs = state.messages[conversationId] ?? [];
    final target = currentMsgs.where((m) => m.id == messageId).firstOrNull;
    if (target == null || target.isDeleted) return;

    final nextReactions = Map<String, List<String>>.from(
      target.reactions.map((k, v) => MapEntry(k, List<String>.from(v))),
    );
    final usersForEmoji = nextReactions[emoji] ?? [];
    final alreadyReacted = usersForEmoji.contains(myId);

    if (alreadyReacted) {
      usersForEmoji.remove(myId);
      if (usersForEmoji.isEmpty) {
        nextReactions.remove(emoji);
      } else {
        nextReactions[emoji] = usersForEmoji;
      }
    } else {
      nextReactions[emoji] = [...usersForEmoji, myId];
    }

    final updatedMsgs = currentMsgs.map((m) {
      if (m.id == messageId) return m.copyWith(reactions: nextReactions);
      return m;
    }).toList();
    final updatedMap = Map<String, List<ChatMessage>>.from(state.messages);
    updatedMap[conversationId] = updatedMsgs;
    state = state.copyWith(messages: updatedMap);

    unawaited(
      DatabaseHelper().updateMessageFields(messageId, {
        'reactions_json':
            nextReactions.isNotEmpty ? jsonEncode(nextReactions) : null,
      }),
    );

    unawaited(
      _chatService.toggleReaction(
        conversationId: conversationId,
        messageId: messageId,
        userId: myId,
        emoji: emoji,
        currentlyReacted: alreadyReacted,
      ),
    );
    unawaited(
      _chatService.broadcastMessageEvent(
        _liveBusChannel,
        event: 'reaction_update',
        payload: {
          'conversation_id': conversationId,
          'message_id': messageId,
        },
      ),
    );
  }

  // ── Notifications Helper ────────────────────────────────────────────────

  void _notifyIncomingMessage(ChatMessage msg) {
    final currentUser = ref.read(authProvider);
    if (currentUser == null || msg.senderId == currentUser.id) return;
    if (msg.isSystem || msg.text.contains('joined the group chat')) return;

    final sender = state.resolveUser(msg.senderId);
    final senderName = msg.senderName ?? sender?.fullName ?? 'AIRA User';
    final convo = state.conversations
        .where((c) => c.id == msg.conversationId)
        .firstOrNull;
    final isGroup = convo?.isGroup ?? !msg.conversationId.startsWith('dm_');

    final title = (isGroup && convo?.name != null && convo!.name!.isNotEmpty)
        ? '$senderName in ${convo.name}'
        : senderName;

    ref
        .read(notificationsProvider.notifier)
        .addNotification(
          userId: currentUser.id,
          type: isGroup ? 'group_chat' : 'chat',
          title: title,
          message: msg.previewText,
          relatedId: msg.conversationId,
          targetRoute: '/chat/${msg.conversationId}',
          actorId: msg.senderId,
          actorName: senderName,
          showBanner: true,
        );
  }
}

final chatProvider = NotifierProvider<ChatNotifier, ChatState>(() {
  return ChatNotifier();
});
