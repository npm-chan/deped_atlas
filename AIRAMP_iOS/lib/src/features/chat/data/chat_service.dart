import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/database/supabase_service.dart';
import '../../../core/services/cloudflare_r2_service.dart';
import '../domain/chat_models.dart';

/// Unified Supabase PostgreSQL + Realtime + Cloudflare R2 messaging backend.
///
/// Replaces the previous 3-way split-brain (Firestore polling + dead localhost
/// WebSocket + partial Supabase inserts) with a single real-time source of truth.
///
/// Schema-resilient: gracefully degrades to legacy base columns if the v2 SQL
/// migration (`docs/supabase_chat_v2_migration.sql`) has not yet been applied.
class ChatService {
  static final ChatService _instance = ChatService._internal();
  factory ChatService() => _instance;
  static ChatService get instance => _instance;
  ChatService._internal();

  SupabaseClient? get _client => SupabaseService.instance.client;
  bool get isAvailable =>
      SupabaseService.instance.isInitialized && _client != null;

  bool _isMissingSchemaError(Object e) {
    final s = e.toString().toLowerCase();
    return s.contains('42703') ||
        s.contains('pgrst204') ||
        s.contains('42p01') ||
        s.contains('pgrst205') ||
        s.contains('does not exist') ||
        s.contains('could not find the') ||
        s.contains('schema cache');
  }

  // ── 1. Users Directory Sync ─────────────────────────────────────────────

  Future<void> upsertUser(ChatUser user) async {
    if (!isAvailable || user.id.isEmpty) return;
    final nowUtc = DateTime.now().toUtc().toIso8601String();
    try {
      await _client!.from('users').upsert({
        'id': user.id,
        'email': user.email,
        'full_name': user.fullName,
        'role': user.role,
        'profile_image': user.profileImage,
        'section': user.section,
        'grade': user.grade,
        'school_id': user.schoolId ?? 'sch_main',
        'last_seen_at': nowUtc,
      }, onConflict: 'id');
    } catch (e) {
      if (_isMissingSchemaError(e)) {
        try {
          await _client!.from('users').upsert({
            'id': user.id,
            'email': user.email,
            'full_name': user.fullName,
            'role': user.role,
            'profile_image': user.profileImage,
          }, onConflict: 'id');
        } catch (fallbackErr) {
          debugPrint('[ChatService] upsertUser fallback note: $fallbackErr');
        }
      } else {
        debugPrint('[ChatService] upsertUser note: $e');
      }
    }
  }

  Future<List<Map<String, dynamic>>> fetchCloudUsers() async {
    if (!isAvailable) return [];
    try {
      final res = await _client!.from('users').select();
      return List<Map<String, dynamic>>.from(res);
    } catch (e) {
      debugPrint('[ChatService] fetchCloudUsers note: $e');
      return [];
    }
  }

  // ── 2. Conversations & Participants ────────────────────────────────────

