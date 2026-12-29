import 'package:drimlink/ui_storage/widgets/native_tab_bar.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads the iOS major version', () {
    expect(DrimNativeTabBar.iosMajor('Version 26.2 (Build 23C55)'), 26);
    expect(DrimNativeTabBar.iosMajor('Version 18.6 (Build 22G86)'), 18);
    expect(DrimNativeTabBar.iosMajor(''), 0);
  });
}
