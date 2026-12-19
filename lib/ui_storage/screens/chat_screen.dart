import 'package:flutter/material.dart';

import '../controller/drim_controller.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';

class ChatScreen extends StatefulWidget {
  final DrimController controller;
  final PeerContact peer;

  const ChatScreen({
    super.key,
    required this.controller,
    required this.peer,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  int _lastMsgCount = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.openChat(widget.peer.userId);
  }

  @override
  void dispose() {
    widget.controller.closeChat(widget.peer.userId);
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    _inputCtrl.clear();
    await widget.controller.sendChatMessage(
      peer: widget.peer,
      text: text,
    );
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final nearby = widget.controller.nearbyStatusFor(widget.peer.userId);
        final messages = widget.controller.messagesFor(widget.peer.userId);

        if (messages.length != _lastMsgCount) {
          _lastMsgCount = messages.length;
          _scrollToBottom();
        }

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        widget.peer.nickname,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      widget.peer.shortTag,
                      style: const TextStyle(
                        fontSize: 12,
                        color: DrimColors.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: nearby != null
                            ? DrimColors.emeraldOnline
                            : DrimColors.textMuted,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      nearby != null
                          ? 'Nearby via BLE (${nearby.rssi} dBm) • E2EE'
                          : 'Out of BLE range • Offline E2EE',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: nearby != null
                            ? DrimColors.emeraldOnline
                            : DrimColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Verify Encryption Fingerprint',
                icon: const Icon(
                  Icons.verified_user_outlined,
                  color: DrimColors.cyanAccent,
                ),
                onPressed: () => _showSecuritySheet(context),
              ),
            ],
          ),
          body: Column(
            children: [
              // E2EE Banner
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                color: DrimColors.surface,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.lock_outline_rounded,
                      size: 13,
                      color: DrimColors.cyanAccent,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'X25519 + ChaCha20-Poly1305 • Key ${widget.peer.keyFingerprint}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: DrimColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Message History
              Expanded(
                child: messages.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(
                            nearby != null
                                ? '${widget.peer.nickname} is in Bluetooth range!\nSend an encrypted offline message below.'
                                : 'No messages yet.\nKeep DrimLink open with Bluetooth ON on both devices.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: DrimColors.textMuted,
                              height: 1.45,
                            ),
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 16,
                        ),
                        itemCount: messages.length,
                        itemBuilder: (context, index) {
                          final msg = messages[index];
                          return _MessageBubble(
                            message: msg,
                            onRetry: msg.status == ChatMessageStatus.failed
                                ? () => widget.controller.retryFailedMessage(
                                      peer: widget.peer,
                                      message: msg,
                                    )
                                : null,
                          );
                        },
                      ),
              ),

              // Composer
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                decoration: const BoxDecoration(
                  color: DrimColors.surface,
                  border: Border(top: BorderSide(color: DrimColors.border)),
                ),
                child: SafeArea(
                  top: false,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _inputCtrl,
                          minLines: 1,
                          maxLines: 4,
                          maxLength: 400,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          decoration: const InputDecoration(
                            hintText: 'Encrypted BLE message...',
                            counterText: '',
                            fillColor: DrimColors.background,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      IconButton.filled(
                        onPressed: _send,
                        style: IconButton.styleFrom(
                          backgroundColor: DrimColors.cyanAccent,
                          foregroundColor: const Color(0xFF05131A),
                          minimumSize: const Size(48, 48),
                        ),
                        icon: const Icon(Icons.send_rounded),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showSecuritySheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DrimColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.shield_rounded, color: DrimColors.cyanAccent),
                  SizedBox(width: 10),
                  Text(
                    'End-to-End Encryption Verified',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Friend: ${widget.peer.nickname} (${widget.peer.shortTag})\n'
                'User ID: ${widget.peer.userId}\n'
                'X25519 Fingerprint: ${widget.peer.keyFingerprint}',
                style: const TextStyle(
                  fontSize: 13.5,
                  height: 1.55,
                  color: DrimColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Every message uses a fresh 96-bit random nonce and ChaCha20-Poly1305 AEAD derived via HKDF-SHA256. No internet or server ever touches your messages.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: DrimColors.textMuted,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final VoidCallback? onRetry;

  const _MessageBubble({
    required this.message,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final isMe = message.isOutgoing;
    final hh = message.createdAt.hour.toString().padLeft(2, '0');
    final mm = message.createdAt.minute.toString().padLeft(2, '0');

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onTap: onRetry,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.76,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: isMe
                ? (message.status == ChatMessageStatus.failed
                    ? DrimColors.coralError.withAlpha(55)
                    : DrimColors.violetPrimary)
                : DrimColors.surfaceElevated,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(18),
              topRight: const Radius.circular(18),
              bottomLeft: Radius.circular(isMe ? 18 : 4),
              bottomRight: Radius.circular(isMe ? 4 : 18),
            ),
            border: message.status == ChatMessageStatus.failed
                ? Border.all(color: DrimColors.coralError)
                : null,
          ),
          child: Column(
            crossAxisAlignment:
                isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Text(
                message.body,
                style: const TextStyle(
                  fontSize: 15.5,
                  height: 1.35,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$hh:$mm',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white.withAlpha(175),
                    ),
                  ),
                  if (isMe) ...[
                    const SizedBox(width: 6),
                    _buildStatusBadge(),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusBadge() {
    switch (message.status) {
      case ChatMessageStatus.sending:
        return Text(
          'Sending…',
          style: TextStyle(
            fontSize: 11,
            color: Colors.white.withAlpha(185),
          ),
        );
      case ChatMessageStatus.sent:
        return const Text(
          '✓ BLE',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        );
      case ChatMessageStatus.delivered:
        return const Text(
          '✓✓ E2EE',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: DrimColors.cyanAccent,
          ),
        );
      case ChatMessageStatus.failed:
        return const Text(
          '⚠ Tap to Retry',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: DrimColors.amberWarning,
          ),
        );
    }
  }
}