  /// Fetches all conversations relevant to [userId], combining explicit rows in
  /// `conversation_participants` with legacy conversations (`dm_*` / `sec_chat_*`)
  /// so no pre-migration threads are ever lost.
  Future<List<Map<String, dynamic>>> fetchConversationsBundle(
    String userId,
  ) async {
    if (!isAvailable || userId.isEmpty) return [];
    final Map<String, Map<String, dynamic>> byConvId = {};

    // 1. Primary path: per-user participant rows + embedded conversation metadata
    try {
      final rows = await _client!
          .from('conversation_participants')
          .select('*, conversations(*)')
          .eq('user_id', userId);

      for (final raw in rows) {
        final row = Map<String, dynamic>.from(raw);
        final convObj = row['conversations'];
        if (convObj is Map) {
          final conv = Map<String, dynamic>.from(convObj);
          final convId = conv['id']?.toString() ?? '';
          if (convId.isEmpty) continue;
          // Overlay per-user participant preferences
          conv['my_last_read_at'] = row['last_read_at'];
          conv['is_archived'] = row['is_archived'] == true;
          conv['is_muted'] = row['is_muted'] == true;
          conv['is_pinned'] = row['is_pinned'] == true;
          conv['cleared_at'] = row['cleared_at'];
          conv['hidden_at'] = row['hidden_at'];
          byConvId[convId] = conv;
        }
      }
    } catch (e) {
      debugPrint('[ChatService] participant join fetch note: $e');
    }

    // 2. Fallback / discovery scan: fetch all conversations so legacy DMs
    //    or section chats without participant rows still sync cleanly
    try {
      final allConvs = await _client!.from('conversations').select();
      for (final raw in allConvs) {
        final conv = Map<String, dynamic>.from(raw);
        final convId = conv['id']?.toString() ?? '';
        if (convId.isEmpty) continue;
        byConvId.putIfAbsent(convId, () => conv);
      }
    } catch (e) {
      debugPrint('[ChatService] conversations scan note: $e');
    }

    // 3. Batch-fetch all participants for discovered conversations so we know
    //    both membership rosters and the other user's last_read_at (Seen status)
    if (byConvId.isNotEmpty) {
      try {
        final convIds = byConvId.keys.toList();
        final allParts = await _client!
            .from('conversation_participants')
            .select()
            .inFilter('conversation_id', convIds);

        final Map<String, List<Map<String, dynamic>>> groupedParts = {};
        for (final raw in allParts) {
          final p = Map<String, dynamic>.from(raw);
          final cid = p['conversation_id']?.toString() ?? '';
          if (cid.isEmpty) continue;
          groupedParts.putIfAbsent(cid, () => []).add(p);
        }

        for (final entry in groupedParts.entries) {
          final conv = byConvId[entry.key];
          if (conv == null) continue;
          final partIds = entry.value
              .map((p) => p['user_id']?.toString() ?? '')
              .where((id) => id.isNotEmpty)
              .toSet()
              .toList();
          conv['participant_ids'] = partIds;

          // Compute the latest read timestamp among OTHER participants (for Seen indicator)
          DateTime? maxOtherRead;
          String? maxOtherReadIso;
          for (final p in entry.value) {
            final uid = p['user_id']?.toString() ?? '';
            if (uid == userId) {
              conv['my_last_read_at'] ??= p['last_read_at'];
              conv['is_archived'] ??= p['is_archived'] == true;
              conv['is_muted'] ??= p['is_muted'] == true;
              conv['is_pinned'] ??= p['is_pinned'] == true;
              conv['cleared_at'] ??= p['cleared_at'];
              conv['hidden_at'] ??= p['hidden_at'];
            } else {
              final rIso = p['last_read_at']?.toString();
              final dt = ChatTime.tryParseUtc(rIso);
              if (dt != null &&
                  (maxOtherRead == null || dt.isAfter(maxOtherRead))) {
                maxOtherRead = dt;
                maxOtherReadIso = dt.toIso8601String();
              }
            }
          }
          if (maxOtherReadIso != null) {
            conv['other_last_read_at'] = maxOtherReadIso;
          }
        }
      } catch (e) {
        debugPrint('[ChatService] batch participants fetch note: $e');
      }
    }

    return byConvId.values.toList();
  }

  /// Ensures a 1-on-1 direct conversation and both participant rows exist in Supabase.
  Future<void> upsertDirectConversation({
    required String conversationId,
    required String myId,
    required String targetId,
    required String title,
    String schoolId = 'sch_main',
  }) async {
    if (!isAvailable) return;
    final nowUtc = DateTime.now().toUtc().toIso8601String();

    try {
      await _client!.from('conversations').upsert({
        'id': conversationId,
        'is_group': false,
        'type': 'direct',
        'title': title,
        'school_id': schoolId,
        'updated_at': nowUtc,
      }, onConflict: 'id');
    } catch (e) {
      if (_isMissingSchemaError(e)) {
        try {
          await _client!.from('conversations').upsert({
            'id': conversationId,
            'is_group': false,
            'title': title,
          }, onConflict: 'id');
        } catch (err) {
          debugPrint('[ChatService] upsertDirectConversation fallback: $err');
        }
      } else {
        debugPrint('[ChatService] upsertDirectConversation error: $e');
      }
    }

    await addParticipants(conversationId, [myId, targetId]);
  }

