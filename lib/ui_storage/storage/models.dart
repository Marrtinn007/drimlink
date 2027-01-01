import 'dart:typed_data';

import '../../identity_crypto/identity_models.dart';

/// Paired 1-to-1 friend record stored locally in SQLite.
class PeerContact {
  final String userId;
  final String nickname;
  final Uint8List publicKeyBytes;
  final Uint8List? avatarBytes;
  final DateTime addedAt;
  final int unreadCount;
  final String? lastMessagePreview;
  final DateTime? lastMessageAt;
  final bool isMutual;
  final bool isBlocked;
  final bool isPinned;
  final String? avatarFrameId;

  const PeerContact({
    required this.userId,
    required this.nickname,
    required this.publicKeyBytes,
    this.avatarBytes,
    required this.addedAt,
    this.unreadCount = 0,
    this.lastMessagePreview,
    this.lastMessageAt,
    this.isMutual = false,
    this.isBlocked = false,
    this.isPinned = false,
    this.avatarFrameId,
  });

  String get shortTag => '#${userId.substring(0, 6).toUpperCase()}';

  String get keyFingerprint {
    final hex = ByteCodec.toHex(publicKeyBytes).toUpperCase();
    return '${hex.substring(0, 4)}·${hex.substring(4, 8)}·${hex.substring(56, 60)}·${hex.substring(60, 64)}';
  }
}

/// Offline E2EE Group Room record stored locally in SQLite.
class GroupRoom {
  final String groupId;
  final String name;
  final Uint8List secretKeyBytes;
  final String? creatorId;
  final DateTime createdAt;
  final int unreadCount;
  final String? lastMessagePreview;
  final DateTime? lastMessageAt;
  final bool isPinned;
  final Uint8List? creatorSignKey;

  /// Grows each time the creator removes someone and replaces the group key.
  final int keyEpoch;

  const GroupRoom({
    required this.groupId,
    required this.name,
    required this.secretKeyBytes,
    this.creatorId,
    required this.createdAt,
    this.unreadCount = 0,
    this.lastMessagePreview,
    this.lastMessageAt,
    this.isPinned = false,
    this.creatorSignKey,
    this.keyEpoch = 0,
  });

  String get shortTag => '#G-${groupId.substring(0, 4).toUpperCase()}';

  GroupQrInvite toQrInvite() {
    return GroupQrInvite(
      groupId: groupId,
      groupName: name,
      secretKeyBytes: secretKeyBytes,
      creatorId: creatorId,
      creatorSignKey: creatorSignKey,
      keyEpoch: keyEpoch,
    );
  }

  String get keyFingerprint {
    final hex = ByteCodec.toHex(secretKeyBytes).toUpperCase();
    return '${hex.substring(0, 4)}·${hex.substring(4, 8)}·${hex.substring(56, 60)}·${hex.substring(60, 64)}';
  }
}

/// Known member inside an Offline E2EE Group Room.
class GroupMember {
  final String groupId;
  final String userId;
  final String nickname;
  final Uint8List? avatarBytes;

  /// Null until this member has announced itself with a version that sends receipts.
  final Uint8List? publicKeyBytes;
  final DateTime joinedAt;
  final DateTime lastSeenAt;

  const GroupMember({
    required this.groupId,
    required this.userId,
    required this.nickname,
    this.avatarBytes,
    this.publicKeyBytes,
    required this.joinedAt,
    required this.lastSeenAt,
  });
}

/// Someone who still has to receive a changed group key, or the news of being removed.
class GroupKeyNotice {
  final String groupId;
  final String userId;
  final String msgId;
  final Uint8List publicKeyBytes;
  final bool isRemoved;

  const GroupKeyNotice({
    required this.groupId,
    required this.userId,
    required this.msgId,
    required this.publicKeyBytes,
    required this.isRemoved,
  });
}

/// Outbox entry without its photo or audio.
class PendingMessage {
  final String msgId;
  final String conversationId;
  final bool isGroup;
  final bool isSos;
  final ChatMessageStatus status;
  final DateTime createdAt;

  const PendingMessage({
    required this.msgId,
    required this.conversationId,
    required this.isGroup,
    required this.isSos,
    required this.status,
    required this.createdAt,
  });
}

/// Real delivery results on this phone since a field test started.
class FieldTestStats {
  final int sent;
  final int delivered;
  final Duration? medianDelay;
  final int maxHops;

  const FieldTestStats({
    this.sent = 0,
    this.delivered = 0,
    this.medianDelay,
    this.maxHops = 0,
  });
}

