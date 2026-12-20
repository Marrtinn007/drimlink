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
  late int _currentIndex;
  bool _chromeVisible = true;
  double _dragY = 0.0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageCtrl = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    setState(() {
      _dragY += details.delta.dy;
    });
  }

  void _onVerticalDragEnd(DragEndDetails details) {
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
                  itemCount: widget.items.length,
                  onPageChanged: (i) => setState(() => _currentIndex = i),
                  itemBuilder: (context, idx) {
                    final p = widget.items[idx];
                    return Center(
                      child: InteractiveViewer(
                        minScale: 1.0,
                        maxScale: 4.0,
                        child: Hero(
                          tag: p.heroTag,
                          child: Image.memory(
                            p.bytes,
                            fit: BoxFit.contain,
                            gaplessPlayback: true,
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
