import 'dart:convert';

/// Centralized UTC normalization, legacy timestamp repair, and Philippine
/// Standard Time (PHT = UTC+8, Asia/Manila, no DST) formatting for chat.
class ChatTime {
  static const Duration philippinesOffset = Duration(hours: 8);

  static final RegExp _tzSuffixRe = RegExp(r'(?:[zZ]|[+-]\d{2}(?::?\d{2})?)$');
  static final RegExp _msgEpochRe = RegExp(r'^msg_(\d{13})(?:_|$)');

  /// Returns current UTC timestamp in canonical ISO-8601 (`...Z`).
  static String nowUtcIso() => DateTime.now().toUtc().toIso8601String();

  /// Parses [raw] strictly as UTC.
  /// - If [raw] has no timezone suffix (e.g., PostgreSQL `timestamp without
  ///   time zone`), treats it as UTC rather than device-local time.
  /// - If [messageId] embeds a 13-digit UTC epoch (`msg_<epochMs>...`) and
  ///   [raw] is shifted by a whole-hour timezone offset (e.g., +8h when a
  ///   legacy client wrote local PHT without timezone offset into a UTC
  ///   column), heals the timestamp back to the true UTC instant from the ID.
  static DateTime? tryParseUtc(String? raw, {String? messageId}) {
    DateTime? parsedUtc;
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isNotEmpty) {
      var candidate = trimmed.contains(' ') && !trimmed.contains('T')
          ? trimmed.replaceFirst(' ', 'T')
          : trimmed;
      if (!_tzSuffixRe.hasMatch(candidate)) {
        candidate = '${candidate}Z';
      }
      parsedUtc = DateTime.tryParse(candidate)?.toUtc();
    }

    DateTime? idEpochUtc;
    if (messageId != null && messageId.isNotEmpty) {
      final match = _msgEpochRe.firstMatch(messageId.trim());
      if (match != null) {
        final ms = int.tryParse(match.group(1)!);
        if (ms != null && ms > 1577836800000) {
          // Valid epoch after 2020-01-01
          idEpochUtc = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
        }
      }
    }

    if (parsedUtc == null) return idEpochUtc;

    if (idEpochUtc != null) {
      final diffMinutes = parsedUtc.difference(idEpochUtc).inMinutes.abs();
      // Detect timezone-offset corruption (e.g., +8h local time written as UTC):
      // whole-hour shift between 1h and 14h (within ±5 min clock/network jitter).
      if (diffMinutes >= 55 && diffMinutes <= 14 * 60 + 5) {
        final remainder = diffMinutes % 60;
        if (remainder <= 5 || remainder >= 55) {
          return idEpochUtc;
        }
      }
    }

