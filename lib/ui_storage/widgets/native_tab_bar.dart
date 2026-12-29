import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The system tab bar, which iOS 26 draws as real Liquid Glass.
/// Spans the bottom of the screen like a native one; the glass capsule sits inside it.
class DrimNativeTabBar extends StatefulWidget {
  /// Whether this device draws the system tab bar as Liquid Glass.
  static final bool isSupported =
      !kIsWeb && Platform.isIOS && iosMajor(Platform.operatingSystemVersion) >= 26;

  /// Reads 26 out of "Version 26.2 (Build 23C55)".
  @visibleForTesting
  static int iosMajor(String version) =>
      int.tryParse(RegExp(r'\d+').firstMatch(version)?.group(0) ?? '') ?? 0;

  final int currentIndex;
  final ValueChanged<int> onChanged;
  final bool hasUnread;
  final bool hasNearby;
  final Uint8List? avatarBytes;
  final List<String> labels;

  const DrimNativeTabBar({
    super.key,
    required this.currentIndex,
    required this.onChanged,
    required this.hasUnread,
    required this.hasNearby,
    required this.avatarBytes,
    required this.labels,
  });

  @override
  State<DrimNativeTabBar> createState() => _DrimNativeTabBarState();
}

class _DrimNativeTabBarState extends State<DrimNativeTabBar> {
  // 49 is the system bar without the safe area; 20 matches `headroom` in DrimNativeTabBar.swift.
  static const double _height = 49.0 + 20.0;

  MethodChannel? _channel;

  Map<String, Object?> get _params => {
        'index': widget.currentIndex,
        'hasUnread': widget.hasUnread,
        'hasNearby': widget.hasNearby,
        'avatar': widget.avatarBytes,
        'labels': widget.labels,
      };

  void _onCreated(int id) {
    _channel = MethodChannel('com.drimlink.ble/tab_bar_$id')
      ..setMethodCallHandler((call) async {
        if (call.method == 'select' && mounted) {
          HapticFeedback.selectionClick();
          widget.onChanged(call.arguments as int);
        }
      })
      ..invokeMethod<void>('update', _params);
  }

  @override
  void didUpdateWidget(covariant DrimNativeTabBar old) {
    super.didUpdateWidget(old);
    if (old.currentIndex != widget.currentIndex ||
        old.hasUnread != widget.hasUnread ||
        old.hasNearby != widget.hasNearby ||
        old.avatarBytes != widget.avatarBytes ||
        !listEquals(old.labels, widget.labels)) {
      _channel?.invokeMethod<void>('update', _params);
    }
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _height + MediaQuery.viewPaddingOf(context).bottom,
      child: UiKitView(
        viewType: 'com.drimlink.ble/tab_bar',
        creationParams: _params,
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: _onCreated,
        // Hand touches over at once so dragging the lens feels native.
        gestureRecognizers: const {
          Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
        },
      ),
    );
  }
}
