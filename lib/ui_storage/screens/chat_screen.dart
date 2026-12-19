import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../identity_crypto/identity_models.dart';
import '../controller/drim_controller.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';
import '../widgets/drim_primitives.dart';
import 'qr_pair_screen.dart';

/// Unified Encrypted Chat Screen for both 1-to-1 Friends and Multi-Hop Group Rooms.
/// Supports text, compressed offline JPEG photos, festival meetup pins, and SOS alerts.
class ChatScreen extends StatefulWidget {
  final DrimController controller;
  final PeerContact? peer;
  final GroupRoom? group;

  const ChatScreen({
    super.key,
    required this.controller,
    this.peer,
    this.group,
  }) : assert(
          (peer != null) ^ (group != null),
          'Provide exactly one of peer or group',
        );

  bool get isGroup => group != null;
  String get conversationId => isGroup ? group!.groupId : peer!.userId;
  String get displayName => isGroup ? group!.name : peer!.nickname;
  String get shortTag => isGroup ? group!.shortTag : peer!.shortTag;
  String get keyFingerprint =>
      isGroup ? group!.keyFingerprint : peer!.keyFingerprint;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final ImagePicker _picker = ImagePicker();
  int _lastMsgCount = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.openConversation(
      widget.conversationId,
      isGroup: widget.isGroup,
    );
  }

  @override
  void dispose() {
    widget.controller.closeConversation(
      widget.conversationId,
      isGroup: widget.isGroup,
    );
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendText() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    HapticFeedback.lightImpact();
    _inputCtrl.clear();
    await _dispatchPayload(kind: RichMessageKind.text, text: text);
  }

  Future<void> _dispatchPayload({
    required RichMessageKind kind,
    String text = '',
    Uint8List? imageBytes,
    String? spotLabel,
  }) async {
    if (widget.isGroup) {
      await widget.controller.sendToGroup(
        group: widget.group!,
        kind: kind,
        text: text,
        imageBytes: imageBytes,
        spotLabel: spotLabel,
      );
    } else {
      await widget.controller.sendToPeer(
        peer: widget.peer!,
        kind: kind,
        text: text,
        imageBytes: imageBytes,
        spotLabel: spotLabel,
      );
    }
    _scrollToBottom();
  }

  Future<void> _pickAndSendPhoto(ImageSource source) async {
    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 420,
        maxHeight: 420,
        imageQuality: 48,
        requestFullMetadata: false,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;

      final caption = _inputCtrl.text.trim();
      if (caption.isNotEmpty) _inputCtrl.clear();

      HapticFeedback.mediumImpact();
      await _dispatchPayload(
        kind: RichMessageKind.image,
        text: caption,
        imageBytes: bytes,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not attach photo: $e')),
        );
      }
    }
  }

  void _openAttachmentTray(DrimFinish finish) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DrimColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
        side: BorderSide(color: DrimColors.hairline),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Send over Bluetooth mesh',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: DrimColors.inkPrimary,
                ),
              ),
              const SizedBox(height: 14),
              _TrayOption(
                icon: Icons.photo_library_outlined,
                title: 'Photo from gallery',
                subtitle: 'Hardware-compressed (~20 KB) for fast BLE burst',
                accent: finish.accent,
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickAndSendPhoto(ImageSource.gallery);
                },
              ),
              const SizedBox(height: 8),
              _TrayOption(
                icon: Icons.camera_alt_outlined,
                title: 'Take photo',
                subtitle: 'Capture and encrypt immediately on device',
                accent: finish.accent,
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickAndSendPhoto(ImageSource.camera);
                },
              ),
              const SizedBox(height: 8),
              _TrayOption(
                icon: Icons.place_outlined,
                title: 'Stage meetup pin',
                subtitle: 'Drop a landmark card (Main Stage, Sound Booth, Gate)',
                accent: finish.accent,
                onTap: () {
                  Navigator.of(ctx).pop();
                  _showSpotPickerDialog(isSos: false);
                },
              ),
              const SizedBox(height: 8),
              _TrayOption(
                icon: Icons.warning_amber_rounded,
                title: 'SOS emergency beacon',
                subtitle: 'High-priority alert relayed up to 6 hops across crowd',
                accent: DrimColors.danger,
                onTap: () {
                  Navigator.of(ctx).pop();
                  _showSpotPickerDialog(isSos: true);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showSpotPickerDialog({required bool isSos}) async {
    const spots = [
      'Main Stage · Front Left',
      'FOH Sound Booth',
      'Medical & Security Tent',
      'Food & Water Zone',
      'Main Exit Gate',
    ];
    String selected = spots.first;
    final noteCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          backgroundColor: DrimColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
            side: BorderSide(
              color: isSos ? DrimColors.danger : DrimColors.hairline,
            ),
          ),
          title: Text(
            isSos ? 'Send SOS emergency beacon' : 'Send meetup spot pin',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...spots.map((s) {
                  final active = s == selected;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: GestureDetector(
                      onTap: () => setModal(() => selected = s),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: active
                              ? DrimColors.surfaceRaised
                              : DrimColors.canvas,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: active
                                ? (isSos
                                    ? DrimColors.danger
                                    : DrimColors.inkPrimary)
                                : DrimColors.hairline,
                          ),
                        ),
                        child: Text(
                          s,
                          style: const TextStyle(
                            fontSize: 13.5,
                            color: DrimColors.inkPrimary,
                          ),
                        ),
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 8),
                TextField(
                  controller: noteCtrl,
                  maxLength: 100,
                  decoration: InputDecoration(
                    hintText: isSos
                        ? 'Need help / low battery note'
                        : 'Optional landmark note',
                    counterText: '',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text(
                'Cancel',
                style: TextStyle(color: DrimColors.inkSecondary),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(
                isSos ? 'Broadcast SOS' : 'Send pin',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: isSos ? DrimColors.danger : DrimColors.inkPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final note = noteCtrl.text.trim();
    noteCtrl.dispose();
    if (confirmed == true) {
      HapticFeedback.heavyImpact();
      await _dispatchPayload(
        kind: isSos ? RichMessageKind.sos : RichMessageKind.pin,
        spotLabel: selected,
        text: note,
      );
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      if (reduceMotion) {
        _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
      } else {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: DrimTokens.stateTransition,
          curve: DrimTokens.curveOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final finish = widget.controller.activeFinish;
        final livePeer = widget.isGroup
            ? null
            : (widget.controller.findContact(widget.peer!.userId) ??
                widget.peer!);
        final nearby = widget.isGroup
            ? null
            : widget.controller.nearbyStatusFor(widget.peer!.userId);
        final anyMeshNodes = widget.controller.nearbyPeers.length;
        final messages = widget.isGroup
            ? widget.controller.messagesForGroup(widget.group!.groupId)
            : widget.controller.messagesForPeer(widget.peer!.userId);
        final txProgress = widget.controller.activeTransferProgress;
        final gutter = DrimTokens.pageGutter(context);

        if (messages.length != _lastMsgCount) {
          _lastMsgCount = messages.length;
          _scrollToBottom();
        }

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: Row(
              children: [
                DrimAvatar(
                  label: livePeer?.nickname ?? widget.displayName,
                  avatarBytes: livePeer?.avatarBytes,
                  size: 36,
                  highlighted: nearby != null ||
                      (widget.isGroup && anyMeshNodes > 0),
                  finish: finish,
                  isGroup: widget.isGroup,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              livePeer?.nickname ?? widget.displayName,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(widget.shortTag, style: DrimType.meta),
                        ],
                      ),
                      const SizedBox(height: 2),
                      if (widget.isGroup)
                        Text(
                          anyMeshNodes > 0
                              ? 'Group mesh · $anyMeshNodes BLE node${anyMeshNodes == 1 ? "" : "s"} nearby'
                              : 'Offline group · Auto-sends in range',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: DrimColors.inkSecondary,
                            fontFeatures: DrimType.tabular,
                          ),
                        )
                      else
                        Row(
                          children: [
                            DrimSignalMeter(
                              rssi: nearby?.rssi,
                              activeColor: finish.accent,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                nearby != null
                                    ? 'Direct · ${nearby.rssi} dBm'
                                    : (anyMeshNodes > 0 &&
                                            widget.controller.multiHopEnabled
                                        ? 'Multi-hop via $anyMeshNodes nearby'
                                        : 'Queues until in range'),
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: DrimColors.inkSecondary,
                                  fontFeatures: DrimType.tabular,
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              if (widget.isGroup)
                IconButton(
                  tooltip: 'Invite friends via Group QR Pass',
                  icon: Icon(
                    Icons.qr_code_2_rounded,
                    size: 21,
                    color: finish.accent,
                  ),
                  onPressed: () {
                    Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => QrPairScreen(
                          controller: widget.controller,
                          initialTab: 0,
                          groupPass: widget.group,
                        ),
                      ),
                    );
                  },
                ),
              IconButton(
                tooltip: 'Encryption details',
                icon: const Icon(
                  Icons.shield_outlined,
                  size: 20,
                  color: DrimColors.inkSecondary,
                ),
                onPressed: () => _showSecuritySheet(context, finish),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(
                      horizontal: gutter,
                      vertical: 7,
                    ),
                    decoration: const BoxDecoration(
                      color: DrimColors.surface,
                      border: Border.symmetric(
                        horizontal: BorderSide(color: DrimColors.hairline),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.lock_outline_rounded,
                          size: 13,
                          color: DrimColors.inkMuted,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            widget.isGroup
                                ? '256-bit Group ChaCha20 · Max ${widget.controller.defaultTtl} hops · ${widget.keyFingerprint}'
                                : 'X25519 · Max ${widget.controller.defaultTtl} hops · ${widget.keyFingerprint}',
                            overflow: TextOverflow.ellipsis,
                            style: DrimType.meta,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Live high-speed BLE image burst progress bar
                  if (txProgress != null)
                    LinearProgressIndicator(
                      value: txProgress,
                      minHeight: 2.5,
                      backgroundColor: DrimColors.surface,
                      color: finish.accent,
                    ),

                  Expanded(
                    child: messages.isEmpty
                        ? _buildEmptyChat(gutter, finish)
                        : ListView.builder(
                            controller: _scrollCtrl,
                            padding: EdgeInsets.symmetric(
                              horizontal: gutter,
                              vertical: 16,
                            ),
                            itemCount: messages.length,
                            itemBuilder: (context, index) {
                              final msg = messages[index];
                              return _MessageBubble(
                                message: msg,
                                finish: finish,
                                onTapImage: msg.imageBytes != null
                                    ? () => _openFullScreenImage(
                                          context,
                                          msg.imageBytes!,
                                          msg.body,
                                        )
                                    : null,
                                onRetry: (msg.status ==
                                            ChatMessageStatus.failed ||
                                        msg.status == ChatMessageStatus.queued)
                                    ? () => widget.controller.retryMessage(msg)
                                    : null,
                              );
                            },
                          ),
                  ),

                  // Composer with Attachment (+) Button
                  Container(
                    padding: EdgeInsets.fromLTRB(gutter, 10, gutter, 12),
                    decoration: const BoxDecoration(
                      color: DrimColors.surface,
                      border: Border(
                        top: BorderSide(color: DrimColors.hairline),
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          DrimTouchable(
                            haptic: true,
                            semanticLabel: 'Attach photo, stage pin, or SOS',
                            onTap: () => _openAttachmentTray(finish),
                            child: Container(
                              width: 46,
                              height: 46,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: DrimColors.canvas,
                                borderRadius: BorderRadius.circular(
                                  DrimTokens.radiusControl,
                                ),
                                border: Border.all(color: DrimColors.hairline),
                              ),
                              child: const Icon(
                                Icons.add_rounded,
                                size: 22,
                                color: DrimColors.inkPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _inputCtrl,
                              minLines: 1,
                              maxLines: 4,
                              maxLength: 400,
                              textInputAction: TextInputAction.send,
                              onSubmitted: (_) => _sendText(),
                              style: const TextStyle(
                                fontSize: 15,
                                color: DrimColors.inkPrimary,
                              ),
                              decoration: InputDecoration(
                                hintText: widget.isGroup
                                    ? 'Broadcast to group'
                                    : 'Message offline',
                                counterText: '',
                                fillColor: DrimColors.canvas,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          DrimTouchable(
                            haptic: true,
                            semanticLabel: 'Send encrypted message',
                            onTap: _sendText,
                            child: Container(
                              width: 46,
                              height: 46,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: DrimColors.inkPrimary,
                                borderRadius: BorderRadius.circular(
                                  DrimTokens.radiusControl,
                                ),
                              ),
                              child: const Icon(
                                Icons.arrow_upward_rounded,
                                size: 21,
                                color: DrimColors.inkOnLight,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptyChat(double gutter, DrimFinish finish) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(gutter + 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 330),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.isGroup
                    ? 'Invite your squad with the QR icon above'
                    : 'Offline encrypted mesh channel ready',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: DrimColors.inkPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                widget.isGroup
                    ? 'Anyone who scans this group pass can exchange messages, photos, and stage meetup pins up to 6 BLE hops away.'
                    : 'Send text, photos, or stage pins anytime. If out of range, messages wait in your outbox and auto-send on contact.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.45,
                  color: DrimColors.inkSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openFullScreenImage(
    BuildContext context,
    Uint8List bytes,
    String caption,
  ) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (ctx) => Scaffold(
          backgroundColor: DrimColors.canvas,
          appBar: AppBar(
            title: Text(
              caption.isNotEmpty ? caption : 'Encrypted photo',
              style: const TextStyle(fontSize: 16),
            ),
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.0,
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          ),
        ),
      ),
    );
  }

  void _showSecuritySheet(BuildContext context, DrimFinish finish) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DrimColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
        side: BorderSide(color: DrimColors.hairline),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    size: 20,
                    color: finish.accent,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    widget.isGroup
                        ? 'Encrypted group mesh room'
                        : 'Verified offline session',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Channel: ${widget.displayName} (${widget.shortTag})\n'
                'ID: ${widget.conversationId}\n'
                'Key fingerprint: ${widget.keyFingerprint}',
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: DrimColors.inkSecondary,
                  fontFeatures: DrimType.tabular,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Intermediate DrimLink phones relay encrypted packets across the crowd without possessing your keys and can never view your text or photos.',
                style: DrimType.meta,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrayOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;

  const _TrayOption({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return DrimTouchable(
      haptic: true,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: DrimColors.canvas,
          borderRadius: BorderRadius.circular(DrimTokens.radiusControl),
          border: Border.all(color: DrimColors.hairline),
        ),
        child: Row(
          children: [
            Icon(icon, size: 21, color: accent),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                  Text(subtitle, style: DrimType.meta),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final DrimFinish finish;
  final VoidCallback? onTapImage;
  final VoidCallback? onRetry;

  const _MessageBubble({
    required this.message,
    required this.finish,
    this.onTapImage,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final isMe = message.isOutgoing;
    final isSos = message.kind == RichMessageKind.sos;
    final isPin = message.kind == RichMessageKind.pin;
    final failed = message.status == ChatMessageStatus.failed;
    final hh = message.createdAt.hour.toString().padLeft(2, '0');
    final mm = message.createdAt.minute.toString().padLeft(2, '0');

    final Color fill;
    final Color border;
    if (isSos) {
      fill = const Color(0xFF2B1616);
      border = DrimColors.danger;
    } else if (!isMe) {
      fill = DrimColors.surface;
      border = DrimColors.hairline;
    } else if (failed) {
      fill = const Color(0xFF281716);
      border = DrimColors.danger;
    } else {
      fill = finish.bubbleFill;
      border = finish.bubbleBorder;
    }

    Widget bubble = Container(
      margin: const EdgeInsets.only(bottom: 8),
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.78,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(DrimTokens.radiusCard),
          topRight: const Radius.circular(DrimTokens.radiusCard),
          bottomLeft: Radius.circular(isMe ? DrimTokens.radiusCard : 4),
          bottomRight: Radius.circular(isMe ? 4 : DrimTokens.radiusCard),
        ),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment:
            isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          // Sender name header inside Group rooms
          if (message.isGroup && !isMe && message.senderName != null) ...[
            Text(
              message.senderName!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: finish.accent,
              ),
            ),
            const SizedBox(height: 4),
          ],

          // Stage Meetup Pin or SOS Emergency Header
          if (isSos || isPin) ...[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isSos ? Icons.warning_amber_rounded : Icons.place_outlined,
                  size: 16,
                  color: isSos ? DrimColors.danger : finish.accent,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    isSos
                        ? 'SOS · ${message.spotLabel ?? "Emergency"}'
                        : (message.spotLabel ?? 'Meetup spot'),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: isSos ? DrimColors.danger : DrimColors.inkPrimary,
                    ),
                  ),
                ),
              ],
            ),
            if (message.body.isNotEmpty) const SizedBox(height: 4),
          ],

          // Compressed Offline Photo Attachment
          if (message.imageBytes != null && message.imageBytes!.isNotEmpty) ...[
            GestureDetector(
              onTap: onTapImage,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxHeight: 230,
                    minWidth: 150,
                  ),
                  child: Image.memory(
                    message.imageBytes!,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                  ),
                ),
              ),
            ),
            if (message.body.isNotEmpty) const SizedBox(height: 7),
          ],

          if (message.body.isNotEmpty)
            Text(
              message.body,
              style: const TextStyle(
                fontSize: 15,
                height: 1.4,
                color: DrimColors.inkPrimary,
              ),
            ),

          const SizedBox(height: 5),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$hh:$mm', style: DrimType.meta),
              if (!isMe && message.hopCount > 1) ...[
                const SizedBox(width: 6),
                Text(
                  '· ${message.hopCount} hops',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: finish.accent,
                    fontFeatures: DrimType.tabular,
                  ),
                ),
              ],
              if (isMe) ...[
                const SizedBox(width: 6),
                _buildVectorStatus(),
              ],
            ],
          ),
        ],
      ),
    );

    if (onRetry != null) {
      bubble = DrimTouchable(
        haptic: true,
        semanticLabel: 'Tap to send immediately',
        onTap: onRetry,
        child: bubble,
      );
    }

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: bubble,
    );
  }

  Widget _buildVectorStatus() {
    final hopSuffix = message.hopCount > 1 ? ' · ${message.hopCount}h' : '';
    switch (message.status) {
      case ChatMessageStatus.sending:
        return const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.schedule_rounded, size: 13, color: DrimColors.inkMuted),
            SizedBox(width: 3),
            Text('Sending', style: DrimType.meta),
          ],
        );
      case ChatMessageStatus.queued:
        return const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.wifi_tethering_rounded,
              size: 13,
              color: DrimColors.warning,
            ),
            SizedBox(width: 3),
            Text(
              'Queued · Auto-sends',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: DrimColors.warning,
              ),
            ),
          ],
        );
      case ChatMessageStatus.sent:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.check_rounded,
              size: 14,
              color: DrimColors.inkSecondary,
            ),
            const SizedBox(width: 2),
            Text(
              message.isGroup ? 'Broadcast' : 'BLE',
              style: DrimType.meta,
            ),
          ],
        );
      case ChatMessageStatus.delivered:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.done_all_rounded, size: 14, color: finish.accent),
            const SizedBox(width: 3),
            Text(
              'Verified$hopSuffix',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: finish.accent,
                fontFeatures: DrimType.tabular,
              ),
            ),
          ],
        );
      case ChatMessageStatus.failed:
        return const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.refresh_rounded, size: 13, color: DrimColors.warning),
            SizedBox(width: 3),
            Text(
              'Tap to retry',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: DrimColors.warning,
              ),
            ),
          ],
        );
    }
  }
}