    return parsedUtc;
  }

  /// Non-nullable UTC parser with epoch-zero fallback.
  static DateTime parseUtc(String? raw, {String? messageId}) {
    return tryParseUtc(raw, messageId: messageId) ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  }

  /// Normalizes any incoming timestamp string into canonical UTC ISO-8601 (`Z`).
  static String normalizeUtcIso(String? raw, {String? messageId}) {
    final dt = tryParseUtc(raw, messageId: messageId);
    if (dt == null) return raw?.trim() ?? '';
    return dt.toUtc().toIso8601String();
  }

  /// Converts a UTC [DateTime] into a wall-clock [DateTime] in Philippine
  /// Standard Time (UTC+8, Asia/Manila), independent of device timezone.
  static DateTime toPhilippinesTime(DateTime utc) {
    final shifted = utc.toUtc().add(philippinesOffset);
    return DateTime(
      shifted.year,
      shifted.month,
      shifted.day,
      shifted.hour,
      shifted.minute,
      shifted.second,
      shifted.millisecond,
      shifted.microsecond,
    );
  }

  /// Current wall-clock time in Philippine Standard Time (UTC+8).
  static DateTime nowPhilippines() => toPhilippinesTime(DateTime.now().toUtc());

  /// Formats an ISO timestamp as 12-hour Philippine clock time (e.g. `8:55 PM`).
  static String formatClockPht(String? iso, {String? messageId}) {
    final utc = tryParseUtc(iso, messageId: messageId);
    if (utc == null) return '';
    final pht = toPhilippinesTime(utc);
    final hour = pht.hour == 0 ? 12 : (pht.hour > 12 ? pht.hour - 12 : pht.hour);
    final minute = pht.minute.toString().padLeft(2, '0');
    final period = pht.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $period';
  }

  /// Formats a Philippine wall-clock date for chat room day dividers.
  static String formatDateDividerPht(DateTime phtDate) {
    final nowPht = nowPhilippines();
    final today = DateTime(nowPht.year, nowPht.month, nowPht.day);
    final target = DateTime(phtDate.year, phtDate.month, phtDate.day);
    final diff = today.difference(target).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final m = months[(phtDate.month - 1).clamp(0, 11)];
    if (phtDate.year == nowPht.year) return '$m ${phtDate.day}';
    return '$m ${phtDate.day}, ${phtDate.year}';
  }

  /// Formats an ISO timestamp for the inbox list in Philippine Standard Time.
  static String formatRelativeInboxPht(String? iso, {String? messageId}) {
    final utc = tryParseUtc(iso, messageId: messageId);
    if (utc == null) return '';
    final pht = toPhilippinesTime(utc);
    final nowPht = nowPhilippines();
    final diff = nowPht.difference(pht);
    if (diff.inSeconds < 60) return 'Now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    final today = DateTime(nowPht.year, nowPht.month, nowPht.day);
    final target = DateTime(pht.year, pht.month, pht.day);
    final dayDiff = today.difference(target).inDays;
    if (dayDiff == 0) {
      final h = pht.hour == 0 ? 12 : (pht.hour > 12 ? pht.hour - 12 : pht.hour);
      final m = pht.minute.toString().padLeft(2, '0');
      final p = pht.hour >= 12 ? 'PM' : 'AM';
      return '$h:$m $p';
    }
    if (dayDiff == 1) return 'Yesterday';
    if (dayDiff > 1 && dayDiff < 7) {
      const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      return days[(pht.weekday - 1).clamp(0, 6)];
    }
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${months[(pht.month - 1).clamp(0, 11)]} ${pht.day}';
  }

  /// Deterministic chronological comparator for chat messages (UTC ascending).
  static int compareMessages(ChatMessage a, ChatMessage b) {
    final cmp = a.createdAtUtc.compareTo(b.createdAtUtc);
    if (cmp != 0) return cmp;
    return a.id.compareTo(b.id);
  }
}

enum ChatMessageStatus { sending, sent, failed }

class ChatUser {
  final String id;
  final String fullName;
  final String email;
  final String role;
  final String? section;
  final String? grade;
  final String? profileImage;
  final String? schoolId;
  final bool isOnline;
  final String? lastSeenAt;

  const ChatUser({
    required this.id,
    required this.fullName,
    required this.email,
    required this.role,
    this.section,
    this.grade,
    this.profileImage,
    this.schoolId,
    this.isOnline = false,
    this.lastSeenAt,
  });

  bool get isSuperAdmin => role == 'super_admin';
  bool get isAdmin => role == 'admin';
  bool get isTeacher => role == 'teacher';
  bool get isStudent => role == 'student';
  bool get isStaff =>
      role == 'teacher' || role == 'admin' || role == 'super_admin';

  String get roleLabel {
    switch (role) {
      case 'super_admin':
        return 'Super Admin';
      case 'admin':
        return 'Administrator';
      case 'teacher':
        return 'Teacher';
      default:
        return 'Student';
    }
  }

  String get cleanSection {
    final raw = section?.trim() ?? '';
    if (raw.isEmpty) return '';
    if (raw.toLowerCase().startsWith('grade')) {
      final idx = raw.indexOf('-');
      if (idx != -1) return raw.substring(idx + 1).trim();
    }
    return raw;
  }

  ChatUser copyWith({
    String? id,
    String? fullName,
    String? email,
    String? role,
    String? section,
    String? grade,
    String? profileImage,
    String? schoolId,
    bool? isOnline,
    String? lastSeenAt,
  }) {
    return ChatUser(
      id: id ?? this.id,
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      role: role ?? this.role,
      section: section ?? this.section,
      grade: grade ?? this.grade,
      profileImage: profileImage ?? this.profileImage,
      schoolId: schoolId ?? this.schoolId,
      isOnline: isOnline ?? this.isOnline,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
    );
  }