/// Emoji reaction attached to a chat message (synced E2EE over BLE).
class MessageReaction {
  final String msgId;
  final String reactorUserId;
  final String emoji;
  final DateTime updatedAt;

  const MessageReaction({
    required this.msgId,
    required this.reactorUserId,
    required this.emoji,
    required this.updatedAt,
  });
}

enum ChatMessageStatus {
  sending,
  queued,
  sent,
  delivered,
  read,
  failed,
  recalled;

  static ChatMessageStatus fromDb(String raw) {
    for (final s in ChatMessageStatus.values) {
      if (s.name == raw) return s;
    }
    return ChatMessageStatus.sent;
  }
}

/// Offline chat message (text, compressed photo, stage meetup pin, SOS beacon, or system event).
class ChatMessage {
  final String msgId;

  /// Either a 16-hex `peerUserId` (1-to-1) or a 16-hex `groupId` (Group Room).
  final String conversationId;
  final bool isGroup;
  final bool isOutgoing;
  final RichMessageKind kind;
  final String body;
  final Uint8List? imageBytes;
  final Uint8List? audioBytes;
  final int? audioDurationMs;
  final String? spotLabel;
  final String? senderUserId;
  final String? senderName;
  final String? replyToMsgId;
  final String? replyToPreview;
  final String? replyToSenderName;
  final String? bubbleStyleId;
  final int hopCount;
  final DateTime createdAt;
  final ChatMessageStatus status;

  const ChatMessage({
    required this.msgId,
    required this.conversationId,
    this.isGroup = false,
    required this.isOutgoing,
    this.kind = RichMessageKind.text,
    required this.body,
    this.imageBytes,
    this.audioBytes,
    this.audioDurationMs,
    this.spotLabel,
    this.senderUserId,
    this.senderName,
    this.replyToMsgId,
    this.replyToPreview,
    this.replyToSenderName,
    this.bubbleStyleId,
    this.hopCount = 1,
    required this.createdAt,
    required this.status,
  });

  String get previewLabel {
    if (status == ChatMessageStatus.recalled) {
      return 'ยกเลิกข้อความแล้ว';
    }
    switch (kind) {
      case RichMessageKind.image:
        return body.isNotEmpty ? '[รูปภาพ] $body' : '[รูปภาพ]';
      case RichMessageKind.voice:
        if (audioDurationMs != null && audioDurationMs! > 0) {
          final secs = (audioDurationMs! / 1000).round().clamp(1, 59);
          return '[ข้อความเสียง 0:${secs.toString().padLeft(2, '0')}]';
        }
        return '[ข้อความเสียง]';
      case RichMessageKind.pin:
        return '[หมุดนัดพบ] ${spotLabel ?? "จุดนัดพบ"}${body.isNotEmpty ? " · $body" : ""}';
      case RichMessageKind.sos:
        return '[SOS] ${spotLabel ?? "แจ้งฉุกเฉิน"}${body.isNotEmpty ? " · $body" : ""}';
      case RichMessageKind.profile:
        return 'อัปเดตโปรไฟล์';
      case RichMessageKind.unsend:
        return 'ยกเลิกข้อความแล้ว';
      case RichMessageKind.groupJoin:
        return body.isNotEmpty ? body : 'เข้าร่วมกลุ่ม';
      case RichMessageKind.groupHello:
        return '';
      case RichMessageKind.groupDisband:
        return 'หัวกลุ่มยุบกลุ่มแล้ว';
      case RichMessageKind.groupRename:
        return body.isNotEmpty ? body : 'เปลี่ยนชื่อกลุ่มแล้ว';
      case RichMessageKind.reaction:
        return '';
      case RichMessageKind.nudge:
        return '⚡ สะกิด';
      case RichMessageKind.system:
        return body;
      case RichMessageKind.readReceipt:
        return '';
      case RichMessageKind.text:
        return body;
    }
  }
}

/// Ephemeral in-memory message inside the Nearby public `#mesh` broadcast room.
class PublicMeshMessage {
  final String msgId;
  final String senderUserId;
  final String senderName;
  final bool isOutgoing;
  final RichMessageKind kind;
  final String body;
  final Uint8List? audioBytes;
  final int? audioDurationMs;
  final String? spotLabel;
  final int hopCount;
  final DateTime createdAt;

  const PublicMeshMessage({
    required this.msgId,
    required this.senderUserId,
    required this.senderName,
    required this.isOutgoing,
    this.kind = RichMessageKind.text,
    required this.body,
    this.audioBytes,
    this.audioDurationMs,
    this.spotLabel,
    this.hopCount = 1,
    required this.createdAt,
  });
}