  /// Creates or updates a group conversation (section, subject, faculty, or custom).
  Future<void> upsertGroupConversation({
    required String conversationId,
    required String name,
    required List<String> participantIds,
    String? roomAdminId,
    String? roomAdminName,
    String? sectionKey,
    int? sectionId,
    int? subjectId,
    String schoolId = 'sch_main',
  }) async {
    if (!isAvailable) return;
    final nowUtc = DateTime.now().toUtc().toIso8601String();

    try {
      await _client!.from('conversations').upsert({
        'id': conversationId,
        'is_group': true,
        'type': 'group',
        'title': name,
        'section_key': sectionKey,
        'section_id': sectionId,
        'subject_id': subjectId,
        'room_admin_id': roomAdminId,
        'room_admin_name': roomAdminName,
        'school_id': schoolId,
        'updated_at': nowUtc,
      }, onConflict: 'id');
    } catch (e) {
      if (_isMissingSchemaError(e)) {
        try {
          await _client!.from('conversations').upsert({
            'id': conversationId,
            'is_group': true,
            'title': name,
          }, onConflict: 'id');
        } catch (err) {
          debugPrint('[ChatService] upsertGroupConversation fallback: $err');
        }
      } else {
        debugPrint('[ChatService] upsertGroupConversation error: $e');
      }
    }

    if (participantIds.isNotEmpty) {
      await addParticipants(
        conversationId,
        participantIds,
        adminUserId: roomAdminId,
      );
    }
  }

  Future<void> addParticipants(
    String conversationId,
    List<String> userIds, {
    String? adminUserId,
  }) async {
    if (!isAvailable || userIds.isEmpty) return;
    final uniqueIds = userIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();
    if (uniqueIds.isEmpty) return;

    final nowUtc = DateTime.now().toUtc().toIso8601String();
    final rows = uniqueIds
        .map(
          (uid) => {
            'conversation_id': conversationId,
            'user_id': uid,
            'role': uid == adminUserId ? 'admin' : 'member',
            'joined_at': nowUtc,
          },
        )
        .toList();

    try {
      await _client!
          .from('conversation_participants')
          .upsert(rows, onConflict: 'conversation_id,user_id');
    } catch (e) {
      if (_isMissingSchemaError(e)) {
        try {
          final minimal = uniqueIds
              .map((uid) => {'conversation_id': conversationId, 'user_id': uid})
              .toList();
          await _client!
              .from('conversation_participants')
              .upsert(minimal, onConflict: 'conversation_id,user_id');
        } catch (err) {
          debugPrint('[ChatService] addParticipants fallback note: $err');
        }
      } else {
        debugPrint('[ChatService] addParticipants note: $e');
      }
    }
  }

  Future<void> removeParticipant(String conversationId, String userId) async {
    if (!isAvailable) return;
    try {
      await _client!
          .from('conversation_participants')
          .delete()
          .eq('conversation_id', conversationId)
          .eq('user_id', userId);
    } catch (e) {
      debugPrint('[ChatService] removeParticipant note: $e');
    }
  }

  Future<void> renameConversation(String conversationId, String newName) async {
    if (!isAvailable) return;
    final nowUtc = DateTime.now().toUtc().toIso8601String();
    try {
      await _client!
          .from('conversations')
          .update({'title': newName, 'updated_at': nowUtc})
          .eq('id', conversationId);
    } catch (e) {
      if (_isMissingSchemaError(e)) {
        try {
          await _client!
              .from('conversations')
              .update({'title': newName})
              .eq('id', conversationId);
        } catch (_) {}
      } else {
        debugPrint('[ChatService] renameConversation error: $e');
      }
    }
  }

  Future<void> markConversationRead({
    required String conversationId,
    required String userId,
    required String readAtIso,
  }) async {
    if (!isAvailable) return;
    try {
      await _client!.from('conversation_participants').upsert({
        'conversation_id': conversationId,
        'user_id': userId,
        'last_read_at': readAtIso,
      }, onConflict: 'conversation_id,user_id');
    } catch (e) {
      debugPrint('[ChatService] markConversationRead note: $e');
    }
  }

  Future<void> updateParticipantPrefs({
    required String conversationId,
    required String userId,
    bool? isArchived,
    bool? isMuted,
    bool? isPinned,
    String? clearedAt,
    String? hiddenAt,
    bool clearHidden = false,
  }) async {
    if (!isAvailable) return;
    final payload = <String, dynamic>{
      'conversation_id': conversationId,
      'user_id': userId,
    };
    if (isArchived != null) payload['is_archived'] = isArchived;
    if (isMuted != null) payload['is_muted'] = isMuted;
    if (isPinned != null) payload['is_pinned'] = isPinned;
    if (clearedAt != null) payload['cleared_at'] = clearedAt;
    if (clearHidden) {
      payload['hidden_at'] = null;
    } else if (hiddenAt != null) {
      payload['hidden_at'] = hiddenAt;
    }

    try {
      await _client!
          .from('conversation_participants')
          .upsert(payload, onConflict: 'conversation_id,user_id');
    } catch (e) {
      debugPrint('[ChatService] updateParticipantPrefs note: $e');
    }
  }

