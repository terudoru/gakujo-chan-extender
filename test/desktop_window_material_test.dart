import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/desktop_window_material.dart';

void main() {
  test('Mica is offered on Windows 11 builds only', () {
    expect(supportsWindowsMica('Windows 11 Pro 10.0 (Build 26100)'), isTrue);
    expect(supportsWindowsMica('Windows 11 Pro 10.0 (Build 22000)'), isTrue);
    expect(supportsWindowsMica('Windows 10 Pro 10.0 (Build 19045)'), isFalse);
    expect(supportsWindowsMica('Windows'), isFalse);
  });
}
