import '../../identity_crypto/identity_models.dart';
import '../../mesh_router/mesh_router_service.dart';

/// Formatted payload ready to dispatch to native `UNUserNotificationCenter` (iOS)
/// or `NotificationCompat` (Android).
class LocalNotificationPayload {
  final String id;
  final String title;
  final String body;
  final String conversationId;
  final bool isGroup;
  final bool isSos;

  const LocalNotificationPayload({
    required this.id,
    required this.title,
    required this.body,
    required this.conversationId,
    required this.isGroup,
    required this.isSos,
  });
}

/// Pure decision engine determining when to show an offline Local Notification.
/// Suppresses banners when:
/// - Offline receiving is disabled
/// - Packet is only being relayed as a zero-knowledge bridge for someone else
/// - App is currently active in the foreground
/// - Message is a silent control packet (`profile`, `groupHello`, `unsend`)
class NotificationDecisionEngine {
  static LocalNotificationPayload? evaluate({
    required bool bleReceiveEnabled,
    required bool isAppInForeground,
    required String? activeConversationKey,
    required IncomingDecryptedMessage incoming,
    required String resolvedSenderName,
    String? groupName,
    bool isRelayedForStranger = false,
    bool isThai = true,
    bool hidePreviews = false,
  }) {
    if (!bleReceiveEnabled) return null;
    if (isRelayedForStranger) return null;

    final env = incoming.envelope;
    // An SOS must be noticed even while the user looks at another screen of the app.
    final openChat =
        '${incoming.groupId != null ? 'g' : 'p'}:${(incoming.groupId ?? incoming.senderUserId).toLowerCase()}';
    if (isAppInForeground &&
        (env.kind != RichMessageKind.sos || activeConversationKey == openChat)) {
      return null;
    }
    switch (env.kind) {
      case RichMessageKind.profile:
      case RichMessageKind.groupHello:
      case RichMessageKind.unsend:
      case RichMessageKind.system:
      case RichMessageKind.readReceipt:
      case RichMessageKind.reaction:
      case RichMessageKind.groupRename:
        return null;

      case RichMessageKind.text:
      case RichMessageKind.image:
      case RichMessageKind.voice:
      case RichMessageKind.pin:
      case RichMessageKind.sos:
      case RichMessageKind.nudge:
      case RichMessageKind.groupJoin:
      case RichMessageKind.groupDisband:
        break;
    }

    final isGroup = incoming.groupId != null;
    final convId = (incoming.groupId ?? incoming.senderUserId).toLowerCase();
    final isSos = env.kind == RichMessageKind.sos;
    final isNudge = env.kind == RichMessageKind.nudge;

    if (hidePreviews) {
      return LocalNotificationPayload(
        id: incoming.msgId,
        title: 'DrimLink',
        body: isSos
            ? (isThai ? 'แจ้งเตือนฉุกเฉิน SOS' : 'Emergency SOS alert')
            : isNudge
                ? (isThai ? 'มีเพื่อนสะกิดเรียกคุณ' : 'A friend nudged you')
                : (isThai ? 'คุณได้รับข้อความใหม่' : 'New encrypted message'),
        conversationId: convId,
        isGroup: isGroup,
        isSos: isSos,
      );
    }

    final String title;
    if (isGroup && groupName != null && groupName.trim().isNotEmpty) {
      title = isSos ? 'SOS · $groupName' : groupName;
    } else {
      title = isSos ? 'SOS · $resolvedSenderName' : resolvedSenderName;
    }

    final String prefix = isGroup ? '$resolvedSenderName: ' : '';
    final String body;
    switch (env.kind) {
      case RichMessageKind.image:
        final label = isThai ? 'ส่งรูปภาพ' : 'Sent a photo';
        body = env.text.isNotEmpty ? '$prefix$label · ${env.text}' : '$prefix$label';
      case RichMessageKind.voice:
        final secs = env.audioDurationMs != null && env.audioDurationMs! > 0
            ? ' 0:${((env.audioDurationMs! / 1000).round().clamp(1, 59)).toString().padLeft(2, '0')}'
            : '';
        final label = isThai ? 'ส่งข้อความเสียง$secs' : 'Sent a voice message$secs';
        body = '$prefix$label';
      case RichMessageKind.pin:
        final spot = env.spotLabel ?? (isThai ? 'จุดนัดพบ' : 'Meetup');
        final label = isThai ? 'หมุดนัดพบ' : 'Meetup pin';
        body = env.text.isNotEmpty
            ? '$prefix$label $spot · ${env.text}'
            : '$prefix$label $spot';
      case RichMessageKind.sos:
        final spot = env.spotLabel ?? (isThai ? 'แจ้งฉุกเฉิน' : 'Emergency');
        final label = isThai ? 'ต้องการความช่วยเหลือที่' : 'Needs help at';
        body = env.text.isNotEmpty
            ? '$prefix$label $spot · ${env.text}'
            : '$prefix$label $spot';
      case RichMessageKind.groupJoin:
        body = isThai
            ? '$resolvedSenderName เข้าร่วมกลุ่ม'
            : '$resolvedSenderName joined the group';
      case RichMessageKind.groupDisband:
        body = isThai
            ? 'หัวกลุ่มได้ยุบกลุ่มนี้แล้ว'
            : 'The owner disbanded this group';
      case RichMessageKind.nudge:
        body = isThai
            ? '⚡ $resolvedSenderName สะกิดเรียกคุณ!'
            : '⚡ $resolvedSenderName nudged you!';
      case RichMessageKind.text:
        body = '$prefix${env.text}';
      default:
        return null;
    }

    return LocalNotificationPayload(
      id: incoming.msgId,
      title: title,
      body: body,
      conversationId: convId,
      isGroup: isGroup,
      isSos: isSos,
    );
  }
}
