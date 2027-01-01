import 'package:flutter/cupertino.dart';

/// iOS-native interactive slide route for [ChatScreen].
///
/// Unlike manually shifting `Scaffold` inside an opaque `MaterialPageRoute`
/// (which reveals empty black canvas behind the chat), this route drives the
/// real [CupertinoPageRoute] transition controller so the previous screen
/// (`HomeScreen` / `FriendsScreen`) stays rendered underneath with authentic
/// iOS parallax and edge shadow during both left-edge and full-screen swipe-back.
class DrimChatPageRoute<T> extends CupertinoPageRoute<T> {
  bool _interactivePopActive = false;
  bool _didPopFromGesture = false;

  DrimChatPageRoute({
    required super.builder,
    super.settings,
    super.maintainState = true,
    super.fullscreenDialog = false,
  });

  static DrimChatPageRoute<dynamic>? of(BuildContext context) {
    final route = ModalRoute.of(context);
    return route is DrimChatPageRoute<dynamic> ? route : null;
  }

  /// Whether this route can currently be dragged back interactively.
  bool get canInteractivePop =>
      navigator != null &&
      isCurrent &&
      !isFirst &&
      controller != null &&
      !_didPopFromGesture;

  bool get isInteractivePopActive => _interactivePopActive;

  /// Begins an interactive swipe-back gesture driven by `ChatScreen`.
  bool startInteractivePop() {
    if (!canInteractivePop) return false;
    if (_interactivePopActive) return true;
    final nav = navigator!;
    final ctrl = controller!;
    _interactivePopActive = true;
    ctrl.stop();
    if (!nav.userGestureInProgress) {
      nav.didStartUserGesture();
    }
    return true;
  }

  /// Updates the route transition linearly from screen-space horizontal drag [offsetPx].
  void updateInteractivePopOffset(double offsetPx, double viewportWidth) {
    if (!_interactivePopActive) return;
    final ctrl = controller;
    if (ctrl == null || viewportWidth <= 0) return;
    final nextValue = (1.0 - (offsetPx / viewportWidth)).clamp(0.0, 1.0);
    if ((ctrl.value - nextValue).abs() >= 0.0005) {
      ctrl.value = nextValue;
    }
  }

  /// Finishes the interactive swipe-back. Returns `true` if the route pops.
  bool endInteractivePop({
    required double velocityPxPerSec,
    required double viewportWidth,
  }) {
    if (!_interactivePopActive) return false;
    _interactivePopActive = false;

    final nav = navigator;
    final ctrl = controller;
    if (nav == null || ctrl == null) return false;

    final draggedFraction = (1.0 - ctrl.value).clamp(0.0, 1.0);
    final draggedPx = draggedFraction * (viewportWidth > 0 ? viewportWidth : 390);
    final shouldPop =
        draggedFraction >= 0.24 || draggedPx >= 76.0 || velocityPxPerSec >= 320.0;

    if (!shouldPop) {
      _settleBack(nav, ctrl, draggedFraction);
      return false;
    }

    _didPopFromGesture = true;
    if (isCurrent) {
      nav.pop();
    }
    if (ctrl.isAnimating) {
      final remaining = ctrl.value.clamp(0.0, 1.0);
      final ms = (240 * remaining).round().clamp(90, 240);
      ctrl.animateBack(
        0.0,
        duration: Duration(milliseconds: ms),
        curve: Curves.easeOutCubic,
      );
      _stopUserGestureOnComplete(nav, ctrl);
    } else if (nav.userGestureInProgress) {
      nav.didStopUserGesture();
    }
    return true;
  }

  /// Cancels an active interactive swipe-back and snaps cleanly back to full chat.
  void cancelInteractivePop() {
    if (!_interactivePopActive) return;
    _interactivePopActive = false;
    final nav = navigator;
    final ctrl = controller;
    if (nav == null || ctrl == null) return;
    _settleBack(nav, ctrl, (1.0 - ctrl.value).clamp(0.0, 1.0));
  }

  void _settleBack(
    NavigatorState nav,
    AnimationController ctrl,
    double draggedFraction,
  ) {
    if (ctrl.value >= 1.0) {
      if (nav.userGestureInProgress) {
        nav.didStopUserGesture();
      }
      return;
    }
    final ms = (220 * draggedFraction).round().clamp(85, 220);
    ctrl.animateTo(
      1.0,
      duration: Duration(milliseconds: ms),
      curve: Curves.easeOutCubic,
    );
    _stopUserGestureOnComplete(nav, ctrl);
  }

  void _stopUserGestureOnComplete(NavigatorState nav, AnimationController ctrl) {
    late AnimationStatusListener listener;
    listener = (AnimationStatus status) {
      if (status == AnimationStatus.completed ||
          status == AnimationStatus.dismissed) {
        ctrl.removeStatusListener(listener);
        if (nav.userGestureInProgress) {
          nav.didStopUserGesture();
        }
      }
    };
    ctrl.addStatusListener(listener);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Use CupertinoPageTransition directly (without attaching the built-in
    // 20px edge back-gesture detector) so ChatScreen's full-screen swipe-back
    // and swipe-to-reply / swipe-to-reveal timestamps never fight in the arena.
    return CupertinoPageTransition(
      primaryRouteAnimation: animation,
      secondaryRouteAnimation: secondaryAnimation,
      linearTransition: navigator?.userGestureInProgress ?? false,
      child: child,
    );
  }

  @override
  void dispose() {
    if (_interactivePopActive) {
      _interactivePopActive = false;
      final nav = navigator;
      if (nav != null && nav.userGestureInProgress) {
        nav.didStopUserGesture();
      }
    }
    super.dispose();
  }
}