  factory ChatUser.fromJson(Map<String, dynamic> json) {
    return ChatUser(
      id: json['id']?.toString() ?? '',
      fullName: (json['fullName'] ?? json['full_name'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      role: (json['role'] ?? 'student').toString(),
      section: json['section']?.toString(),
      grade: json['grade']?.toString(),
      profileImage: (json['profileImage'] ?? json['profile_image'])?.toString(),
      schoolId: (json['schoolId'] ?? json['school_id'])?.toString(),
      isOnline: json['isOnline'] == true || json['is_online'] == true,
      lastSeenAt: (json['lastSeenAt'] ?? json['last_seen_at'])?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'fullName': fullName,
      'full_name': fullName,
      'email': email,
      'role': role,
      'section': section,
      'grade': grade,
      'profile_image': profileImage,
      'school_id': schoolId,
    };
  }
}

class ChatMessage {
  final String id;
  final String conversationId;
  final String senderId;
  final String? senderName;
  final String? senderRole;
  final String text;
  final String createdAt; // Always stored as UTC ISO-8601 when generated
  final bool isRead;
  final String messageType; // 'text' | 'image' | 'file' | 'system'
  final String? attachmentUrl;
  final String? attachmentName;
  final int? attachmentSize;
  final String? replyToId;
  final String? replyPreviewText;
  final String? replySenderName;
  final String? editedAt;
  final String? deletedAt;
  final Map<String, List<String>> reactions; // emoji -> list of userIds
  final ChatMessageStatus status;

  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    this.senderName,
    this.senderRole,
    required this.text,
    required this.createdAt,
    this.isRead = false,
    this.messageType = 'text',
    this.attachmentUrl,
    this.attachmentName,
    this.attachmentSize,
    this.replyToId,
    this.replyPreviewText,
    this.replySenderName,
    this.editedAt,
    this.deletedAt,
    this.reactions = const {},
    this.status = ChatMessageStatus.sent,
  });

  bool get isDeleted => deletedAt != null && deletedAt!.isNotEmpty;
  bool get isEdited => editedAt != null && editedAt!.isNotEmpty && !isDeleted;
  bool get isSystem =>
      messageType == 'system' ||
      senderId == 'system' ||
      id.startsWith('msg_join_') ||
      id.startsWith('msg_welcome_') ||
      text.endsWith(' has joined the group chat!');
  bool get hasAttachment => attachmentUrl != null && attachmentUrl!.isNotEmpty;
  bool get isImage => messageType == 'image' && hasAttachment;
  bool get isFile => messageType == 'file' && hasAttachment;

  DateTime get createdAtUtc => ChatTime.parseUtc(createdAt, messageId: id);

  DateTime get createdAtPhilippines => ChatTime.toPhilippinesTime(createdAtUtc);

  String get previewText {
    if (isDeleted) return 'Message unsent';
    if (text.trim().isNotEmpty) return text.trim();
    if (isImage) return 'Sent a photo';
    if (isFile) {
      return attachmentName != null && attachmentName!.isNotEmpty
          ? 'Sent a file: $attachmentName'
          : 'Sent an attachment';
    }
    return '';
  }

  ChatMessage copyWith({
    String? id,
    String? conversationId,
    String? senderId,
    String? senderName,
    String? senderRole,
    String? text,
    String? createdAt,
    bool? isRead,
    String? messageType,
    String? attachmentUrl,
    String? attachmentName,
    int? attachmentSize,
    String? replyToId,
    String? replyPreviewText,
    String? replySenderName,
    String? editedAt,
    String? deletedAt,
    Map<String, List<String>>? reactions,
    ChatMessageStatus? status,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      conversationId: conversationId ?? this.conversationId,
      senderId: senderId ?? this.senderId,
      senderName: senderName ?? this.senderName,
      senderRole: senderRole ?? this.senderRole,
      text: text ?? this.text,
      createdAt: createdAt ?? this.createdAt,
      isRead: isRead ?? this.isRead,
      messageType: messageType ?? this.messageType,
      attachmentUrl: attachmentUrl ?? this.attachmentUrl,
      attachmentName: attachmentName ?? this.attachmentName,
      attachmentSize: attachmentSize ?? this.attachmentSize,
      replyToId: replyToId ?? this.replyToId,
      replyPreviewText: replyPreviewText ?? this.replyPreviewText,
      replySenderName: replySenderName ?? this.replySenderName,
      editedAt: editedAt ?? this.editedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      reactions: reactions ?? this.reactions,
      status: status ?? this.status,
    );
  }

  static Map<String, List<String>> _parseReactions(dynamic raw) {
    if (raw == null) return const {};
    try {
      final decoded = raw is String && raw.isNotEmpty ? jsonDecode(raw) : raw;
      if (decoded is Map) {
        final result = <String, List<String>>{};
        decoded.forEach((key, value) {
          if (value is List) {
            final users = value
                .map((e) => e.toString())
                .where((e) => e.isNotEmpty)
                .toSet()
                .toList();
            if (users.isNotEmpty) {
              result[key.toString()] = users;
            }
          }
        });
        return result;
      }
    } catch (_) {}
    return const {};
  }

