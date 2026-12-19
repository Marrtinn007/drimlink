import 'dart:typed_data';

import '../../identity_crypto/identity_models.dart';

/// Paired friend record stored locally in SQLite.
class PeerContact {
  final String userId;
  final String nickname;
  final Uint8List publicKeyBytes;
  final DateTime addedAt;
  final int unreadCount;
  final String? lastMessagePreview;
  final DateTime? lastMessageAt;

  const PeerContact({
    required this.userId,
    required this.nickname,
    required this.publicKeyBytes,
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

enum ChatMessageStatus {
  sending,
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

/// Offline chat message persisted in SQLite.
class ChatMessage {
  final String msgId;
  final String peerUserId;
  final bool isOutgoing;
  final String body;
  final DateTime createdAt;
  final ChatMessageStatus status;

  const ChatMessage({
    required this.msgId,
    required this.peerUserId,
    required this.isOutgoing,
    required this.body,
    required this.createdAt,
    required this.status,
  });

  ChatMessage copyWith({ChatMessageStatus? status}) {
    return ChatMessage(
      msgId: msgId,
      peerUserId: peerUserId,
      isOutgoing: isOutgoing,
      body: body,
      createdAt: createdAt,
      status: status ?? this.status,
    );
  }
}
