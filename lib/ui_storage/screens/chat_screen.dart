import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../identity_crypto/identity_models.dart';
import '../controller/drim_controller.dart';
import '../l10n/drim_l10n.dart';
import '../storage/models.dart';
import '../theme/drim_theme.dart';
import '../widgets/chat_theme_sheet.dart';
import '../widgets/custom_photo_picker_sheet.dart';
import '../widgets/drim_chat_cosmetics.dart';
import '../widgets/drim_chat_route.dart';
import '../widgets/drim_primitives.dart';
import '../widgets/drim_theme_atmosphere.dart';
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

  /// Optional prefilled draft used only during CI screenshot tour to verify Send button alignment.
  final String initialDraftText;
  final bool initialOpenThemeSheet;

  const ChatScreen({
    super.key,
    required this.controller,
    this.peer,
    this.group,
    this.initialRevealOffset = 0.0,
    this.initialDraftText = '',
    this.initialOpenThemeSheet = false,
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

  /// Formats a chat time separator label using human-friendly relative rules:
  /// - Today: `Today HH:mm` (day start) or `HH:mm` (15m+ gap)
  /// - Within the past 6 days: `Weekday HH:mm` (e.g. `วันเสาร์ 16:23` / `Sat 16:23`)
  /// - Older, same year: `d MMM HH:mm` (e.g. `14 ก.พ. 12:21`, omitting current year)
  /// - Different year: `d MMM yyyy HH:mm` (e.g. `24 ธ.ค. 2026 12:21`)
  static String formatTimeSeparatorLabel(
    DateTime dt, {
    required DateTime now,
    required bool isNewDay,
    required DrimL10n l10n,
  }) {
    final nowDay = DateTime(now.year, now.month, now.day);
    final dtDay = DateTime(dt.year, dt.month, dt.day);
    final daysAgo = nowDay.difference(dtDay).inDays;
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final clock = '$h:$m';

    if (daysAgo == 0) {
      return isNewDay ? '${l10n.today} $clock' : clock;
    }
    if (daysAgo >= 1 && daysAgo <= 6) {
      return '${l10n.weekdayName(dt.weekday)} $clock';
    }
    final mon = l10n.monthShort(dt.month);
    if (dt.year == now.year) {
      return '${dt.day} $mon $clock';
    }
    return '${dt.day} $mon ${dt.year} $clock';
  }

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
  double _edgePopOffset = 0.0;
  double _popStartGlobalX = 0.0;
  double _edgeDragStartX = 0.0;
  bool _isEdgePopping = false;
  bool _usingRoutePop = false;
  _BodyDragMode _bodyDragMode = _BodyDragMode.undecided;
  int _lastMsgCount = 0;
  bool _historySeeded = false;
  final Set<String> _seenMsgIds = {};
  final Set<String> _animatingMsgIds = {};
  ChatMessage? _replyingTo;
  String? _highlightedMsgId;
  Timer? _highlightTimer;
  bool _isRecordingVoice = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;
  bool _searchMode = false;
  final TextEditingController _chatSearchCtrl = TextEditingController();
  String _chatSearchQuery = '';
  int _searchMatchCursor = 0;
  // Cache MemoryImage per msgId so SQLite reloads never allocate fresh cache keys or flash photos.
  final Map<String, MemoryImage> _imageProviderCache = {};

  MemoryImage? _imageProviderFor(ChatMessage msg) {
    final bytes = msg.imageBytes;
    if (bytes == null || bytes.isEmpty) return null;
    return _imageProviderCache.putIfAbsent(msg.msgId, () => MemoryImage(bytes));
  }

  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // The microphone must not stay on once the app has left the screen.
    _lifecycle = AppLifecycleListener(
      onHide: () {
        if (_isRecordingVoice) unawaited(_cancelVoiceRecord());
      },
    );
    if (widget.initialDraftText.isNotEmpty) {
      _inputCtrl.text = widget.initialDraftText;
    }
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
          final l10n = DrimL10n.of(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(l10n.groupDisbandedToast)),
          );
          Navigator.of(context).pop();
        }
      });
    }

    widget.controller
        .openConversation(
      widget.conversationId,
      isGroup: widget.isGroup,
    )
        .then((_) {
      if (!mounted) return;
      final loaded = widget.isGroup
          ? widget.controller.messagesForGroup(widget.group!.groupId)
          : widget.controller.messagesForPeer(widget.peer!.userId);
      for (final m in loaded) {
        _seenMsgIds.add(m.msgId.toLowerCase());
      }
      if (!_historySeeded) {
        setState(() => _historySeeded = true);
      }
    });

    if (widget.initialOpenThemeSheet) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showChatThemeSheet(
          context,
          controller: widget.controller,
          conversationId: widget.conversationId,
          isGroup: widget.isGroup,
          chatTitle: widget.displayName,
        );
      });
    }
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
    _lifecycle.dispose();
    _recordTimer?.cancel();
    if (_isRecordingVoice) {
      unawaited(widget.controller.nativePlatform.cancelVoiceRecord());
    }
    _highlightTimer?.cancel();
    _imageProviderCache.clear();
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
    _chatSearchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    _retractCtrl.stop();
    _bodyDragMode = _BodyDragMode.undecided;
    _popStartGlobalX = details.globalPosition.dx;
    _dragAccum = _revealOffset;
    _usingRoutePop = false;
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details) {
    if (_bodyDragMode == _BodyDragMode.undecided) {
      final totalDx = details.globalPosition.dx - _popStartGlobalX;
      if ((details.delta.dx > 0.5 || totalDx > 4.0) &&
          Navigator.canPop(context)) {
        _bodyDragMode = _BodyDragMode.popBack;
        _isEdgePopping = true;
        final chatRoute = DrimChatPageRoute.of(context);
        if (chatRoute != null && chatRoute.startInteractivePop()) {
          _usingRoutePop = true;
          _popStartGlobalX = details.globalPosition.dx;
        } else {
          _usingRoutePop = false;
          _popStartGlobalX = details.globalPosition.dx - _edgePopOffset;
        }
      } else if (details.delta.dx < -0.5 || totalDx < -4.0) {
        _bodyDragMode = _BodyDragMode.timestamp;
      } else {
        return;
      }
    }

    if (_bodyDragMode == _BodyDragMode.popBack) {
      final width = MediaQuery.sizeOf(context).width;
      if (_usingRoutePop) {
        final offset = (details.globalPosition.dx - _popStartGlobalX)
            .clamp(0.0, width);
        DrimChatPageRoute.of(context)?.updateInteractivePopOffset(offset, width);
        return;
      }
      // Fallback when ChatScreen is not hosted inside DrimChatPageRoute.
      final maxSlide = width * 0.85;
      final next = (details.globalPosition.dx - _popStartGlobalX)
          .clamp(0.0, maxSlide);
      if ((next - _edgePopOffset).abs() >= 0.5) {
        setState(() => _edgePopOffset = next);
      }
      return;
    }

    // Dragging finger left (delta.dx < 0) increases reveal offset
    _dragAccum = (_dragAccum - details.delta.dx).clamp(0.0, 160.0);
    // Smooth rubber-band curve capping at _maxRevealWidth (64px)
    final damped =
        _maxRevealWidth * (1.0 - math.exp(-_dragAccum / 52.0));
    setState(() {
      _revealOffset = damped.clamp(0.0, _maxRevealWidth);
    });
  }

  void _onHorizontalDragEnd([DragEndDetails? details]) {
    if (_bodyDragMode == _BodyDragMode.popBack) {
      final vel = details?.primaryVelocity ?? 0.0;
      _bodyDragMode = _BodyDragMode.undecided;
      _isEdgePopping = false;
      if (_usingRoutePop) {
        _usingRoutePop = false;
        final popped = DrimChatPageRoute.of(context)?.endInteractivePop(
              velocityPxPerSec: vel,
              viewportWidth: MediaQuery.sizeOf(context).width,
            ) ??
            false;
        if (popped) {
          HapticFeedback.selectionClick();
        }
        return;
      }
      final shouldPop = _edgePopOffset >= 64.0 || vel >= 260.0;
      if (shouldPop && Navigator.canPop(context)) {
        HapticFeedback.selectionClick();
        Navigator.of(context).pop();
      } else if (_edgePopOffset != 0.0) {
        setState(() => _edgePopOffset = 0.0);
      }
      return;
    }
    _bodyDragMode = _BodyDragMode.undecided;
    if (_revealOffset <= 0.5) {
      if (_revealOffset != 0) setState(() => _revealOffset = 0);
      return;
    }
    _retractStartOffset = _revealOffset;
    _retractCtrl.forward(from: 0);
  }

  void _onHorizontalDragCancel() {
    if (_bodyDragMode == _BodyDragMode.popBack) {
      _bodyDragMode = _BodyDragMode.undecided;
      _isEdgePopping = false;
      if (_usingRoutePop) {
        _usingRoutePop = false;
        DrimChatPageRoute.of(context)?.cancelInteractivePop();
      } else if (_edgePopOffset != 0.0) {
        setState(() => _edgePopOffset = 0.0);
      }
      return;
    }
    _onHorizontalDragEnd();
  }

  void _onTimestampOnlyDragStart(DragStartDetails details) {
    _retractCtrl.stop();
    _bodyDragMode = _BodyDragMode.timestamp;
    _dragAccum = _revealOffset;
  }

  void _onTimestampOnlyDragUpdate(DragUpdateDetails details) {
    _dragAccum = (_dragAccum - details.delta.dx).clamp(0.0, 160.0);
    final damped = _maxRevealWidth * (1.0 - math.exp(-_dragAccum / 52.0));
    setState(() {
      _revealOffset = damped.clamp(0.0, _maxRevealWidth);
    });
  }

  void _onTimestampOnlyDragEnd() {
    _bodyDragMode = _BodyDragMode.undecided;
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

  void _startReply(ChatMessage msg) {
    if (msg.status == ChatMessageStatus.recalled ||
        msg.kind == RichMessageKind.system) {
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _replyingTo = msg;
      _attachmentMenuOpen = false;
    });
    _inputFocusNode.requestFocus();
  }

  void _clearReply() {
    if (_replyingTo == null) return;
    HapticFeedback.selectionClick();
    setState(() => _replyingTo = null);
  }

  String _buildReplySenderName(ChatMessage msg, DrimL10n l10n) {
    if (msg.isOutgoing) {
      return widget.controller.identity?.nickname ?? l10n.you;
    }
    return msg.senderName ?? widget.displayName;
  }

  String _buildReplyPreviewText(ChatMessage msg, DrimL10n l10n) {
    String raw;
    if (msg.body.trim().isNotEmpty) {
      raw = msg.body.trim().replaceAll('\n', ' ');
    } else if (msg.kind == RichMessageKind.image) {
      raw = l10n.previewPhoto;
    } else if (msg.kind == RichMessageKind.voice) {
      raw = l10n.voiceMessageLabel;
    } else if (msg.kind == RichMessageKind.pin) {
      raw = '${l10n.previewMeetup} · ${msg.spotLabel ?? l10n.spotMeetupFallback}';
    } else if (msg.kind == RichMessageKind.sos) {
      raw = 'SOS · ${msg.spotLabel ?? l10n.spotEmergencyFallback}';
    } else {
      raw = l10n.previewEmptyChat;
    }
    return raw.length > 90 ? '${raw.substring(0, 90)}…' : raw;
  }

  void _onTapReplyQuote(String targetMsgId, List<ChatMessage> messages) {
    final targetLower = targetMsgId.toLowerCase();
    final exists = messages.any((m) => m.msgId.toLowerCase() == targetLower);
    if (!exists) return;
    HapticFeedback.selectionClick();
    _highlightTimer?.cancel();
    setState(() => _highlightedMsgId = targetLower);
    _highlightTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted && _highlightedMsgId == targetLower) {
        setState(() => _highlightedMsgId = null);
      }
    });
  }

  Future<void> _dispatchPayload({
    required RichMessageKind kind,
    String text = '',
    Uint8List? imageBytes,
    Uint8List? audioBytes,
    int? audioDurationMs,
    String? spotLabel,
  }) async {
    final l10n = DrimL10n.of(context);
    final replyTarget = _replyingTo;
    final replyId = replyTarget?.msgId;
    final replyPreview =
        replyTarget != null ? _buildReplyPreviewText(replyTarget, l10n) : null;
    final replySender =
        replyTarget != null ? _buildReplySenderName(replyTarget, l10n) : null;

    if (replyTarget != null && mounted) {
      setState(() => _replyingTo = null);
    }

    if (widget.isGroup) {
      final liveGroup =
          widget.controller.findGroup(widget.group!.groupId) ?? widget.group!;
      await widget.controller.sendToGroup(
        group: liveGroup,
        kind: kind,
        text: text,
        imageBytes: imageBytes,
        audioBytes: audioBytes,
        audioDurationMs: audioDurationMs,
        spotLabel: spotLabel,
        replyToMsgId: replyId,
        replyToPreview: replyPreview,
        replyToSenderName: replySender,
      );
    } else {
      final livePeer =
          widget.controller.findContact(widget.peer!.userId) ?? widget.peer!;
      await widget.controller.sendToPeer(
        peer: livePeer,
        kind: kind,
        text: text,
        imageBytes: imageBytes,
        audioBytes: audioBytes,
        audioDurationMs: audioDurationMs,
        spotLabel: spotLabel,
        replyToMsgId: replyId,
        replyToPreview: replyPreview,
        replyToSenderName: replySender,
      );
    }
    _scrollToBottom();
  }

  Future<void> _startVoiceRecord() async {
    final l10n = DrimL10n.of(context);
    FocusManager.instance.primaryFocus?.unfocus();
    final ok = await widget.controller.nativePlatform.startVoiceRecord();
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
      _isRecordingVoice = true;
      _recordSeconds = 0;
      _attachmentMenuOpen = false;
    });
    _recordTimer?.cancel();
    _recordTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || !_isRecordingVoice) {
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
      _isRecordingVoice = false;
      _recordSeconds = 0;
    });
    await widget.controller.nativePlatform.cancelVoiceRecord();
  }

  Future<void> _finishAndSendVoice() async {
    _recordTimer?.cancel();
    setState(() {
      _isRecordingVoice = false;
      _recordSeconds = 0;
    });
    final res = await widget.controller.nativePlatform.stopVoiceRecord();
    if (res == null || res.bytes.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(DrimL10n.of(context).voiceTooShort)),
        );
      }
      return;
    }
    HapticFeedback.lightImpact();
    await _dispatchPayload(
      kind: RichMessageKind.voice,
      audioBytes: res.bytes,
      audioDurationMs: res.durationMs,
    );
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
        maxWidth: 520,
        maxHeight: 520,
        imageQuality: 52,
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
        final l10n = DrimL10n.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.couldNotAttachPhoto(e))),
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

  void _openSearchBar() {
    setState(() {
      _searchMode = true;
      _chatSearchQuery = '';
      _chatSearchCtrl.clear();
      _searchMatchCursor = 0;
    });
  }

  void _closeSearchBar() {
    setState(() {
      _searchMode = false;
      _chatSearchQuery = '';
      _chatSearchCtrl.clear();
      _searchMatchCursor = 0;
      _highlightedMsgId = null;
    });
  }

  void _focusSearchMatch(
    List<ChatMessage> messages,
    List<int> matchIndices,
    int cursor,
  ) {
    if (matchIndices.isEmpty) return;
    final safeCursor = cursor.clamp(0, matchIndices.length - 1);
    final msgIndex = matchIndices[safeCursor];
    final target = messages[msgIndex];
    final targetId = target.msgId.toLowerCase();
    setState(() {
      _searchMatchCursor = safeCursor;
      _highlightedMsgId = targetId;
    });
    if (_scrollCtrl.hasClients && messages.length > 1) {
      final reversePos = (messages.length - 1 - msgIndex).toDouble();
      final approxOffset = (reversePos * 74.0)
          .clamp(0.0, _scrollCtrl.position.maxScrollExtent);
      _scrollCtrl.animateTo(
        approxOffset,
        duration: const Duration(milliseconds: 240),
        curve: DrimTokens.curveOut,
      );
    }
  }

  Future<void> _sendSosQuickReply(ChatMessage sosMsg, String replyText) async {
    final l10n = DrimL10n.of(context);
    HapticFeedback.lightImpact();
    final replyPreview = _buildReplyPreviewText(sosMsg, l10n);
    final replySender = _buildReplySenderName(sosMsg, l10n);
    if (widget.isGroup) {
      await widget.controller.sendToGroup(
        group: widget.controller.findGroup(widget.group!.groupId) ??
            widget.group!,
        kind: RichMessageKind.text,
        text: replyText,
        replyToMsgId: sosMsg.msgId,
        replyToPreview: replyPreview,
        replyToSenderName: replySender,
      );
    } else {
      await widget.controller.sendToPeer(
        peer: widget.controller.findContact(widget.peer!.userId) ?? widget.peer!,
        kind: RichMessageKind.text,
        text: replyText,
        replyToMsgId: sosMsg.msgId,
        replyToPreview: replyPreview,
        replyToSenderName: replySender,
      );
    }
    _scrollToBottom();
  }

  void _openSharedMediaGallery(
    BuildContext context,
    List<ChatMessage> imageMessages,
  ) {
    final l10n = DrimL10n.of(context);
    final reversed = imageMessages.reversed.toList();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DrimColors.surfaceRaised,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        builder: (ctx, scrollCtrl) => SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: DrimColors.hairline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 14, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${l10n.sharedPhotosTitle} (${reversed.length})',
                        style: DrimType.title,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: DrimColors.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: reversed.isEmpty
                    ? Center(
                        child: Text(
                          l10n.sharedPhotosEmpty,
                          style: DrimType.meta,
                        ),
                      )
                    : GridView.builder(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 4,
                          mainAxisSpacing: 4,
                        ),
                        itemCount: reversed.length,
                        itemBuilder: (ctx, idx) {
                          final m = reversed[idx];
                          return GestureDetector(
                            onTap: () {
                              Navigator.of(ctx).pop();
                              _openIgPhotoViewer(context, imageMessages, m.msgId);
                            },
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image(
                                image: _imageProviderFor(m) ??
                                    MemoryImage(m.imageBytes!),
                                fit: BoxFit.cover,
                                gaplessPlayback: true,
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showRenameGroupDialog(
    BuildContext context,
    GroupRoom grp,
  ) async {
    final l10n = DrimL10n.of(context);
    // Not disposed: the closing dialog still builds with it, then it is garbage collected.
    final nameCtrl = TextEditingController(text: grp.name);
    final nextName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DrimColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
        ),
        title: Text(
          l10n.renameGroupTitle,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: DrimColors.inkPrimary,
          ),
        ),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          maxLength: 32,
          textInputAction: TextInputAction.done,
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
          decoration: InputDecoration(
            hintText: l10n.renameGroupHint,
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
            onPressed: () => Navigator.of(ctx).pop(nameCtrl.text.trim()),
            child: Text(
              l10n.save,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
              ),
            ),
          ),
        ],
      ),
    );
    if (nextName != null && nextName.length >= 2 && nextName != grp.name) {
      HapticFeedback.mediumImpact();
      await widget.controller.renameGroup(grp.groupId, nextName);
    }
  }

  Future<void> _showSpotPickerDialog({required bool isSos}) async {
    final l10n = DrimL10n.of(context);
    const spots = [
      'Main Stage',
      'Sound Booth',
      'Medical Tent',
      'Food Zone',
      'Exit Gate',
    ];
    String selected = spots.first;
    // Not disposed: the closing dialog still builds with it, then it is garbage collected.
    final customSpotCtrl = TextEditingController();
    // Not disposed: the closing dialog still builds with it, then it is garbage collected.
    final noteCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          backgroundColor: DrimColors.surfaceRaised,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
          ),
          title: Text(
            isSos ? l10n.spotDialogSosTitle : l10n.spotDialogMeetupTitle,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: isSos ? DrimColors.sosLabel : DrimColors.inkPrimary,
            ),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ...spots.map((s) {
                  final active =
                      customSpotCtrl.text.trim().isEmpty && s == selected;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: GestureDetector(
                      onTap: () => setModal(() {
                        selected = s;
                        customSpotCtrl.clear();
                      }),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: active
                              ? (isSos
                                  ? const Color(0xFF3A1A1A)
                                  : DrimColors.surfaceHover)
                              : DrimColors.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: active
                              ? Border.all(
                                  color: isSos
                                      ? DrimColors.danger
                                      : DrimColors.inkPrimary.withAlpha(90),
                                )
                              : null,
                        ),
                        child: Text(
                          s,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: DrimColors.inkPrimary,
                          ),
                        ),
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 4),
                TextField(
                  controller: customSpotCtrl,
                  maxLength: 36,
                  onChanged: (_) => setModal(() {}),
                  decoration: InputDecoration(
                    hintText: l10n.spotCustomHint,
                    filled: true,
                    fillColor: DrimColors.surface,
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: noteCtrl,
                  maxLength: 100,
                  decoration: InputDecoration(
                    hintText: l10n.spotNoteHint,
                    filled: true,
                    fillColor: DrimColors.surface,
                    counterText: '',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                l10n.cancel,
                style: const TextStyle(color: DrimColors.inkSecondary),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(
                l10n.send,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: isSos ? DrimColors.sosLabel : DrimColors.inkPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final customSpot = customSpotCtrl.text.trim();
    final finalSpot = customSpot.isNotEmpty ? customSpot : selected;
    final note = noteCtrl.text.trim();
    if (confirmed == true) {
      HapticFeedback.heavyImpact();
      await _dispatchPayload(
        kind: isSos ? RichMessageKind.sos : RichMessageKind.pin,
        spotLabel: finalSpot,
        text: note,
      );
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients || _scrollCtrl.offset <= 2.0) {
        return;
      }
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
        final chatAppearance = widget.controller.appearanceForChat(
          widget.conversationId,
          isGroup: widget.isGroup,
        );
        final finish = chatAppearance.finish;
        final livePeer = widget.isGroup
            ? null
            : (widget.controller.findContact(widget.peer!.userId) ??
                widget.peer!);
        final liveGroup = widget.isGroup
            ? (widget.controller.findGroup(widget.group!.groupId) ??
                widget.group!)
            : null;
        final liveTitle = liveGroup?.name ?? livePeer?.nickname ?? widget.displayName;
        final livePeerFrame = DrimAvatarFrame.fromId(livePeer?.avatarFrameId);
        final nearby = widget.isGroup
            ? null
            : widget.controller.nearbyStatusFor(widget.peer!.userId);
        final anyMeshNodes = widget.controller.nearbyPeers.length;
        final messages = widget.isGroup
            ? widget.controller.messagesForGroup(widget.group!.groupId)
            : widget.controller.messagesForPeer(widget.peer!.userId);
        final txProgress = widget.controller.activeTransferProgress;
        final gutter = DrimTokens.pageGutter(context);

        if (!_historySeeded && messages.isNotEmpty) {
          for (final m in messages) {
            _seenMsgIds.add(m.msgId.toLowerCase());
          }
          _historySeeded = true;
        } else if (_historySeeded) {
          var gotIncoming = false;
          for (final m in messages) {
            final id = m.msgId.toLowerCase();
            if (_seenMsgIds.add(id)) {
              _animatingMsgIds.add(id);
              if (!m.isOutgoing && m.kind != RichMessageKind.system) {
                gotIncoming = true;
              }
            }
          }
          if (gotIncoming && !widget.controller.reduceMotion) {
            HapticFeedback.selectionClick();
          }
        }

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

        final l10n = DrimL10n.of(context);
        final isOnline = nearby != null ||
            (widget.isGroup &&
                (widget.controller
                            .otherOnlineMemberCount(widget.group!.groupId) >
                        0 ||
                    (widget.controller.multiHopEnabled && anyMeshNodes > 0)));
        final onlineMembers = widget.isGroup
            ? widget.controller.onlineMemberCount(widget.group!.groupId)
            : 0;
        final totalMembers = widget.isGroup
            ? widget.controller.membersForGroup(widget.group!.groupId).length
            : 0;
        final peerLiveStatus = !widget.isGroup && livePeer != null
            ? widget.controller.statusForPeer(livePeer.userId)
            : null;
        final String baseSubtitle = widget.isGroup
            ? (totalMembers > 0
                ? l10n.groupMembersSummary(totalMembers, onlineMembers)
                : (anyMeshNodes > 0 ? l10n.activeNearby : l10n.offline))
            : (nearby != null
                ? l10n.nearby
                : (anyMeshNodes > 0 && widget.controller.multiHopEnabled
                    ? l10n.meshRange
                    : l10n.offline));
        final String subtitle = peerLiveStatus != null
            ? '$peerLiveStatus · $baseSubtitle'
            : baseSubtitle;

        // Precompute stable key -> reverse index map so reverse ListView never reuses shifted Elements.
        final reverseIndexById = <String, int>{
          for (var i = 0; i < messages.length; i++)
            messages[i].msgId: messages.length - 1 - i,
        };
        final messageById = <String, ChatMessage>{
          for (final m in messages) m.msgId.toLowerCase(): m,
        };
        // Answering an SOS is an ordinary reply, so it is delivered as reliably as one.
        final sosRepliesById = <String, List<ChatMessage>>{
          for (final m in messages)
            if (m.kind == RichMessageKind.sos) m.msgId.toLowerCase(): [],
        };
        if (sosRepliesById.isNotEmpty) {
          for (final m in messages) {
            if (m.status == ChatMessageStatus.recalled) continue;
            sosRepliesById[m.replyToMsgId?.toLowerCase()]?.add(m);
          }
        }
        final livePeerAvatarBytes = widget.peer != null
            ? (widget.controller.findContact(widget.peer!.userId)?.avatarBytes ??
                widget.peer?.avatarBytes)
            : null;
        final groupMemberById = widget.isGroup
            ? <String, GroupMember>{
                for (final m in widget.controller
                    .membersForGroup(widget.group!.groupId))
                  m.userId.toLowerCase(): m,
              }
            : const <String, GroupMember>{};

        // Precompute swipeable image viewer list
        final imageMessages = messages
            .where((m) =>
                m.status != ChatMessageStatus.recalled &&
                m.imageBytes != null &&
                m.imageBytes!.isNotEmpty)
            .toList();

        // Precompute in-chat search matches (newest first)
        final searchQ = _chatSearchQuery.trim().toLowerCase();
        final searchMatchIndices = <int>[];
        if (_searchMode && searchQ.isNotEmpty) {
          for (var i = messages.length - 1; i >= 0; i--) {
            final m = messages[i];
            if (m.status == ChatMessageStatus.recalled ||
                m.kind == RichMessageKind.system) {
              continue;
            }
            if (m.body.toLowerCase().contains(searchQ) ||
                (m.spotLabel ?? '').toLowerCase().contains(searchQ)) {
              searchMatchIndices.add(i);
            }
          }
        }

        // Only show calm terminal receipt ("Delivered" / "Read" / "Sent to mesh")
        // on the very last message of the chat when it is ours — just like iMessage/IG DM,
        // so "Read" never floats awkwardly in the middle of a conversation above incoming replies.
        String? terminalReceiptMsgId;
        if (messages.isNotEmpty) {
          final tail = messages.last;
          if (tail.isOutgoing &&
              tail.kind != RichMessageKind.system &&
              tail.status != ChatMessageStatus.recalled) {
            terminalReceiptMsgId = tail.msgId;
          }
        }

        final groupHeaderMembers = widget.isGroup
            ? widget.controller
                .membersForGroup(widget.group!.groupId)
                .take(2)
                .map((m) => (nickname: m.nickname, avatarBytes: m.avatarBytes))
                .toList()
            : const <({String nickname, Uint8List? avatarBytes})>[];

        final activeWallpaper = chatAppearance.wallpaper;
        final headerTopInset =
            MediaQuery.paddingOf(context).top + kToolbarHeight;

        return Stack(
          children: [
            // IMPORTANT: Always keep DecoratedBox mounted (never toggle null decoration!)
            // so Scaffold & RawGestureDetector NEVER remount mid-swipe on the first drag pixel!
            AnimatedContainer(
              duration: _isEdgePopping
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: DrimTokens.curveOut,
              transform: Matrix4.translationValues(_edgePopOffset, 0, 0),
              decoration: BoxDecoration(
                boxShadow: _edgePopOffset > 1
                    ? [
                        BoxShadow(
                          color: Colors.black.withAlpha(180),
                          blurRadius: 24,
                          offset: const Offset(-6, 0),
                        ),
                      ]
                    : const [],
              ),
              child: Scaffold(
          backgroundColor: finish.canvasColor,
          extendBodyBehindAppBar: true,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            shadowColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            automaticallyImplyLeading: false,
            leadingWidth: Navigator.canPop(context) ? 62 : 16,
            leading: Navigator.canPop(context)
                ? Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Center(
                      child: _FrostedHeaderIconButton(
                        icon: Icons.arrow_back_ios_new_rounded,
                        iconSize: 17,
                        reduceTransparency:
                            widget.controller.reduceTransparency,
                        tooltip: MaterialLocalizations.of(context)
                            .backButtonTooltip,
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                    ),
                  )
                : null,
            titleSpacing: Navigator.canPop(context) ? 4 : 16,
            title: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.isGroup
                  ? () => _showGroupMenuSheet(context, finish, imageMessages)
                  : () => _showDetailsSheet(context, finish, imageMessages),
              child: Row(
                children: [
                  widget.isGroup
                      ? DrimGroupAvatar(
                          groupName: liveTitle,
                          members: groupHeaderMembers,
                          size: 36,
                          showOnlineDot: isOnline,
                          finish: finish,
                        )
                      : Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: livePeerFrame.overflowAt(32),
                          ),
                          child: DrimAvatar(
                            label: liveTitle,
                            avatarBytes: livePeer?.avatarBytes,
                            size: livePeerFrame.artScale > 1 ? 32 : 36,
                            showOnlineDot: isOnline,
                            finish: finish,
                            frame: livePeerFrame,
                          ),
                        ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          liveTitle,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            color: DrimColors.inkPrimary,
                            shadows: [
                              Shadow(
                                color: Color(0x88000000),
                                blurRadius: 8,
                              ),
                            ],
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isOnline) ...[
                              Container(
                                width: 6.5,
                                height: 6.5,
                                margin: const EdgeInsets.only(right: 5),
                                decoration: const BoxDecoration(
                                  color: DrimColors.signalLive,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                            Flexible(
                              child: Text(
                                subtitle,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isOnline
                                      ? FontWeight.w500
                                      : FontWeight.w400,
                                  color: isOnline
                                      ? DrimColors.signalLive
                                      : DrimColors.inkSecondary,
                                  shadows: const [
                                    Shadow(
                                      color: Color(0x88000000),
                                      blurRadius: 6,
                                    ),
                                  ],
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
              Padding(
                padding: const EdgeInsets.only(right: 14),
                child: Center(
                  child: _FrostedHeaderIconButton(
                    icon: widget.isGroup
                        ? Icons.more_horiz_rounded
                        : Icons.info_outline_rounded,
                    iconSize: widget.isGroup ? 21 : 19,
                    reduceTransparency: widget.controller.reduceTransparency,
                    tooltip: l10n.detailsTitle,
                    onTap: widget.isGroup
                        ? () =>
                            _showGroupMenuSheet(context, finish, imageMessages)
                        : () =>
                            _showDetailsSheet(context, finish, imageMessages),
                  ),
                ),
              ),
            ],
          ),
          body: Stack(
            children: [
              Positioned.fill(
                child: (activeWallpaper == DrimChatWallpaper.pureOled &&
                        (chatAppearance.customWallpaperPath == null ||
                            chatAppearance.customWallpaperPath!.isEmpty))
                    ? DrimThemeAtmosphere(
                        finish: finish,
                        reduceMotion: widget.controller.reduceMotion,
                        intensity: 0.78,
                      )
                    : DrimChatWallpaperBackdrop(
                        wallpaper: activeWallpaper,
                        accent: finish.accent,
                        reduceMotion: widget.controller.reduceMotion,
                        blurEnabled: chatAppearance.wallpaperBlur,
                        dimLevel: chatAppearance.wallpaperDim,
                        customImagePath: chatAppearance.customWallpaperPath,
                      ),
              ),
              Center(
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
                        if (txProgress != null || _searchMode)
                          SizedBox(height: headerTopInset),
                        if (txProgress != null)
                          LinearProgressIndicator(
                            value: txProgress,
                            minHeight: 2,
                            backgroundColor: Colors.transparent,
                            color: finish.accent,
                          ),
                        if (_searchMode)
                          Container(
                            padding: EdgeInsets.fromLTRB(gutter, 8, gutter - 4, 8),
                            decoration: const BoxDecoration(
                              color: DrimColors.canvas,
                              border: Border(
                                bottom: BorderSide(
                                  color: DrimColors.hairline,
                                  width: 0.7,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Container(
                                    height: 38,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    decoration: BoxDecoration(
                                      color: DrimColors.surface,
                                      borderRadius: BorderRadius.circular(
                                        DrimTokens.radiusPill,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.search_rounded,
                                          size: 17,
                                          color: DrimColors.inkMuted,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: TextField(
                                            controller: _chatSearchCtrl,
                                            autofocus: true,
                                            onChanged: (v) {
                                              setState(() {
                                                _chatSearchQuery = v;
                                                _searchMatchCursor = 0;
                                              });
                                            },
                                            style: const TextStyle(
                                              fontSize: 14,
                                              color: DrimColors.inkPrimary,
                                            ),
                                            decoration: InputDecoration(
                                              hintText: l10n.searchInChatHint,
                                              hintStyle: const TextStyle(
                                                fontSize: 14,
                                                color: DrimColors.inkMuted,
                                              ),
                                              filled: false,
                                              isDense: true,
                                              contentPadding: EdgeInsets.zero,
                                              border: InputBorder.none,
                                              enabledBorder: InputBorder.none,
                                              focusedBorder: InputBorder.none,
                                            ),
                                          ),
                                        ),
                                        if (searchQ.isNotEmpty)
                                          Text(
                                            searchMatchIndices.isEmpty
                                                ? '0'
                                                : '${(_searchMatchCursor.clamp(0, searchMatchIndices.length - 1)) + 1}/${searchMatchIndices.length}',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: DrimColors.inkSecondary,
                                              fontFeatures: DrimType.tabular,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (searchMatchIndices.isNotEmpty) ...[
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(
                                      Icons.keyboard_arrow_up_rounded,
                                      size: 20,
                                      color: DrimColors.inkPrimary,
                                    ),
                                    onPressed: () {
                                      final next = (_searchMatchCursor + 1) %
                                          searchMatchIndices.length;
                                      _focusSearchMatch(
                                        messages,
                                        searchMatchIndices,
                                        next,
                                      );
                                    },
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 20,
                                      color: DrimColors.inkPrimary,
                                    ),
                                    onPressed: () {
                                      final prev = (_searchMatchCursor -
                                              1 +
                                              searchMatchIndices.length) %
                                          searchMatchIndices.length;
                                      _focusSearchMatch(
                                        messages,
                                        searchMatchIndices,
                                        prev,
                                      );
                                    },
                                  ),
                                ],
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 19,
                                    color: DrimColors.inkSecondary,
                                  ),
                                  onPressed: _closeSearchBar,
                                ),
                              ],
                            ),
                          ),

                        // Bottom-anchored message stream:
                        // - Swiping right on empty space (or left bezel) exits cleanly back to Chats
                        // - Swiping right directly on a friend's bubble triggers Reply
                        // - Swiping left directly on your own bubble triggers Reply-to-self
                        // - Swiping left on empty space reveals timestamps on the right margin
                        Expanded(
                          child: RawGestureDetector(
                            behavior: HitTestBehavior.translucent,
                            gestures: <Type, GestureRecognizerFactory>{
                              _EdgeSafeHorizontalDragRecognizer:
                                  GestureRecognizerFactoryWithHandlers<
                                      _EdgeSafeHorizontalDragRecognizer>(
                                () => _EdgeSafeHorizontalDragRecognizer(
                                  leftEdgeExclusion: 22.0,
                                ),
                                (instance) {
                                  instance
                                    ..onStart = _onHorizontalDragStart
                                    ..onUpdate = _onHorizontalDragUpdate
                                    ..onEnd = _onHorizontalDragEnd
                                    ..onCancel = _onHorizontalDragCancel;
                                },
                              ),
                            },
                            child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onTap: _dismissKeyboardAndMenu,
                              onLongPress: () {
                                _dismissKeyboardAndMenu();
                                HapticFeedback.mediumImpact();
                                showChatThemeSheet(
                                  context,
                                  controller: widget.controller,
                                  conversationId: widget.conversationId,
                                  isGroup: widget.isGroup,
                                  chatTitle: liveTitle,
                                );
                              },
                                child: messages.isEmpty
                                    ? Padding(
                                        padding: EdgeInsets.only(
                                          top: headerTopInset,
                                        ),
                                        child: _buildEmptyChat(gutter),
                                      )
                                    : ListView.builder(
                                      controller: _scrollCtrl,
                                      reverse: true,
                                      keyboardDismissBehavior:
                                          ScrollViewKeyboardDismissBehavior.manual,
                                      padding: EdgeInsets.fromLTRB(
                                        gutter,
                                        _searchMode
                                            ? 12
                                            : headerTopInset + 16,
                                        gutter,
                                        14,
                                      ),
                                    itemCount: messages.length,
                                    findChildIndexCallback: (Key key) {
                                      if (key is ValueKey<String>) {
                                        return reverseIndexById[key.value];
                                      }
                                      return null;
                                    },
                                    itemBuilder: (context, index) {
                                    final msgIndex = messages.length - 1 - index;
                                    final msg = messages[msgIndex];
                                    final replyTarget = msg.replyToMsgId != null
                                        ? messageById[
                                            msg.replyToMsgId!.toLowerCase()]
                                        : null;
                                    final replyImageProvider = (replyTarget !=
                                                null &&
                                            replyTarget.status !=
                                                ChatMessageStatus.recalled)
                                        ? _imageProviderFor(replyTarget)
                                        : null;
                                    final prev = msgIndex > 0
                                        ? messages[msgIndex - 1]
                                        : null;
                                    final next = msgIndex + 1 < messages.length
                                        ? messages[msgIndex + 1]
                                        : null;

                                    final separator = _computeTimeSeparator(
                                      previous: prev?.createdAt,
                                      current: msg.createdAt,
                                      l10n: l10n,
                                    );
                                    final nextSeparator = next != null
                                        ? _computeTimeSeparator(
                                            previous: msg.createdAt,
                                            current: next.createdAt,
                                            l10n: l10n,
                                          )
                                        : null;

                                    final groupedWithPrev = prev != null &&
                                        separator == null &&
                                        prev.kind != RichMessageKind.system &&
                                        prev.isOutgoing == msg.isOutgoing &&
                                        prev.senderUserId == msg.senderUserId &&
                                        msg.createdAt
                                                .difference(prev.createdAt)
                                                .inMinutes <
                                            3;

                                    final groupedWithNext = next != null &&
                                        nextSeparator == null &&
                                        next.kind != RichMessageKind.system &&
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

                                    final senderKey =
                                        msg.senderUserId?.toLowerCase();
                                    final incomingAvatarBytes = !msg.isOutgoing
                                        ? (widget.isGroup
                                            ? (senderKey != null
                                                ? (groupMemberById[senderKey]
                                                        ?.avatarBytes ??
                                                    widget.controller
                                                        .findContact(senderKey)
                                                        ?.avatarBytes)
                                                : null)
                                            : livePeerAvatarBytes)
                                        : null;
                                    final incomingAvatarLabel =
                                        msg.senderName ?? widget.displayName;
                                    final showIncomingAvatar =
                                        !msg.isOutgoing && !groupedWithNext;
                                    final msgIdLower =
                                        msg.msgId.toLowerCase();
                                    final shouldAnimateEntrance =
                                        _animatingMsgIds.contains(msgIdLower);
                                    final msgReactions =
                                        widget.controller.reactionsFor(
                                      widget.conversationId,
                                      msg.msgId,
                                      isGroup: widget.isGroup,
                                    );

                                      return DrimMessageEntrance(
                                        key: ValueKey<String>(msg.msgId),
                                        animate: shouldAnimateEntrance,
                                        isOutgoing: msg.isOutgoing,
                                        reduceMotion:
                                            widget.controller.reduceMotion,
                                        onCompleted: () {
                                          _animatingMsgIds.remove(msgIdLower);
                                        },
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                          if (separator != null)
                                            _TimeSeparatorHeader(info: separator),
                                          if (msg.kind == RichMessageKind.system)
                                            _SystemEventPill(text: msg.body)
                                          else if (msg.isOutgoing)
                                            _SwipeRevealMessageRow(
                                              message: msg,
                                              finish: finish,
                                              l10n: l10n,
                                              myNickname: widget.controller
                                                  .identity?.nickname,
                                              peerFallbackName:
                                                  widget.displayName,
                                              highlighted:
                                                  _highlightedMsgId ==
                                                      msg.msgId.toLowerCase(),
                                              imageProvider:
                                                  _imageProviderFor(msg),
                                              replyImageProvider:
                                                  replyImageProvider,
                                              canSwipeReplySelf: msg.status !=
                                                  ChatMessageStatus.recalled,
                                              reduceMotion: widget
                                                  .controller.reduceMotion,
                                              onSwipeReplySelf: () =>
                                                  _startReply(msg),
                                              onPopDragStart:
                                                  _onHorizontalDragStart,
                                              onPopDragUpdate:
                                                  _onHorizontalDragUpdate,
                                              onPopDragEnd:
                                                  _onHorizontalDragEnd,
                                              revealOffset: _revealOffset,
                                              maxRevealWidth: _maxRevealWidth,
                                              groupedWithPrev: groupedWithPrev,
                                              tightBottom: groupedWithNext,
                                              showGroupAuthor: showAuthor,
                                              isLatestOutgoing:
                                                  msg.msgId ==
                                                      terminalReceiptMsgId,
                                              groupReadCount: widget.isGroup
                                                  ? widget.controller
                                                      .groupReadCountFor(
                                                      widget.group!.groupId,
                                                      msg.msgId,
                                                    )
                                                  : 0,
                                              groupReach: widget.isGroup
                                                  ? widget.controller
                                                      .groupReachFor(
                                                      widget.group!.groupId,
                                                      msg.msgId,
                                                    )
                                                  : null,
                                              sosReplies: sosRepliesById[
                                                  msg.msgId.toLowerCase()],
                                              onTapReplyQuote: (targetId) =>
                                                  _onTapReplyQuote(
                                                targetId,
                                                messages,
                                              ),
                                              onTapImage: (msg.status !=
                                                          ChatMessageStatus
                                                              .recalled &&
                                                      msg.imageBytes != null &&
                                                      msg.imageBytes!
                                                          .isNotEmpty)
                                                  ? () => _openIgPhotoViewer(
                                                        context,
                                                        imageMessages,
                                                        msg.msgId,
                                                      )
                                                  : null,
                                              isPlayingVoice: widget.controller
                                                      .playingVoiceMsgId ==
                                                  msg.msgId.toLowerCase(),
                                              onToggleVoice: (msg.status !=
                                                          ChatMessageStatus
                                                              .recalled &&
                                                      msg.audioBytes != null &&
                                                      msg.audioBytes!
                                                          .isNotEmpty)
                                                  ? () => widget.controller
                                                      .togglePlayVoice(
                                                        msg.msgId,
                                                        msg.audioBytes!,
                                                      )
                                                  : null,
                                                onLongPress: () =>
                                                  _showMessageActions(
                                                      context, msg),
                                                reactions: msgReactions,
                                                onDoubleTapHeart: msg.status !=
                                                        ChatMessageStatus
                                                            .recalled
                                                    ? () {
                                                        HapticFeedback
                                                            .lightImpact();
                                                        widget.controller
                                                            .toggleReaction(
                                                          conversationId: widget
                                                              .conversationId,
                                                          isGroup:
                                                              widget.isGroup,
                                                          targetMsgId:
                                                              msg.msgId,
                                                          emoji: '❤️',
                                                        );
                                                      }
                                                    : null,
                                                onTapReactionEmoji: (emoji) {
                                                  HapticFeedback
                                                      .selectionClick();
                                                  widget.controller
                                                      .toggleReaction(
                                                    conversationId:
                                                        widget.conversationId,
                                                    isGroup: widget.isGroup,
                                                    targetMsgId: msg.msgId,
                                                    emoji: emoji,
                                                  );
                                                },
                                                onCancelPending: (msg
                                                          .isOutgoing &&
                                                      (msg.status ==
                                                              ChatMessageStatus
                                                                  .sending ||
                                                          msg.status ==
                                                              ChatMessageStatus
                                                                  .queued ||
                                                          msg.status ==
                                                              ChatMessageStatus
                                                                  .failed))
                                                  ? () => widget.controller
                                                      .cancelOrUnsendMessage(
                                                          msg)
                                                  : null,
                                              onRetry: (msg.status ==
                                                          ChatMessageStatus
                                                              .failed ||
                                                      msg.status ==
                                                          ChatMessageStatus
                                                              .queued ||
                                                      (!msg.isGroup &&
                                                          msg.status ==
                                                              ChatMessageStatus
                                                                  .sent))
                                                  ? () => widget.controller
                                                      .retryMessage(msg)
                                                  : null,
                                            )
                                          else
                                            _SwipeRevealMessageRow(
                                              message: msg,
                                              finish: finish,
                                              l10n: l10n,
                                              myNickname: widget.controller
                                                  .identity?.nickname,
                                              peerFallbackName:
                                                  widget.displayName,
                                              highlighted:
                                                  _highlightedMsgId ==
                                                      msg.msgId.toLowerCase(),
                                              imageProvider:
                                                  _imageProviderFor(msg),
                                              replyImageProvider:
                                                  replyImageProvider,
                                              showIncomingAvatar:
                                                  showIncomingAvatar,
                                              incomingAvatarLabel:
                                                  incomingAvatarLabel,
                                              incomingAvatarBytes:
                                                  incomingAvatarBytes,
                                              dropAvatar:
                                                  shouldAnimateEntrance &&
                                                      groupedWithPrev &&
                                                      !widget.controller
                                                          .reduceMotion,
                                              canSwipeReplyIncoming:
                                                  msg.status !=
                                                      ChatMessageStatus
                                                          .recalled,
                                              reduceMotion: widget
                                                  .controller.reduceMotion,
                                              onSwipeReplyIncoming: () =>
                                                  _startReply(msg),
                                              onTimestampDragStart:
                                                  _onTimestampOnlyDragStart,
                                              onTimestampDragUpdate:
                                                  _onTimestampOnlyDragUpdate,
                                              onTimestampDragEnd:
                                                  _onTimestampOnlyDragEnd,
                                              revealOffset: _revealOffset,
                                              maxRevealWidth: _maxRevealWidth,
                                              groupedWithPrev:
                                                  groupedWithPrev,
                                              tightBottom: groupedWithNext,
                                              showGroupAuthor: showAuthor,
                                              isLatestOutgoing:
                                                  msg.msgId ==
                                                      terminalReceiptMsgId,
                                              groupReadCount: widget.isGroup
                                                  ? widget.controller
                                                      .groupReadCountFor(
                                                      widget.group!.groupId,
                                                      msg.msgId,
                                                    )
                                                  : 0,
                                              groupReach: widget.isGroup
                                                  ? widget.controller
                                                      .groupReachFor(
                                                      widget.group!.groupId,
                                                      msg.msgId,
                                                    )
                                                  : null,
                                              sosReplies: sosRepliesById[
                                                  msg.msgId.toLowerCase()],
                                              onTapReplyQuote: (targetId) =>
                                                  _onTapReplyQuote(
                                                targetId,
                                                messages,
                                              ),
                                              onTapImage: (msg.status !=
                                                          ChatMessageStatus
                                                              .recalled &&
                                                      msg.imageBytes !=
                                                          null &&
                                                      msg.imageBytes!
                                                          .isNotEmpty)
                                                  ? () => _openIgPhotoViewer(
                                                        context,
                                                        imageMessages,
                                                        msg.msgId,
                                                      )
                                                  : null,
                                              isPlayingVoice: widget
                                                      .controller
                                                      .playingVoiceMsgId ==
                                                  msg.msgId.toLowerCase(),
                                              onToggleVoice: (msg.status !=
                                                          ChatMessageStatus
                                                              .recalled &&
                                                      msg.audioBytes !=
                                                          null &&
                                                      msg.audioBytes!
                                                          .isNotEmpty)
                                                  ? () => widget.controller
                                                      .togglePlayVoice(
                                                        msg.msgId,
                                                        msg.audioBytes!,
                                                      )
                                                  : null,
                                              onLongPress: () =>
                                                  _showMessageActions(
                                                      context, msg),
                                              reactions: msgReactions,
                                              onDoubleTapHeart: msg.status !=
                                                      ChatMessageStatus
                                                          .recalled
                                                  ? () {
                                                      HapticFeedback
                                                          .lightImpact();
                                                      widget.controller
                                                          .toggleReaction(
                                                        conversationId: widget
                                                            .conversationId,
                                                        isGroup:
                                                            widget.isGroup,
                                                        targetMsgId:
                                                            msg.msgId,
                                                        emoji: '❤️',
                                                      );
                                                    }
                                                  : null,
                                              onTapReactionEmoji: (emoji) {
                                                HapticFeedback
                                                    .selectionClick();
                                                widget.controller
                                                    .toggleReaction(
                                                  conversationId:
                                                      widget.conversationId,
                                                  isGroup: widget.isGroup,
                                                  targetMsgId: msg.msgId,
                                                  emoji: emoji,
                                                );
                                              },
                                              onSosQuickReply: msg.kind ==
                                                      RichMessageKind.sos
                                                  ? (txt) =>
                                                      _sendSosQuickReply(
                                                        msg,
                                                        txt,
                                                      )
                                                  : null,
                                              onCancelPending: null,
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
                                        ),
                                      );
                                    },
                                  ),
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
                                AnimatedSize(
                                  duration: widget.controller.reduceMotion
                                      ? Duration.zero
                                      : const Duration(milliseconds: 180),
                                  curve: DrimTokens.curveOut,
                                  child: _replyingTo == null
                                      ? const SizedBox.shrink()
                                      : _ComposerReplyBar(
                                          title: _replyingTo!.isOutgoing
                                              ? l10n.replyingToSelf
                                              : l10n.replyingTo(
                                                  _buildReplySenderName(
                                                    _replyingTo!,
                                                    l10n,
                                                  ),
                                                ),
                                          preview: _buildReplyPreviewText(
                                            _replyingTo!,
                                            l10n,
                                          ),
                                          thumbnailProvider:
                                              _imageProviderFor(_replyingTo!),
                                          accent: finish.accent,
                                          gutter: gutter,
                                          onCancel: _clearReply,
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
                                        semanticLabel: l10n.attachPhotoLibrary,
                                        onTap: _toggleAttachmentMenu,
                                        child: Container(
                                          width: 44,
                                          height: 44,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: _attachmentMenuOpen
                                                ? DrimColors.surfaceHover
                                                : DrimColors.surfaceRaised,
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: Colors.white.withAlpha(18),
                                              width: 0.7,
                                            ),
                                          ),
                                          child: AnimatedRotation(
                                            turns: _attachmentMenuOpen ? 0.125 : 0.0,
                                            duration: widget.controller.reduceMotion
                                                ? Duration.zero
                                                : const Duration(milliseconds: 180),
                                            curve: DrimTokens.curveOut,
                                            child: const Icon(
                                              Icons.add_rounded,
                                              size: 22,
                                              color: DrimColors.inkPrimary,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Container(
                                          constraints: const BoxConstraints(
                                            minHeight: 44,
                                          ),
                                          decoration: BoxDecoration(
                                            color: DrimColors.surfaceRaised,
                                            borderRadius:
                                                BorderRadius.circular(22),
                                            border: Border.all(
                                              color: Colors.white.withAlpha(18),
                                              width: 0.7,
                                            ),
                                          ),
                                          child: Row(
                                            crossAxisAlignment: CrossAxisAlignment.end,
                                            children: [
                                              if (_isRecordingVoice)
                                                Expanded(
                                                  child: _ChatRecordingInline(
                                                    seconds: _recordSeconds,
                                                    label:
                                                        l10n.voiceRecordingHint,
                                                    accent: finish.accent,
                                                    accentInk: finish.accentInk,
                                                    onCancel: _cancelVoiceRecord,
                                                    onSend: _finishAndSendVoice,
                                                  ),
                                                )
                                              else ...[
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
                                                    textAlignVertical:
                                                        TextAlignVertical.center,
                                                    style: const TextStyle(
                                                      fontSize: 15,
                                                      height: 1.333,
                                                      color: DrimColors.inkPrimary,
                                                    ),
                                                    strutStyle: const StrutStyle(
                                                      fontSize: 15,
                                                      height: 1.333,
                                                      forceStrutHeight: true,
                                                    ),
                                                    decoration: InputDecoration(
                                                      hintText: l10n.messageHint,
                                                      hintStyle: const TextStyle(
                                                        fontSize: 15,
                                                        height: 1.333,
                                                        color: DrimColors.inkMuted,
                                                      ),
                                                      counterText: '',
                                                      filled: false,
                                                      isDense: true,
                                                      contentPadding:
                                                          const EdgeInsets.fromLTRB(
                                                        16,
                                                        12,
                                                        4,
                                                        12,
                                                      ),
                                                      border: InputBorder.none,
                                                      enabledBorder: InputBorder.none,
                                                      focusedBorder: InputBorder.none,
                                                    ),
                                                  ),
                                                ),
                                                DrimComposerActionBtn(
                                                  canSend: _inputCtrl.text
                                                      .trim()
                                                      .isNotEmpty,
                                                  accent: finish.accent,
                                                  accentInk: finish.accentInk,
                                                  reduceMotion: widget
                                                      .controller.reduceMotion,
                                                  onSend: _sendText,
                                                  onMic: _startVoiceRecord,
                                                ),
                                              ],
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
                                          fontSize: 11,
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

                  // iOS 26 Liquid Glass floating `+` attachment popover (ONLY glass #2)
                  Positioned(
                    left: gutter,
                    bottom: 62 + MediaQuery.paddingOf(context).bottom,
                    child: IgnorePointer(
                      ignoring: !_attachmentMenuOpen,
                      child: AnimatedOpacity(
                        opacity: _attachmentMenuOpen ? 1.0 : 0.0,
                        duration: widget.controller.reduceMotion
                            ? Duration.zero
                            : const Duration(milliseconds: 160),
                        curve: DrimTokens.curveOut,
                        child: AnimatedScale(
                          scale: _attachmentMenuOpen ? 1.0 : 0.90,
                          alignment: Alignment.bottomLeft,
                          duration: widget.controller.reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 220),
                          curve: DrimTokens.curveSpring,
                          child: DrimIosGlassSurface(
                            width: 232,
                            borderRadius: 22,
                            reduceTransparency:
                                widget.controller.reduceTransparency,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _FloatingMenuRow(
                                  icon: Icons.photo_outlined,
                                  label: l10n.attachPhotoLibrary,
                                  badgeColor: DrimColors.badgePhoto,
                                  onTap: () {
                                    _closeAttachmentMenu();
                                    _pickAndSendMultiplePhotos(finish);
                                  },
                                ),
                                _FloatingMenuRow(
                                  icon: Icons.camera_alt_outlined,
                                  label: l10n.attachCamera,
                                  badgeColor: DrimColors.badgeCamera,
                                  onTap: () {
                                    _closeAttachmentMenu();
                                    _pickAndSendCameraPhoto();
                                  },
                                ),
                                _FloatingMenuRow(
                                  icon: Icons.place_outlined,
                                  label: l10n.attachMeetupPin,
                                  badgeColor: DrimColors.badgeMeetup,
                                  onTap: () {
                                    _closeAttachmentMenu();
                                    _showSpotPickerDialog(isSos: false);
                                  },
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  child: Divider(
                                    height: 1,
                                    thickness: 0.7,
                                    color: Colors.white.withAlpha(24),
                                  ),
                                ),
                                _FloatingMenuRow(
                                  icon: Icons.warning_amber_rounded,
                                  label: l10n.attachSos,
                                  badgeColor: DrimColors.badgeSos,
                                  textColor: DrimColors.sosLabel,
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
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: _ProgressiveChatHeaderVeil(
                    topInset: headerTopInset,
                    tintColor: finish.canvasColor,
                    reduceTransparency: widget.controller.reduceTransparency,
                  ),
                ),
              ),
            ],
          ),
        ),
            ),
            if (Navigator.canPop(context))
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: 32,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragStart: (d) {
                    _isEdgePopping = true;
                    _edgeDragStartX = d.globalPosition.dx;
                    final chatRoute = DrimChatPageRoute.of(context);
                    _usingRoutePop =
                        chatRoute != null && chatRoute.startInteractivePop();
                  },
                  onHorizontalDragUpdate: (d) {
                    final width = MediaQuery.sizeOf(context).width;
                    if (_usingRoutePop) {
                      final offset = (d.globalPosition.dx - _edgeDragStartX)
                          .clamp(0.0, width);
                      DrimChatPageRoute.of(context)
                          ?.updateInteractivePopOffset(offset, width);
                      return;
                    }
                    final next = (_edgePopOffset + d.delta.dx).clamp(0.0, 260.0);
                    if (next != _edgePopOffset) {
                      setState(() => _edgePopOffset = next);
                    }
                  },
                  onHorizontalDragEnd: (d) {
                    final vel = d.primaryVelocity ?? 0.0;
                    _isEdgePopping = false;
                    if (_usingRoutePop) {
                      _usingRoutePop = false;
                      final popped = DrimChatPageRoute.of(context)
                              ?.endInteractivePop(
                                velocityPxPerSec: vel,
                                viewportWidth: MediaQuery.sizeOf(context).width,
                              ) ??
                          false;
                      if (popped) {
                        HapticFeedback.selectionClick();
                      }
                      return;
                    }
                    final shouldPop = _edgePopOffset >= 68.0 || vel >= 360.0;
                    if (shouldPop) {
                      HapticFeedback.selectionClick();
                      Navigator.of(context).maybePop();
                    } else if (_edgePopOffset != 0.0) {
                      setState(() => _edgePopOffset = 0.0);
                    }
                  },
                  onHorizontalDragCancel: () {
                    if (_usingRoutePop) {
                      _usingRoutePop = false;
                      _isEdgePopping = false;
                      DrimChatPageRoute.of(context)?.cancelInteractivePop();
                    } else if (_isEdgePopping || _edgePopOffset != 0.0) {
                      setState(() {
                        _isEdgePopping = false;
                        _edgePopOffset = 0.0;
                      });
                    }
                  },
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildEmptyChat(double gutter) {
    // Still loading: "no messages" would be wrong.
    if (!_historySeeded) return const SizedBox.shrink();
    final l10n = DrimL10n.of(context);
    return Center(
      child: Padding(
        padding: EdgeInsets.all(gutter + 24),
        child: Text(
          widget.isGroup ? l10n.emptyChatGroup : l10n.emptyChatPeer,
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
    final l10n = DrimL10n.of(context);
    final items = imageMessages.map((m) {
      final hh = m.createdAt.hour.toString().padLeft(2, '0');
      final mm = m.createdAt.minute.toString().padLeft(2, '0');
      return ViewerPhotoItem(
        heroTag: 'img_${m.msgId}',
        bytes: m.imageBytes!,
        senderName: m.isOutgoing
            ? (widget.controller.identity?.nickname ?? l10n.you)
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

    final l10n = DrimL10n.of(context);
    const quickEmojis = ['❤️', '😂', '😮', '🔥', '👍'];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DrimColors.surfaceRaised,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Quick Emoji Reaction Bar
              Container(
                margin: const EdgeInsets.fromLTRB(8, 2, 8, 10),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: DrimColors.surface,
                  borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    for (final emoji in quickEmojis)
                      GestureDetector(
                        onTap: () {
                          Navigator.of(ctx).pop();
                          HapticFeedback.lightImpact();
                          widget.controller.toggleReaction(
                            conversationId: widget.conversationId,
                            isGroup: widget.isGroup,
                            targetMsgId: msg.msgId,
                            emoji: emoji,
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: Text(
                            emoji,
                            style: const TextStyle(fontSize: 24),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              ListTile(
                leading: const Icon(
                  Icons.reply_rounded,
                  color: DrimColors.inkPrimary,
                ),
                title: Text(l10n.replyAction),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _startReply(msg);
                },
              ),
              if (msg.body.isNotEmpty)
                ListTile(
                  leading: const Icon(
                    Icons.copy_rounded,
                    color: DrimColors.inkPrimary,
                  ),
                  title: Text(l10n.copyMessage),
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
                    isPending ? l10n.cancelSendingNow : l10n.unsendMessage,
                    style: const TextStyle(
                      color: DrimColors.danger,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  subtitle: isPending
                      ? null
                      : Text(
                          l10n.unsendSub,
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

  void _showGroupMenuSheet(
    BuildContext context,
    DrimFinish finish,
    List<ChatMessage> imageMessages,
  ) {
    final baseGrp = widget.group!;
    final me = widget.controller.identity;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DrimColors.surfaceRaised,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
      ),
      builder: (_) => ListenableBuilder(
        listenable: widget.controller,
        builder: (ctx, _) {
          final grp =
              widget.controller.findGroup(baseGrp.groupId) ?? baseGrp;
          final isCreator = me != null &&
              grp.creatorId != null &&
              grp.creatorId!.toLowerCase() == me.userId.toLowerCase();
          final l10n = DrimL10n.of(ctx);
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
                      DrimGroupAvatar(
                        groupName: grp.name,
                        members: members
                            .take(2)
                            .map((m) => (
                                  nickname: m.nickname,
                                  avatarBytes: m.avatarBytes,
                                ))
                            .toList(),
                        size: 48,
                        cutoutColor: DrimColors.surfaceRaised,
                        finish: finish,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(grp.name, style: DrimType.title),
                            Text(
                              l10n.groupMembersSummary(
                                members.length,
                                widget.controller.onlineMemberCount(grp.groupId),
                              ),
                              style: DrimType.meta,
                            ),
                          ],
                        ),
                      ),
                      if (isCreator)
                        IconButton(
                          tooltip: l10n.renameGroupTitle,
                          icon: const Icon(
                            Icons.edit_rounded,
                            size: 19,
                            color: DrimColors.inkSecondary,
                          ),
                          onPressed: () => _showRenameGroupDialog(ctx, grp),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Search, Shared Photos & Per-Chat Theme quick tiles
                  Row(
                    children: [
                      Expanded(
                        child: _SheetActionCard(
                          icon: Icons.search_rounded,
                          label: l10n.isThai ? 'ค้นหา' : 'Search',
                          onTap: () {
                            Navigator.of(ctx).pop();
                            _openSearchBar();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _SheetActionCard(
                          icon: Icons.photo_library_outlined,
                          label: l10n.isThai ? 'รูปภาพ' : 'Photos',
                          badgeCount: imageMessages.length,
                          onTap: () {
                            Navigator.of(ctx).pop();
                            _openSharedMediaGallery(context, imageMessages);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _SheetActionCard(
                          icon: Icons.palette_outlined,
                          label: l10n.isThai ? 'ธีมห้อง' : 'Theme',
                          onTap: () {
                            Navigator.of(ctx).pop();
                            showChatThemeSheet(
                              context,
                              controller: widget.controller,
                              conversationId: widget.conversationId,
                              isGroup: true,
                              chatTitle: grp.name,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _buildNotificationSoundCard(
                    context: ctx,
                    finish: finish,
                    l10n: l10n,
                    isGroup: true,
                  ),
                  const SizedBox(height: 10),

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
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        color: DrimColors.surface,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.qr_code_2_rounded,
                              size: 20, color: finish.accent),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              l10n.groupQrShortcut,
                              style: const TextStyle(
                                fontSize: 15,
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

                  Text(
                    l10n.groupMembersTitle,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (members.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        l10n.groupNoOtherMembers,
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
                            DrimAvatar(
                              label: m.nickname,
                              avatarBytes: m.avatarBytes,
                              size: 40,
                              showOnlineDot: online,
                              onlineDotCutout: DrimColors.surfaceRaised,
                              finish: finish,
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
                                              ? '${m.nickname} (${l10n.you})'
                                              : m.nickname,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w500,
                                            color: DrimColors.inkPrimary,
                                          ),
                                        ),
                                      ),
                                      if (isOwner) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 7,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: finish.accentMuted,
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            l10n.groupOwnerBadge,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: finish.accent,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  Text(
                                    online ? l10n.online : l10n.offline,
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
                            if (isCreator && !isSelf)
                              TextButton(
                                onPressed: () =>
                                    _confirmRemoveMember(ctx, grp, m),
                                child: Text(
                                  l10n.removeMemberAction,
                                  style: const TextStyle(
                                    color: DrimColors.inkSecondary,
                                  ),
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
                      isCreator ? l10n.disbandGroup : l10n.leaveGroup,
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

  Future<void> _confirmRemoveMember(
    BuildContext context,
    GroupRoom grp,
    GroupMember member,
  ) async {
    final l10n = DrimL10n.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DrimColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
        ),
        title: Text(
          l10n.removeMemberTitle(member.nickname),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        content: Text(l10n.removeMemberBody, style: DrimType.meta),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              l10n.cancel,
              style: const TextStyle(color: DrimColors.inkSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              l10n.removeMemberAction,
              style: const TextStyle(
                color: DrimColors.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final needRescan =
        await widget.controller.removeGroupMember(grp.groupId, member.userId);
    if (needRescan.isEmpty || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DrimColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
        ),
        content: Text(
          l10n.membersMustRescan(needRescan.join(', ')),
          style: DrimType.meta,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.ok),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmGroupExit(
    BuildContext context,
    GroupRoom grp, {
    required bool isCreator,
  }) async {
    final l10n = DrimL10n.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DrimColors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DrimTokens.radiusCard),
        ),
        title: Text(
          isCreator
              ? l10n.disbandGroupConfirmTitle(grp.name)
              : l10n.leaveGroupConfirmTitle(grp.name),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        content: Text(
          isCreator
              ? l10n.disbandGroupConfirmBody
              : l10n.leaveGroupConfirmBody,
          style: DrimType.meta,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              l10n.cancel,
              style: const TextStyle(color: DrimColors.inkSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              isCreator ? l10n.disbandAction : l10n.leaveAction,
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

  void _showDetailsSheet(
    BuildContext context,
    DrimFinish finish,
    List<ChatMessage> imageMessages,
  ) {
    final l10n = DrimL10n.of(context);
    final livePeer = widget.peer != null
        ? (widget.controller.findContact(widget.peer!.userId) ?? widget.peer!)
        : null;
    final online = livePeer != null &&
        widget.controller.nearbyStatusFor(livePeer.userId) != null;
    final peerName = livePeer?.nickname ?? widget.displayName;
    final peerFrame = DrimAvatarFrame.fromId(livePeer?.avatarFrameId);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DrimColors.surfaceRaised,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
      ),
      builder: (_) => ListenableBuilder(
        listenable: widget.controller,
        builder: (ctx, _) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 18),
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(42),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              // Centered profile hero (iOS / Instagram DM style)
              Center(
                child: Padding(
                  padding: EdgeInsets.all(peerFrame.overflowAt(64)),
                  child: DrimAvatar(
                    label: peerName,
                    avatarBytes: livePeer?.avatarBytes,
                    size: 64,
                    showOnlineDot: online,
                    onlineDotCutout: DrimColors.surfaceRaised,
                    finish: finish,
                    frame: peerFrame,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      peerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: DrimColors.inkPrimary,
                      ),
                    ),
                  ),
                  if (livePeer != null && livePeer.isMutual) ...[
                    const SizedBox(width: 7),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: DrimColors.signalLive.withAlpha(28),
                        borderRadius:
                            BorderRadius.circular(DrimTokens.radiusPill),
                        border: Border.all(
                          color: DrimColors.signalLive.withAlpha(65),
                          width: 0.7,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.verified_rounded,
                            size: 12.5,
                            color: DrimColors.signalLive,
                          ),
                          const SizedBox(width: 3.5),
                          Text(
                            l10n.mutualBadgeShort,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: DrimColors.signalLive,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              if (livePeer != null) ...[
                const SizedBox(height: 4),
                Text(
                  '${online ? l10n.online : l10n.offline} · ${livePeer.isMutual ? l10n.mutualVerified : l10n.waitingTheirScan}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: online ? DrimColors.signalLive : DrimColors.inkMuted,
                  ),
                ),
              ],
              const SizedBox(height: 20),
              // Balanced 4-tile vertical quick actions (zero text truncation)
              Row(
                children: [
                  Expanded(
                    child: _SheetActionCard(
                      icon: Icons.search_rounded,
                      label: l10n.isThai ? 'ค้นหา' : 'Search',
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _openSearchBar();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _SheetActionCard(
                      icon: Icons.photo_library_outlined,
                      label: l10n.isThai ? 'รูปภาพ' : 'Photos',
                      badgeCount: imageMessages.length,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _openSharedMediaGallery(context, imageMessages);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _SheetActionCard(
                      icon: Icons.palette_outlined,
                      label: l10n.isThai ? 'ธีมห้อง' : 'Theme',
                      onTap: () {
                        Navigator.of(ctx).pop();
                        showChatThemeSheet(
                          context,
                          controller: widget.controller,
                          conversationId: widget.conversationId,
                          isGroup: false,
                          chatTitle: peerName,
                        );
                      },
                    ),
                  ),
                  if (livePeer != null) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SheetActionCard(
                        icon: Icons.bolt_rounded,
                        iconColor: finish.accent,
                        label: l10n.nudgeAction,
                        onTap: () async {
                          Navigator.of(ctx).pop();
                          HapticFeedback.heavyImpact();
                          await widget.controller.sendNudge(livePeer);
                        },
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              _buildNotificationSoundCard(
                context: ctx,
                finish: finish,
                l10n: l10n,
                isGroup: false,
              ),
              if (livePeer != null) ...[
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: () async {
                    HapticFeedback.selectionClick();
                    final confirm = await showDialog<bool>(
                      context: ctx,
                      builder: (dCtx) => AlertDialog(
                        backgroundColor: DrimColors.surfaceRaised,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(DrimTokens.radiusCard),
                        ),
                        title: Row(
                          children: [
                            const Icon(
                              Icons.block_rounded,
                              size: 20,
                              color: DrimColors.danger,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                l10n.blockConfirmTitle(livePeer.nickname),
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                  color: DrimColors.inkPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        content: Text(
                          l10n.blockConfirmBody,
                          style: const TextStyle(
                            fontSize: 14,
                            height: 1.45,
                            color: DrimColors.inkSecondary,
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(dCtx).pop(false),
                            child: Text(
                              l10n.cancel,
                              style: const TextStyle(
                                color: DrimColors.inkSecondary,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(dCtx).pop(true),
                            child: Text(
                              l10n.isThai ? 'ยืนยันบล็อก' : 'Block',
                              style: const TextStyle(
                                color: DrimColors.danger,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                    if (confirm != true) return;
                    if (ctx.mounted) {
                      Navigator.of(ctx).pop();
                    }
                    HapticFeedback.mediumImpact();
                    await widget.controller.blockPeer(livePeer.userId);
                    if (context.mounted) {
                      Navigator.of(context).pop();
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: DrimColors.danger.withAlpha(20),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: DrimColors.danger.withAlpha(52),
                        width: 0.75,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.block_rounded,
                          size: 18,
                          color: DrimColors.danger,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          l10n.blockUser,
                          style: const TextStyle(
                            fontSize: 15,
                            color: DrimColors.danger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildNotificationSoundCard({
    required BuildContext context,
    required DrimFinish finish,
    required DrimL10n l10n,
    required bool isGroup,
  }) {
    final current = widget.controller.notificationSoundFor(
      widget.conversationId,
      isGroup: isGroup,
    );
    final isSilent = current == DrimNotificationSound.silent;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        _showNotificationSoundPicker(
          context: context,
          finish: finish,
          isGroup: isGroup,
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: DrimColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: Colors.white.withAlpha(14),
            width: 0.7,
          ),
        ),
        child: Row(
          children: [
            Icon(
              isSilent
                  ? Icons.notifications_off_outlined
                  : Icons.notifications_active_outlined,
              size: 19,
              color: isSilent ? DrimColors.inkMuted : finish.accent,
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                l10n.notificationSoundTitle,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: DrimColors.inkPrimary,
                ),
              ),
            ),
            Text(
              current.label(isThai: l10n.isThai),
              style: const TextStyle(
                fontSize: 13,
                color: DrimColors.inkSecondary,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: DrimColors.inkMuted,
            ),
          ],
        ),
      ),
    );
  }

  void _showNotificationSoundPicker({
    required BuildContext context,
    required DrimFinish finish,
    required bool isGroup,
  }) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: DrimColors.surfaceRaised,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(DrimTokens.radiusPanel)),
      ),
      builder: (_) => ListenableBuilder(
        listenable: widget.controller,
        builder: (ctx, _) {
          final l10n = DrimL10n.of(ctx);
          final selected = widget.controller.notificationSoundFor(
            widget.conversationId,
            isGroup: isGroup,
          );
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.65,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: Colors.white.withAlpha(42),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Text(
                      l10n.notificationSoundTitle,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: DrimColors.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      l10n.notificationSoundSub,
                      style: const TextStyle(
                        fontSize: 12,
                        color: DrimColors.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final sound in DrimNotificationSound.values)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                sound == DrimNotificationSound.silent
                                    ? Icons.notifications_off_outlined
                                    : Icons.music_note_rounded,
                                size: 20,
                                color: selected == sound
                                    ? finish.accent
                                    : DrimColors.inkSecondary,
                              ),
                              title: Text(
                                sound.label(isThai: l10n.isThai),
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: selected == sound
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: DrimColors.inkPrimary,
                                ),
                              ),
                              trailing: selected == sound
                                  ? Icon(
                                      Icons.check_rounded,
                                      color: finish.accent,
                                      size: 20,
                                    )
                                  : null,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                widget.controller.setNotificationSound(
                                  conversationId: widget.conversationId,
                                  isGroup: isGroup,
                                  sound: sound,
                                );
                                widget.controller
                                    .previewNotificationSound(sound);
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Determines whether a date divider (different calendar day) or time gap label (>=15 min)
  /// should appear above [current].
  _SeparatorInfo? _computeTimeSeparator({
    required DateTime? previous,
    required DateTime current,
    required DrimL10n l10n,
  }) {
    final now = DateTime.now();
    if (previous == null) {
      return _SeparatorInfo(
        label: ChatScreen.formatTimeSeparatorLabel(
          current,
          now: now,
          isNewDay: true,
          l10n: l10n,
        ),
        isNewDay: !_isSameDay(current, now),
      );
    }

    if (!_isSameDay(previous, current)) {
      return _SeparatorInfo(
        label: ChatScreen.formatTimeSeparatorLabel(
          current,
          now: now,
          isNewDay: true,
          l10n: l10n,
        ),
        isNewDay: true,
      );
    }

    if (current.difference(previous).inMinutes >= 15) {
      return _SeparatorInfo(
        label: ChatScreen.formatTimeSeparatorLabel(
          current,
          now: now,
          isNewDay: false,
          l10n: l10n,
        ),
        isNewDay: false,
      );
    }

    return null;
  }

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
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
    return Padding(
      padding: EdgeInsets.only(
        top: info.isNewDay ? 16 : 12,
        bottom: info.isNewDay ? 14 : 10,
      ),
      child: Center(
        child: Text(
          info.label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: info.isNewDay ? DrimColors.inkSecondary : DrimColors.inkMuted,
            fontFeatures: DrimType.tabular,
            shadows: const [
              Shadow(color: Color(0x88000000), blurRadius: 6),
            ],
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

enum _MsgDragMode { undecided, reply, timestamp }

enum _BodyDragMode { undecided, timestamp, popBack }

/// Horizontal drag recognizer that ignores pointers starting inside the iOS
/// left-edge back-swipe zone (`dx <= leftEdgeExclusion`), allowing native
/// `CupertinoPageRoute` interactive pop gestures to win 100% of the time.
class _EdgeSafeHorizontalDragRecognizer
    extends HorizontalDragGestureRecognizer {
  final double leftEdgeExclusion;

  _EdgeSafeHorizontalDragRecognizer({this.leftEdgeExclusion = 48.0});

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (event.position.dx <= leftEdgeExclusion) {
      return;
    }
    super.addAllowedPointer(event);
  }
}

/// Wraps each message row so swiping RIGHT triggers IG-style Reply (with elastic icon feedback)
/// while swiping LEFT forwards cleanly to the parent's timestamp-reveal gesture.
class _SwipeableMessageItem extends StatefulWidget {
  final bool canReply;
  final bool reduceMotion;
  final VoidCallback onSwipeReply;
  final GestureDragStartCallback onTimestampDragStart;
  final GestureDragUpdateCallback onTimestampDragUpdate;
  final VoidCallback onTimestampDragEnd;
  final Widget child;

  const _SwipeableMessageItem({
    required this.canReply,
    required this.reduceMotion,
    required this.onSwipeReply,
    required this.onTimestampDragStart,
    required this.onTimestampDragUpdate,
    required this.onTimestampDragEnd,
    required this.child,
  });

  @override
  State<_SwipeableMessageItem> createState() => _SwipeableMessageItemState();
}

class _SwipeableMessageItemState extends State<_SwipeableMessageItem>
    with SingleTickerProviderStateMixin {
  static const double _replyTrigger = 46.0;
  static const double _maxReplyShift = 64.0;

  late final AnimationController _snapBackCtrl;
  _MsgDragMode _mode = _MsgDragMode.undecided;
  double _replyAccum = 0.0;
  double _replyOffset = 0.0;
  double _snapStart = 0.0;
  bool _crossedHaptic = false;

  @override
  void initState() {
    super.initState();
    _snapBackCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 190),
    )..addListener(() {
        final t = DrimTokens.curveOut.transform(_snapBackCtrl.value);
        setState(() {
          _replyOffset = _snapStart * (1.0 - t);
        });
      });
  }

  @override
  void dispose() {
    _snapBackCtrl.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails details) {
    _snapBackCtrl.stop();
    _mode = _MsgDragMode.undecided;
    _replyAccum = _replyOffset;
    _crossedHaptic = false;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_mode == _MsgDragMode.undecided) {
      if (details.delta.dx > 0.5 && widget.canReply) {
        _mode = _MsgDragMode.reply;
      } else if (details.delta.dx < -0.5) {
        _mode = _MsgDragMode.timestamp;
        widget.onTimestampDragStart(
          DragStartDetails(
            globalPosition: details.globalPosition,
            localPosition: details.localPosition,
          ),
        );
      } else {
        return;
      }
    }

    if (_mode == _MsgDragMode.timestamp) {
      widget.onTimestampDragUpdate(details);
      return;
    }

    _replyAccum = (_replyAccum + details.delta.dx).clamp(0.0, 140.0);
    final damped =
        (_maxReplyShift * (1.0 - math.exp(-_replyAccum / 52.0))).clamp(
      0.0,
      _maxReplyShift,
    );
    if (damped >= _replyTrigger && !_crossedHaptic) {
      _crossedHaptic = true;
      HapticFeedback.mediumImpact();
    } else if (damped < _replyTrigger - 6 && _crossedHaptic) {
      _crossedHaptic = false;
    }
    setState(() => _replyOffset = damped);
  }

  void _onDragEnd([DragEndDetails? _]) {
    if (_mode == _MsgDragMode.timestamp) {
      _mode = _MsgDragMode.undecided;
      widget.onTimestampDragEnd();
      return;
    }
    if (_mode == _MsgDragMode.reply) {
      final triggered = _replyOffset >= _replyTrigger;
      _mode = _MsgDragMode.undecided;
      if (triggered) {
        widget.onSwipeReply();
      }
      if (widget.reduceMotion || _replyOffset <= 0.5) {
        setState(() => _replyOffset = 0.0);
      } else {
        _snapStart = _replyOffset;
        _snapBackCtrl.forward(from: 0);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_replyOffset / _replyTrigger).clamp(0.0, 1.0);
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: <Type, GestureRecognizerFactory>{
        _EdgeSafeHorizontalDragRecognizer:
            GestureRecognizerFactoryWithHandlers<
                _EdgeSafeHorizontalDragRecognizer>(
          () => _EdgeSafeHorizontalDragRecognizer(leftEdgeExclusion: 32.0),
          (instance) {
            instance
              ..onStart = _onDragStart
              ..onUpdate = _onDragUpdate
              ..onEnd = _onDragEnd
              ..onCancel = () => _onDragEnd();
          },
        ),
      },
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.centerLeft,
        children: [
          if (_replyOffset > 2)
            Positioned(
              left: 4,
              child: Opacity(
                opacity: progress,
                child: Transform.scale(
                  scale: 0.65 + (0.35 * progress),
                  child: Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: progress >= 1.0
                          ? DrimColors.surfaceHover
                          : DrimColors.surface,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.reply_rounded,
                      size: 17,
                      color: progress >= 1.0
                          ? DrimColors.inkPrimary
                          : DrimColors.inkSecondary,
                    ),
                  ),
                ),
              ),
            ),
          Transform.translate(
            offset: Offset(_replyOffset, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

class _ComposerReplyBar extends StatelessWidget {
  final String title;
  final String preview;
  final ImageProvider? thumbnailProvider;
  final Color accent;
  final double gutter;
  final VoidCallback onCancel;

  const _ComposerReplyBar({
    required this.title,
    required this.preview,
    this.thumbnailProvider,
    required this.accent,
    required this.gutter,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(gutter, 8, gutter - 6, 4),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: DrimColors.hairline, width: 0.7)),
      ),
      child: Row(
        children: [
          Container(
            width: 2.5,
            height: 36,
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          if (thumbnailProvider != null) ...[
            const SizedBox(width: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image(
                image: thumbnailProvider!,
                width: 36,
                height: 36,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              ),
            ),
          ],
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: DrimColors.inkPrimary,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  preview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    color: DrimColors.inkMuted,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onCancel,
            visualDensity: VisualDensity.compact,
            icon: const Icon(
              Icons.close_rounded,
              size: 19,
              color: DrimColors.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SwipeRevealMessageRow extends StatelessWidget {
  final ChatMessage message;
  final DrimFinish finish;
  final DrimL10n l10n;
  final String? myNickname;
  final String peerFallbackName;
  final bool highlighted;
  final ImageProvider? imageProvider;
  final ImageProvider? replyImageProvider;
  final bool showIncomingAvatar;
  final String? incomingAvatarLabel;
  final Uint8List? incomingAvatarBytes;
  final bool dropAvatar;
  final List<MessageReaction> reactions;
  final VoidCallback? onDoubleTapHeart;
  final ValueChanged<String>? onTapReactionEmoji;
  final ValueChanged<String>? onSosQuickReply;
  final bool canSwipeReplySelf;
  final bool canSwipeReplyIncoming;
  final bool reduceMotion;
  final VoidCallback? onSwipeReplySelf;
  final VoidCallback? onSwipeReplyIncoming;
  final GestureDragStartCallback? onTimestampDragStart;
  final GestureDragUpdateCallback? onTimestampDragUpdate;
  final VoidCallback? onTimestampDragEnd;
  final GestureDragStartCallback? onPopDragStart;
  final GestureDragUpdateCallback? onPopDragUpdate;
  final GestureDragEndCallback? onPopDragEnd;
  final double revealOffset;
  final double maxRevealWidth;
  final bool groupedWithPrev;
  final bool tightBottom;
  final bool showGroupAuthor;
  final bool isLatestOutgoing;
  final int groupReadCount;
  final ({int reached, int total})? groupReach;

  /// Replies to this message when it is an SOS.
  final List<ChatMessage>? sosReplies;
  final ValueChanged<String>? onTapReplyQuote;
  final VoidCallback? onTapImage;
  final bool isPlayingVoice;
  final VoidCallback? onToggleVoice;
  final VoidCallback? onLongPress;
  final VoidCallback? onCancelPending;
  final VoidCallback? onRetry;

  const _SwipeRevealMessageRow({
    required this.message,
    required this.finish,
    required this.l10n,
    this.myNickname,
    required this.peerFallbackName,
    this.highlighted = false,
    this.imageProvider,
    this.replyImageProvider,
    this.showIncomingAvatar = false,
    this.incomingAvatarLabel,
    this.incomingAvatarBytes,
    this.dropAvatar = false,
    this.reactions = const [],
    this.onDoubleTapHeart,
    this.onTapReactionEmoji,
    this.onSosQuickReply,
    this.canSwipeReplySelf = false,
    this.canSwipeReplyIncoming = false,
    this.reduceMotion = false,
    this.onSwipeReplySelf,
    this.onSwipeReplyIncoming,
    this.onTimestampDragStart,
    this.onTimestampDragUpdate,
    this.onTimestampDragEnd,
    this.onPopDragStart,
    this.onPopDragUpdate,
    this.onPopDragEnd,
    required this.revealOffset,
    required this.maxRevealWidth,
    required this.groupedWithPrev,
    required this.tightBottom,
    required this.showGroupAuthor,
    required this.isLatestOutgoing,
    this.groupReadCount = 0,
    this.groupReach,
    this.sosReplies,
    this.onTapReplyQuote,
    this.onTapImage,
    this.isPlayingVoice = false,
    this.onToggleVoice,
    this.onLongPress,
    this.onCancelPending,
    this.onRetry,
  });

  String _replyHeaderLabel() {
    final targetName = (message.replyToSenderName ?? '').trim();
    final myName = (myNickname ?? '').trim();
    final isReplyingToMe =
        targetName.isNotEmpty && myName.isNotEmpty && targetName == myName;
    if (message.isOutgoing) {
      if (targetName.isEmpty || isReplyingToMe) return l10n.youReplied;
      return l10n.youRepliedTo(targetName);
    }
    if (isReplyingToMe) return l10n.repliedToYou;
    final sender = (message.senderName ?? peerFallbackName).trim();
    if (targetName.isEmpty) return l10n.replyAction;
    return l10n.repliedTo(sender, targetName);
  }

  @override
  Widget build(BuildContext context) {
    final isMe = message.isOutgoing;
    final hh = message.createdAt.hour.toString().padLeft(2, '0');
    final mm = message.createdAt.minute.toString().padLeft(2, '0');
    final timeOpacity = (revealOffset / 42.0).clamp(0.0, 1.0);

    // Outgoing bubbles slide left by full revealOffset; incoming bubbles shift gently
    final bubbleShift = isMe ? -revealOffset : -(revealOffset * 0.35);

    final statusNote = _subtleDeliveryCaption();
    final hasReply = message.replyToMsgId != null &&
        message.replyToMsgId!.isNotEmpty &&
        message.status != ChatMessageStatus.recalled;
    const double avatarGap = 8;
    const double incomingLane = 28 + avatarGap;

    Widget bubbleCore = _DoubleTapHeartWrapper(
      onDoubleTap: onDoubleTapHeart,
      onLongPress: onLongPress,
      reduceMotion: reduceMotion,
      child: _CleanBubbleBody(
        message: message,
        finish: finish,
        reduceMotion: reduceMotion,
        l10n: l10n,
        imageProvider: imageProvider,
        groupedWithPrev: hasReply ? false : groupedWithPrev,
        groupedWithNext: tightBottom,
        onTapImage: onTapImage,
        isPlayingVoice: isPlayingVoice,
        onToggleVoice: onToggleVoice,
        onSosQuickReply: onSosQuickReply,
        sosReplies: sosReplies ?? const [],
        onRetry: onRetry,
      ),
    );

    if (reactions.isNotEmpty && message.status != ChatMessageStatus.recalled) {
      final counts = <String, int>{};
      for (final r in reactions) {
        counts[r.emoji] = (counts[r.emoji] ?? 0) + 1;
      }
      final reactionPill = Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: DrimColors.surfaceHover,
          borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
          border: Border.all(color: DrimColors.canvas, width: 1.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in counts.entries)
              GestureDetector(
                onTap: onTapReactionEmoji != null
                    ? () => onTapReactionEmoji!(entry.key)
                    : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        entry.key,
                        style: const TextStyle(fontSize: 13, height: 1.05),
                      ),
                      if (entry.value > 1) ...[
                        const SizedBox(width: 2),
                        Text(
                          '${entry.value}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: DrimColors.inkSecondary,
                            fontFeatures: DrimType.tabular,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
      bubbleCore = Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            bubbleCore,
            Positioned(
              right: isMe ? 10 : null,
              left: isMe ? null : 10,
              bottom: -12,
              child: reactionPill,
            ),
          ],
        ),
      );
    }

    if (isMe && canSwipeReplySelf && onSwipeReplySelf != null) {
      bubbleCore = _OutgoingBubbleSwipeReply(
        reduceMotion: reduceMotion,
        onSwipeReply: onSwipeReplySelf!,
        onPopDragStart: onPopDragStart,
        onPopDragUpdate: onPopDragUpdate,
        onPopDragEnd: onPopDragEnd,
        child: bubbleCore,
      );
    } else if (!isMe && canSwipeReplyIncoming && onSwipeReplyIncoming != null) {
      bubbleCore = _SwipeableMessageItem(
        canReply: true,
        reduceMotion: reduceMotion,
        onSwipeReply: onSwipeReplyIncoming!,
        onTimestampDragStart: onTimestampDragStart ?? (_) {},
        onTimestampDragUpdate: onTimestampDragUpdate ?? (_) {},
        onTimestampDragEnd: onTimestampDragEnd ?? () {},
        child: bubbleCore,
      );
    }

    final Widget alignedBubble = isMe
        ? bubbleCore
        : Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(
                width: 28,
                height: 28,
                child: showIncomingAvatar
                    ? DrimAvatarDrop(
                        animate: dropAvatar,
                        child: DrimAvatar(
                          label: incomingAvatarLabel ?? peerFallbackName,
                          avatarBytes: incomingAvatarBytes,
                          size: 28,
                          finish: finish,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: avatarGap),
              Flexible(child: bubbleCore),
            ],
          );

    final hasReactions =
        reactions.isNotEmpty && message.status != ChatMessageStatus.recalled;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      margin: EdgeInsets.only(
        bottom: statusNote != null ? 10 : (tightBottom ? 3 : 10),
      ),
      padding: highlighted
          ? const EdgeInsets.symmetric(vertical: 3, horizontal: 2)
          : EdgeInsets.zero,
      decoration: highlighted
          ? BoxDecoration(
              color: Colors.white.withAlpha(18),
              borderRadius: BorderRadius.circular(20),
            )
          : null,
      child: Column(
        crossAxisAlignment:
            isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (showGroupAuthor && message.senderName != null && !hasReply)
            Padding(
              padding: EdgeInsets.only(left: incomingLane + 10, bottom: 3),
              child: Text(
                message.senderName!,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: DrimColors.inkMuted,
                ),
              ),
            ),
          if (hasReply)
            Transform.translate(
              offset: Offset(bubbleShift, 0),
              child: Padding(
                padding: EdgeInsets.only(
                  left: isMe ? 0 : incomingLane + 2,
                  right: isMe ? 6 : 0,
                  bottom: 4,
                ),
                child: Column(
                  crossAxisAlignment:
                      isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: EdgeInsets.only(
                        left: isMe ? 0 : 8,
                        right: isMe ? 8 : 0,
                        bottom: 4,
                      ),
                      child: Text(
                        _replyHeaderLabel(),
                        style: const TextStyle(
                          fontSize: 12,
                          color: DrimColors.inkMuted,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: onTapReplyQuote != null
                          ? () => onTapReplyQuote!(message.replyToMsgId!)
                          : null,
                      child: replyImageProvider != null
                          ? IntrinsicHeight(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (!isMe) ...[
                                    Container(
                                      width: 3,
                                      decoration: BoxDecoration(
                                        color: Colors.white.withAlpha(65),
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(16),
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        minWidth: 68,
                                        minHeight: 68,
                                        maxWidth: 112,
                                        maxHeight: 152,
                                      ),
                                      child: Stack(
                                        fit: StackFit.passthrough,
                                        children: [
                                          Image(
                                            image: replyImageProvider!,
                                            fit: BoxFit.cover,
                                            gaplessPlayback: true,
                                          ),
                                          Positioned.fill(
                                            child: ColoredBox(
                                              color:
                                                  Colors.black.withAlpha(78),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (isMe) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      width: 3,
                                      decoration: BoxDecoration(
                                        color: Colors.white.withAlpha(65),
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                if (!isMe) ...[
                                  Container(
                                    width: 2.5,
                                    height: 26,
                                    decoration: BoxDecoration(
                                      color: Colors.white.withAlpha(55),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth:
                                        MediaQuery.sizeOf(context).width * 0.60,
                                  ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: DrimColors.surfaceRaised,
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: Text(
                                      (message.replyToPreview ?? '').isNotEmpty
                                          ? message.replyToPreview!
                                          : l10n.previewEmptyChat,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: DrimColors.inkSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                                if (isMe) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    width: 2.5,
                                    height: 26,
                                    decoration: BoxDecoration(
                                      color: Colors.white.withAlpha(55),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                    ),
                  ],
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
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: DrimColors.inkMuted,
                            fontFeatures: DrimType.tabular,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // Clean timestamp-free bubble with organic grouped corners & last-in-group avatar
              Align(
                alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                child: Transform.translate(
                  offset: Offset(bubbleShift, 0),
                  child: alignedBubble,
                ),
              ),
            ],
          ),
          if (statusNote != null)
            Padding(
              padding: EdgeInsets.only(
                top: hasReactions ? 6 : 5,
                right: 6,
                bottom: 2,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _statusIcon(),
                    size: 12.5,
                    color: _statusColor(),
                  ),
                  const SizedBox(width: 4),
                  GestureDetector(
                    onTap: onRetry,
                    child: Text(
                      statusNote,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.2,
                        fontWeight: (message.status ==
                                    ChatMessageStatus.delivered ||
                                message.status == ChatMessageStatus.read ||
                                message.status == ChatMessageStatus.queued)
                            ? FontWeight.w500
                            : FontWeight.w400,
                        color: _statusColor(),
                      ),
                    ),
                  ),
                  if (onCancelPending != null) ...[
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: onCancelPending,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: DrimColors.danger.withAlpha(28),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          l10n.cancelShort,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: DrimColors.danger,
                          ),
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

  Color _statusColor() {
    return switch (message.status) {
      ChatMessageStatus.failed => DrimColors.danger,
      ChatMessageStatus.queued => DrimColors.warning,
      ChatMessageStatus.delivered ||
      ChatMessageStatus.read =>
        DrimColors.signalLive,
      ChatMessageStatus.sent => DrimColors.inkSecondary,
      _ => DrimColors.inkMuted,
    };
  }

  IconData _statusIcon() {
    return switch (message.status) {
      ChatMessageStatus.sending => Icons.north_east_rounded,
      ChatMessageStatus.queued => Icons.schedule_rounded,
      ChatMessageStatus.failed => Icons.error_outline_rounded,
      ChatMessageStatus.sent => Icons.check_rounded,
      ChatMessageStatus.delivered => Icons.done_rounded,
      ChatMessageStatus.read => Icons.done_all_rounded,
      ChatMessageStatus.recalled => Icons.undo_rounded,
    };
  }

  String? _subtleDeliveryCaption() {
    if (!message.isOutgoing) return null;
    if (message.status == ChatMessageStatus.recalled) return null;
    if (message.status == ChatMessageStatus.sending) return l10n.statusSending;
    if (message.status == ChatMessageStatus.queued) return l10n.statusQueued;
    if (message.status == ChatMessageStatus.failed) return l10n.statusFailed;
    if (!message.isGroup && message.status == ChatMessageStatus.sent) {
      return l10n.statusSentAwaitingDelivery;
    }
    if (isLatestOutgoing &&
        !message.isGroup &&
        message.status == ChatMessageStatus.read) {
      return l10n.statusRead;
    }
    if (isLatestOutgoing && message.isGroup && groupReadCount > 0) {
      return l10n.statusReadBy(groupReadCount);
    }
    if (isLatestOutgoing && message.status == ChatMessageStatus.delivered) {
      return message.hopCount > 1
          ? l10n.statusDeliveredHops(message.hopCount)
          : l10n.statusDelivered;
    }
    if (message.isGroup && message.status == ChatMessageStatus.sent) {
      final reach = groupReach;
      final fullyReached =
          reach != null && reach.total > 0 && reach.reached >= reach.total;
      if (!fullyReached || isLatestOutgoing) {
        return reach != null && reach.reached > 0
            ? l10n.statusReachedMembers(reach.reached, reach.total)
            : l10n.statusSentGroup;
      }
    }
    return null;
  }
}

class _CleanBubbleBody extends StatelessWidget {
  final ChatMessage message;
  final DrimFinish finish;
  final bool reduceMotion;
  final DrimL10n l10n;
  final ImageProvider? imageProvider;
  final bool groupedWithPrev;
  final bool groupedWithNext;
  final VoidCallback? onTapImage;
  final bool isPlayingVoice;
  final VoidCallback? onToggleVoice;
  final ValueChanged<String>? onSosQuickReply;
  final List<ChatMessage> sosReplies;
  final VoidCallback? onRetry;

  const _CleanBubbleBody({
    required this.message,
    required this.finish,
    this.reduceMotion = false,
    required this.l10n,
    this.imageProvider,
    required this.groupedWithPrev,
    required this.groupedWithNext,
    this.onTapImage,
    this.isPlayingVoice = false,
    this.onToggleVoice,
    this.onSosQuickReply,
    this.sosReplies = const [],
    this.onRetry,
  });

  BorderRadius _bubbleRadius(bool isMe) {
    const outer = Radius.circular(22);
    const inner = Radius.circular(7);
    if (isMe) {
      return BorderRadius.only(
        topLeft: outer,
        bottomLeft: outer,
        topRight: groupedWithPrev ? inner : outer,
        bottomRight: groupedWithNext ? inner : outer,
      );
    }
    return BorderRadius.only(
      topRight: outer,
      bottomRight: outer,
      topLeft: groupedWithPrev ? inner : outer,
      bottomLeft: groupedWithNext ? inner : outer,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMe = message.isOutgoing;
    final radius = _bubbleRadius(isMe);

    if (message.status == ChatMessageStatus.recalled) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: radius,
          border: Border.all(color: DrimColors.hairline),
        ),
        child: Text(
          l10n.previewRecalled,
          style: const TextStyle(
            fontSize: 14,
            fontStyle: FontStyle.italic,
            color: DrimColors.inkMuted,
          ),
        ),
      );
    }

    final isSos = message.kind == RichMessageKind.sos;
    final isPin = message.kind == RichMessageKind.pin;
    final isVoice = message.kind == RichMessageKind.voice;
    final isNudge = message.kind == RichMessageKind.nudge;
    final hasImage =
        message.imageBytes != null && message.imageBytes!.isNotEmpty;

    // Signature Offline Nudge pill (`⚡`)
    if (isNudge) {
      final label = isMe
          ? l10n.nudgeOutgoingLabel
          : l10n.nudgeIncomingLabel(message.senderName ?? '');
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: finish.accentMuted,
          borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
          border: Border.all(color: finish.accent.withAlpha(115), width: 1.0),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bolt_rounded, size: 17, color: finish.accent),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: finish.accent,
              ),
            ),
          ],
        ),
      );
    }

    // Offline Voice Note bubble with animated left-to-right waveform progress
    if (isVoice) {
      return _VoiceNoteBubble(
        durationMs: message.audioDurationMs ?? 1000,
        isOutgoing: isMe,
        isPlaying: isPlayingVoice,
        finish: finish,
        borderRadius: radius,
        onTap: onToggleVoice,
      );
    }

    // Pure photo without text renders edge-to-edge like Instagram DM
    if (hasImage && message.body.isEmpty && !isSos && !isPin) {
      return GestureDetector(
        onTap: onTapImage,
        child: Hero(
          tag: 'img_${message.msgId}',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.66,
                maxHeight: 250,
              ),
              child: Image(
                image: imageProvider ?? MemoryImage(message.imageBytes!),
                fit: BoxFit.cover,
                gaplessPlayback: true,
              ),
            ),
          ),
        ),
      );
    }

    // Stylized Meetup Pin card
    if (isPin) {
      return Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.72,
        ),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: DrimColors.surfaceRaised,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 68,
              width: double.infinity,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: CustomPaint(painter: _MiniMapGridPainter()),
                  ),
                  Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: DrimColors.badgeMeetup,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.place_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    message.spotLabel ?? l10n.spotMeetupFallback,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: DrimColors.inkPrimary,
                    ),
                  ),
                  if (message.body.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      message.body,
                      style: const TextStyle(
                        fontSize: 14,
                        color: DrimColors.inkSecondary,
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

    // Clean crimson SOS card
    if (isSos) {
      final sosResponders = {
        for (final m in sosReplies)
          if (!m.isOutgoing) m.senderName ?? l10n.sosSomeone,
      };
      return Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.74,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF331414),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: DrimColors.danger.withAlpha(110),
            width: 0.9,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: DrimColors.badgeSos,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.warning_amber_rounded,
                    size: 13,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'SOS · ${message.spotLabel ?? l10n.spotEmergencyFallback}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: DrimColors.sosLabel,
                    ),
                  ),
                ),
              ],
            ),
            if (message.body.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(
                message.body,
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.38,
                  color: DrimColors.inkPrimary,
                ),
              ),
            ],
            if (isMe) ...[
              const SizedBox(height: 8),
              Text(
                sosResponders.isEmpty
                    ? l10n.sosNobodyYet
                    : l10n.sosAcknowledgedBy(sosResponders.join(', ')),
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: DrimColors.inkSecondary,
                ),
              ),
            ],
            if (!isMe && onSosQuickReply != null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  if (!sosReplies.any((m) => m.isOutgoing))
                    _SosQuickPill(
                      label: l10n.sosAcknowledge,
                      onTap: () => onSosQuickReply!(l10n.sosAcknowledge),
                    ),
                  _SosQuickPill(
                    label: l10n.sosQuickComing,
                    onTap: () => onSosQuickReply!(l10n.sosQuickComing),
                  ),
                  _SosQuickPill(
                    label: l10n.sosQuickSafe,
                    onTap: () => onSosQuickReply!(l10n.sosQuickSafe),
                  ),
                ],
              ),
            ],
          ],
        ),
      );
    }

    // Borderless organic chat bubble (with optional Spark Shop bubble style & ornaments on outgoing!)
    final maxW = MediaQuery.sizeOf(context).width * 0.74;
    Widget buildInnerContent(Color textColor) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hasImage) ...[
              GestureDetector(
                onTap: onTapImage,
                child: Hero(
                  tag: 'img_${message.msgId}',
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: Image(
                        image: imageProvider ?? MemoryImage(message.imageBytes!),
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
                style: TextStyle(
                  fontSize: 15,
                  height: 1.38,
                  color: textColor,
                ),
              ),
          ],
        );

    // Immutable per-message bubble style:
    // Every message (both yours and your friend's) permanently renders the exact
    // bubble style stamped when it was sent. Switching to a new bubble later only
    // affects NEW messages — earlier messages keep their original look forever!
    final DrimBubbleStyle resolvedStyle =
        DrimBubbleStyle.fromId(message.bubbleStyleId);

    final Widget content = (isMe || resolvedStyle != DrimBubbleStyle.matteClassic)
        ? DrimBubbleDecorator(
            style: resolvedStyle,
            finish: finish,
            borderRadius: radius,
            maxWidth: maxW,
            reduceMotion: reduceMotion,
            builder: buildInnerContent,
          )
        : Container(
            constraints: BoxConstraints(maxWidth: maxW),
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
            decoration: BoxDecoration(
              color: DrimColors.surfaceRaised,
              borderRadius: radius,
              border: Border.all(color: Colors.white.withAlpha(14), width: 0.65),
            ),
            child: buildInnerContent(DrimColors.inkPrimary),
          );

    if (onRetry != null) {
      return GestureDetector(onTap: onRetry, child: content);
    }
    return content;
  }
}

class _SheetActionCard extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String label;
  final int? badgeCount;
  final VoidCallback onTap;

  const _SheetActionCard({
    required this.icon,
    this.iconColor,
    required this.label,
    this.badgeCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final showBadge = badgeCount != null && badgeCount! > 0;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 13),
        decoration: BoxDecoration(
          color: DrimColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: Colors.white.withAlpha(14),
            width: 0.7,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  icon,
                  size: 21,
                  color: iconColor ?? DrimColors.inkPrimary,
                ),
                if (showBadge)
                  Positioned(
                    top: -6,
                    right: -11,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: DrimColors.surfaceHover,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Colors.white.withAlpha(24),
                          width: 0.6,
                        ),
                      ),
                      child: Text(
                        '$badgeCount',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: DrimColors.inkPrimary,
                          fontFeatures: DrimType.tabular,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: DrimColors.inkPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SosQuickPill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _SosQuickPill({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(24),
          borderRadius: BorderRadius.circular(DrimTokens.radiusPill),
          border: Border.all(color: Colors.white.withAlpha(38), width: 0.7),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: DrimColors.inkPrimary,
          ),
        ),
      ),
    );
  }
}

/// Offline Voice Note bubble with animated left-to-right progress across the 11-bar waveform.
class _VoiceNoteBubble extends StatefulWidget {
  final int durationMs;
  final bool isOutgoing;
  final bool isPlaying;
  final DrimFinish finish;
  final BorderRadius borderRadius;
  final VoidCallback? onTap;

  const _VoiceNoteBubble({
    required this.durationMs,
    required this.isOutgoing,
    required this.isPlaying,
    required this.finish,
    required this.borderRadius,
    this.onTap,
  });

  @override
  State<_VoiceNoteBubble> createState() => _VoiceNoteBubbleState();
}

class _VoiceNoteBubbleState extends State<_VoiceNoteBubble> {
  static const List<double> _bars = [
    6.0,
    12.0,
    18.0,
    10.0,
    16.0,
    8.0,
    19.0,
    12.0,
    7.0,
    14.0,
    9.0,
  ];

  Timer? _tickTimer;
  DateTime? _startedAt;
  double _progress = 0.0;

  @override
  void initState() {
    super.initState();
    if (widget.isPlaying) _startTicker();
  }

  @override
  void didUpdateWidget(covariant _VoiceNoteBubble oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !oldWidget.isPlaying) {
      _startTicker();
    } else if (!widget.isPlaying && oldWidget.isPlaying) {
      _stopTicker();
    }
  }

  void _startTicker() {
    _tickTimer?.cancel();
    _startedAt = DateTime.now();
    _progress = 0.0;
    final totalMs = widget.durationMs.clamp(800, 20000);
    _tickTimer = Timer.periodic(const Duration(milliseconds: 70), (_) {
      if (!mounted || !widget.isPlaying || _startedAt == null) return;
      final elapsed = DateTime.now().difference(_startedAt!).inMilliseconds;
      setState(() {
        _progress = (elapsed / totalMs).clamp(0.0, 1.0);
      });
    });
  }

  void _stopTicker() {
    _tickTimer?.cancel();
    _tickTimer = null;
    _startedAt = null;
    if (_progress != 0.0) {
      setState(() => _progress = 0.0);
    }
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final totalSecs = (widget.durationMs / 1000).round().clamp(1, 59);
    final displaySecs = widget.isPlaying
        ? (totalSecs * (1.0 - _progress)).ceil().clamp(0, totalSecs)
        : totalSecs;
    final fg = widget.isOutgoing ? widget.finish.accentInk : DrimColors.inkPrimary;
    final litBars =
        widget.isPlaying ? (_progress * _bars.length).ceil().clamp(1, _bars.length) : 0;

    return GestureDetector(
      onTap: widget.onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: widget.isOutgoing ? widget.finish.accent : DrimColors.surfaceRaised,
          borderRadius: widget.borderRadius,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: fg.withAlpha(32),
                shape: BoxShape.circle,
              ),
              child: Icon(
                widget.isPlaying ? Icons.stop_rounded : Icons.play_arrow_rounded,
                size: 19,
                color: fg,
              ),
            ),
            const SizedBox(width: 9),
            for (var i = 0; i < _bars.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 90),
                width: 2.5,
                height: _bars[i],
                margin: const EdgeInsets.only(right: 2.5),
                decoration: BoxDecoration(
                  color: widget.isPlaying
                      ? fg.withAlpha(i < litBars ? 250 : 95)
                      : fg.withAlpha(165),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            const SizedBox(width: 7),
            Text(
              '0:${displaySecs.toString().padLeft(2, '0')}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fg,
                fontFeatures: DrimType.tabular,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniMapGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF101514),
    );
    final gridPaint = Paint()
      ..color = Colors.white.withAlpha(14)
      ..strokeWidth = 0.8;
    for (double x = 0; x < size.width; x += 22) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y < size.height; y += 22) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _FloatingMenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color badgeColor;
  final Color textColor;
  final VoidCallback onTap;

  const _FloatingMenuRow({
    required this.icon,
    required this.label,
    required this.badgeColor,
    this.textColor = DrimColors.inkPrimary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: badgeColor,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 18, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: textColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatRecordingInline extends StatelessWidget {
  final int seconds;
  final String label;
  final Color accent;
  final Color accentInk;
  final VoidCallback onCancel;
  final VoidCallback onSend;

  const _ChatRecordingInline({
    required this.seconds,
    required this.label,
    required this.accent,
    required this.accentInk,
    required this.onCancel,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            icon: const Icon(
              Icons.close_rounded,
              size: 19,
              color: DrimColors.inkSecondary,
            ),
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
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: DrimColors.inkPrimary,
                fontFeatures: DrimType.tabular,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 5, 5, 5),
            child: GestureDetector(
              onTap: onSend,
              child: Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.arrow_upward_rounded,
                  size: 19,
                  color: accentInk,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Captures leftward drags directly on an outgoing bubble to trigger reply-to-self,
/// while forwarding rightward drags to the chat screen's swipe-back-to-Home gesture.
class _OutgoingBubbleSwipeReply extends StatefulWidget {
  final bool reduceMotion;
  final VoidCallback onSwipeReply;
  final GestureDragStartCallback? onPopDragStart;
  final GestureDragUpdateCallback? onPopDragUpdate;
  final GestureDragEndCallback? onPopDragEnd;
  final Widget child;

  const _OutgoingBubbleSwipeReply({
    required this.reduceMotion,
    required this.onSwipeReply,
    this.onPopDragStart,
    this.onPopDragUpdate,
    this.onPopDragEnd,
    required this.child,
  });

  @override
  State<_OutgoingBubbleSwipeReply> createState() =>
      _OutgoingBubbleSwipeReplyState();
}

class _OutgoingBubbleSwipeReplyState extends State<_OutgoingBubbleSwipeReply>
    with SingleTickerProviderStateMixin {
  static const double _replyTrigger = 46.0;
  static const double _maxShift = 64.0;

  late final AnimationController _snapBackCtrl;
  _MsgDragMode _mode = _MsgDragMode.undecided;
  double _accum = 0.0;
  double _shift = 0.0;
  double _snapStart = 0.0;
  bool _crossedHaptic = false;

  @override
  void initState() {
    super.initState();
    _snapBackCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 190),
    )..addListener(() {
        final t = DrimTokens.curveOut.transform(_snapBackCtrl.value);
        setState(() => _shift = _snapStart * (1.0 - t));
      });
  }

  @override
  void dispose() {
    _snapBackCtrl.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails details) {
    _snapBackCtrl.stop();
    _mode = _MsgDragMode.undecided;
    _accum = _shift;
    _crossedHaptic = false;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_mode == _MsgDragMode.undecided) {
      if (details.delta.dx < -0.5) {
        _mode = _MsgDragMode.reply;
      } else if (details.delta.dx > 0.5 && widget.onPopDragStart != null) {
        _mode = _MsgDragMode.timestamp; // reuse enum slot for forwarded swipe-back
        widget.onPopDragStart!(
          DragStartDetails(
            globalPosition: details.globalPosition,
            localPosition: details.localPosition,
          ),
        );
      } else {
        return;
      }
    }

    if (_mode == _MsgDragMode.timestamp) {
      widget.onPopDragUpdate?.call(details);
      return;
    }

    // Pull left (delta.dx < 0) to reply-to-self
    _accum = (_accum - details.delta.dx).clamp(0.0, 140.0);
    final damped =
        (_maxShift * (1.0 - math.exp(-_accum / 52.0))).clamp(0.0, _maxShift);
    if (damped >= _replyTrigger && !_crossedHaptic) {
      _crossedHaptic = true;
      HapticFeedback.mediumImpact();
    } else if (damped < _replyTrigger - 6 && _crossedHaptic) {
      _crossedHaptic = false;
    }
    setState(() => _shift = damped);
  }

  void _onDragEnd([DragEndDetails? details]) {
    if (_mode == _MsgDragMode.timestamp) {
      _mode = _MsgDragMode.undecided;
      widget.onPopDragEnd?.call(details ?? DragEndDetails());
      return;
    }
    _mode = _MsgDragMode.undecided;
    final triggered = _shift >= _replyTrigger;
    if (triggered) {
      widget.onSwipeReply();
    }
    if (widget.reduceMotion || _shift <= 0.5) {
      setState(() => _shift = 0.0);
    } else {
      _snapStart = _shift;
      _snapBackCtrl.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_shift / _replyTrigger).clamp(0.0, 1.0);
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: <Type, GestureRecognizerFactory>{
        _EdgeSafeHorizontalDragRecognizer:
            GestureRecognizerFactoryWithHandlers<
                _EdgeSafeHorizontalDragRecognizer>(
          () => _EdgeSafeHorizontalDragRecognizer(leftEdgeExclusion: 36.0),
          (instance) {
            instance
              ..onStart = _onDragStart
              ..onUpdate = _onDragUpdate
              ..onEnd = _onDragEnd
              ..onCancel = () => _onDragEnd();
          },
        ),
      },
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.centerRight,
        children: [
          if (_shift > 2)
            Positioned(
              right: 2,
              child: Opacity(
                opacity: progress,
                child: Transform.scale(
                  scale: 0.65 + (0.35 * progress),
                  child: Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: progress >= 1.0
                          ? DrimColors.surfaceHover
                          : DrimColors.surface,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.reply_rounded,
                      size: 17,
                      color: progress >= 1.0
                          ? DrimColors.inkPrimary
                          : DrimColors.inkSecondary,
                    ),
                  ),
                ),
              ),
            ),
          Transform.translate(
            offset: Offset(-_shift, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

/// Wraps a chat bubble so double-tapping triggers a crisp Instagram DM-style
/// floating heart burst right over the bubble while toggling ❤️.
class _DoubleTapHeartWrapper extends StatefulWidget {
  final VoidCallback? onDoubleTap;
  final VoidCallback? onLongPress;
  final bool reduceMotion;
  final Widget child;

  const _DoubleTapHeartWrapper({
    this.onDoubleTap,
    this.onLongPress,
    this.reduceMotion = false,
    required this.child,
  });

  @override
  State<_DoubleTapHeartWrapper> createState() => _DoubleTapHeartWrapperState();
}

class _DoubleTapHeartWrapperState extends State<_DoubleTapHeartWrapper>
    with SingleTickerProviderStateMixin {
  late final AnimationController _heartCtrl;
  bool _showBurst = false;

  @override
  void initState() {
    super.initState();
    _heartCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _showBurst = false);
        }
      });
  }

  @override
  void dispose() {
    _heartCtrl.dispose();
    super.dispose();
  }

  void _handleDoubleTap() {
    final cb = widget.onDoubleTap;
    if (cb == null) return;
    cb();
    if (!widget.reduceMotion && !MediaQuery.disableAnimationsOf(context)) {
      setState(() => _showBurst = true);
      _heartCtrl.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTap: widget.onDoubleTap != null ? _handleDoubleTap : null,
      onLongPress: widget.onLongPress,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          widget.child,
          if (_showBurst)
            IgnorePointer(
              child: AnimatedBuilder(
                animation: _heartCtrl,
                builder: (context, child) {
                  final t = _heartCtrl.value;
                  final scale = t < 0.35
                      ? Curves.easeOutBack.transform((t / 0.35).clamp(0.0, 1.0)) *
                          1.15
                      : 1.15 - ((t - 0.35) / 0.65) * 0.25;
                  final opacity = t < 0.65
                      ? 1.0
                      : (1.0 - ((t - 0.65) / 0.35)).clamp(0.0, 1.0);
                  final dy = -18.0 * Curves.easeOut.transform(t);
                  return Opacity(
                    opacity: opacity,
                    child: Transform.translate(
                      offset: Offset(0, dy),
                      child: Transform.scale(scale: scale, child: child),
                    ),
                  );
                },
                child: const Text(
                  '❤️',
                  style: TextStyle(
                    fontSize: 32,
                    shadows: [
                      Shadow(color: Colors.black54, blurRadius: 12),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// iOS 26 / Instagram DM circular frosted header button (`<`, `(i)`, `...`).
class _FrostedHeaderIconButton extends StatelessWidget {
  final IconData icon;
  final double iconSize;
  final bool reduceTransparency;
  final String tooltip;
  final VoidCallback onTap;

  const _FrostedHeaderIconButton({
    required this.icon,
    required this.iconSize,
    this.reduceTransparency = false,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final pill = Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: reduceTransparency
            ? DrimColors.surfaceRaised
            : Colors.white.withAlpha(22),
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withAlpha(38),
          width: 0.75,
        ),
      ),
      child: Icon(
        icon,
        size: iconSize,
        color: DrimColors.inkPrimary,
      ),
    );
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: reduceTransparency
                ? pill
                : ClipOval(
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                      child: pill,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Progressive frosted blur + smooth vertical fade behind the floating chat header.
///
/// Sits above the scrolling messages/photos and below the transparent [AppBar],
/// so photos and messages melt softly into blur with zero hard cutoff line.
class _ProgressiveChatHeaderVeil extends StatelessWidget {
  final double topInset;
  final Color tintColor;
  final bool reduceTransparency;

  const _ProgressiveChatHeaderVeil({
    required this.topInset,
    required this.tintColor,
    required this.reduceTransparency,
  });

  Widget _blurBand(double height, double sigma) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: height,
      child: ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalHeight = topInset + 34.0;
    return SizedBox(
      height: totalHeight,
      child: Stack(
        children: [
          if (!reduceTransparency) ...[
            _blurBand(topInset + 22.0, 1.5),
            _blurBand(topInset + 8.0, 3.5),
            _blurBand(topInset * 0.90, 7.0),
            _blurBand(topInset * 0.62, 12.0),
          ],
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.36, 0.58, 0.76, 0.90, 1.0],
                  colors: [
                    tintColor.withAlpha(reduceTransparency ? 250 : 238),
                    tintColor.withAlpha(reduceTransparency ? 235 : 204),
                    tintColor.withAlpha(reduceTransparency ? 185 : 148),
                    tintColor.withAlpha(reduceTransparency ? 105 : 76),
                    tintColor.withAlpha(reduceTransparency ? 32 : 22),
                    tintColor.withAlpha(0),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