  static ChatMessageStatus _parseStatus(dynamic raw) {
    switch (raw?.toString()) {
      case 'sending':
        return ChatMessageStatus.sending;
      case 'failed':
        return ChatMessageStatus.failed;
      default:
        return ChatMessageStatus.sent;
    }
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final msgId = (json['id'] ?? '').toString();
    final rawText = (json['text'] ?? json['content'] ?? '').toString();
    final rawSenderId = (json['sender_id'] ?? json['senderId'] ?? '').toString();
    final rawAttachment =
        (json['attachment_url'] ?? json['attachmentUrl'])?.toString();
    var msgType = (json['message_type'] ?? json['messageType'])?.toString();
    if (msgType == null || msgType.isEmpty) {
      if (rawSenderId == 'system' ||
          msgId.startsWith('msg_join_') ||
          msgId.startsWith('msg_welcome_') ||
          rawText.endsWith(' has joined the group chat!')) {
        msgType = 'system';
      } else if (rawAttachment != null && rawAttachment.isNotEmpty) {
        final lower = rawAttachment.toLowerCase();
        if (lower.contains('.png') ||
            lower.contains('.jpg') ||
            lower.contains('.jpeg') ||
            lower.contains('.webp') ||
            lower.contains('.gif')) {
          msgType = 'image';
        } else {
          msgType = 'file';
        }
      } else {
        msgType = 'text';
      }
    }

    final rawCreatedAt =
        (json['created_at'] ?? json['createdAt'] ?? '').toString();
    final normalizedCreatedAt = ChatTime.normalizeUtcIso(
      rawCreatedAt,
      messageId: msgId,
    );

    return ChatMessage(
      id: msgId,
      conversationId:
          (json['conversation_id'] ?? json['conversationId'] ?? '').toString(),
      senderId: rawSenderId,
      senderName: (json['sender_name'] ?? json['senderName'])?.toString(),
      senderRole: (json['sender_role'] ?? json['senderRole'])?.toString(),
      text: rawText,
      createdAt: normalizedCreatedAt,
      isRead:
          json['is_read'] == 1 ||
          json['is_read'] == true ||
          json['isRead'] == true,
      messageType: msgType,
      attachmentUrl: rawAttachment,
      attachmentName:
          (json['attachment_name'] ?? json['attachmentName'])?.toString(),
      attachmentSize: json['attachment_size'] is int
          ? json['attachment_size'] as int
          : int.tryParse(json['attachment_size']?.toString() ?? ''),
      replyToId: (json['reply_to_id'] ?? json['replyToId'])?.toString(),
      replyPreviewText:
          (json['reply_preview_text'] ?? json['replyPreviewText'])?.toString(),
      replySenderName:
          (json['reply_sender_name'] ?? json['replySenderName'])?.toString(),
      editedAt: (json['edited_at'] ?? json['editedAt'])?.toString(),
      deletedAt: (json['deleted_at'] ?? json['deletedAt'])?.toString(),
      reactions: _parseReactions(json['reactions_json'] ?? json['reactions']),
      status: _parseStatus(json['send_status'] ?? json['status']),
    );
  }

  Map<String, dynamic> toSqliteMap() {
    return {
      'id': id,
      'conversation_id': conversationId,
      'sender_id': senderId,
      'sender_name': senderName,
      'sender_role': senderRole,
      'text': text,
      'message_type': messageType,
      'attachment_url': attachmentUrl,
      'attachment_name': attachmentName,
      'attachment_size': attachmentSize,
      'reply_to_id': replyToId,
      'reply_preview_text': replyPreviewText,
      'reply_sender_name': replySenderName,
      'edited_at': editedAt,
      'deleted_at': deletedAt,
      'reactions_json': reactions.isNotEmpty ? jsonEncode(reactions) : null,
      'send_status': status.name,
      'created_at': createdAt,
      'is_read': isRead ? 1 : 0,
    };
  }
}

