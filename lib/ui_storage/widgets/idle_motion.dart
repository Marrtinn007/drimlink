import 'dart:async';

import 'package:flutter/foundation.dart';

/// Decorative loops repaint the whole screen many times a second. They freeze when nobody
/// has touched the screen for a while and go on from the same frame at the next touch.
class IdleMotion {
  static const Duration quietAfter = Duration(seconds: 20);
  static final ValueNotifier<bool> isQuiet = ValueNotifier(false);
  static Timer? _timer;

  static void touched() {
    isQuiet.value = false;
    _timer?.cancel();
    _timer = Timer(quietAfter, () => isQuiet.value = true);
  }

  static void stop() => _timer?.cancel();
}
