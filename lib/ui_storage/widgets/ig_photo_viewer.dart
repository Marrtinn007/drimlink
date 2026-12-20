import 'dart:typed_data';
import 'package:drimlink_ble/drimlink_ble.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/drim_l10n.dart';
import '../theme/drim_theme.dart';

class ViewerPhotoItem {
  final String heroTag;
  final Uint8List bytes;
  final String senderName;
  final String timeLabel;
  final String caption;

  const ViewerPhotoItem({
    required this.heroTag,
    required this.bytes,
    required this.senderName,
    required this.timeLabel,
    required this.caption,
  });
}

/// Full-screen Instagram DM style photo viewer:
/// - Immersive black backdrop with Hero zoom transition
/// - Horizontal swipe between all photos in the chat
/// - Pinch-to-zoom & double-tap zoom
/// - Smooth vertical drag-to-dismiss gesture
class IgPhotoViewer extends StatefulWidget {
  final List<ViewerPhotoItem> items;
  final int initialIndex;
  final DrimLinkBle platform;

  const IgPhotoViewer({
    super.key,
    required this.items,
    required this.initialIndex,
    required this.platform,
  });

  static Future<void> open(
    BuildContext context, {
    required List<ViewerPhotoItem> items,
    required int initialIndex,
    required DrimLinkBle platform,
  }) {
    return Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 190),
        pageBuilder: (_, __, ___) => IgPhotoViewer(
          items: items,
          initialIndex: initialIndex.clamp(0, items.length - 1),
          platform: platform,
        ),
        transitionsBuilder: (_, anim, __, child) {
          return FadeTransition(opacity: anim, child: child);
        },
      ),
    );
  }

  @override
  State<IgPhotoViewer> createState() => _IgPhotoViewerState();
}

class _IgPhotoViewerState extends State<IgPhotoViewer> {
  late final PageController _pageCtrl;
  final Map<int, TransformationController> _zoomCtrls = {};
  Offset? _doubleTapLocalPos;
  late int _currentIndex;
  bool _chromeVisible = true;
  double _dragY = 0.0;
  bool _saving = false;

  TransformationController _zoomCtrlFor(int index) =>
      _zoomCtrls.putIfAbsent(index, TransformationController.new);

  bool get _isCurrentZoomed {
    final ctrl = _zoomCtrls[_currentIndex];
    if (ctrl == null) return false;
    return ctrl.value.getMaxScaleOnAxis() > 1.05;
  }

  void _handleDoubleTap(int index) {
    final ctrl = _zoomCtrlFor(index);
    final currentScale = ctrl.value.getMaxScaleOnAxis();
    if (currentScale > 1.05) {
      ctrl.value = Matrix4.identity();
    } else {
      final pos = _doubleTapLocalPos ?? Offset.zero;
      const targetScale = 2.6;
      final dx = -pos.dx * (targetScale - 1.0);
      final dy = -pos.dy * (targetScale - 1.0);
      ctrl.value = Matrix4.identity()
        ..translate(dx, dy)
        ..scale(targetScale);
    }
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageCtrl = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    for (final ctrl in _zoomCtrls.values) {
      ctrl.dispose();
    }
    _zoomCtrls.clear();
    _pageCtrl.dispose();
    super.dispose();
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (_isCurrentZoomed) return;
    setState(() {
      _dragY += details.delta.dy;
    });
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (_isCurrentZoomed) return;
    if (_dragY.abs() > 110 ||
        (details.primaryVelocity != null &&
            details.primaryVelocity!.abs() > 650)) {
      Navigator.of(context).pop();
    } else {
      setState(() => _dragY = 0.0);
    }
  }

  Future<void> _saveCurrent() async {
    if (_saving) return;
    setState(() => _saving = true);
    HapticFeedback.selectionClick();
    final ok = await widget.platform.saveImageToGallery(
      bytes: widget.items[_currentIndex].bytes,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    final l10n = DrimL10n.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? l10n.viewerSaved : l10n.viewerSaveFailed),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.items[_currentIndex];
    final bgAlpha =
        (255 * (1.0 - (_dragY.abs() / 360.0)).clamp(0.18, 1.0)).round();
    final scale = (1.0 - (_dragY.abs() / 900.0)).clamp(0.76, 1.0);

    return Scaffold(
      backgroundColor: Colors.black.withAlpha(bgAlpha),
      body: Stack(
        children: [
          GestureDetector(
            onTap: () => setState(() => _chromeVisible = !_chromeVisible),
            onVerticalDragUpdate: _onVerticalDragUpdate,
            onVerticalDragEnd: _onVerticalDragEnd,
            child: Transform.translate(
              offset: Offset(0, _dragY),
              child: Transform.scale(
                scale: scale,
                child: PageView.builder(
                  controller: _pageCtrl,
                  physics: _isCurrentZoomed
                      ? const NeverScrollableScrollPhysics()
                      : const PageScrollPhysics(),
                  itemCount: widget.items.length,
                  onPageChanged: (i) {
                    setState(() => _currentIndex = i);
                  },
                  itemBuilder: (context, idx) {
                    final p = widget.items[idx];
                    final zoomCtrl = _zoomCtrlFor(idx);
                    return GestureDetector(
                      onDoubleTapDown: (d) =>
                          _doubleTapLocalPos = d.localPosition,
                      onDoubleTap: () => _handleDoubleTap(idx),
                      child: Center(
                        child: InteractiveViewer(
                          transformationController: zoomCtrl,
                          minScale: 1.0,
                          maxScale: 6.0,
                          onInteractionEnd: (_) {
                            if (mounted) setState(() {});
                          },
                          child: Hero(
                            tag: p.heroTag,
                            child: Image.memory(
                              p.bytes,
                              fit: BoxFit.contain,
                              filterQuality: FilterQuality.high,
                              gaplessPlayback: true,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),

          // Translucent top chrome
          if (_chromeVisible && _dragY.abs() < 40)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: EdgeInsets.fromLTRB(
                  8,
                  MediaQuery.paddingOf(context).top + 6,
                  8,
                  10,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withAlpha(185),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.senderName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            widget.items.length > 1
                                ? '${item.timeLabel} · ${_currentIndex + 1}/${widget.items.length}'
                                : item.timeLabel,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white.withAlpha(185),
                              fontFeatures: DrimType.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: DrimL10n.of(context).save,
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(
                              Icons.download_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                      onPressed: _saveCurrent,
                    ),
                  ],
                ),
              ),
            ),

          // Optional bottom caption overlay
          if (_chromeVisible && item.caption.isNotEmpty && _dragY.abs() < 40)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: EdgeInsets.fromLTRB(
                  20,
                  18,
                  20,
                  MediaQuery.paddingOf(context).bottom + 18,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.black.withAlpha(190),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: Text(
                  item.caption,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14.5,
                    color: Colors.white,
                    height: 1.35,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