class ChatConversation {
  final String id;
  final String type; // 'direct' | 'group'
  final String? name;
  final List<ChatUser> participants;
  final ChatMessage? lastMessage;
  final int unreadCount;
  final bool isArchived;
  final bool isMuted;
  final bool isPinned;
  final String? sectionKey;
  final int? sectionId;
  final int? subjectId;
  final String? roomAdminId;
  final String? roomAdminName;
  final List<String> participantIds;
  final String? schoolId;
  final String? avatarUrl;
  final String? lastMessageText;
  final String? lastMessageSenderId;
  final String? lastMessageSenderName;
  final String? lastMessageAt;
  final String? createdAt;
  final String? myLastReadAt;
  final String? otherLastReadAt;
  final String? clearedAt;
  final String? hiddenAt;
  final List<String> typingUserNames;

  const ChatConversation({
    required this.id,
    required this.type,
    this.name,
    required this.participants,
    this.lastMessage,
    this.unreadCount = 0,
    this.isArchived = false,
    this.isMuted = false,
    this.isPinned = false,
    this.sectionKey,
    this.sectionId,
    this.subjectId,
    this.roomAdminId,
    this.roomAdminName,
    this.participantIds = const [],
    this.schoolId,
    this.avatarUrl,
    this.lastMessageText,
    this.lastMessageSenderId,
    this.lastMessageSenderName,
    this.lastMessageAt,
    this.createdAt,
    this.myLastReadAt,
    this.otherLastReadAt,
    this.clearedAt,
    this.hiddenAt,
    this.typingUserNames = const [],
  });

  bool get isGroup => type == 'group' || !id.startsWith('dm_');

  DateTime get sortTimestamp {
    if (lastMessage != null) return lastMessage!.createdAtUtc;
    final raw = lastMessageAt ?? createdAt ?? '';
    return ChatTime.parseUtc(raw);
  }

  String get previewSnippet {
    if (typingUserNames.isNotEmpty) {
      if (typingUserNames.length == 1) {
        return '${typingUserNames.first} is typing...';
      }
      return '${typingUserNames.length} people are typing...';
    }
    if (lastMessage != null) {
      return lastMessage!.previewText;
    }
    if (lastMessageText != null && lastMessageText!.trim().isNotEmpty) {
      return lastMessageText!.trim();
    }
    return 'No messages yet';
  }

  ChatConversation copyWith({
    String? id,
    String? type,
    String? name,
    List<ChatUser>? participants,
    ChatMessage? lastMessage,
    bool clearLastMessage = false,
    int? unreadCount,
    bool? isArchived,
    bool? isMuted,
    bool? isPinned,
    String? sectionKey,
    int? sectionId,
    int? subjectId,
    String? roomAdminId,
    String? roomAdminName,
    List<String>? participantIds,
    String? schoolId,
    String? avatarUrl,
    String? lastMessageText,
    String? lastMessageSenderId,
    String? lastMessageSenderName,
    String? lastMessageAt,
    String? createdAt,
    String? myLastReadAt,
    String? otherLastReadAt,
    String? clearedAt,
    String? hiddenAt,
    bool clearHiddenAt = false,
    List<String>? typingUserNames,
  }) {
    return ChatConversation(
      id: id ?? this.id,
      type: type ?? this.type,
      name: name ?? this.name,
      participants: participants ?? this.participants,
      lastMessage: clearLastMessage ? null : (lastMessage ?? this.lastMessage),
      unreadCount: unreadCount ?? this.unreadCount,
      isArchived: isArchived ?? this.isArchived,
      isMuted: isMuted ?? this.isMuted,
      isPinned: isPinned ?? this.isPinned,
      sectionKey: sectionKey ?? this.sectionKey,
      sectionId: sectionId ?? this.sectionId,
      subjectId: subjectId ?? this.subjectId,
      roomAdminId: roomAdminId ?? this.roomAdminId,
      roomAdminName: roomAdminName ?? this.roomAdminName,
      participantIds: participantIds ?? this.participantIds,
      schoolId: schoolId ?? this.schoolId,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      lastMessageText: lastMessageText ?? this.lastMessageText,
      lastMessageSenderId: lastMessageSenderId ?? this.lastMessageSenderId,
      lastMessageSenderName:
          lastMessageSenderName ?? this.lastMessageSenderName,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      createdAt: createdAt ?? this.createdAt,
      myLastReadAt: myLastReadAt ?? this.myLastReadAt,
      otherLastReadAt: otherLastReadAt ?? this.otherLastReadAt,
      clearedAt: clearedAt ?? this.clearedAt,
      hiddenAt: clearHiddenAt ? null : (hiddenAt ?? this.hiddenAt),
      typingUserNames: typingUserNames ?? this.typingUserNames,
    );
  }