  // ── 3. Messages & Reactions ─────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> fetchMessages(
    String conversationId, {
    int limit = 150,
  }) async {
    if (!isAvailable || conversationId.isEmpty) return [];
    try {
      final res = await _client!
          .from('messages')
          .select()
          .eq('conversation_id', conversationId)
          .order('created_at', ascending: true)
          .limit(limit);
      return List<Map<String, dynamic>>.from(res);
    } catch (e) {
      debugPrint('[ChatService] fetchMessages error: $e');
      return [];
    }
  }

  /// Fetches the most recent messages across all inbox conversations in a
  /// single lightweight query so the Messages list always displays real-time
  /// last-message previews and unread counts even before opening a thread or
  /// before the v2 `last_message_text` trigger is installed in Supabase.
  Future<List<Map<String, dynamic>>> fetchRecentMessagesForConversations(
    List<String> conversationIds, {
    int limit = 100,
  }) async {
    if (!isAvailable || conversationIds.isEmpty) return [];
    try {
      final res = await _client!
          .from('messages')
          .select()
          .inFilter('conversation_id', conversationIds)
          .order('created_at', ascending: false)
          .limit(limit);
      return List<Map<String, dynamic>>.from(res);
    } catch (e) {
      debugPrint('[ChatService] fetchRecentMessagesForConversations note: $e');
      return [];
    }
  }

  /// Fetches reactions for a conversation, grouped as `messageId -> emoji -> [userIds]`.
  Future<Map<String, Map<String, List<String>>>> fetchReactions(
    String conversationId,
  ) async {
    if (!isAvailable || conversationId.isEmpty) return {};
    try {
      final rows = await _client!
          .from('message_reactions')
          .select()
          .eq('conversation_id', conversationId);
      final Map<String, Map<String, List<String>>> grouped = {};
      for (final raw in rows) {
        final msgId = raw['message_id']?.toString() ?? '';
        final emoji = raw['emoji']?.toString() ?? '';
        final uid = raw['user_id']?.toString() ?? '';
        if (msgId.isEmpty || emoji.isEmpty || uid.isEmpty) continue;
        final byEmoji = grouped.putIfAbsent(msgId, () => {});
        final list = byEmoji.putIfAbsent(emoji, () => []);
        if (!list.contains(uid)) list.add(uid);
      }
      return grouped;
    } catch (e) {
      // Silently ignore if message_reactions table hasn't been migrated yet
      if (!_isMissingSchemaError(e)) {
        debugPrint('[ChatService] fetchReactions note: $e');
      }
      return {};
    }
  }

  /// Persists a chat message to Supabase, guaranteeing conversation row exists.
  /// Throws on true network/auth failure so ChatNotifier can mark status = failed.
  Future<void> sendMessage(
    ChatMessage msg, {
    String? conversationTitle,
    List<String> participantIds = const [],
    String schoolId = 'sch_main',
  }) async {
    if (!isAvailable) {
      throw StateError('Supabase client is not initialized.');
    }

    // Ensure conversation header exists first (without clobbering an existing
    // custom/section group title with a generic placeholder)
    final safeTitle = (conversationTitle != null &&
            conversationTitle.trim().isNotEmpty &&
            conversationTitle != 'Group Chat' &&
            conversationTitle != 'Chat')
        ? conversationTitle.trim()
        : null;
    try {
      final headerPayload = <String, dynamic>{
        'id': msg.conversationId,
        'is_group': !msg.conversationId.startsWith('dm_'),
        'type': msg.conversationId.startsWith('dm_') ? 'direct' : 'group',
        'title': ?safeTitle,
        'school_id': schoolId,
        'last_message_id': msg.id,
        'last_message_text': msg.previewText,
        'last_message_sender_id': msg.senderId,
        'last_message_sender_name': msg.senderName,
        'last_message_at': msg.createdAt,
        'updated_at': msg.createdAt,
      };
      await _client!.from('conversations').upsert(
        headerPayload,
        onConflict: 'id',
      );
    } catch (e) {
      if (_isMissingSchemaError(e)) {
        try {
          await _client!.from('conversations').upsert(
            {
              'id': msg.conversationId,
              'is_group': !msg.conversationId.startsWith('dm_'),
              'title': safeTitle ??
                  (msg.conversationId.startsWith('dm_')
                      ? 'Direct Message'
                      : 'Group Chat'),
            },
            onConflict: 'id',
            ignoreDuplicates: safeTitle == null,
          );
        } catch (_) {}
      }
    }

    if (participantIds.isNotEmpty) {
      unawaited(addParticipants(msg.conversationId, participantIds));
    }

    // Insert full v2 message payload, with fallback to v1 base columns
    final fullPayload = <String, dynamic>{
      'id': msg.id,
      'conversation_id': msg.conversationId,
      'sender_id': msg.senderId,
      'sender_name': msg.senderName,
      'sender_role': msg.senderRole,
      'text': msg.text,
      'content': msg.text,
      'message_type': msg.messageType,
      'attachment_url': msg.attachmentUrl,
      'attachment_name': msg.attachmentName,
      'attachment_size': msg.attachmentSize,
      'reply_to_id': msg.replyToId,
      'reply_preview_text': msg.replyPreviewText,
      'reply_sender_name': msg.replySenderName,
      'created_at': msg.createdAt,
    };

    try {
      await _client!.from('messages').upsert(fullPayload, onConflict: 'id');
    } catch (e) {
      if (_isMissingSchemaError(e)) {
        await _client!.from('messages').upsert({
          'id': msg.id,
          'conversation_id': msg.conversationId,
          'sender_id': msg.senderId,
          'text': msg.text,
          'content': msg.text,
          'attachment_url': msg.attachmentUrl,
          'created_at': msg.createdAt,
        }, onConflict: 'id');
      } else {
        rethrow;
      }
    }
  }

  Future<void> editMessage({
    required String messageId,
    required String newText,
    required String editedAtIso,
  }) async {
    if (!isAvailable) return;
    try {
      await _client!
          .from('messages')
          .update({
            'text': newText,
            'content': newText,
            'edited_at': editedAtIso,
          })
          .eq('id', messageId);
    } catch (e) {
      if (_isMissingSchemaError(e)) {
        try {
          await _client!
              .from('messages')
              .update({'text': newText, 'content': newText})
              .eq('id', messageId);
        } catch (_) {}
      } else {
        debugPrint('[ChatService] editMessage error: $e');
      }
    }
  }

  /// Messenger-style soft unsend: marks `deleted_at` and clears content while
  /// preserving thread integrity; falls back to hard delete on legacy schema.
  Future<void> unsendMessage({
    required String messageId,
    required String deletedAtIso,
  }) async {
    if (!isAvailable) return;
    try {
      await _client!
          .from('messages')
          .update({
            'text': '',
            'content': '',
            'attachment_url': null,
            'deleted_at': deletedAtIso,
          })
          .eq('id', messageId);
    } catch (e) {
      if (_isMissingSchemaError(e)) {
        try {
          await _client!.from('messages').delete().eq('id', messageId);
        } catch (_) {}
      } else {
        debugPrint('[ChatService] unsendMessage error: $e');
      }
    }
  }

  Future<void> toggleReaction({
    required String conversationId,
    required String messageId,
    required String userId,
    required String emoji,
    required bool currentlyReacted,
  }) async {
    if (!isAvailable) return;
    try {
      if (currentlyReacted) {
        await _client!
            .from('message_reactions')
            .delete()
            .eq('message_id', messageId)
            .eq('user_id', userId)
            .eq('emoji', emoji);
      } else {
        final reactId = 'rx_${messageId}_${userId}_${emoji.hashCode}';
        await _client!.from('message_reactions').upsert({
          'id': reactId,
          'message_id': messageId,
          'conversation_id': conversationId,
          'user_id': userId,
          'emoji': emoji,
          'created_at': DateTime.now().toUtc().toIso8601String(),
        }, onConflict: 'message_id,user_id,emoji');
      }
    } catch (e) {
      debugPrint('[ChatService] toggleReaction note: $e');
    }
  }

  // ── 4. Attachments via Cloudflare R2 ────────────────────────────────────

  Future<String?> uploadAttachment({
    required String conversationId,
    required Uint8List bytes,
    required String fileName,
    required String contentType,
    void Function(double progress)? onProgress,
  }) async {
    final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final stamp = DateTime.now().toUtc().millisecondsSinceEpoch;
    final r2Path = 'chat_attachments/$conversationId/${stamp}_$safeName';
    return CloudflareR2Service.instance.uploadBytes(
      bytes: bytes,
      path: r2Path,
      contentType: contentType,
      onProgress: onProgress,
    );
  }

  String resolveAttachmentUrl(String? rawUrl) {
    return CloudflareR2Service.instance.getAccessibleUrl(rawUrl);
  }

  // ── 5. Cross-Device Chat Notifications ──────────────────────────────────

  Future<void> dispatchChatNotifications({
    required List<String> recipientIds,
    required String senderId,
    required String senderName,
    required String conversationId,
    required String title,
    required String body,
    required bool isGroup,
  }) async {
    if (!isAvailable || recipientIds.isEmpty) return;
    final nowUtc = DateTime.now().toUtc().toIso8601String();
    final ts = DateTime.now().toUtc().millisecondsSinceEpoch;

    for (final uid in recipientIds) {
      if (uid.isEmpty || uid == senderId) continue;
      final notifId = 'notif_chat_${conversationId}_${uid}_$ts';
      unawaited(
        SupabaseService.instance.saveNotification({
          'id': notifId,
          'user_id': uid,
          'type': isGroup ? 'group_chat' : 'chat',
          'title': title,
          'message': body,
          'is_read': false,
          'created_at': nowUtc,
          'related_id': conversationId,
          'target_route': '/chat/$conversationId',
          'actor_id': senderId,
          'actor_name': senderName,
        }),
      );
    }
  }

  // ── 6. Supabase Realtime Channels (Messages, Inbox, Typing, Presence) ───

  /// Subscribes to real-time inserts/updates/deletes for a specific chat room
  /// AND attaches a broadcast listener for typing indicators on the same channel.
  RealtimeChannel? subscribeToRoom({
    required String conversationId,
    required void Function(Map<String, dynamic> row, PostgresChangeEvent event)
    onMessageEvent,
    required VoidCallback onReactionChange,
    required void Function(String userId, String userName, bool isTyping)
    onTypingEvent,
    required void Function(RealtimeSubscribeStatus status) onStatus,
  }) {
    if (!isAvailable) return null;
    final channel = _client!.channel('chat_room:$conversationId');

    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'messages',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'conversation_id',
            value: conversationId,
          ),
          callback: (payload) {
            if (payload.eventType == PostgresChangeEvent.delete) {
              onMessageEvent(
                Map<String, dynamic>.from(payload.oldRecord),
                payload.eventType,
              );
            } else {
              onMessageEvent(
                Map<String, dynamic>.from(payload.newRecord),
                payload.eventType,
              );
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'message_reactions',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'conversation_id',
            value: conversationId,
          ),
          callback: (_) => onReactionChange(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'conversation_participants',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'conversation_id',
            value: conversationId,
          ),
          callback: (_) => onReactionChange(),
        )
        .onBroadcast(
          event: 'typing',
          callback: (payload) {
            final uid = payload['user_id']?.toString() ?? '';
            final name = payload['user_name']?.toString() ?? 'Someone';
            final typing = payload['is_typing'] == true;
            if (uid.isNotEmpty) {
              onTypingEvent(uid, name, typing);
            }
          },
        )
        .subscribe((status, [error]) {
          onStatus(status);
          if (error != null) {
            debugPrint('[ChatService] Room channel $conversationId error: $error');
          }
        });

    return channel;
  }

  Future<void> broadcastTyping(
    RealtimeChannel? channel, {
    required String userId,
    required String userName,
    required bool isTyping,
  }) async {
    if (channel == null) return;
    try {
      await channel.sendBroadcastMessage(
        event: 'typing',
        payload: {
          'user_id': userId,
          'user_name': userName,
          'is_typing': isTyping,
        },
      );
    } catch (_) {}
  }

  /// Subscribes globally to inbox-level events (new messages, new conversations,
  /// participant changes) so unread badges and thread order update instantly
  /// even when the user isn't inside a specific chat room.
  RealtimeChannel? subscribeToInbox({
    required String userId,
    required void Function(Map<String, dynamic> newMessageRow) onAnyNewMessage,
    required VoidCallback onConversationChanged,
    required void Function(RealtimeSubscribeStatus status) onStatus,
  }) {
    if (!isAvailable) return null;
    final channel = _client!.channel('chat_inbox:$userId');

    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          callback: (payload) {
            onAnyNewMessage(Map<String, dynamic>.from(payload.newRecord));
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'conversations',
          callback: (_) => onConversationChanged(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'conversation_participants',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: userId,
          ),
          callback: (_) => onConversationChanged(),
        )
        .subscribe((status, [error]) {
          onStatus(status);
          if (error != null) {
            debugPrint('[ChatService] Inbox channel error: $error');
          }
        });

    return channel;
  }

  /// Shared Supabase Realtime Broadcast bus (`airamp_chat_live_bus`) delivering
  /// sub-100ms inbox & chat-room updates across Web and Mobile without requiring
  /// Postgres Realtime publications or extra database permissions.
  RealtimeChannel? subscribeToLiveBus({
    required void Function(Map<String, dynamic> msgPayload) onNewMessage,
    required void Function(Map<String, dynamic> msgPayload) onMessageUpdated,
    required void Function(String conversationId) onReactionChanged,
    void Function(RealtimeSubscribeStatus status)? onStatus,
  }) {
    if (!isAvailable) return null;
    final channel = _client!.channel(
      'airamp_chat_live_bus',
      opts: const RealtimeChannelConfig(self: false),
    );

    channel
        .onBroadcast(
          event: 'new_message',
          callback: (payload) {
            if (payload.isNotEmpty) {
              onNewMessage(Map<String, dynamic>.from(payload));
            }
          },
        )
        .onBroadcast(
          event: 'update_message',
          callback: (payload) {
            if (payload.isNotEmpty) {
              onMessageUpdated(Map<String, dynamic>.from(payload));
            }
          },
        )
        .onBroadcast(
          event: 'reaction_update',
          callback: (payload) {
            final cid = payload['conversation_id']?.toString() ?? '';
            if (cid.isNotEmpty) {
              onReactionChanged(cid);
            }
          },
        )
        .subscribe((status, [error]) {
          onStatus?.call(status);
          if (error != null) {
            debugPrint('[ChatService] Live bus error: $error');
          }
        });

    return channel;
  }

  Future<void> broadcastMessageEvent(
    RealtimeChannel? busChannel, {
    required String event,
    required Map<String, dynamic> payload,
  }) async {
    if (busChannel == null) return;
    try {
      await busChannel.sendBroadcastMessage(
        event: event,
        payload: payload,
      );
    } catch (e) {
      debugPrint('[ChatService] broadcastMessageEvent($event) note: $e');
    }
  }

  /// Global Presence channel tracking who is currently Active Now across AIRAMP.
  RealtimeChannel? subscribeToPresence({
    required String userId,
    required String fullName,
    required String role,
    required void Function(Set<String> onlineUserIds) onPresenceChanged,
  }) {
    if (!isAvailable || userId.isEmpty) return null;
    final channel = _client!.channel(
      'airamp_online_presence',
      opts: RealtimeChannelConfig(key: userId),
    );

    void extractOnline() {
      try {
        final states = channel.presenceState();
        final Set<String> ids = {};
        for (final singleState in states) {
          if (singleState.key.isNotEmpty) {
            ids.add(singleState.key);
          }
          for (final p in singleState.presences) {
            final uid = p.payload['user_id']?.toString();
            if (uid != null && uid.isNotEmpty) {
              ids.add(uid);
            }
          }
        }
        onPresenceChanged(ids);
      } catch (e) {
        debugPrint('[ChatService] presence extract note: $e');
      }
    }

    channel
        .onPresenceSync((_) => extractOnline())
        .onPresenceJoin((_) => extractOnline())
        .onPresenceLeave((_) => extractOnline())
        .subscribe((status, [error]) async {
          if (status == RealtimeSubscribeStatus.subscribed) {
            try {
              await channel.track({
                'user_id': userId,
                'full_name': fullName,
                'role': role,
                'online_at': DateTime.now().toUtc().toIso8601String(),
              });
            } catch (_) {}
          }
        });

    return channel;
  }

  Future<void> removeChannel(RealtimeChannel? channel) async {
    if (channel == null || !isAvailable) return;
    try {
      await _client!.removeChannel(channel);
    } catch (_) {}
  }
}
