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

  const PeerContact({
    required this.userId,
    required this.nickname,
    required this.publicKeyBytes,
    this.avatarBytes,
    required this.addedAt,
    this.unreadCount = 0,
    this.lastMessagePreview,
    this.lastMessageAt,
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
  final DateTime createdAt;
  final int unreadCount;
  final String? lastMessagePreview;
  final DateTime? lastMessageAt;

  const GroupRoom({
    required this.groupId,
    required this.name,
    required this.secretKeyBytes,
    required this.createdAt,
    this.unreadCount = 0,
    this.lastMessagePreview,
    this.lastMessageAt,
  });

  String get shortTag => '#G-${groupId.substring(0, 4).toUpperCase()}';

  GroupQrInvite toQrInvite() {
    return GroupQrInvite(
      groupId: groupId,
      groupName: name,
      secretKeyBytes: secretKeyBytes,
    );
  }

  String get keyFingerprint {
    final hex = ByteCodec.toHex(secretKeyBytes).toUpperCase();
    return '${hex.substring(0, 4)}·${hex.substring(4, 8)}·${hex.substring(56, 60)}·${hex.substring(60, 64)}';
  }
}

enum ChatMessageStatus {
  sending,
  queued,
  sent,
  delivered,
  failed;

  static ChatMessageStatus fromDb(String raw) {
    for (final s in ChatMessageStatus.values) {
      if (s.name == raw) return s;
    }
    return ChatMessageStatus.sent;
  }
}

/// Offline chat message (text, compressed photo, stage meetup pin, or SOS beacon).
class ChatMessage {
  final String msgId;

  /// Either a 16-hex `peerUserId` (1-to-1) or a 16-hex `groupId` (Group Room).
  final String conversationId;
  final bool isGroup;
  final bool isOutgoing;
  final RichMessageKind kind;
  final String body;
  final Uint8List? imageBytes;
  final String? spotLabel;
  final String? senderUserId;
  final String? senderName;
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
    this.spotLabel,
    this.senderUserId,
    this.senderName,
    this.hopCount = 1,
    required this.createdAt,
    required this.status,
  });

  String get previewLabel {
    switch (kind) {
      case RichMessageKind.image:
        return body.isNotEmpty ? '[Photo] $body' : '[Encrypted photo]';
      case RichMessageKind.pin:
        return '[Meetup] ${spotLabel ?? "Stage pin"}${body.isNotEmpty ? " · $body" : ""}';
      case RichMessageKind.sos:
        return '[SOS] ${spotLabel ?? "Emergency alert"}${body.isNotEmpty ? " · $body" : ""}';
      case RichMessageKind.profile:
        return 'Updated profile';
      case RichMessageKind.text:
        return body;
    }
  }
}
