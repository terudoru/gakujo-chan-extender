import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morebettergakujo_flutter/src/linux_overlay_guard.dart';
import 'package:morebettergakujo_flutter/src/widgets/linux_find_bar.dart';

void main() {
  testWidgets('hides the web view for menus and nested dialogs until closed',
      (tester) async {
    final observer = LinuxOverlayObserver();
    final navigatorKey = GlobalKey<NavigatorState>();
    addTearDown(observer.dispose);

    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigatorKey,
      navigatorObservers: [observer],
      home: Scaffold(
        body: LinuxOverlayGuard(
          obscured: observer.obscured,
          child: const Text('web view'),
        ),
        appBar: AppBar(actions: [
          PopupMenuButton<int>(itemBuilder: (_) => [
                const PopupMenuItem(value: 1, child: Text('menu item')),
              ]),
        ]),
      ),
    ));
    expect(find.text('web view'), findsOneWidget);

    await tester.tap(find.byType(PopupMenuButton<int>));
    await tester.pumpAndSettle();
    expect(find.text('menu item'), findsOneWidget);
    expect(find.text('web view'), findsNothing);

    unawaited(showDialog<void>(
      context: navigatorKey.currentContext!,
      builder: (_) => const AlertDialog(content: Text('dialog')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('dialog'), findsOneWidget);
    expect(find.text('web view'), findsNothing);

    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('menu item'), findsOneWidget);
    expect(find.text('web view'), findsNothing);

    navigatorKey.currentState!.pop();
    await tester.pump();
    expect(find.text('web view'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('web view'), findsOneWidget);
  });

  Future<void> showSnapshotGuard(
    WidgetTester tester, {
    required ValueNotifier<bool> obscured,
    required GlobalKey<LinuxOverlayGuardState> key,
    required Future<Uint8List?> Function() takeSnapshot,
    ValueNotifier<int>? navigation,
    bool forceObscured = false,
    Future<bool> Function()? hasNativeFocus,
    Future<void> Function()? releaseNativeFocus,
    Future<void> Function()? restoreNativeFocus,
    ValueChanged<bool>? onObscuredChanged,
    Widget? child,
    Widget? footer,
  }) => tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(devicePixelRatio: 2),
        child: child!,
      ),
      home: Scaffold(
        body: Column(
          children: [
            SizedBox(
              width: 320,
              height: 200,
              child: LinuxOverlayGuard(
                key: key,
                obscured: obscured,
                forceObscured: forceObscured,
                navigation: navigation,
                takeSnapshot: takeSnapshot,
                hasNativeFocus: hasNativeFocus,
                releaseNativeFocus: releaseNativeFocus,
                restoreNativeFocus: restoreNativeFocus,
                onObscuredChanged: onObscuredChanged,
                child: child ?? const Text('native page'),
              ),
            ),
            ?footer,
          ],
        ),
      ),
    ),
  );

  Uint8List pagePng() =>
      File('macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_16.png')
          .readAsBytesSync();

  for (final selectAll in [false, true]) {
    testWidgets(
      'find context menu keeps page pixels until ${selectAll ? 'select all' : 'dismissed'}',
      (tester) async {
        final obscured = ValueNotifier(false);
        final key = GlobalKey<LinuxOverlayGuardState>();
        final controller = TextEditingController(text: 'find me');
        final focusNode = FocusNode();
        final reports = <bool>[];
        final bytes = pagePng();
        addTearDown(obscured.dispose);
        addTearDown(() async {
          ContextMenuController.removeAny();
          await tester.pumpWidget(const SizedBox());
          await tester.pump();
          controller.dispose();
          focusNode.dispose();
        });
        await showSnapshotGuard(
          tester,
          obscured: obscured,
          key: key,
          takeSnapshot: () async => bytes,
          onObscuredChanged: reports.add,
          footer: LinuxFindBar(
            controller: controller,
            focusNode: focusNode,
            onFind: (_, {bool forward = true}) {},
            onClose: () {},
          ),
        );
        // Only populate the image cache here; the menu must initiate capture.
        await tester.runAsync(
          () => precacheImage(
            MemoryImage(bytes, scale: 2),
            tester.element(find.byType(LinuxOverlayGuard)),
          ),
        );
        controller.selection = const TextSelection.collapsed(offset: 2);
        await tester.tap(
          find.byType(TextField),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
        expect(find.byType(LinuxTextSelectionToolbar), findsOneWidget);
        expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
        expect(obscured.value, isFalse);
        expect(reports, [false, true]);
        expect(find.text('native page'), findsNothing);
        expect(find.byType(Image), findsOneWidget);

        if (selectAll) {
          await tester.tap(find.text('Select all'));
          expect(
            controller.selection,
            TextSelection(baseOffset: 0, extentOffset: controller.text.length),
          );
        } else {
          await tester.tap(find.byType(Image), kind: PointerDeviceKind.mouse);
        }
        await tester.pumpAndSettle();
        expect(reports, [false, true, false]);
        expect(find.byType(LinuxTextSelectionToolbar), findsNothing);
        expect(find.byType(Image), findsNothing);
        expect(find.text('native page'), findsOneWidget);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.linux),
    );
  }

  testWidgets('replacing a toolbar keeps coverage until routes also close', (
    tester,
  ) async {
    final obscured = ValueNotifier(false);
    final key = GlobalKey<LinuxOverlayGuardState>();
    final first = ContextMenuController();
    final second = ContextMenuController();
    final reports = <bool>[];
    addTearDown(obscured.dispose);
    addTearDown(() async {
      ContextMenuController.removeAny();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
    await showSnapshotGuard(
      tester,
      obscured: obscured,
      key: key,
      takeSnapshot: () async => null,
      onObscuredChanged: reports.add,
    );
    final context = tester.element(find.byType(LinuxOverlayGuard));
    first.show(
      context: context,
      contextMenuBuilder: (_) =>
          const LinuxTextSelectionToolbar(child: Text('first toolbar')),
    );
    await tester.pumpAndSettle();
    expect(reports, [false, true]);
    second.show(
      context: context,
      contextMenuBuilder: (_) =>
          const LinuxTextSelectionToolbar(child: Text('second toolbar')),
    );
    await tester.pumpAndSettle();
    expect(first.isShown, isFalse);
    expect(second.isShown, isTrue);
    expect(reports, [false, true]);
    obscured.value = true;
    second.remove();
    await tester.pumpAndSettle();
    expect(find.text('native page'), findsNothing);
    expect(reports, [false, true]);
    obscured.value = false;
    await tester.pumpAndSettle();
    expect(find.text('native page'), findsOneWidget);
    expect(reports, [false, true, false]);
  });

  testWidgets('obscuring is reported before the snapshot hides the page',
      (tester) async {
    final obscured = ValueNotifier(false);
    final key = GlobalKey<LinuxOverlayGuardState>();
    final pending = Completer<Uint8List?>();
    final reports = <bool>[];
    addTearDown(obscured.dispose);
    Future<void> show({bool force = false}) => showSnapshotGuard(
      tester,
      obscured: obscured,
      key: key,
      takeSnapshot: () => pending.future,
      forceObscured: force,
      onObscuredChanged: reports.add,
    );
    await show();
    expect(reports, [false]);
    obscured.value = true;
    expect(reports, [false, true]);
    expect(find.text('native page'), findsOneWidget);
    await show(force: true);
    obscured.value = false;
    expect(reports, [false, true]);
    await show();
    expect(reports, [false, true, false]);
    pending.complete(null);
    await tester.pump();
  });

  testWidgets('initial forced overlays suppress native prompts immediately',
      (tester) async {
    final obscured = ValueNotifier(false);
    final key = GlobalKey<LinuxOverlayGuardState>();
    final reports = <bool>[];
    addTearDown(obscured.dispose);
    await showSnapshotGuard(
      tester,
      obscured: obscured,
      key: key,
      takeSnapshot: () async => null,
      forceObscured: true,
      onObscuredChanged: reports.add,
    );
    expect(reports, [true]);
  });

  testWidgets(
    'snapshot fills the view at device scale and is dropped on close',
    (tester) async {
      final obscured = ValueNotifier(false);
      final key = GlobalKey<LinuxOverlayGuardState>();
      final bytes = pagePng();
      addTearDown(obscured.dispose);
      await showSnapshotGuard(
        tester,
        obscured: obscured,
        key: key,
        takeSnapshot: () async => bytes,
      );
      await tester.runAsync(() async {
        obscured.value = true;
        await key.currentState!.snapshotReady;
      });
      await tester.pump();
      expect(find.text('native page'), findsNothing);
      final image = tester.widget<Image>(find.byType(Image));
      final provider = image.image as MemoryImage;
      expect(provider.bytes, same(bytes));
      expect(provider.scale, 2);
      expect(image.fit, BoxFit.none);
      expect(image.alignment, Alignment.topLeft);
      expect(image.gaplessPlayback, isTrue);
      expect(image.filterQuality, FilterQuality.none);
      expect(tester.getSize(find.byType(Image)), const Size(320, 200));

      obscured.value = false;
      await tester.pump();
      expect(find.text('native page'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(
        PaintingBinding.instance.imageCache.containsKey(provider),
        isFalse,
      );
    },
  );

  testWidgets(
    'slow snapshots reveal menus at 300ms and still replace blank with pixels',
    (tester) async {
      final obscured = ValueNotifier(false);
      final key = GlobalKey<LinuxOverlayGuardState>();
      final pending = Completer<Uint8List?>();
      addTearDown(obscured.dispose);
      await showSnapshotGuard(
        tester,
        obscured: obscured,
        key: key,
        takeSnapshot: () => pending.future,
      );
      obscured.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 299));
      expect(find.text('native page'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text('native page'), findsNothing);
      expect(find.byType(Image), findsNothing);
      final bytes = pagePng();
      await tester.runAsync(
        () => precacheImage(
          MemoryImage(bytes, scale: 2),
          tester.element(find.byType(LinuxOverlayGuard)),
        ),
      );
      pending.complete(bytes);
      await tester.pump();
      await tester.pump();
      expect(find.byType(Image), findsOneWidget);

      obscured.value = false;
      await tester.pump();
      expect(find.text('native page'), findsOneWidget);
    },
  );

  testWidgets('a snapshot ready before 300ms replaces the live page directly', (
    tester,
  ) async {
    final obscured = ValueNotifier(false);
    final key = GlobalKey<LinuxOverlayGuardState>();
    final pending = Completer<Uint8List?>();
    addTearDown(obscured.dispose);
    await showSnapshotGuard(
      tester,
      obscured: obscured,
      key: key,
      takeSnapshot: () => pending.future,
    );
    obscured.value = true;
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('native page'), findsOneWidget);
    final bytes = pagePng();
    await tester.runAsync(
      () => precacheImage(
        MemoryImage(bytes, scale: 2),
        tester.element(find.byType(LinuxOverlayGuard)),
      ),
    );
    pending.complete(bytes);
    await tester.pump();
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('native page'), findsNothing);
  });

  testWidgets('returns input to Flutter before a slow snapshot', (tester) async {
    final obscured = ValueNotifier(false);
    addTearDown(obscured.dispose);
    final snapshot = Completer<Uint8List?>();
    final calls = <String>[];
    await showSnapshotGuard(
      tester,
      obscured: obscured,
      key: GlobalKey<LinuxOverlayGuardState>(),
      hasNativeFocus: () async {
        calls.add('check');
        return true;
      },
      releaseNativeFocus: () async => calls.add('release'),
      takeSnapshot: () {
        calls.add('snapshot');
        return snapshot.future;
      },
      restoreNativeFocus: () async => calls.add('restore'),
    );
    obscured.value = true;
    expect(calls, ['check', 'release', 'snapshot']);
    await tester.pump();
    expect(find.text('native page'), findsOneWidget);
    snapshot.complete(null);
    await tester.pump();
    obscured.value = false;
    await tester.pumpAndSettle();
    expect(calls, ['check', 'release', 'snapshot', 'restore']);
  });

  testWidgets('only presses outside the visible page release focus', (tester) async {
    final obscured = ValueNotifier(false);
    addTearDown(obscured.dispose);
    var releases = 0;
    await showSnapshotGuard(
      tester,
      obscured: obscured,
      key: GlobalKey<LinuxOverlayGuardState>(),
      takeSnapshot: () async => null,
      releaseNativeFocus: () async {
        releases++;
      },
      footer: const Text('toolbar'),
    );
    await tester.tapAt(tester.getCenter(find.text('native page')));
    expect(releases, 0);
    final toolbar = tester.getCenter(find.text('toolbar'));
    await tester.tapAt(toolbar);
    expect(releases, 1);
    obscured.value = true;
    await tester.pump();
    await tester.tapAt(toolbar);
    expect(releases, 2);
    await tester.pumpWidget(const SizedBox());
    await tester.tapAt(toolbar);
    expect(releases, 2);
  });

  for (final hadFocus in [false, true]) {
    testWidgets(
      'closing an overlay restores only prior page focus ($hadFocus)',
      (tester) async {
        final obscured = ValueNotifier(false);
        final key = GlobalKey<LinuxOverlayGuardState>();
        var restores = 0;
        addTearDown(obscured.dispose);
        await showSnapshotGuard(
          tester,
          obscured: obscured,
          key: key,
          takeSnapshot: () async => null,
          hasNativeFocus: () async => hadFocus,
          restoreNativeFocus: () async {
            restores++;
          },
        );
        obscured.value = true;
        await tester.pump();
        obscured.value = false;
        await tester.pump();
        await tester.pump();
        expect(restores, hadFocus ? 1 : 0);
      },
    );
  }

  testWidgets('restoring the page does not take focus from a Flutter input', (
    tester,
  ) async {
    final obscured = ValueNotifier(false);
    final key = GlobalKey<LinuxOverlayGuardState>();
    final input = FocusNode();
    var restores = 0;
    addTearDown(obscured.dispose);
    addTearDown(input.dispose);
    await showSnapshotGuard(
      tester,
      obscured: obscured,
      key: key,
      takeSnapshot: () async => null,
      hasNativeFocus: () async => true,
      restoreNativeFocus: () async {
        restores++;
      },
      footer: TextField(focusNode: input),
    );
    obscured.value = true;
    await tester.pump();
    input.requestFocus();
    await tester.pump();
    expect(input.hasFocus, isTrue);
    obscured.value = false;
    await tester.pump();
    await tester.pump();
    expect(input.hasFocus, isTrue);
    expect(restores, 0);
  });

  for (final fails in [false, true]) {
    testWidgets(
      'unavailable snapshot falls back without blocking overlays ($fails)',
      (tester) async {
        final obscured = ValueNotifier(false);
        final key = GlobalKey<LinuxOverlayGuardState>();
        addTearDown(obscured.dispose);
        await showSnapshotGuard(
          tester,
          obscured: obscured,
          key: key,
          takeSnapshot: () async {
            if (fails) throw StateError('renderer unavailable');
            return null;
          },
        );
        obscured.value = true;
        await tester.pump();
        expect(find.text('native page'), findsNothing);
        expect(find.byType(Image), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('navigation drops both current and pending snapshots', (
    tester,
  ) async {
    final obscured = ValueNotifier(false);
    final navigation = ValueNotifier(0);
    final key = GlobalKey<LinuxOverlayGuardState>();
    final pending = Completer<Uint8List?>();
    var captures = 0;
    addTearDown(obscured.dispose);
    addTearDown(navigation.dispose);
    await showSnapshotGuard(
      tester,
      obscured: obscured,
      navigation: navigation,
      key: key,
      takeSnapshot: () =>
          ++captures == 1 ? pending.future : Future.value(pagePng()),
    );
    obscured.value = true;
    await tester.pump();
    navigation.value++;
    await tester.pump();
    pending.complete(pagePng());
    await tester.pump();
    expect(find.byType(Image), findsNothing);
    expect(find.text('native page'), findsNothing);

    obscured.value = false;
    await tester.pump();
    await tester.runAsync(() async {
      obscured.value = true;
      await key.currentState!.snapshotReady;
    });
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(captures, 2);
    navigation.value++;
    await tester.pump();
    expect(find.byType(Image), findsNothing);
    expect(find.text('native page'), findsNothing);
  });

  testWidgets(
    'closing or disposing during capture ignores the pending result',
    (tester) async {
      final obscured = ValueNotifier(false);
      final key = GlobalKey<LinuxOverlayGuardState>();
      final pending = Completer<Uint8List?>();
      addTearDown(obscured.dispose);
      await showSnapshotGuard(
        tester,
        obscured: obscured,
        key: key,
        takeSnapshot: () => pending.future,
      );
      obscured.value = true;
      await tester.pump();
      obscured.value = false;
      await tester.pump();
      expect(find.text('native page'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      pending.complete(pagePng());
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('settings can prepare a snapshot before pushing their route', (
    tester,
  ) async {
    final obscured = ValueNotifier(false);
    final key = GlobalKey<LinuxOverlayGuardState>();
    addTearDown(obscured.dispose);
    Future<Uint8List?> takeSnapshot() async => pagePng();
    await showSnapshotGuard(
      tester,
      obscured: obscured,
      key: key,
      takeSnapshot: takeSnapshot,
    );
    await tester.runAsync(() async {
      await showSnapshotGuard(
        tester,
        obscured: obscured,
        key: key,
        takeSnapshot: takeSnapshot,
        forceObscured: true,
      );
      await key.currentState!.snapshotReady;
    });
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    await showSnapshotGuard(
      tester,
      obscured: obscured,
      key: key,
      takeSnapshot: takeSnapshot,
    );
    expect(find.text('native page'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('one snapshot stays under nested dialogs until the final exit', (
    tester,
  ) async {
    final observer = LinuxOverlayObserver();
    final navigatorKey = GlobalKey<NavigatorState>();
    final guardKey = GlobalKey<LinuxOverlayGuardState>();
    var captures = 0;
    ModalRoute<void>? firstRoute;
    addTearDown(observer.dispose);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: [observer],
        home: Scaffold(
          body: LinuxOverlayGuard(
            key: guardKey,
            obscured: observer.obscured,
            takeSnapshot: () async {
              captures++;
              return pagePng();
            },
            child: const Text('native page'),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      unawaited(
        showDialog<void>(
          context: navigatorKey.currentContext!,
          builder: (context) {
          firstRoute = ModalRoute.of<void>(context);
          return const AlertDialog(content: Text('first dialog'));
        },
        ),
      );
      await guardKey.currentState!.snapshotReady;
    });
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    unawaited(
      showDialog<void>(
        context: navigatorKey.currentContext!,
        builder: (_) => const AlertDialog(content: Text('nested dialog')),
      ),
    );
    await tester.pumpAndSettle();
    expect(captures, 1);
    expect(find.byType(Image), findsOneWidget);
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    navigatorKey.currentState!.pop();
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => firstRoute!.completed.timeout(const Duration(seconds: 1)),
    );
    await tester.pump();
    expect(observer.obscured.value, isFalse);
    expect(find.byType(Image), findsNothing);
    expect(find.text('native page'), findsOneWidget);
  });

  testWidgets('bad PNG data falls back without an image decode error', (
    tester,
  ) async {
    final obscured = ValueNotifier(false);
    final key = GlobalKey<LinuxOverlayGuardState>();
    addTearDown(obscured.dispose);
    await showSnapshotGuard(
      tester,
      obscured: obscured,
      key: key,
      takeSnapshot: () async => Uint8List.fromList([1, 2, 3]),
    );
    await tester.runAsync(() async {
      obscured.value = true;
      await key.currentState!.snapshotReady;
    });
    await tester.pump();
    expect(find.byType(Image), findsNothing);
    expect(find.text('native page'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('disposing an obscured guard ignores the pending snapshot', (
    tester,
  ) async {
    final obscured = ValueNotifier(false);
    final key = GlobalKey<LinuxOverlayGuardState>();
    final pending = Completer<Uint8List?>();
    addTearDown(obscured.dispose);
    await showSnapshotGuard(
      tester,
      obscured: obscured,
      key: key,
      takeSnapshot: () => pending.future,
    );
    obscured.value = true;
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    pending.complete(pagePng());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
