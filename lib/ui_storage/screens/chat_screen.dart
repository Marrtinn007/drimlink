import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../identity_crypto/identity_models.dart';
import '../controller/drim_controller.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';
import '../widgets/custom_photo_picker_sheet.dart';
import '../widgets/drim_primitives.dart';
import '../widgets/ig_photo_viewer.dart';
import 'qr_pair_screen.dart';

/// Ultra-clean Chat Screen inspired by Instagram DM:
/// - No top encryption clutter banner
/// - No timestamps inside bubbles
/// - Swipe & hold left anywhere on messages to smoothly reveal timestamps from the right
/// - Automatic date & time gap separators when messages are >15 minutes or days apart
class ChatScreen extends StatefulWidget {
  final DrimController controller;
  final PeerContact? peer;
  final GroupRoom? group;

  /// Used only during automated iOS Simulator screenshot capture to preview mid-swipe state.
  final double initialRevealOffset;

  const ChatScreen({
    super.key,
    required this.controller,
    this.peer,
    this.group,
    this.initialRevealOffset = 0.0,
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

class _ChatScreenState extends State<ChatScreen>
    with SingleTickerProviderStateMixin {
  static const double _maxRevealWidth = 64.0;

  final TextEditingController _inputCtrl = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();
  final ImagePicker _picker = ImagePicker();

  late final AnimationController _retractCtrl;
  StreamSubscription<String>? _disbandSub;
  bool _attachmentMenuOpen = false;
  bool _showScrollToBottom = false;
  int _unreadWhileScrolledUp = 0;
  double _keyboardDragOffset = 0.0;
  bool _isDraggingKeyboard = false;
  double? _pointerDownY;
  int? _activePointerId;
  bool _crossedDismissHaptic = false;
  double _lastPointerY = 0.0;
  double _lastPointerDy = 0.0;
  double _dragAccum = 0.0;
  double _revealOffset = 0.0;
  double _retractStartOffset = 0.0;
  int _lastMsgCount = 0;

  @override
  void initState() {
    super.initState();
    _revealOffset = widget.initialRevealOffset.clamp(0.0, _maxRevealWidth);
    _inputFocusNode.addListener(_onInputFocusChanged);
    _scrollCtrl.addListener(_onScrollChanged);
    _retractCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        final t = DrimTokens.curveOut.transform(_retractCtrl.value);
        setState(() {
          _revealOffset = _retractStartOffset * (1.0 - t);
        });
      });

    if (widget.isGroup) {
      _disbandSub = widget.controller.groupDisbandedStream.listen((gid) {
        if (!mounted) return;
        if (gid.toLowerCase() == widget.conversationId.toLowerCase()) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('หัวกลุ่มได้ยุบกลุ่มนี้แล้ว')),
          );
          Navigator.of(context).pop();
        }
      });
    }

    widget.controller.openConversation(
      widget.conversationId,
      isGroup: widget.isGroup,
    );
  }

  @override
  void didUpdateWidget(covariant ChatScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialRevealOffset != oldWidget.initialRevealOffset) {
      setState(() {
        _revealOffset = widget.initialRevealOffset.clamp(0.0, _maxRevealWidth);
      });
    }
  }

  void _onInputFocusChanged() {
    if (_inputFocusNode.hasFocus && _attachmentMenuOpen) {
      setState(() => _attachmentMenuOpen = false);
    }
  }

  void _dismissKeyboardAndMenu() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_attachmentMenuOpen) {
      setState(() => _attachmentMenuOpen = false);
    }
  }

  void _toggleAttachmentMenu() {
    HapticFeedback.selectionClick();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _attachmentMenuOpen = !_attachmentMenuOpen);
  }

  void _onScrollChanged() {
    if (!_scrollCtrl.hasClients) return;
    final offset = _scrollCtrl.offset;
    final shouldShow = offset > 260.0;
    final shouldResetUnread = offset <= 80.0 && _unreadWhileScrolledUp > 0;
    if (shouldShow != _showScrollToBottom || shouldResetUnread) {
      setState(() {
        _showScrollToBottom = shouldShow;
        if (shouldResetUnread) _unreadWhileScrolledUp = 0;
      });
    }
  }

  void _onPointerDownForKeyboard(PointerDownEvent event) {
    _activePointerId = event.pointer;
    _pointerDownY = event.position.dy;
    _lastPointerY = event.position.dy;
    _lastPointerDy = 0.0;
    _crossedDismissHaptic = false;
  }

  void _onPointerMoveForKeyboard(PointerMoveEvent event, BuildContext context) {
    if (event.pointer != _activePointerId) return;
    final kbHeight = MediaQuery.viewInsetsOf(context).bottom;
    if (kbHeight <= 40.0) return;

    final screenH = MediaQuery.sizeOf(context).height;
    final composerTopY = screenH - kbHeight - 58.0;
    final dy = event.position.dy - _lastPointerY;
    _lastPointerY = event.position.dy;
    _lastPointerDy = dy;

    final startY = _pointerDownY ?? event.position.dy;
    final draggedDownIntoComposer =
        startY < composerTopY && event.position.dy >= composerTopY - 8.0 && dy > 0;
    final draggedDownInsideComposer =
        startY >= composerTopY && (event.position.dy - startY) > 18.0;

    if (!_isDraggingKeyboard &&
        (draggedDownIntoComposer || draggedDownInsideComposer)) {
      _isDraggingKeyboard = true;
    }

    if (_isDraggingKeyboard) {
      final rawOffset = (event.position.dy - composerTopY).clamp(0.0, 110.0);
      if (rawOffset >= 58.0 && !_crossedDismissHaptic) {
        _crossedDismissHaptic = true;
        HapticFeedback.selectionClick();
      } else if (rawOffset < 44.0 && _crossedDismissHaptic) {
        _crossedDismissHaptic = false;
      }
      if ((rawOffset - _keyboardDragOffset).abs() > 0.5) {
        setState(() => _keyboardDragOffset = rawOffset);
      }
    }
  }

  void _onPointerEndForKeyboard(int pointer) {
    if (pointer != _activePointerId) return;
    if (_isDraggingKeyboard) {
      final shouldDismiss = _keyboardDragOffset >= 58.0 ||
          (_keyboardDragOffset >= 24.0 && _lastPointerDy > 9.0);
      if (shouldDismiss) {
        FocusManager.instance.primaryFocus?.unfocus();
      }
    }
    final hadOffset = _keyboardDragOffset != 0.0 || _isDraggingKeyboard;
    _isDraggingKeyboard = false;
    _activePointerId = null;
    _pointerDownY = null;
    _crossedDismissHaptic = false;
    if (hadOffset) {
      setState(() => _keyboardDragOffset = 0.0);
    }
  }

  void _jumpToLatestMessages() {
    HapticFeedback.selectionClick();
    if (_unreadWhileScrolledUp != 0) {
      setState(() => _unreadWhileScrolledUp = 0);
    }
    if (!_scrollCtrl.hasClients) return;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      _scrollCtrl.jumpTo(0.0);
    } else {
      _scrollCtrl.animateTo(
        0.0,
        duration: const Duration(milliseconds: 280),
        curve: DrimTokens.curveOut,
      );
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScrollChanged);
    _inputFocusNode.removeListener(_onInputFocusChanged);
    _inputFocusNode.dispose();
    _disbandSub?.cancel();
    _retractCtrl.dispose();
    widget.controller.closeConversation(
      widget.conversationId,
      isGroup: widget.isGroup,
    );
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    _retractCtrl.stop();
    _dragAccum = _revealOffset;
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    // Dragging finger left (delta.dx < 0) increases reveal offset
    _dragAccum = (_dragAccum - details.delta.dx).clamp(0.0, 160.0);
    // Smooth rubber-band curve capping at _maxRevealWidth (64px)
    final damped =
        _maxRevealWidth * (1.0 - math.exp(-_dragAccum / 52.0));
    setState(() {
      _revealOffset = damped.clamp(0.0, _maxRevealWidth);
    });
  }

  void _onHorizontalDragEnd([DragEndDetails? _]) {
    if (_revealOffset <= 0.5) {
      if (_revealOffset != 0) setState(() => _revealOffset = 0);
      return;
    }
    _retractStartOffset = _revealOffset;
    _retractCtrl.forward(from: 0);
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

  Future<void> _pickAndSendMultiplePhotos(DrimFinish finish) async {
    final images = await CustomPhotoPickerSheet.pickMultipleCompressed(
      context,
      platform: widget.controller.nativePlatform,
      finish: finish,
      maxSelection: 5,
    );
    if (images == null || images.isEmpty || !mounted) return;

    final caption = _inputCtrl.text.trim();
    if (caption.isNotEmpty) _inputCtrl.clear();

    HapticFeedback.mediumImpact();
    for (var i = 0; i < images.length; i++) {
      await _dispatchPayload(
        kind: RichMessageKind.image,
        text: i == 0 ? caption : '',
        imageBytes: images[i],
      );
    }
  }

  Future<void> _pickAndSendCameraPhoto() async {
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.camera,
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

  // Floating vertical list menu replaces the old bottom sheet popup.
  void _closeAttachmentMenu() {
    if (_attachmentMenuOpen) {
      setState(() => _attachmentMenuOpen = false);
    }
  }

  Future<void> _showSpotPickerDialog({required bool isSos}) async {
    const spots = [
      'Main Stage',
      'Sound Booth',
      'Medical Tent',
      'Food Zone',
      'Exit Gate',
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
            isSos ? 'SOS alert' : 'Meetup spot',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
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
                          borderRadius: BorderRadius.circular(10),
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
                            fontSize: 14,
                            color: DrimColors.inkPrimary,
                          ),
                        ),
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 6),
                TextField(
                  controller: noteCtrl,
                  maxLength: 100,
                  decoration: const InputDecoration(
                    hintText: 'Note (optional)',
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
                'Send',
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
        _scrollCtrl.jumpTo(0.0);
      } else {
        _scrollCtrl.animateTo(
          0.0,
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
          final isNewerIncoming = messages.length > _lastMsgCount &&
              messages.isNotEmpty &&
              !messages.last.isOutgoing;
          final hadMessages = _lastMsgCount > 0;
          _lastMsgCount = messages.length;
          if (hadMessages && _showScrollToBottom && isNewerIncoming) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                setState(() => _unreadWhileScrolledUp++);
              }
            });
          } else {
            _scrollToBottom();
          }
        }

        final isOnline =
            nearby != null || (widget.isGroup && anyMeshNodes > 0);
        final onlineMembers = widget.isGroup
            ? widget.controller.onlineMemberCount(widget.group!.groupId)
            : 0;
        final totalMembers = widget.isGroup
            ? widget.controller.membersForGroup(widget.group!.groupId).length
            : 0;
        final String subtitle = widget.isGroup
            ? (totalMembers > 0
                ? 'สมาชิก $totalMembers คน · ออนไลน์ $onlineMembers'
                : (anyMeshNodes > 0 ? 'Active nearby' : 'Offline'))
            : (nearby != null
                ? 'Nearby'
                : (anyMeshNodes > 0 && widget.controller.multiHopEnabled
                    ? 'Mesh range'
                    : 'Offline'));

        // Precompute swipeable image viewer list
        final imageMessages = messages
            .where((m) =>
                m.status != ChatMessageStatus.recalled &&
                m.imageBytes != null &&
                m.imageBytes!.isNotEmpty)
            .toList();

        // Identify last outgoing message id for subtle delivery caption below bubble
        String? lastOutgoingId;
        for (var i = messages.length - 1; i >= 0; i--) {
          if (messages[i].isOutgoing &&
              messages[i].status != ChatMessageStatus.recalled) {
            lastOutgoingId = messages[i].msgId;
            break;
          }
        }

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(1),
              child: Divider(height: 1, color: DrimColors.hairline),
            ),
            title: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.isGroup
                  ? () => _showGroupMenuSheet(context, finish)
                  : () => _showDetailsSheet(context, finish),
              child: Row(
                children: [
                  DrimAvatar(
                    label: livePeer?.nickname ?? widget.displayName,
                    avatarBytes: livePeer?.avatarBytes,
                    size: 34,
                    highlighted: isOnline,
                    finish: finish,
                    isGroup: widget.isGroup,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          livePeer?.nickname ?? widget.displayName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                          ),
                        ),
                        Row(
                          children: [
                            if (isOnline) ...[
                              Container(
                                width: 6,
                                height: 6,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: DrimColors.signalLive,
                                ),
                              ),
                              const SizedBox(width: 5),
                            ],
                            Flexible(
                              child: Text(
                                subtitle,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: DrimColors.inkMuted,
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
            ),
            actions: [
              if (widget.isGroup)
                IconButton(
                  tooltip: 'Group menu',
                  icon: const Icon(
                    Icons.more_horiz_rounded,
                    size: 24,
                    color: DrimColors.inkPrimary,
                  ),
                  onPressed: () => _showGroupMenuSheet(context, finish),
                )
              else
                IconButton(
                  tooltip: 'Details',
                  icon: const Icon(
                    Icons.info_outline_rounded,
                    size: 21,
                    color: DrimColors.inkSecondary,
                  ),
                  onPressed: () => _showDetailsSheet(context, finish),
                ),
              const SizedBox(width: 4),
            ],
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Listener(
                onPointerDown: _onPointerDownForKeyboard,
                onPointerMove: (e) => _onPointerMoveForKeyboard(e, context),
                onPointerUp: (e) => _onPointerEndForKeyboard(e.pointer),
                onPointerCancel: (e) => _onPointerEndForKeyboard(e.pointer),
                child: Stack(
                  children: [
                    Column(
                      children: [
                        if (txProgress != null)
                          LinearProgressIndicator(
                            value: txProgress,
                            minHeight: 2,
                            backgroundColor: Colors.transparent,
                            color: finish.accent,
                          ),

                        // Bottom-anchored message stream (keeps keyboard open when scrolling
                        // history; dismisses via tap on empty space or IG-style drag down to keyboard)
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onTap: _dismissKeyboardAndMenu,
                            onHorizontalDragStart:
                                messages.isEmpty ? null : _onHorizontalDragStart,
                            onHorizontalDragUpdate:
                                messages.isEmpty ? null : _onHorizontalDragUpdate,
                            onHorizontalDragEnd:
                                messages.isEmpty ? null : _onHorizontalDragEnd,
                            onHorizontalDragCancel: messages.isEmpty
                                ? null
                                : () => _onHorizontalDragEnd(),
                            child: messages.isEmpty
                                ? _buildEmptyChat(gutter)
                                : ListView.builder(
                                    controller: _scrollCtrl,
                                    reverse: true,
                                    keyboardDismissBehavior:
                                        ScrollViewKeyboardDismissBehavior.manual,
                                    padding: EdgeInsets.symmetric(
                                      horizontal: gutter,
                                      vertical: 14,
                                    ),
                                  itemCount: messages.length,
                                  itemBuilder: (context, index) {
                                    final msgIndex = messages.length - 1 - index;
                                    final msg = messages[msgIndex];
                                    final prev = msgIndex > 0
                                        ? messages[msgIndex - 1]
                                        : null;
                                    final next = msgIndex + 1 < messages.length
                                        ? messages[msgIndex + 1]
                                        : null;

                                    final separator = _computeTimeSeparator(
                                      previous: prev?.createdAt,
                                      current: msg.createdAt,
                                    );

                                    final groupedWithNext = next != null &&
                                        next.isOutgoing == msg.isOutgoing &&
                                        next.senderUserId == msg.senderUserId &&
                                        next.createdAt
                                                .difference(msg.createdAt)
                                                .inMinutes <
                                            3;

                                    final showAuthor = widget.isGroup &&
                                        !msg.isOutgoing &&
                                        (prev == null ||
                                            prev.senderUserId !=
                                                msg.senderUserId ||
                                            separator != null);

                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        if (separator != null)
                                          _TimeSeparatorHeader(info: separator),
                                        if (msg.kind == RichMessageKind.system)
                                          _SystemEventPill(text: msg.body)
                                        else
                                          _SwipeRevealMessageRow(
                                            message: msg,
                                            finish: finish,
                                            revealOffset: _revealOffset,
                                            maxRevealWidth: _maxRevealWidth,
                                            tightBottom: groupedWithNext,
                                            showGroupAuthor: showAuthor,
                                            isLatestOutgoing:
                                                msg.msgId == lastOutgoingId,
                                            groupReadCount: widget.isGroup
                                                ? widget.controller
                                                    .groupReadCountFor(
                                                    widget.group!.groupId,
                                                    msg.msgId,
                                                  )
                                                : 0,
                                            onTapImage: (msg.status !=
                                                        ChatMessageStatus
                                                            .recalled &&
                                                    msg.imageBytes != null &&
                                                    msg.imageBytes!.isNotEmpty)
                                                ? () => _openIgPhotoViewer(
                                                      context,
                                                      imageMessages,
                                                      msg.msgId,
                                                    )
                                                : null,
                                            onLongPress: () =>
                                                _showMessageActions(
                                                    context, msg),
                                            onCancelPending: (msg.isOutgoing &&
                                                    (msg.status ==
                                                            ChatMessageStatus
                                                                .sending ||
                                                        msg.status ==
                                                            ChatMessageStatus
                                                                .queued))
                                                ? () => widget.controller
                                                    .cancelOrUnsendMessage(msg)
                                                : null,
                                            onRetry: (msg.status ==
                                                        ChatMessageStatus
                                                            .failed ||
                                                    msg.status ==
                                                        ChatMessageStatus
                                                            .queued)
                                                ? () => widget.controller
                                                    .retryMessage(msg)
                                                : null,
                                          ),
                                      ],
                                    );
                                  },
                                ),
                        ),
                      ),

                      // Minimal clean pill composer with interactive tuck feedback
                      AnimatedContainer(
                        duration: _isDraggingKeyboard
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        curve: DrimTokens.curveOut,
                        transform: Matrix4.translationValues(
                          0,
                          _keyboardDragOffset * 0.55,
                          0,
                        ),
                        child: Opacity(
                          opacity: (1.0 - (_keyboardDragOffset / 180.0))
                              .clamp(0.65, 1.0),
                          child: SafeArea(
                            top: false,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_keyboardDragOffset > 6)
                                  Container(
                                    width: 34,
                                    height: 3.5,
                                    margin: const EdgeInsets.only(top: 4),
                                    decoration: BoxDecoration(
                                      color: _keyboardDragOffset >= 58
                                          ? finish.accent
                                          : DrimColors.hairline,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    gutter,
                                    6,
                                    gutter,
                                    10,
                                  ),
                                  child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              DrimTouchable(
                                semanticLabel: 'Add attachment',
                                onTap: _toggleAttachmentMenu,
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _attachmentMenuOpen
                                        ? DrimColors.surfaceActive
                                        : DrimColors.surface,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: _attachmentMenuOpen
                                          ? finish.accent.withAlpha(140)
                                          : DrimColors.hairline,
                                    ),
                                  ),
                                  child: AnimatedRotation(
                                    turns: _attachmentMenuOpen ? 0.125 : 0.0,
                                    duration: const Duration(milliseconds: 160),
                                    curve: DrimTokens.curveOut,
                                    child: const Icon(
                                      Icons.add_rounded,
                                      size: 21,
                                      color: DrimColors.inkPrimary,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: DrimColors.surface,
                                    borderRadius: BorderRadius.circular(22),
                                    border:
                                        Border.all(color: DrimColors.hairline),
                                  ),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: _inputCtrl,
                                          focusNode: _inputFocusNode,
                                          minLines: 1,
                                          maxLines: 4,
                                          maxLength: 400,
                                          onChanged: (_) => setState(() {}),
                                          textInputAction: TextInputAction.send,
                                          onSubmitted: (_) => _sendText(),
                                          style: const TextStyle(
                                            fontSize: 15,
                                            color: DrimColors.inkPrimary,
                                          ),
                                          decoration: const InputDecoration(
                                            hintText: 'Message...',
                                            counterText: '',
                                            filled: false,
                                            isDense: true,
                                            contentPadding: EdgeInsets.fromLTRB(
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
                                      if (_inputCtrl.text.trim().isNotEmpty)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 5,
                                            bottom: 4,
                                          ),
                                          child: GestureDetector(
                                            onTap: _sendText,
                                            child: Container(
                                              width: 32,
                                              height: 32,
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: finish.accent,
                                                shape: BoxShape.circle,
                                              ),
                                              child: const Icon(
                                                Icons.arrow_upward_rounded,
                                                size: 18,
                                                color: DrimColors.inkOnLight,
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
                    ],
                  ),

                  // Floating Scroll-to-Bottom button when reading older chat history
                  Positioned(
                    right: gutter,
                    bottom: 64 + MediaQuery.paddingOf(context).bottom,
                    child: IgnorePointer(
                      ignoring: !_showScrollToBottom,
                      child: AnimatedOpacity(
                        opacity: _showScrollToBottom ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 160),
                        curve: DrimTokens.curveOut,
                        child: AnimatedScale(
                          scale: _showScrollToBottom ? 1.0 : 0.85,
                          duration: const Duration(milliseconds: 160),
                          curve: DrimTokens.curveOut,
                          child: GestureDetector(
                            onTap: _jumpToLatestMessages,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: DrimColors.surfaceRaised,
                                    shape: BoxShape.circle,
                                    border:
                                        Border.all(color: DrimColors.hairline),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withAlpha(110),
                                        blurRadius: 12,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 23,
                                    color: DrimColors.inkPrimary,
                                  ),
                                ),
                                if (_unreadWhileScrolledUp > 0)
                                  Positioned(
                                    top: -4,
                                    right: -4,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1.5,
                                      ),
                                      constraints: const BoxConstraints(
                                        minWidth: 18,
                                      ),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: finish.accent,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        _unreadWhileScrolledUp > 9
                                            ? '9+'
                                            : '$_unreadWhileScrolledUp',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: DrimColors.inkOnLight,
                                          fontFeatures: DrimType.tabular,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Outside-tap barrier to dismiss floating attachment menu
                  if (_attachmentMenuOpen)
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: _closeAttachmentMenu,
                      ),
                    ),

                  // Clean floating vertical list menu anchored right above the + button
                  Positioned(
                    left: gutter,
                    bottom: 62 + MediaQuery.paddingOf(context).bottom,
                    child: IgnorePointer(
                      ignoring: !_attachmentMenuOpen,
                      child: AnimatedOpacity(
                        opacity: _attachmentMenuOpen ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 150),
                        curve: DrimTokens.curveOut,
                        child: AnimatedScale(
                          scale: _attachmentMenuOpen ? 1.0 : 0.92,
                          alignment: Alignment.bottomLeft,
                          duration: const Duration(milliseconds: 160),
                          curve: DrimTokens.curveOut,
                          child: Container(
                            width: 220,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              color: DrimColors.surfaceRaised,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: DrimColors.hairline),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withAlpha(110),
                                  blurRadius: 20,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _FloatingMenuRow(
                                  icon: Icons.photo_outlined,
                                  label: 'คลังรูปภาพ',
                                  color: finish.accent,
                                  onTap: () {
                                    _closeAttachmentMenu();
                                    _pickAndSendMultiplePhotos(finish);
                                  },
                                ),
                                const Divider(
                                  height: 1,
                                  thickness: 0.8,
                                  color: DrimColors.hairline,
                                ),
                                _FloatingMenuRow(
                                  icon: Icons.camera_alt_outlined,
                                  label: 'กล้องถ่ายรูป',
                                  color: finish.accent,
                                  onTap: () {
                                    _closeAttachmentMenu();
                                    _pickAndSendCameraPhoto();
                                  },
                                ),
                                const Divider(
                                  height: 1,
                                  thickness: 0.8,
                                  color: DrimColors.hairline,
                                ),
                                _FloatingMenuRow(
                                  icon: Icons.place_outlined,
                                  label: 'หมุดนัดพบ',
                                  color: finish.accent,
                                  onTap: () {
                                    _closeAttachmentMenu();
                                    _showSpotPickerDialog(isSos: false);
                                  },
                                ),
                                const Divider(
                                  height: 1,
                                  thickness: 0.8,
                                  color: DrimColors.hairline,
                                ),
                                _FloatingMenuRow(
                                  icon: Icons.warning_amber_rounded,
                                  label: 'แจ้งฉุกเฉิน SOS',
                                  color: DrimColors.danger,
                                  textColor: DrimColors.danger,
                                  onTap: () {
                                    _closeAttachmentMenu();
                                    _showSpotPickerDialog(isSos: true);
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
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

  Widget _buildEmptyChat(double gutter) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(gutter + 24),
        child: Text(
          widget.isGroup
              ? 'แตะปุ่ม ••• ด้านบนเพื่อแชร์ QR ชวนเพื่อนเข้ากลุ่ม'
              : 'ยังไม่มีข้อความ',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 14,
            color: DrimColors.inkMuted,
          ),
        ),
      ),
    );
  }

  void _openIgPhotoViewer(
    BuildContext context,
    List<ChatMessage> imageMessages,
    String tappedMsgId,
  ) {
    final items = imageMessages.map((m) {
      final hh = m.createdAt.hour.toString().padLeft(2, '0');
      final mm = m.createdAt.minute.toString().padLeft(2, '0');
      return ViewerPhotoItem(
        heroTag: 'img_${m.msgId}',
        bytes: m.imageBytes!,
        senderName: m.isOutgoing
            ? (widget.controller.identity?.nickname ?? 'คุณ')
            : (m.senderName ?? widget.displayName),
        timeLabel: '$hh:$mm',
        caption: m.body,
      );
    }).toList();
    final idx = imageMessages.indexWhere((m) => m.msgId == tappedMsgId);
    IgPhotoViewer.open(
      context,
      items: items,
      initialIndex: idx < 0 ? 0 : idx,
      platform: widget.controller.nativePlatform,
    );
  }

  void _showMessageActions(BuildContext context, ChatMessage msg) {
    if (msg.status == ChatMessageStatus.recalled ||
        msg.kind == RichMessageKind.system) {
      return;
    }
    HapticFeedback.mediumImpact();
    final isPending = msg.status == ChatMessageStatus.sending ||
        msg.status == ChatMessageStatus.queued ||
        msg.status == ChatMessageStatus.failed;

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
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (msg.body.isNotEmpty)
                ListTile(
                  leading: const Icon(
                    Icons.copy_rounded,
                    color: DrimColors.inkPrimary,
                  ),
                  title: const Text('คัดลอกข้อความ'),
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: msg.body));
                    Navigator.of(ctx).pop();
                  },
                ),
              if (msg.isOutgoing)
                ListTile(
                  leading: const Icon(
                    Icons.undo_rounded,
                    color: DrimColors.danger,
                  ),
                  title: Text(
                    isPending ? 'ยกเลิกการส่งทันที' : 'ยกเลิกข้อความ',
                    style: const TextStyle(
                      color: DrimColors.danger,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  subtitle: isPending
                      ? null
                      : const Text(
                          'ข้อความจะหายบนเครื่องเพื่อนเมื่ออยู่ในระยะบลูทูธ',
                          style: DrimType.meta,
                        ),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await widget.controller.cancelOrUnsendMessage(msg);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showGroupMenuSheet(BuildContext context, DrimFinish finish) {
    final grp = widget.group!;
    final me = widget.controller.identity;
    final isCreator = me != null &&
        grp.creatorId != null &&
        grp.creatorId!.toLowerCase() == me.userId.toLowerCase();

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DrimColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
        side: BorderSide(color: DrimColors.hairline),
      ),
      builder: (_) => ListenableBuilder(
        listenable: widget.controller,
        builder: (ctx, _) {
          final members = widget.controller.membersForGroup(grp.groupId);
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: DrimColors.hairline,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      DrimAvatar(
                        label: grp.name,
                        size: 46,
                        highlighted: true,
                        finish: finish,
                        isGroup: true,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(grp.name, style: DrimType.title),
                            Text(
                              'สมาชิก ${members.length} คน · ออนไลน์ ${widget.controller.onlineMemberCount(grp.groupId)}',
                              style: DrimType.meta,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Group QR shortcut
                  DrimTouchable(
                    haptic: true,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => QrPairScreen(
                            controller: widget.controller,
                            initialTab: 0,
                            groupPass: grp,
                          ),
                        ),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: DrimColors.canvas,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: DrimColors.hairline),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.qr_code_2_rounded,
                              size: 20, color: finish.accent),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              'QR โค้ดกลุ่ม (บันทึก / แชร์)',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w500,
                                color: DrimColors.inkPrimary,
                              ),
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded,
                              size: 18, color: DrimColors.inkMuted),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),

                  const Text(
                    'สมาชิกในกลุ่ม',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (members.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        'ยังไม่มีข้อมูลสมาชิกอื่น',
                        style: DrimType.meta,
                      ),
                    )
                  else
                    ...members.map((m) {
                      final online = widget.controller.isMemberOnline(m.userId);
                      final isOwner = grp.creatorId != null &&
                          m.userId.toLowerCase() == grp.creatorId!.toLowerCase();
                      final isSelf = me != null &&
                          m.userId.toLowerCase() == me.userId.toLowerCase();
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Row(
                          children: [
                            Stack(
                              children: [
                                DrimAvatar(
                                  label: m.nickname,
                                  avatarBytes: m.avatarBytes,
                                  size: 38,
                                  highlighted: online,
                                  finish: finish,
                                ),
                                if (online)
                                  Positioned(
                                    right: 0,
                                    bottom: 0,
                                    child: Container(
                                      width: 10,
                                      height: 10,
                                      decoration: BoxDecoration(
                                        color: DrimColors.signalLive,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: DrimColors.surface,
                                          width: 1.8,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          isSelf
                                              ? '${m.nickname} (คุณ)'
                                              : m.nickname,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w500,
                                            color: DrimColors.inkPrimary,
                                          ),
                                        ),
                                      ),
                                      if (isOwner) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: finish.accentMuted,
                                            borderRadius:
                                                BorderRadius.circular(5),
                                          ),
                                          child: Text(
                                            'หัวกลุ่ม',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w600,
                                              color: finish.accent,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  Text(
                                    online ? 'ออนไลน์' : 'ออฟไลน์',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: online
                                          ? DrimColors.signalLive
                                          : DrimColors.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    }),

                  const SizedBox(height: 16),
                  const Divider(height: 1, color: DrimColors.hairline),
                  const SizedBox(height: 8),

                  // Creator -> Disband group; Member -> Leave group
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      isCreator
                          ? Icons.delete_forever_rounded
                          : Icons.exit_to_app_rounded,
                      color: DrimColors.danger,
                    ),
                    title: Text(
                      isCreator ? 'ยุบกลุ่ม (ลบกลุ่ม)' : 'ออกจากกลุ่ม',
                      style: const TextStyle(
                        color: DrimColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      await _confirmGroupExit(context, grp, isCreator: isCreator);
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmGroupExit(
    BuildContext context,
    GroupRoom grp, {
    required bool isCreator,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DrimColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          side: const BorderSide(color: DrimColors.hairline),
        ),
        title: Text(
          isCreator ? 'ยุบกลุ่ม "${grp.name}"?' : 'ออกจากกลุ่ม "${grp.name}"?',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        content: Text(
          isCreator
              ? 'ประวัติแชทและห้องกลุ่มนี้จะถูกลบ และแจ้งสมาชิกที่อยู่ในระยะบลูทูธ'
              : 'ประวัติแชทในกลุ่มนี้จะถูกลบออกจากเครื่องของคุณ',
          style: DrimType.meta,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(
              'ยกเลิก',
              style: TextStyle(color: DrimColors.inkSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              isCreator ? 'ยุบกลุ่ม' : 'ออก',
              style: const TextStyle(
                color: DrimColors.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    if (isCreator) {
      await widget.controller.disbandGroup(grp.groupId);
    } else {
      await widget.controller.leaveGroup(grp.groupId);
    }
    if (context.mounted) {
      Navigator.of(context).pop();
    }
  }

  void _showDetailsSheet(BuildContext context, DrimFinish finish) {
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
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.displayName,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: DrimColors.inkPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'End-to-end encrypted · Key ${widget.keyFingerprint}',
                style: DrimType.meta,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Determines whether a date divider (different calendar day) or time gap label (>=15 min)
  /// should appear above [current].
  _SeparatorInfo? _computeTimeSeparator({
    required DateTime? previous,
    required DateTime current,
  }) {
    final now = DateTime.now();
    if (previous == null) {
      final sameDayAsNow = _isSameDay(current, now);
      return _SeparatorInfo(
        label: sameDayAsNow
            ? 'Today ${_fmtClock(current)}'
            : _fmtDateAndTime(current, now),
        isNewDay: !sameDayAsNow,
      );
    }

    if (!_isSameDay(previous, current)) {
      return _SeparatorInfo(
        label: _isSameDay(current, now)
            ? 'Today ${_fmtClock(current)}'
            : _fmtDateAndTime(current, now),
        isNewDay: true,
      );
    }

    if (current.difference(previous).inMinutes >= 15) {
      return _SeparatorInfo(
        label: _fmtClock(current),
        isNewDay: false,
      );
    }

    return null;
  }

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static String _fmtClock(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  static String _fmtDateAndTime(DateTime dt, DateTime now) {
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
    final yesterday = now.subtract(const Duration(days: 1));
    if (_isSameDay(dt, yesterday)) {
      return 'Yesterday ${_fmtClock(dt)}';
    }
    final mon = months[dt.month - 1];
    if (dt.year == now.year) {
      return '${dt.day} $mon, ${_fmtClock(dt)}';
    }
    return '${dt.day} $mon ${dt.year}, ${_fmtClock(dt)}';
  }
}

class _SeparatorInfo {
  final String label;
  final bool isNewDay;

  const _SeparatorInfo({required this.label, required this.isNewDay});
}

class _TimeSeparatorHeader extends StatelessWidget {
  final _SeparatorInfo info;

  const _TimeSeparatorHeader({required this.info});

  @override
  Widget build(BuildContext context) {
    if (info.isNewDay) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(
          children: [
            const Expanded(
              child: Divider(height: 1, color: DrimColors.hairline),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                info.label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: DrimColors.inkMuted,
                  fontFeatures: DrimType.tabular,
                ),
              ),
            ),
            const Expanded(
              child: Divider(height: 1, color: DrimColors.hairline),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 10),
      child: Center(
        child: Text(
          info.label,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: DrimColors.inkMuted,
            fontFeatures: DrimType.tabular,
          ),
        ),
      ),
    );
  }
}

class _SystemEventPill extends StatelessWidget {
  final String text;

  const _SystemEventPill({required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: DrimColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: DrimColors.hairline),
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: DrimColors.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _SwipeRevealMessageRow extends StatelessWidget {
  final ChatMessage message;
  final DrimFinish finish;
  final double revealOffset;
  final double maxRevealWidth;
  final bool tightBottom;
  final bool showGroupAuthor;
  final bool isLatestOutgoing;
  final int groupReadCount;
  final VoidCallback? onTapImage;
  final VoidCallback? onLongPress;
  final VoidCallback? onCancelPending;
  final VoidCallback? onRetry;

  const _SwipeRevealMessageRow({
    required this.message,
    required this.finish,
    required this.revealOffset,
    required this.maxRevealWidth,
    required this.tightBottom,
    required this.showGroupAuthor,
    required this.isLatestOutgoing,
    this.groupReadCount = 0,
    this.onTapImage,
    this.onLongPress,
    this.onCancelPending,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final isMe = message.isOutgoing;
    final hh = message.createdAt.hour.toString().padLeft(2, '0');
    final mm = message.createdAt.minute.toString().padLeft(2, '0');
    final timeOpacity = (revealOffset / 42.0).clamp(0.0, 1.0);

    // Outgoing bubbles slide left by full revealOffset; incoming bubbles shift gently
    final bubbleShift = isMe ? -revealOffset : -(revealOffset * 0.35);

    final statusNote = _subtleDeliveryCaption();

    return Padding(
      padding: EdgeInsets.only(bottom: tightBottom ? 3 : 10),
      child: Column(
        crossAxisAlignment:
            isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (showGroupAuthor && message.senderName != null)
            Padding(
              padding: const EdgeInsets.only(left: 12, bottom: 3),
              child: Text(
                message.senderName!,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: DrimColors.inkMuted,
                ),
              ),
            ),
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.centerRight,
            children: [
              // Timestamp revealed on the right margin while swiping left (IG DM style)
              if (revealOffset > 1)
                Positioned(
                  right: 0,
                  child: Opacity(
                    opacity: timeOpacity,
                    child: Transform.translate(
                      offset: Offset(maxRevealWidth - revealOffset, 0),
                      child: SizedBox(
                        width: maxRevealWidth - 8,
                        child: Text(
                          '$hh:$mm',
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: DrimColors.inkMuted,
                            fontFeatures: DrimType.tabular,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // Clean timestamp-free bubble
              Align(
                alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                child: Transform.translate(
                  offset: Offset(bubbleShift, 0),
                  child: GestureDetector(
                    onLongPress: onLongPress,
                    child: _CleanBubbleBody(
                      message: message,
                      finish: finish,
                      onTapImage: onTapImage,
                      onRetry: onRetry,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (statusNote != null)
            Padding(
              padding: const EdgeInsets.only(top: 3, right: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onTap: onRetry,
                    child: Text(
                      statusNote,
                      style: TextStyle(
                        fontSize: 11,
                        color: message.status == ChatMessageStatus.failed
                            ? DrimColors.danger
                            : DrimColors.inkMuted,
                      ),
                    ),
                  ),
                  if (onCancelPending != null) ...[
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: onCancelPending,
                      child: const Text(
                        'ยกเลิก',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: DrimColors.danger,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  String? _subtleDeliveryCaption() {
    if (!message.isOutgoing) return null;
    if (message.status == ChatMessageStatus.recalled) return null;
    if (message.status == ChatMessageStatus.sending) return 'กำลังส่ง…';
    if (message.status == ChatMessageStatus.queued) {
      return 'รอสัญญาณ';
    }
    if (message.status == ChatMessageStatus.failed) return 'แตะเพื่อส่งใหม่';
    if (isLatestOutgoing &&
        !message.isGroup &&
        message.status == ChatMessageStatus.read) {
      return 'อ่านแล้ว';
    }
    if (isLatestOutgoing && message.isGroup && groupReadCount > 0) {
      return 'อ่านแล้ว $groupReadCount';
    }
    if (isLatestOutgoing && message.status == ChatMessageStatus.delivered) {
      return message.hopCount > 1
          ? 'ส่งถึงแล้ว · ${message.hopCount} ฮอป'
          : 'ส่งถึงแล้ว';
    }
    return null;
  }
}

class _CleanBubbleBody extends StatelessWidget {
  final ChatMessage message;
  final DrimFinish finish;
  final VoidCallback? onTapImage;
  final VoidCallback? onRetry;

  const _CleanBubbleBody({
    required this.message,
    required this.finish,
    this.onTapImage,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final isMe = message.isOutgoing;

    if (message.status == ChatMessageStatus.recalled) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: DrimColors.hairline),
        ),
        child: const Text(
          'ยกเลิกข้อความแล้ว',
          style: TextStyle(
            fontSize: 13.5,
            fontStyle: FontStyle.italic,
            color: DrimColors.inkMuted,
          ),
        ),
      );
    }

    final isSos = message.kind == RichMessageKind.sos;
    final isPin = message.kind == RichMessageKind.pin;
    final hasImage =
        message.imageBytes != null && message.imageBytes!.isNotEmpty;

    // Pure photo without text renders edge-to-edge like Instagram DM
    if (hasImage && message.body.isEmpty && !isSos && !isPin) {
      return GestureDetector(
        onTap: onTapImage,
        child: Hero(
          tag: 'img_${message.msgId}',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.66,
                maxHeight: 240,
              ),
              child: Image.memory(
                message.imageBytes!,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              ),
            ),
          ),
        ),
      );
    }

    final Color fill;
    final Color? borderColor;
    if (isSos) {
      fill = const Color(0xFF2B1616);
      borderColor = DrimColors.danger;
    } else if (!isMe) {
      fill = DrimColors.surfaceRaised;
      borderColor = null;
    } else {
      fill = finish.bubbleFill;
      borderColor = finish.bubbleBorder;
    }

    Widget content = Container(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.74,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(18),
        border: borderColor != null ? Border.all(color: borderColor) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isSos || isPin) ...[
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isSos ? Icons.warning_amber_rounded : Icons.place_outlined,
                  size: 15,
                  color: isSos ? DrimColors.danger : finish.accent,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    isSos
                        ? 'SOS · ${message.spotLabel ?? "Emergency"}'
                        : (message.spotLabel ?? 'Meetup'),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: isSos ? DrimColors.danger : DrimColors.inkPrimary,
                    ),
                  ),
                ),
              ],
            ),
            if (message.body.isNotEmpty) const SizedBox(height: 3),
          ],
          if (hasImage) ...[
            GestureDetector(
              onTap: onTapImage,
              child: Hero(
                tag: 'img_${message.msgId}',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: Image.memory(
                      message.imageBytes!,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    ),
                  ),
                ),
              ),
            ),
            if (message.body.isNotEmpty) const SizedBox(height: 8),
          ],
          if (message.body.isNotEmpty)
            Text(
              message.body,
              style: const TextStyle(
                fontSize: 15,
                height: 1.38,
                color: DrimColors.inkPrimary,
              ),
            ),
        ],
      ),
    );

    if (onRetry != null) {
      return GestureDetector(onTap: onRetry, child: content);
    }
    return content;
  }
}

class _FloatingMenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final Color textColor;
  final VoidCallback onTap;

  const _FloatingMenuRow({
    required this.icon,
    required this.label,
    required this.color,
    this.textColor = DrimColors.inkPrimary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Icon(icon, size: 19, color: color),
              const SizedBox(width: 12),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: textColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