  factory ChatConversation.fromJson(Map<String, dynamic> json) {
    List<String> parsedParticipantIds = [];
    final rawIds =
        json['participant_ids'] ??
        json['participantIds'] ??
        json['participants'];
    if (rawIds is List) {
      parsedParticipantIds = rawIds
          .map((e) => e is Map ? (e['id']?.toString() ?? '') : e.toString())
          .where((e) => e.isNotEmpty)
          .toList();
    } else if (rawIds is String && rawIds.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawIds);
        if (decoded is List) {
          parsedParticipantIds = decoded
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList();
        }
      } catch (_) {
        parsedParticipantIds = rawIds
            .split(',')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
    }

    final rawType = json['type']?.toString();
    final isGroupFlag = json['is_group'] == true || json['is_group'] == 1;
    final resolvedType =
        rawType ?? (isGroupFlag ? 'group' : 'direct');

    return ChatConversation(
      id: (json['id'] ?? '').toString(),
      type: resolvedType,
      name: (json['name'] ?? json['title'])?.toString(),
      participants:
          (json['participants'] as List?)
              ?.whereType<Map>()
              .map(
                (e) => ChatUser.fromJson(Map<String, dynamic>.from(e)),
              )
              .toList() ??
          const [],
      lastMessage: json['lastMessage'] is Map
          ? ChatMessage.fromJson(
              Map<String, dynamic>.from(json['lastMessage'] as Map),
            )
          : null,
      unreadCount: (json['unreadCount'] as num?)?.toInt() ?? 0,
      isArchived:
          (json['isArchived'] ?? json['is_archived']) == 1 ||
          (json['isArchived'] == true) ||
          (json['is_archived'] == true),
      isMuted:
          (json['isMuted'] ?? json['is_muted']) == 1 ||
          (json['isMuted'] == true) ||
          (json['is_muted'] == true),
      isPinned:
          (json['isPinned'] ?? json['is_pinned']) == 1 ||
          (json['isPinned'] == true) ||
          (json['is_pinned'] == true),
      sectionKey: (json['section_key'] ?? json['sectionKey'])?.toString(),
      sectionId: json['section_id'] is int
          ? json['section_id'] as int
          : int.tryParse(json['section_id']?.toString() ?? ''),
      subjectId: json['subject_id'] is int
          ? json['subject_id'] as int
          : int.tryParse(json['subject_id']?.toString() ?? ''),
      roomAdminId: (json['room_admin_id'] ?? json['roomAdminId'])?.toString(),
      roomAdminName:
          (json['room_admin_name'] ?? json['roomAdminName'])?.toString(),
      participantIds: parsedParticipantIds,
      schoolId: (json['school_id'] ?? json['schoolId'])?.toString(),
      avatarUrl: (json['avatar_url'] ?? json['avatarUrl'])?.toString(),
      lastMessageText:
          (json['last_message_text'] ?? json['lastMessageText'])?.toString(),
      lastMessageSenderId:
          (json['last_message_sender_id'] ?? json['lastMessageSenderId'])
              ?.toString(),
      lastMessageSenderName:
          (json['last_message_sender_name'] ?? json['lastMessageSenderName'])
              ?.toString(),
      lastMessageAt:
          (json['last_message_at'] ?? json['lastMessageAt'])?.toString(),
      createdAt: (json['created_at'] ?? json['createdAt'])?.toString(),
      myLastReadAt:
          (json['my_last_read_at'] ?? json['myLastReadAt'])?.toString(),
      otherLastReadAt:
          (json['other_last_read_at'] ?? json['otherLastReadAt'])?.toString(),
      clearedAt: (json['cleared_at'] ?? json['clearedAt'])?.toString(),
      hiddenAt: (json['hidden_at'] ?? json['hiddenAt'])?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'type': type,
      'name': name,
      'unreadCount': unreadCount,
      'isArchived': isArchived,
      'isMuted': isMuted,
      'isPinned': isPinned,
      'section_key': sectionKey,
      'section_id': sectionId,
      'subject_id': subjectId,
      'room_admin_id': roomAdminId,
      'room_admin_name': roomAdminName,
      'participant_ids': participantIds,
      'school_id': schoolId,
      'avatar_url': avatarUrl,
      'last_message_text': lastMessageText,
      'last_message_sender_id': lastMessageSenderId,
      'last_message_sender_name': lastMessageSenderName,
      'last_message_at': lastMessageAt,
      'created_at': createdAt,
    };
  }
}