/// Breakdown of local on-device SQLite storage consumed by DrimLink.
class DrimStorageStats {
  final int dbFileBytes;
  final int photoBytes;
  final int photoCount;
  final int voiceBytes;
  final int voiceCount;
  final int custodyBytes;
  final int custodyCount;
  final int messageCount;

  const DrimStorageStats({
    this.dbFileBytes = 0,
    this.photoBytes = 0,
    this.photoCount = 0,
    this.voiceBytes = 0,
    this.voiceCount = 0,
    this.custodyBytes = 0,
    this.custodyCount = 0,
    this.messageCount = 0,
  });

  int get mediaBytes => photoBytes + voiceBytes;
  int get otherBytes => (dbFileBytes - mediaBytes - custodyBytes).clamp(0, dbFileBytes);

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 KB';
    if (bytes < 1024 * 1024) {
      final kb = (bytes / 1024).ceil();
      return '$kb KB';
    }
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(mb >= 10 ? 0 : 1)} MB';
  }
}

/// Queue-aware ordering for offline BLE mesh conversations.
///
/// Outgoing messages that have not reached the recipient yet (`queued`,
/// `sending`, `failed`, or recently unacknowledged 1-to-1 `sent` messages)
/// stay cleanly queued at the bottom after already-arrived messages so an
/// undelivered message never sits buried above newer incoming replies.
class DrimMessageOrdering {
  static const Duration activeDeliveryWindow = Duration(minutes: 10);

  static bool isPendingInQueue(
    ChatMessage msg, {
    DateTime? latestSettledAt,
  }) {
    if (!msg.isOutgoing || msg.kind == RichMessageKind.system) return false;
    switch (msg.status) {
      case ChatMessageStatus.queued:
      case ChatMessageStatus.sending:
      case ChatMessageStatus.failed:
        return true;
      case ChatMessageStatus.sent:
        if (msg.isGroup || latestSettledAt == null) return false;
        return latestSettledAt.difference(msg.createdAt) <=
            activeDeliveryWindow;
      case ChatMessageStatus.delivered:
      case ChatMessageStatus.read:
      case ChatMessageStatus.recalled:
        return false;
    }
  }

  static List<ChatMessage> sortConversationMessages(List<ChatMessage> raw) {
    if (raw.length <= 1) return List<ChatMessage>.of(raw);

    DateTime? latestSettledAt;
    for (final m in raw) {
      final isSettled = !m.isOutgoing ||
          m.kind == RichMessageKind.system ||
          m.status == ChatMessageStatus.delivered ||
          m.status == ChatMessageStatus.read ||
          m.status == ChatMessageStatus.recalled ||
          (m.isGroup && m.status == ChatMessageStatus.sent);
      if (isSettled &&
          (latestSettledAt == null || m.createdAt.isAfter(latestSettledAt))) {
        latestSettledAt = m.createdAt;
      }
    }

    final settled = <ChatMessage>[];
    final pending = <ChatMessage>[];
    for (final m in raw) {
      if (isPendingInQueue(m, latestSettledAt: latestSettledAt)) {
        pending.add(m);
      } else {
        settled.add(m);
      }
    }

    int compareByTime(ChatMessage a, ChatMessage b) {
      final cmp = a.createdAt.compareTo(b.createdAt);
      if (cmp != 0) return cmp;
      return a.msgId.compareTo(b.msgId);
    }

    settled.sort(compareByTime);
    pending.sort(compareByTime);
    return [...settled, ...pending];
  }
}

/// Customizable per-contact & per-group notification chime options.
enum DrimNotificationSound {
  defaultTone('default', 'Default', 'ค่าเริ่มต้น'),
  chime('drim_chime', 'Drim Chime', 'กระดิ่ง Drim'),
  droplet('drim_droplet', 'Water Drop', 'หยดน้ำ'),
  crystal('drim_crystal', 'Crystal Ping', 'คริสตัล'),
  bloom('drim_bloom', 'Soft Bloom', 'กลีบดอกไม้'),
  spark('drim_spark', 'Volt Spark', 'สปาร์ค'),
  pop('drim_pop', 'Bubble Pop', 'บับเบิล'),
  silent('silent', 'Silent', 'ปิดเสียง');

  final String id;
  final String labelEn;
  final String labelTh;

  const DrimNotificationSound(this.id, this.labelEn, this.labelTh);

  String label({required bool isThai}) => isThai ? labelTh : labelEn;

  static DrimNotificationSound fromId(String? raw) {
    for (final s in DrimNotificationSound.values) {
      if (s.id == raw) return s;
    }
    return DrimNotificationSound.defaultTone;
  }
}
