import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../identity_crypto/identity_models.dart';
import '../controller/drim_controller.dart';
import '../l10n/drim_l10n.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';
import '../widgets/drim_primitives.dart';

/// Public Nearby `#mesh` Broadcast Room (ephemeral in-memory only, no QR required).
/// Supports text messages, offline voice notes, meetup pins, and SOS alerts.
class PublicMeshScreen extends StatefulWidget {
  final DrimController controller;

  const PublicMeshScreen({super.key, required this.controller});

  @override
  State<PublicMeshScreen> createState() => _PublicMeshScreenState();
}

class _PublicMeshScreenState extends State<PublicMeshScreen> {
  final TextEditingController _inputCtrl = TextEditingController();
  bool _isRecording = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;

  DrimController get controller => widget.controller;

  @override
  void dispose() {
    _recordTimer?.cancel();
    if (_isRecording) {
      unawaited(controller.nativePlatform.cancelVoiceRecord());
    }
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendText() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    HapticFeedback.lightImpact();
    _inputCtrl.clear();
    setState(() {});
    try {
      await controller.sendPublicMeshMessage(
        kind: RichMessageKind.text,
        text: text,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(DrimL10n.of(context).publicMeshNoPeersToast)),
        );
      }
    }
  }

  Future<void> _startVoiceRecord() async {
    final l10n = DrimL10n.of(context);
    final ok = await controller.nativePlatform.startVoiceRecord();
    if (!ok) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.voicePermissionDenied)),
        );
      }
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _isRecording = true;
      _recordSeconds = 0;
    });
    _recordTimer?.cancel();
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || !_isRecording) {
        t.cancel();
        return;
      }
      setState(() => _recordSeconds++);
      if (_recordSeconds >= 20) {
        t.cancel();
        unawaited(_finishAndSendVoice());
      }
    });
  }

  Future<void> _cancelVoiceRecord() async {
    _recordTimer?.cancel();
    setState(() {
      _isRecording = false;
      _recordSeconds = 0;
    });
    await controller.nativePlatform.cancelVoiceRecord();
  }

  Future<void> _finishAndSendVoice() async {
    _recordTimer?.cancel();
    setState(() {
      _isRecording = false;
      _recordSeconds = 0;
    });
    final res = await controller.nativePlatform.stopVoiceRecord();
    if (res == null || res.bytes.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(DrimL10n.of(context).voiceTooShort)),
        );
      }
      return;
    }
    HapticFeedback.lightImpact();
    try {
      await controller.sendPublicMeshMessage(
        kind: RichMessageKind.voice,
        audioBytes: res.bytes,
        audioDurationMs: res.durationMs,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(DrimL10n.of(context).publicMeshNoPeersToast)),
        );
      }
    }
  }

  Future<void> _sendQuickSpot({required bool isSos}) async {
    final l10n = DrimL10n.of(context);
    final labelCtrl = TextEditingController();
    final spot = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DrimColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
        ),
        title: Text(
          isSos ? l10n.attachSos : l10n.attachMeetupPin,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        content: TextField(
          controller: labelCtrl,
          autofocus: true,
          maxLength: 36,
          decoration: InputDecoration(
            hintText: l10n.spotLocationHint,
            filled: true,
            fillColor: DrimColors.surface,
            counterText: '',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              l10n.cancel,
              style: const TextStyle(color: DrimColors.inkSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(labelCtrl.text.trim()),
            child: Text(
              l10n.pickerSend,
              style: TextStyle(
                color: isSos ? DrimColors.danger : DrimColors.inkPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    labelCtrl.dispose();
    if (spot == null || spot.isEmpty) return;
    try {
      await controller.sendPublicMeshMessage(
        kind: isSos ? RichMessageKind.sos : RichMessageKind.pin,
        spotLabel: spot,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.publicMeshNoPeersToast)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final l10n = DrimL10n.of(context);
        final finish = controller.activeFinish;
        final msgs = controller.publicMeshMessages.reversed.toList();
        final nearbyCount = controller.nearbyPeers
            .where((p) =>
                p.userId == null ||
                !controller.blockedIds.contains(p.userId!.toLowerCase()))
            .length;
        final gutter = DrimTokens.pageGutter(context);

        return Scaffold(
          backgroundColor: DrimColors.canvas,
          appBar: AppBar(
            backgroundColor: DrimColors.canvas,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            titleSpacing: 0,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      l10n.publicMeshTitle,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: DrimColors.inkPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: DrimColors.surfaceRaised,
                        borderRadius:
                            BorderRadius.circular(DrimTokens.radiusPill),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: nearbyCount > 0
                                  ? DrimColors.signalLive
                                  : DrimColors.inkMuted,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '$nearbyCount',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: DrimColors.inkSecondary,
                              fontFeatures: DrimType.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Text(
                  l10n.publicMeshSubtitle,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: DrimColors.inkMuted,
                  ),
                ),
              ],
            ),
            actions: [
              if (msgs.isNotEmpty)
                TextButton(
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    controller.clearPublicMeshMessages();
                  },
                  child: Text(
                    l10n.publicMeshClear,
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: DrimColors.inkSecondary,
                    ),
                  ),
                ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 8),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: DrimColors.surface,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          l10n.publicMeshBanner,
                          style: const TextStyle(
                            fontSize: 12,
                            color: DrimColors.inkSecondary,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: msgs.isEmpty
                          ? Center(
                              child: Padding(
                                padding: EdgeInsets.all(gutter + 24),
                                child: Text(
                                  l10n.publicMeshEmpty,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: DrimColors.inkMuted,
                                  ),
                                ),
                              ),
                            )
                          : ListView.builder(
                              reverse: true,
                              padding: EdgeInsets.fromLTRB(gutter, 6, gutter, 12),
                              itemCount: msgs.length,
                              itemBuilder: (context, index) {
                                final m = msgs[index];
                                return _PublicMeshBubble(
                                  key: ValueKey(m.msgId),
                                  message: m,
                                  finish: finish,
                                  isPlaying: controller.playingVoiceMsgId ==
                                      m.msgId.toLowerCase(),
                                  onToggleVoice: m.audioBytes != null
                                      ? () => controller.togglePlayVoice(
                                            m.msgId,
                                            m.audioBytes!,
                                          )
                                      : null,
                                );
                              },
                            ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(gutter, 6, gutter, 10),
                      child: _isRecording
                          ? _RecordingBar(
                              seconds: _recordSeconds,
                              label: l10n.voiceRecordingHint,
                              accent: finish.accent,
                              accentInk: finish.accentInk,
                              onCancel: _cancelVoiceRecord,
                              onSend: _finishAndSendVoice,
                            )
                          : Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                DrimTouchable(
                                  onTap: () => _sendQuickSpot(isSos: false),
                                  child: Container(
                                    width: 40,
                                    height: 40,
                                    alignment: Alignment.center,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF1A1A20),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.place_outlined,
                                      size: 20,
                                      color: DrimColors.inkPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF16161B),
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        Expanded(
                                          child: TextField(
                                            controller: _inputCtrl,
                                            minLines: 1,
                                            maxLines: 3,
                                            maxLength: 280,
                                            onChanged: (_) => setState(() {}),
                                            textInputAction:
                                                TextInputAction.send,
                                            onSubmitted: (_) => _sendText(),
                                            style: const TextStyle(
                                              fontSize: 15,
                                              color: DrimColors.inkPrimary,
                                            ),
                                            decoration: InputDecoration(
                                              hintText: l10n.publicMeshHint,
                                              counterText: '',
                                              filled: false,
                                              isDense: true,
                                              contentPadding:
                                                  const EdgeInsets.fromLTRB(
                                                16,
                                                11,
                                                8,
                                                11,
                                              ),
                                              border: InputBorder.none,
                                              enabledBorder: InputBorder.none,
                                              focusedBorder: InputBorder.none,
                                            ),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 4,
                                            bottom: 4,
                                          ),
                                          child: _inputCtrl.text
                                                  .trim()
                                                  .isNotEmpty
                                              ? GestureDetector(
                                                  onTap: _sendText,
                                                  child: Container(
                                                    width: 32,
                                                    height: 32,
                                                    alignment: Alignment.center,
                                                    decoration: BoxDecoration(
                                                      color: finish.accent,
                                                      shape: BoxShape.circle,
                                                    ),
                                                    child: Icon(
                                                      Icons
                                                          .arrow_upward_rounded,
                                                      size: 18,
                                                      color: finish.accentInk,
                                                    ),
                                                  ),
                                                )
                                              : GestureDetector(
                                                  onTap: _startVoiceRecord,
                                                  child: Container(
                                                    width: 32,
                                                    height: 32,
                                                    alignment: Alignment.center,
                                                    decoration:
                                                        const BoxDecoration(
                                                      color: Color(0xFF23232A),
                                                      shape: BoxShape.circle,
                                                    ),
                                                    child: const Icon(
                                                      Icons.mic_none_rounded,
                                                      size: 18,
                                                      color: DrimColors
                                                          .inkPrimary,
                                                    ),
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
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PublicMeshBubble extends StatelessWidget {
  final PublicMeshMessage message;
  final DrimFinish finish;
  final bool isPlaying;
  final VoidCallback? onToggleVoice;

  const _PublicMeshBubble({
    super.key,
    required this.message,
    required this.finish,
    required this.isPlaying,
    this.onToggleVoice,
  });

  @override
  Widget build(BuildContext context) {
    final isMe = message.isOutgoing;
    final hh = message.createdAt.hour.toString().padLeft(2, '0');
    final mm = message.createdAt.minute.toString().padLeft(2, '0');
    final isSos = message.kind == RichMessageKind.sos;
    final isPin = message.kind == RichMessageKind.pin;
    final isVoice = message.kind == RichMessageKind.voice;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 290),
          child: Column(
            crossAxisAlignment:
                isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 3, left: 4, right: 4),
                child: Text(
                  '${message.senderName} · $hh:$mm${message.hopCount > 1 ? " · ${message.hopCount}h" : ""}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: DrimColors.inkMuted,
                    fontFeatures: DrimType.tabular,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: isSos
                      ? DrimColors.danger.withAlpha(38)
                      : (isMe ? finish.accent : DrimColors.surfaceRaised),
                  borderRadius: BorderRadius.circular(18),
                  border: isSos
                      ? Border.all(color: DrimColors.danger.withAlpha(110))
                      : null,
                ),
                child: isVoice
                    ? _PublicVoiceContent(
                        durationMs: message.audioDurationMs ?? 0,
                        isPlaying: isPlaying,
                        fg: isMe ? finish.accentInk : DrimColors.inkPrimary,
                        onTap: onToggleVoice,
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isSos || isPin) ...[
                            Icon(
                              isSos
                                  ? Icons.warning_amber_rounded
                                  : Icons.place_outlined,
                              size: 16,
                              color: isSos
                                  ? DrimColors.danger
                                  : (isMe
                                      ? finish.accentInk
                                      : DrimColors.signalLive),
                            ),
                            const SizedBox(width: 6),
                          ],
                          Flexible(
                            child: Text(
                              (isSos || isPin)
                                  ? (message.spotLabel ?? message.body)
                                  : message.body,
                              style: TextStyle(
                                fontSize: 14.5,
                                color: isSos
                                    ? DrimColors.inkPrimary
                                    : (isMe
                                        ? finish.accentInk
                                        : DrimColors.inkPrimary),
                                height: 1.35,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PublicVoiceContent extends StatelessWidget {
  final int durationMs;
  final bool isPlaying;
  final Color fg;
  final VoidCallback? onTap;

  const _PublicVoiceContent({
    required this.durationMs,
    required this.isPlaying,
    required this.fg,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final secs = (durationMs / 1000).round().clamp(1, 59);
    return GestureDetector(
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isPlaying ? Icons.stop_rounded : Icons.play_arrow_rounded,
            size: 22,
            color: fg,
          ),
          const SizedBox(width: 6),
          for (final h in const [6.0, 11.0, 16.0, 9.0, 14.0, 10.0, 15.0, 8.0])
            Container(
              width: 2.5,
              height: h,
              margin: const EdgeInsets.only(right: 2.5),
              decoration: BoxDecoration(
                color: fg.withAlpha(isPlaying ? 240 : 165),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          const SizedBox(width: 6),
          Text(
            '0:${secs.toString().padLeft(2, '0')}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: fg,
              fontFeatures: DrimType.tabular,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecordingBar extends StatelessWidget {
  final int seconds;
  final String label;
  final Color accent;
  final Color accentInk;
  final VoidCallback onCancel;
  final VoidCallback onSend;

  const _RecordingBar({
    required this.seconds,
    required this.label,
    required this.accent,
    required this.accentInk,
    required this.onCancel,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: DrimColors.surfaceRaised,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            icon: const Icon(Icons.close_rounded,
                size: 20, color: DrimColors.inkSecondary),
            onPressed: onCancel,
          ),
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(
              color: DrimColors.danger,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$label  0:${seconds.toString().padLeft(2, '0')} / 0:20',
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
                fontFeatures: DrimType.tabular,
              ),
            ),
          ),
          GestureDetector(
            onTap: onSend,
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.arrow_upward_rounded, size: 18, color: accentInk),
            ),
          ),
        ],
      ),
    );
  }
}
