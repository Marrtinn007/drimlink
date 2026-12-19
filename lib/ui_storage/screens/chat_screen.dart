import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/drim_controller.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';
import '../widgets/drim_primitives.dart';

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
    HapticFeedback.lightImpact();
    _inputCtrl.clear();
    await widget.controller.sendChatMessage(
      peer: widget.peer,
      text: text,
    );
    _scrollToBottom();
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
        final nearby = widget.controller.nearbyStatusFor(widget.peer.userId);
        final messages = widget.controller.messagesFor(widget.peer.userId);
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
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              widget.peer.nickname,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            widget.peer.shortTag,
                            style: DrimType.meta,
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          DrimSignalMeter(
                            rssi: nearby?.rssi,
                            activeColor: finish.accent,
                          ),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              nearby != null
                                  ? 'Direct BLE · ${nearby.rssi} dBm'
                                  : 'Out of Bluetooth range',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: nearby != null
                                    ? DrimColors.inkSecondary
                                    : DrimColors.inkMuted,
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
              IconButton(
                tooltip: 'Encryption key details',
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
                  // Quiet hairline cryptographic verification bar
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(
                      horizontal: gutter,
                      vertical: 8,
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
                            'X25519 · ChaCha20-Poly1305 · ${widget.peer.keyFingerprint}',
                            overflow: TextOverflow.ellipsis,
                            style: DrimType.meta,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Message stream
                  Expanded(
                    child: messages.isEmpty
                        ? _buildEmptyChat(nearby != null, gutter)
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
                                onRetry: msg.status == ChatMessageStatus.failed
                                    ? () =>
                                        widget.controller.retryFailedMessage(
                                          peer: widget.peer,
                                          message: msg,
                                        )
                                    : null,
                              );
                            },
                          ),
                  ),

                  // Tactile message composer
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
                          Expanded(
                            child: TextField(
                              controller: _inputCtrl,
                              minLines: 1,
                              maxLines: 4,
                              maxLength: 400,
                              textInputAction: TextInputAction.send,
                              onSubmitted: (_) => _send(),
                              style: const TextStyle(
                                fontSize: 15,
                                color: DrimColors.inkPrimary,
                              ),
                              decoration: const InputDecoration(
                                hintText: 'Message offline',
                                counterText: '',
                                fillColor: DrimColors.canvas,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          DrimTouchable(
                            haptic: true,
                            semanticLabel: 'Send encrypted message',
                            onTap: _send,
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

  Widget _buildEmptyChat(bool isNearby, double gutter) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(gutter + 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isNearby
                    ? '${widget.peer.nickname} is in direct Bluetooth range'
                    : 'Waiting for Bluetooth range',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: DrimColors.inkPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isNearby
                    ? 'Messages encrypt on your device and deliver straight over BLE with zero internet'
                    : 'Keep DrimLink open with Bluetooth active on both devices when nearby',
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
                  const Text(
                    'Verified offline session',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                'Contact: ${widget.peer.nickname} (${widget.peer.shortTag})\n'
                'Node ID: ${widget.peer.userId}\n'
                'X25519 key: ${widget.peer.keyFingerprint}',
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: DrimColors.inkSecondary,
                  fontFeatures: DrimType.tabular,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Each packet derives a directional key via HKDF-SHA256 and authenticates headers with ChaCha20-Poly1305 AEAD.',
                style: DrimType.meta,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final DrimFinish finish;
  final VoidCallback? onRetry;

  const _MessageBubble({
    required this.message,
    required this.finish,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final isMe = message.isOutgoing;
    final failed = message.status == ChatMessageStatus.failed;
    final hh = message.createdAt.hour.toString().padLeft(2, '0');
    final mm = message.createdAt.minute.toString().padLeft(2, '0');

    final fill = !isMe
        ? DrimColors.surface
        : (failed ? const Color(0xFF281716) : finish.bubbleFill);
    final border = !isMe
        ? DrimColors.hairline
        : (failed ? DrimColors.danger : finish.bubbleBorder);

    Widget bubble = Container(
      margin: const EdgeInsets.only(bottom: 8),
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.76,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
              Text(
                '$hh:$mm',
                style: DrimType.meta,
              ),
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
        semanticLabel: 'Message failed, tap to retry sending',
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
    switch (message.status) {
      case ChatMessageStatus.sending:
        return const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.schedule_rounded,
              size: 13,
              color: DrimColors.inkMuted,
            ),
            SizedBox(width: 3),
            Text('Sending', style: DrimType.meta),
          ],
        );
      case ChatMessageStatus.sent:
        return const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.check_rounded,
              size: 14,
              color: DrimColors.inkSecondary,
            ),
            SizedBox(width: 2),
            Text('BLE', style: DrimType.meta),
          ],
        );
      case ChatMessageStatus.delivered:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.done_all_rounded,
              size: 14,
              color: finish.accent,
            ),
            const SizedBox(width: 3),
            Text(
              'Verified',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: finish.accent,
              ),
            ),
          ],
        );
      case ChatMessageStatus.failed:
        return const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.refresh_rounded,
              size: 13,
              color: DrimColors.warning,
            ),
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
