import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Waits for work that runs on the real clock, such as file I/O, while the
/// widget test clock stays fake. Returns whether [ready] became true.
///
/// Each poll waits [realStep] of real time. The first [fakeSteps] polls then
/// advance fake time by [fakeStep], or call [pump] instead, as the old
/// fixed-count loops did. A slow disk then gets more real time, up to
/// [timeout], without advancing fake time any further.
Future<bool> waitForRealIo(
  WidgetTester tester,
  FutureOr<bool> Function() ready, {
  int fakeSteps = 150,
  Duration fakeStep = Duration.zero,
  Duration realStep = const Duration(milliseconds: 10),
  Future<void> Function()? pump,
  Duration timeout = const Duration(seconds: 30),
}) async {
  final elapsed = Stopwatch()..start();
  for (var i = 0; ; i++) {
    if (await ready()) return true;
    if (i >= fakeSteps && elapsed.elapsed > timeout) return false;
    await tester.runAsync(() => Future<void>.delayed(realStep));
    if (i >= fakeSteps) {
      await tester.pump();
    } else if (pump != null) {
      await pump();
    } else {
      await tester.pump(fakeStep);
    }
  }
}
