// This widget test lives outside test/ to keep screenshots opt-in.
// Pass --dart-define=GAKUJO_PHONE=true for Android at 393 x 852 (DPR 1).
// Add --dart-define=GAKUJO_PHONE_SIZE=small (320 x 640) or landscape (852 x 393).
// Add --dart-define=GAKUJO_DARK=true for the matching dark capture.
// Pass --dart-define=GAKUJO_KAWAII=true for the kawaii theme.
// Pass --dart-define=GAKUJO_LARGE_TEXT=true for 150% text and keyboard checks.
// Pass --dart-define=GAKUJO_IMAGE_SCALE=2 for sharper README and wiki images.
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gakujo_theme/gakujo_theme.dart';
import 'package:morebettergakujo_flutter/main.dart';
import 'package:morebettergakujo_flutter/src/app_licenses.dart';
import 'package:morebettergakujo_flutter/src/app_update_service.dart';
import 'package:morebettergakujo_flutter/src/gakujo_activity_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_app_settings.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_history_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_download_request.dart';
import 'package:morebettergakujo_flutter/src/gakujo_local_prefs_store.dart';
import 'package:morebettergakujo_flutter/src/gakujo_notification_history.dart';
import 'package:morebettergakujo_flutter/src/gakujo_web_app.dart';
import 'package:morebettergakujo_flutter/src/google_drive_file_saver.dart';
import 'package:morebettergakujo_flutter/src/planner_bridge/planner_page.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_config.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_engine.dart';
import 'package:morebettergakujo_flutter/src/star_sync/star_sync_google_auth.dart';
import 'package:morebettergakujo_flutter/src/widgets/app_update_banner.dart';
import 'package:morebettergakujo_flutter/src/widgets/drive_save_folder_dialog.dart';
import 'package:morebettergakujo_flutter/src/widgets/keyboard_dismiss.dart';
import 'package:morebettergakujo_flutter/src/widgets/notification_history_dialog.dart';
import 'package:morebettergakujo_flutter/src/widgets/registration_assist_panel.dart';
import 'package:morebettergakujo_flutter/src/widgets/settings_workspace.dart';
import 'package:morebettergakujo_flutter/src/widgets/star_sync_section.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:webview_flutter_windows/webview_flutter_windows.dart'
    as windows;

import '../../test/support/real_io_wait.dart';

const _phone = bool.fromEnvironment('GAKUJO_PHONE');
const _dark = bool.fromEnvironment('GAKUJO_DARK');
const _kawaii = bool.fromEnvironment('GAKUJO_KAWAII');
const _largeText = bool.fromEnvironment('GAKUJO_LARGE_TEXT');
const _phoneSize = String.fromEnvironment('GAKUJO_PHONE_SIZE');
const _imageScale = 0.0 + int.fromEnvironment('GAKUJO_IMAGE_SCALE', defaultValue: 1);
final _previewSize = !_phone
    ? const Size(1280, 800)
    : switch (_phoneSize) {
        'small' => const Size(320, 640),
        'landscape' => const Size(852, 393),
        _ => const Size(393, 852),
      };

void main() {
  _DesignPreviewBinding();

  setUpAll(() async {
    await _loadPreviewFonts();
    registerBundledLicenses();
    // Decode the real license assets outside the widget test's fake clock.
    final licenses = await LicenseRegistry.licenses.toList();
    LicenseRegistry.reset();
    LicenseRegistry.addLicense(() => Stream.fromIterable(licenses));
  });

  testWidgets('capture the preview theme', (tester) async {
    final data = Directory.systemTemp.createTempSync('gakujo-design-preview-');
    addTearDown(() => data.delete(recursive: true));
    final webViewReady = Completer<void>();
    final webViewEvents = _mockPlatform(tester, data, webViewReady.future);

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = _previewSize;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final prefs = _PreviewPrefs();
    final frame = GlobalKey();
    final navigator = GlobalKey<NavigatorState>();
    final output = Directory(
      p.join(
        'build',
        _phone
            ? [
                'design_preview_phone',
                if (_phoneSize.isNotEmpty) _phoneSize,
                if (_largeText) 'large',
                if (_dark) 'dark',
                if (_kawaii) 'kawaii',
              ].join('_')
            : _kawaii
            ? 'design_preview_kawaii'
            : _dark
            ? 'design_preview_dark'
            : _largeText
            ? 'design_preview_150'
            : 'design_preview',
      ),
    );
    Widget previewApp({GakujoAppSettingsStore? settingsStore}) =>
        RepaintBoundary(
          key: frame,
          child: Semantics(
            key: const ValueKey('preview-semantics'),
            container: true,
            child: ColoredBox(
              color: _dark ? const Color(0xff292a2c) : const Color(0xffd8dadb),
              child: MaterialApp(
                locale: gakujoLocale,
                supportedLocales: const [gakujoLocale],
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                builder: (context, child) {
                  final app = GakujoKeyboardDismiss(child: gakujoMotionBuilder(context, child));
                  return _largeText
                      ? MediaQuery(
                          data: MediaQuery.of(context)
                              .copyWith(textScaler: TextScaler.linear(1.5)),
                          child: app,
                        )
                      : app;
                },
                debugShowCheckedModeBanner: false,
                navigatorKey: navigator,
                theme: buildGakujoTheme(
                  _phone ? TargetPlatform.android : TargetPlatform.windows,
                  hasWindowMaterial: !_phone,
                  dark: _dark,
                  kawaii: _kawaii,
                ),
                themeMode: ThemeMode.light,
                home: GakujoWebApp(
                  appSettingsStore: settingsStore,
                  localPrefsStore: prefs,
                  updateService: _PreviewUpdates(
                    available: settingsStore == null,
                  ),
                  googleAuth: _SignedOutGoogle(),
                  gakujoReachable: () async => false,
                ),
              ),
            ),
          ),
        );
    await tester.pumpWidget(previewApp());

    Future<void> tap(Finder finder) async {
      if (_phone && finder.hitTestable().evaluate().isEmpty) {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
      }
      expect(finder.hitTestable(), findsOneWidget);
      await tester.tap(finder.hitTestable());
      await tester.pumpAndSettle();
    }

    Future<void> capture(String name) async {
      final boundary =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final file = await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: _imageScale);
        try {
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          await output.create(recursive: true);
          return await File(p.join(output.path, '$name.png')).writeAsBytes(
            png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
          );
        } finally {
          image.dispose();
        }
      });
      expect(file, isNotNull, reason: 'Failed to write $name.png');
      debugPrint(file!.absolute.path);
    }

    Future<void> closeRoute() async {
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
    }

    Future<void> revealAndTap(String label) async {
      final text = find.text(label);
      await tester.ensureVisible(text);
      await tester.pumpAndSettle();
      await tap(text);
    }

    Future<void> tapPhoneAction(String label) async {
      final direct = find.descendant(
        of: find.byType(GakujoCustomToolbar),
        matching: find.byTooltip(
          RegExp('^${RegExp.escape(label)}(?: \\(.*\\))?\$'),
        ),
      );
      if (direct.evaluate().isNotEmpty) {
        await tap(direct);
      } else {
        await tap(find.byTooltip('メニュー'));
        await revealAndTap(label);
      }
    }

    Future<void> captureSettingsKeyboard() async {
      final saveButtons = find.widgetWithText(FilledButton, '保存');
      expect(saveButtons, findsNWidgets(2));
      for (var index = 0; index < 2; index++) {
        final surface = find.descendant(
          of: saveButtons.at(index),
          matching: find.byType(Material),
        );
        expect(tester.getSize(surface.first).height, 32);
      }
      final searchField = find.byKey(SettingsWorkspace.searchKey);
      await tap(searchField);
      bool focusInside(Key key) {
        var matches = false;
        FocusManager.instance.primaryFocus!.context!.visitAncestorElements((
          element,
        ) {
          matches = element.widget.key == key;
          return !matches;
        });
        return matches;
      }

      for (var index = 0; index < 8; index++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(focusInside(SettingsWorkspace.sidebarKey), isTrue);
      }
      await capture('06-settings-keyboard');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(focusInside(SettingsWorkspace.paneKey), isTrue);
    }

    final menu = find.byTooltip('メニュー');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.bySemanticsLabel('WebViewを準備中'), findsOneWidget);
    await capture('44-webview-loading');
    webViewReady.complete();
    await tester.pumpAndSettle();
    expect(find.byType(Texture), findsOneWidget);
    final update = find.byType(AppUpdateBanner);
    for (
      var seconds = 0;
      seconds < 10 && update.evaluate().isEmpty;
      seconds++
    ) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(update, findsOneWidget);
    if (_phone) {
      expect(
        tester.getTopLeft(update).dy,
        tester.getBottomLeft(find.byType(GakujoCustomToolbar)).dy,
      );
      expect(tester.getSize(find.byTooltip('閉じる')), const Size.square(48));
    }
    await capture('23-update-banner');
    await tap(
      find.descendant(
        of: update,
        matching: _phone ? find.byTooltip('閉じる') : find.text('閉じる'),
      ),
    );
    await capture('01-main');
    unawaited(
      showGakujoDialog<void>(
        context: tester.element(find.byType(GakujoWebApp)),
        builder: (_) => DriveSaveFolderDialog(
          load: () async => [
            for (var i = 1; i <= 500; i++)
              GoogleDriveFolder(
                id: 'course-$i',
                name: '講義資料',
                path: '授業 $i / 講義資料',
              ),
          ],
          pick: () async => null,
          create: (_) async => throw StateError('Unexpected folder creation'),
          save: (_, _) async {},
          currentId: 'course-1',
        ),
      ),
    );
    await tester.pumpAndSettle();
    final rows = find.byType(RadioListTile<String>).evaluate().length;
    debugPrint('Drive folder rows mounted: $rows');
    expect(rows, lessThan(50));
    final filter = find.widgetWithText(TextField, 'フォルダを検索');
    await tester.ensureVisible(filter);
    await tester.enterText(filter, '授業 499');
    await tester.pumpAndSettle();
    await capture('50-drive-folder-search');
    await closeRoute();
    if (_phone) {
        const gestureInset = 24.0;
        const statusInset = 24.0;
        tester.view.padding = const FakeViewPadding(
          top: statusInset,
          bottom: gestureInset,
        );
        addTearDown(tester.view.resetPadding);
        final toolbar = find.byType(GakujoCustomToolbar);
        for (final width in [320.0, 393.0, 430.0]) {
          tester.view.physicalSize = Size(width, 852);
          await tester.pumpAndSettle();
          final barBounds = tester.getRect(toolbar);
          expect(barBounds.top, statusInset);
          expect(barBounds.height, 48);
          expect(tester.getRect(menu).right, width);
          for (final tooltip in ['前のページ', '次のページ', '再読み込み', 'メニュー']) {
            final action = find.descendant(
              of: toolbar,
              matching: find.byTooltip(tooltip),
            );
            final bounds = tester.getRect(action);
            expect(bounds.width, greaterThanOrEqualTo(48));
            expect(bounds.height, greaterThanOrEqualTo(48));
            expect(bounds.left, greaterThanOrEqualTo(barBounds.left));
            expect(bounds.right, lessThanOrEqualTo(barBounds.right));
          }
          await tap(menu);
          final popup = find.byType(Scrollbar);
          expect(popup, findsOneWidget);
          final popupBounds = tester.getRect(popup);
          expect(popupBounds.top, greaterThanOrEqualTo(barBounds.bottom));
          expect(popupBounds.bottom, lessThanOrEqualTo(852 - gestureInset));
          expect(find.text('再読み込み'), findsNothing);
          expect(find.text('スター付き連絡通知'), findsNothing);
          final copyRow = find.ancestor(
            of: find.text('URLをコピー'),
            matching: find.byWidgetPredicate(
              (widget) => widget is PopupMenuItem<String>,
            ),
          );
          expect(tester.getSize(copyRow).height, greaterThanOrEqualTo(48));
          if (width == 320) {
            final label = tester.renderObject<RenderParagraph>(
              find.text('AKIKO（空き講義室検索）'),
            );
            if (!_largeText) {
              expect(
                label.getMaxIntrinsicWidth(double.infinity),
                lessThanOrEqualTo(label.size.width),
              );
            }
            expect(
              tester.getRect(find.text('設定')).top,
              lessThan(tester.getRect(find.text('URLをコピー')).top),
            );
          }
          await closeRoute();
        }
        tester.view.physicalSize = _phoneSize.isEmpty && !_largeText
            ? const Size(320, 360)
            : _previewSize;
        await tester.pumpAndSettle();
        await tap(menu);
        final menuScrollbar = find.byType(Scrollbar);
        expect(tester.widget<Scrollbar>(menuScrollbar).thumbVisibility, isTrue);
        if (_phoneSize.isEmpty && !_largeText) {
          expect(find.text('URLをコピー').hitTestable(), findsNothing);
        }
        await tester.ensureVisible(find.text('URLをコピー'));
        await tester.pumpAndSettle();
        expect(find.text('URLをコピー').hitTestable(), findsOneWidget);
        await capture('02-toolbar-menu-scrolled');
        await closeRoute();
        tester.view.physicalSize = _previewSize;
        await tester.pumpAndSettle();
        await tester.longPress(menu);
        await tester.pumpAndSettle();
        expect(find.byType(ReorderableListView), findsOneWidget);
        await tester.runAsync(() => tester.tap(find.text('完了')));
        expect(
          await waitForRealIo(
            tester,
            () => menu.evaluate().isNotEmpty,
            pump: () async => tester.pumpAndSettle(),
          ),
          isTrue,
          reason: 'The toolbar must return after saving the layout.',
        );
        await tap(menu);
        await capture('02-toolbar-menu');
        await closeRoute();
        await tapPhoneAction('通知履歴');
        await tester.pumpAndSettle();
        await capture('03-notification-history');
        await closeRoute();
        await tapPhoneAction('スター付き連絡通知');
        await capture('04-starred-notices');
        expect(
          tester.getSize(find.widgetWithText(TextField, '通知を検索')).width,
          _previewSize.width - 32,
        );
        final sort = find.byTooltip('並べ替え');
        expect(tester.getSize(sort), const Size.square(48));
        await tap(sort);
        await capture('36-starred-notices-sort-menu');
        await tap(
          find.ancestor(
            of: find.text('掲載日の古い順'),
            matching: find.byWidgetPredicate(
              (widget) => widget is CheckedPopupMenuItem,
            ),
          ),
        );
        expect(find.text('掲載日の古い順'), findsNothing);
        await closeRoute();
        await tapPhoneAction('設定');
        await tester.pumpAndSettle();
        if (_phoneSize == 'small') {
          final subtitle = tester.renderObject<RenderParagraph>(
            find.textContaining(RegExp('^学情・')),
          );
          // The longer subtitle, shown when Google sign-in is available.
          final painter = TextPainter(
            text: TextSpan(text: '学情・Google・外部連携', style: subtitle.text.style),
            textDirection: TextDirection.ltr,
          )..layout();
          addTearDown(painter.dispose);
          expect(
            painter.width,
            lessThanOrEqualTo(subtitle.constraints.maxWidth),
          );
        }
        await capture('06-settings');
        await revealAndTap('アカウントと連携');
        expect(find.text('保存済みの認証情報を削除'), findsNothing);
        expect(find.text('ログインの補助'), findsNothing);
        for (final label in ['ログイン補助', '2FA自動入力', 'セッション自動延長']) {
          final toggle = find.widgetWithText(SwitchListTile, label);
          expect(tester.getSize(toggle).height, greaterThanOrEqualTo(48));
          final paragraph = tester.renderObject<RenderParagraph>(
            find.text(label),
          );
          expect(paragraph.text.style!.fontSize, 14);
        }
        await capture('07-settings-login');
        expect(
          find.widgetWithText(TextField, '2FA秘密鍵（Base32）'),
          findsOneWidget,
        );
        final saves = find.widgetWithText(FilledButton, '保存');
        expect(saves, findsNWidgets(2));
        const minimumTouchSize = Size.square(48);
        for (var index = 0; index < 2; index++) {
          final save = saves.at(index);
          final surface = find
              .descendant(of: save, matching: find.byType(Material))
              .first;
          final target = tester.getSize(save);
          final painted = tester.getSize(surface);
          debugPrint(
            'Phone save ${index + 1}: target $target, surface $painted',
          );
          for (final size in [target, painted]) {
            expect(size.width, greaterThanOrEqualTo(minimumTouchSize.width));
            expect(size.height, greaterThanOrEqualTo(minimumTouchSize.height));
          }
          final button = tester.widget<FilledButton>(save);
          expect(button.onPressed, isNull);
          final style = button.style!;
          final theme = Theme.of(tester.element(save));
          const states = {WidgetState.disabled};
          expect(style.backgroundColor!.resolve(states), Colors.transparent);
          expect(
            style.foregroundColor!.resolve(states),
            theme.colorScheme.onSurfaceVariant,
          );
          expect(
            style.side!.resolve(states)?.color,
            theme.colorScheme.outlineVariant,
          );
          final textLum = style.foregroundColor!
              .resolve(states)!
              .computeLuminance();
          final bgLum = theme.scaffoldBackgroundColor.computeLuminance();
          final ratio = (textLum + .05) / (bgLum + .05);
          final contrast = ratio < 1 ? 1 / ratio : ratio;
          debugPrint(
            'Phone disabled save contrast: ${contrast.toStringAsFixed(2)}:1',
          );
          expect(contrast, greaterThanOrEqualTo(4.5));
        }
        const help = 'QRコード横のBase32を使用（6桁コード不可）';
        final info = find.byTooltip(help);
        final infoSize = tester.getSize(info);
        debugPrint('Phone info: $infoSize');
        expect(infoSize, minimumTouchSize);
        await tester.ensureVisible(info);
        await tester.pumpAndSettle();
        await tester.tapAt(tester.getTopLeft(info) + const Offset(4, 4));
        await tester.pumpAndSettle();
        expect(find.text(help), findsOneWidget);
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        for (final label in ['端末内に保存', '共用端末には保存しない']) {
          final paragraph = tester.renderObject<RenderParagraph>(
            find.text(label),
          );
          final size = paragraph.text.style!.fontSize!;
          debugPrint('Phone helper $label: ${size}sp');
          expect(size, greaterThanOrEqualTo(14));
        }
        final eyes = find.byTooltip('表示');
        expect(eyes, findsNWidgets(2));
        for (var index = 0; index < 2; index++) {
          final eye = eyes.at(index);
          expect(tester.getSize(eye), const Size.square(48));
          await tap(eye);
          final hide = find.byTooltip('非表示');
          final field = find.ancestor(
            of: hide,
            matching: find.byType(TextField),
          );
          expect(tester.widget<TextField>(field).obscureText, isFalse);
          await tap(hide);
          expect(
            tester
                .widget<TextField>(
                  find.ancestor(
                    of: eyes.at(index),
                    matching: find.byType(TextField),
                  ),
                )
                .obscureText,
            isTrue,
          );
        }
        final sectionBack = find.descendant(
          of: find.byType(SettingsWorkspace),
          matching: find.byTooltip('戻る'),
        );
        final search = find.byKey(SettingsWorkspace.searchKey);
        await tap(sectionBack);
        await tester.enterText(search, 'ログイン補助');
        await tester.pumpAndSettle();
        await tap(find.text('アカウントと連携 › ログイン補助'));
        expect(find.text('ログイン補助').hitTestable(), findsOneWidget);
        await tap(sectionBack);
        await tester.enterText(search, '提出期限');
        await tester.pumpAndSettle();
        expect(find.text('通知 › 提出期限の通知').hitTestable(), findsOneWidget);
        await capture('39-settings-search-results');
        await tap(find.byTooltip('検索をクリア'));
        for (final (label, name) in [
          ('ツールバーと画面', '08-settings-appearance'),
          ('課題と連絡', '17-settings-coursework'),
          ('ダウンロード', '14-settings-downloads'),
          ('通知', '09-settings-notifications'),
          ('カレンダー', '15-settings-integrations'),
          ('同期とデータ管理', '16-settings-sync'),
          ('このアプリについて', '18-settings-about'),
        ]) {
          await revealAndTap(label);
          await capture(name);
          if (label == '課題と連絡') {
            await revealAndTap('保存済み課題一覧');
            await tap(find.text('レポート・小テスト・アンケート'));
            await capture('56-saved-assignments');
            await closeRoute();
            await revealAndTap('連絡の除外キーワード');
            await capture('19-settings-excluded-keywords');
            await closeRoute();
          } else if (label == 'ダウンロード') {
            await revealAndTap('ダウンロード記録');
            await tap(find.text('ダウンロード履歴'));
            expect(find.text('講義資料.pdf'), findsOneWidget);
            await capture('25-download-history');
            await closeRoute();
            await revealAndTap('ダウンロード記録');
            await tap(find.text('授業ごとの資料'));
            await tap(find.text('情報科学入門'));
            await capture('57-course-materials');
            await closeRoute();
          } else if (label == '同期とデータ管理') {
            await revealAndTap('データ管理');
            await capture('55-data-management');
            await closeRoute();
          }
          await tap(sectionBack);
        }
        await tap(find.byTooltip('報告・要望'));
        expect(find.textContaining('投稿は公開されます'), findsOneWidget);
        expect(find.text('不具合'), findsOneWidget);
        await capture('10-support-choices');
        final pullRequest = find.text('Pull Request');
        await tester.ensureVisible(pullRequest);
        await tester.pumpAndSettle();
        expect(pullRequest.hitTestable(), findsOneWidget);
        await capture('10-support-choices-scrolled');
        await closeRoute();
        await closeRoute();
        await tapPhoneAction('設定');
        await tester.pumpAndSettle();
        await revealAndTap('ツールバーと画面');
        await revealAndTap('ツールバーとメニューを編集');
        final editorTitle = tester.renderObject<RenderParagraph>(
          find.text('配置を編集'),
        );
        expect(editorTitle.didExceedMaxLines, isFalse);
        if (_largeText) {
          final label = find.text('AKIKO（空き講義室検索）');
          final list = find.byType(ReorderableListView).first;
          await tester.scrollUntilVisible(
            label,
            80,
            scrollable: find.descendant(
              of: list,
              matching: find.byType(Scrollable),
            ),
          );
          await tester.pumpAndSettle();
          final tile = find.ancestor(of: label, matching: find.byType(ListTile));
          final bounds = tester.getRect(list);
          final labelBounds = tester.getRect(label);
          expect(tester.getSize(tile).height, greaterThan(48));
          expect(labelBounds.top, greaterThanOrEqualTo(bounds.top));
          expect(labelBounds.bottom, lessThanOrEqualTo(bounds.bottom));
          expect(
            tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
            isFalse,
          );
        }
        await capture('13-toolbar-layout-editor');
        final addLink = find.widgetWithText(OutlinedButton, 'リンクを追加');
        expect(tester.getSize(addLink).height, greaterThanOrEqualTo(48));
        await tap(find.byTooltip('編集メニュー'));
        await tap(find.text('初期状態に戻す'));
        expect(find.text('初期状態に戻しますか？'), findsOneWidget);
        await tap(find.text('キャンセル'));
        await closeRoute();
        await closeRoute();
        final messenger = ScaffoldMessenger.of(
          tester.element(find.byType(GakujoCustomToolbar)),
        );
        messenger.showSnackBar(const SnackBar(content: Text('保存場所をコピーしました')));
        await tester.pumpAndSettle();
        await capture('24-snackbar');
        messenger.hideCurrentSnackBar();
        await tester.pumpAndSettle();
        final events = webViewEvents[73]!;
        for (final (error, label, captureName) in [
          (
            windows.WebErrorStatus.hostNameNotResolved,
            'オフライン',
            '45-webview-offline',
          ),
          (
            windows.WebErrorStatus.errorHttpInvalidServerResponse,
            'ページを読み込めません',
            '46-webview-error',
          ),
        ]) {
          events.success({'type': 'onLoadError', 'value': error.index});
          await tester.pumpAndSettle();
          expect(find.text(label), findsOneWidget);
          expect(find.byType(Texture), findsNothing);
          await capture(captureName);
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        return;
      }
      if (_largeText) {
      final semantics = tester.ensureSemantics();
      await tester.pump();
      _expectNamedButtons(tester);
      await tap(menu);
      await capture('02-toolbar-menu');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('通知履歴'), findsNothing);

      await tap(find.byTooltip(RegExp(r'^設定(?: \(|$)')));
      _expectNamedButtons(tester);
      await capture('06-settings');
      final sidebar = find.byKey(SettingsWorkspace.sidebarKey);
      await captureSettingsKeyboard();
      for (final (label, name) in [
        ('ツールバーと画面', '08-settings-appearance'),
        ('ダウンロード', '14-settings-downloads'),
      ]) {
        await tap(find.descendant(of: sidebar, matching: find.text(label)));
        _expectNamedButtons(tester);
        await capture(name);
      }
      await tester.enterText(find.byKey(SettingsWorkspace.searchKey), '架空語');
      await tester.pumpAndSettle();
      await capture('48-settings-search-empty');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await tap(find.byTooltip('報告・要望'));
      expect(find.text('不具合').hitTestable(), findsOneWidget);
      expect(find.textContaining('投稿は公開されます'), findsOneWidget);
      await capture('10-support-choices');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('不具合'), findsNothing);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      return;
    }

    final events = webViewEvents[73]!;
    Future<void> webViewEvent(String type, Object value) async {
      events.success({'type': type, 'value': value});
      await tester.pumpAndSettle();
    }

    await tap(menu);
    await capture('53-toolbar-menu-clean');
    await closeRoute();

    await webViewEvent(
      'onLoadError',
      windows.WebErrorStatus.disconnected.index,
    );
    expect(find.text('オフライン · 接続後に自動で再読み込み'), findsOneWidget);
    await capture('45-webview-offline');
    await webViewEvent(
      'onLoadError',
      windows.WebErrorStatus.errorHttpInvalidServerResponse.index,
    );
    expect(find.text('ページを読み込めません'), findsOneWidget);
    await capture('46-webview-error');
    await webViewEvent('navigationBlocked', 'https://example.com/');
    expect(find.text('外部サイトをブロックしました'), findsOneWidget);
    await capture('47-webview-blocked');
    await tester.pump(const Duration(seconds: 13));
    await tester.pumpAndSettle();
    events.success({
      'type': 'navigationStarting',
      'value': 'https://gakujo.iess.niigata-u.ac.jp/campusweb/',
    });
    events.success({
      'type': 'loadingStateChanged',
      'value': windows.LoadingState.navigationCompleted.index,
    });
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    await mouse.addPointer(
      location: tester.getCenter(find.byTooltip(RegExp(r'^設定(?: \(|$)'))),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await capture('30-toolbar-tooltip');
    await mouse.removePointer();
    await tester.pumpAndSettle();
    final menuCenter = tester.getCenter(menu.hitTestable());
    await mouse.addPointer(location: menuCenter);
    await mouse.down(menuCenter);
    await mouse.up();
    await mouse.removePointer();
    await tester.pumpAndSettle();
    expect(find.text('通知履歴'), findsNothing);
    expect(find.text('Ctrl+R').hitTestable(), findsOneWidget);
    await capture('02-toolbar-menu');
    final plannerMenuItem = find.text('履修手帖');
    await tester.ensureVisible(plannerMenuItem);
    await tester.pumpAndSettle();
    final menuMouse = await tester.createGesture(
      kind: ui.PointerDeviceKind.mouse,
    );
    await menuMouse.addPointer(location: tester.getCenter(plannerMenuItem));
    await tester.pumpAndSettle();
    await capture('33-toolbar-menu-hover');
    await menuMouse.removePointer();

    await closeRoute();
    await tap(find.byTooltip('通知履歴'));
    expect(find.text('学情にログインしてください。'), findsOneWidget);
    await capture('03-notification-history');
    await closeRoute();

    final account = ValueNotifier<String?>('preview');
    addTearDown(account.dispose);
    unawaited(
      showGakujoDialog<void>(
        context: tester.element(find.byType(GakujoWebApp)),
        builder: (_) => NotificationHistoryDialog(
          account: account.value,
          activeAccount: account,
          entries: Future.value([
            GakujoNotificationHistoryEntry(
              title: 'レポート（あと1日）',
              body: '第3回レポート\n情報処理概論\n6/12 23:59まで',
              postedAt: DateTime(2026, 6, 11, 10),
            ),
            GakujoNotificationHistoryEntry(
              title: '連絡通知',
              body: '講義資料を公開しました\n2026/06/10 15:00 情報処理概論',
              postedAt: DateTime(2026, 6, 10, 15),
            ),
          ]),
          targetUrl: (_) => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(find.text('講義資料を公開しました'));
    expect(
      tester.getTopLeft(find.text('2026/06/10 15:00 情報処理概論')).dx,
      tester.getTopLeft(find.text('講義資料を公開しました')).dx,
    );
    await capture('34-notification-history-list');
    await closeRoute();

    await tap(menu);
    await revealAndTap('履修手帖');
    expect(find.byType(HostedPlannerPage), findsOneWidget);
    expect(find.byType(Texture), findsOneWidget);
    await capture('20-hosted-planner');
    await closeRoute();

    await tap(find.byTooltip('スター付き連絡通知'));
    expect(find.text('スター付き連絡通知'), findsOneWidget);
    await capture('04-starred-notices');
    await tap(find.text('スターを付けた順'));
    expect(find.text('掲載日の新しい順'), findsOneWidget);
    await capture('36-starred-notices-sort-menu');
    await tap(find.text('掲載日の新しい順'));
    expect(find.text('掲載日の新しい順'), findsOneWidget);
    await closeRoute();

    await tap(find.byTooltip('AKIKO（空き講義室検索・CIRCLE 運営の外部サービス）'));
    expect(find.text('外部サービス'), findsOneWidget);
    await capture('05-external-service-notice');
    await tap(find.text('キャンセル'));

    await tap(find.byTooltip(RegExp(r'^設定(?: \(|$)')));
    expect(find.text('設定'), findsOneWidget);
    expect(find.byTooltip('閉じる'), findsOneWidget);
    expect(find.text('閉じる'), findsNothing);
    final sidebar = find.byKey(SettingsWorkspace.sidebarKey);
    expect(sidebar, findsOneWidget);
    Finder sidebarSection(String label) =>
        find.descendant(of: sidebar, matching: find.text(label));
    await capture('06-settings');
    await captureSettingsKeyboard();

    for (final (label, name) in [
      ('アカウントと連携', '07-settings-login'),
      ('ツールバーと画面', '08-settings-appearance'),
      ('通知', '09-settings-notifications'),
      ('カレンダー', '15-settings-integrations'),
      ('ダウンロード', '14-settings-downloads'),
      ('同期とデータ管理', '16-settings-sync'),
      ('課題と連絡', '17-settings-coursework'),
    ]) {
      await tap(sidebarSection(label));
      if (_kawaii && name == '08-settings-appearance') {
        await tap(find.text('kawaii'));
      }
      await capture(name);
      if (name == '08-settings-appearance') {
        await tap(find.text('変更'));
        await capture('54-theme-color');
        await tap(find.text('キャンセル'));
        await revealAndTap('ツールバーとメニューを編集');
        expect(find.byType(GakujoToolbarLayoutEditor), findsOneWidget);
        expect(find.text('成績'), findsOneWidget);
        await capture('13-toolbar-layout-editor');
        await tap(find.byTooltip('ツールバー: GPAの操作'));
        expect(find.text('下へ移動'), findsOneWidget);
        await capture('31-toolbar-layout-item-menu');
        await closeRoute();
        final add = find.byTooltip('追加');
        expect(add, findsNWidgets(2));
        await tap(add.first);
        await capture('35-toolbar-layout-add-menu');
        await closeRoute();
        final panes = find.byType(ReorderableListView);
        expect(panes, findsNWidgets(2));
        for (final (index, tooltip) in [
          'ツールバー: メニューの操作',
          'メニュー: 再読み込みの操作',
        ].indexed) {
          final pane = panes.at(index);
          final lastRow = find.byTooltip(tooltip);
          await tester.scrollUntilVisible(
            lastRow,
            120,
            scrollable: find.descendant(
              of: pane,
              matching: find.byType(Scrollable),
            ),
          );
          await tester.pumpAndSettle();
          expect(lastRow.hitTestable(), findsOneWidget);
          expect(
            tester
                .getRect(pane)
                .contains(tester.getBottomRight(lastRow) - const Offset(1, 1)),
            isTrue,
          );
        }
        await capture('43-toolbar-layout-editor-scrolled');
        await closeRoute();
        final zoom = find.byType(GakujoFixedZoomStepper);
        await tester.ensureVisible(zoom);
        await tester.pumpAndSettle();
        final down = find.descendant(of: zoom, matching: find.byTooltip('縮小'));
        final up = find.descendant(of: zoom, matching: find.byTooltip('拡大'));
        await tap(down);
        expect(
          find.descendant(of: zoom, matching: find.text('99%')),
          findsOneWidget,
        );
        expect(prefs.savedSettings!.desktopZoomSettings.fixedPercent, 99);
        await capture('37-fixed-zoom-dropdown');
        await tap(up);
        expect(prefs.savedSettings!.desktopZoomSettings.fixedPercent, 100);
      }
      if (name == '16-settings-sync') {
        await revealAndTap('データ管理');
        await capture('55-data-management');
        await closeRoute();
      }
      if (name == '17-settings-coursework') {
        await revealAndTap('保存済み課題一覧');
        await tap(find.text('レポート・小テスト・アンケート'));
        await capture('56-saved-assignments');
        await closeRoute();
        await revealAndTap('連絡の除外キーワード');
        await capture('19-settings-excluded-keywords');
        await closeRoute();
      }
      if (name == '15-settings-integrations') {
        await revealAndTap('スケジュール連携');
        expect(find.text('Googleスケジュール連携'), findsOneWidget);
        await tap(find.text(GakujoCalendarImportMethod.automatic.label));
        await capture('38-calendar-method-dropdown');
        await tap(find.text(GakujoCalendarImportMethod.icsFile.label));
        await capture('27-calendar-export');
        await closeRoute();
      }
      if (name == '14-settings-downloads') {
        await revealAndTap('ダウンロード記録');
        await tap(find.text('授業ごとの資料'));
        await tap(find.text('情報科学入門'));
        await capture('57-course-materials');
        await closeRoute();
        for (final (label, filename, row) in [
          ('ダウンロード履歴', '25-download-history', '講義資料.pdf'),
          ('失敗したダウンロード', '26-failed-downloads', '課題の説明.pdf'),
        ]) {
          await revealAndTap('ダウンロード記録');
          await tap(find.text(label));
          expect(find.text(row), findsOneWidget);
          await capture(filename);
          if (filename == '25-download-history') {
            await tap(find.byTooltip('保存場所をコピー').first);
            expect(
              find.descendant(
                of: find.ancestor(
                  of: find.text('設定'),
                  matching: find.byType(Scaffold),
                ),
                matching: find.text('保存場所をコピーしました'),
              ),
              findsOneWidget,
            );
            await capture('24-snackbar');
            await tester.pump(const Duration(seconds: 8));
            await tester.pumpAndSettle();
          } else {
            await closeRoute();
          }
        }
      }
      if (name == '17-settings-saved-data') {
        final rows = [
          for (final label in ['保存済み課題一覧', '下書き', 'お気に入り', 'データ管理'])
            tester.getRect(find.widgetWithText(ListTile, label)),
        ];
        for (final (index, row) in rows.indexed) {
          expect(row.height, 44);
          expect(row.left, rows.first.left);
          expect(row.right, rows.first.right);
          if (index > 0) expect(row.top, rows[index - 1].bottom);
        }
      }
    }

    await tap(find.byTooltip('報告・要望'));
    for (final label in [
      '不具合',
      '改善・新機能',
      '使い方',
      'Pull Request',
    ]) {
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
    expect(find.textContaining('投稿は公開されます'), findsOneWidget);
    await capture('10-support-choices');
    await closeRoute();

    await tap(sidebarSection('このアプリについて'));
    await Scrollable.ensureVisible(tester.element(find.text('アップデートの通知')));
    await tester.pumpAndSettle();
    await capture('18-settings-about');
    await revealAndTap('オープンソースライセンス');
    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.text('ライセンス'), findsOneWidget);
    expect(find.byTooltip('戻る'), findsOneWidget);
    await capture('12-licenses');
    final abseil = find.widgetWithText(ListTile, 'abseil');
    await tester.scrollUntilVisible(
      abseil,
      200,
      scrollable: find
          .descendant(
            of: find.byType(LicensePage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tap(abseil);
    expect(
      find.descendant(
        of: find.byType(SliverAppBar),
        matching: find.text('abseil'),
      ),
      findsOneWidget,
    );
    await capture('42-license-detail');
    await closeRoute();

    final search = find.byKey(SettingsWorkspace.searchKey);
    await tester.enterText(search, '通知履歴');
    await tester.pumpAndSettle();
    await tap(find.text('通知 › 通知履歴'));
    await tap(find.text('通知履歴', findRichText: true));
    expect(find.byType(NotificationHistoryDialog), findsOneWidget);
    await closeRoute();
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    tester.widget<TextField>(search).focusNode!.unfocus();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).focusNode!.hasFocus, isFalse);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
    await tester.enterText(search, '提出期限');
    await tester.pumpAndSettle();
    final result = find.text('通知 › 通知する提出期限');
    expect(result, findsOneWidget);
    final pane = find.byKey(SettingsWorkspace.paneKey);
    expect(
      find.descendant(of: pane, matching: find.text('通知')),
      findsOneWidget,
    );
    expect(find.text('アップデートの通知'), findsNothing);
    expect(
      find
          .descendant(
            of: pane,
            matching: find.widgetWithText(SwitchListTile, '提出期限の通知'),
          )
          .hitTestable(),
      findsOneWidget,
    );
    expect(
      find.descendant(of: pane, matching: find.byType(CheckboxListTile)),
      findsWidgets,
    );
    await capture('39-settings-search-results');
    await tester.enterText(search, '架空語');
    await tester.pumpAndSettle();
    expect(find.text('該当なし'), findsOneWidget);
    await capture('48-settings-search-empty');
    await tester.enterText(search, '提出期限');
    await tester.pumpAndSettle();
    await tap(result);
    expect(find.text('通知する提出期限').hitTestable(), findsOneWidget);
    expect(find.byKey(SettingsWorkspace.highlightKey), findsOneWidget);
    await capture('40-settings-search-highlight');
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pumpAndSettle();

    const flag = GakujoFeatureFlag.deadlineNotifications;
    final deadlineToggle = find.widgetWithText(SwitchListTile, flag.label);
    await tester.enterText(search, '提出期限の通知');
    await tester.pumpAndSettle();
    await tap(deadlineToggle);
    expect(prefs.savedSettings!.isFeatureEnabled(flag), isFalse);
    await tap(find.text('通知 › ${flag.label}'));
    expect(tester.widget<SwitchListTile>(deadlineToggle).value, isFalse);
    await tap(deadlineToggle);
    expect(prefs.savedSettings!.isFeatureEnabled(flag), isTrue);
    await tap(find.byTooltip('閉じる'));

    tester.view.physicalSize = const Size(900, 800);
    await tester.pumpAndSettle();
    await tap(find.byTooltip(RegExp(r'^設定(?: \(|$)')));
    expect(find.byKey(SettingsWorkspace.sidebarKey), findsNothing);
    expect(find.byType(SettingsNavigationRow), findsNWidgets(8));
    await capture('41-settings-list-900');
    await tap(find.byTooltip('閉じる'));
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();

    const folder = GoogleDriveFolder(id: 'preview', name: '授業資料', path: '授業資料');
    const otherFolder = GoogleDriveFolder(
      id: 'preview-archive',
      name: '課題の控え',
      path: '課題の控え',
    );
    unawaited(
      showGakujoDialog<void>(
        context: tester.element(find.byType(GakujoWebApp)),
        builder: (_) => DriveSaveFolderDialog(
          load: () async => [folder, otherFolder],
          pick: () async => folder,
          create: (_) async => folder,
          save: (_, _) async {},
          currentId: folder.id,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DriveSaveFolderDialog), findsOneWidget);
    await capture('22-drive-save-folder');
    await closeRoute();

    unawaited(
      showGakujoCalendarTermRangeDialog(
        context: tester.element(find.byType(GakujoWebApp)),
        title: 'ターム期間を指定',
        actionLabel: '適用',
        initialDate: DateTime(2026, 6, 11),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('開始日'), findsOneWidget);
    await capture('28-calendar-term-range');
    await closeRoute();

    unawaited(
      navigator.currentState!.push<void>(
        MaterialPageRoute(
          builder: (_) => Scaffold(
            bottomNavigationBar: RegistrationAssistPanel(
              status: '1 / 3件　情報科学入門（月1）',
              onSkip: () {},
              onNext: () {},
              onCancel: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(RegistrationAssistPanel), findsOneWidget);
    await capture('21-registration-assist');
    await closeRoute();
    await tester.longPress(find.byType(GakujoCustomToolbar));
    await tester.pumpAndSettle();
    await capture('49-toolbar-placement');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(previewApp(settingsStore: _UnavailableSettings()));
    await tester.pumpAndSettle();
    expect(find.text('保存データをリセット'), findsOneWidget);
    await capture('29-secure-storage-recovery');
    await closeRoute();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(previewApp(settingsStore: GakujoAppSettingsStore()));
    await tester.pumpAndSettle();
    expect(find.text('初回セットアップ'), findsOneWidget);
    await capture('58-initial-setup');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    final syncStatus = ValueNotifier(
      StarSyncStatusSnapshot(
        enabled: true,
        status: StarSyncStatus.ok,
        lastSyncAt: DateTime(2026, 12, 15, 9, 30),
      ),
    );
    addTearDown(syncStatus.dispose);
    var hasBackup = false;
    await tester.pumpWidget(
      RepaintBoundary(
        key: frame,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildGakujoTheme(TargetPlatform.windows, dark: _dark),
          home: const Scaffold(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(
      showGakujoDialog<void>(
        context: tester.element(find.byType(Scaffold)),
        builder: (context) => GakujoAlertDialog(
          title: const Text('同期とデータ管理'),
          scrollable: true,
          content: SizedBox(
            width: 520,
            child: StarSyncSection(
              status: syncStatus,
              googleAvailable: true,
              googleEmail: () => 'student@example.com',
              collectionEnabled: (_) => true,
              onCollectionChanged: (_, _) async {},
              onGoogleSignIn: ({
                required clearLocalStars,
                required expectedAccount,
                required expectedGeneration,
                required onSignedIn,
              }) async => StarSyncDriveSetup.created,
              onGoogleSignOut: () async {},
              onGoogleReSignIn: () async {},
              onLocalStarCount: () async => 0,
              onSnapshotLocalStars: () async => {},
              onRequireAccount: () => 'preview',
              onAccountGeneration: () => 0,
              onSetUpWithDrive: ({
                required resetExisting,
                required clearLocalStars,
                required expectedAccount,
                required expectedGeneration,
              }) async => StarSyncDriveSetup.created,
              onResetWithDrive: () async {},
              onSyncNow: () async {},
              onResumeKeepingLocal: () async {},
              onResumeDiscardingLocal: () async {},
              onListDevices: () async => [],
              onDeleteDevice: (_) async {},
              onDisable: ({required deleteOwnRemoteFile}) async {},
              onBackup: () async {},
              onListBackups: () async => [
                if (hasBackup)
                  StarSyncBackupInfo(
                    deviceId: 'other',
                    isThisDevice: false,
                    lastModified: DateTime(2026, 12, 15, 9, 30),
                  ),
              ],
              onRestoreBackup: (_) async {},
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('閉じる'),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await capture('52-drive-sync');
    await tester.ensureVisible(find.text('バックアップから復元'));
    await tester.pumpAndSettle();
    await tap(find.text('バックアップから復元'));
    expect(find.text('バックアップはありません'), findsOneWidget);
    await capture('49-drive-backups-empty');
    hasBackup = true;
    await tap(find.text('バックアップから復元'));
    await tester.ensureVisible(find.text('他の端末'));
    await tester.pumpAndSettle();
    await tap(find.text('他の端末'));
    expect(find.textContaining('他の端末（2026/12/15 09:30）'), findsOneWidget);
    await capture('51-drive-restore-confirm');
    await tap(find.text('キャンセル'));
    await tap(find.text('閉じる'));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    // Settings changes schedule a backup. Pump its file-close callbacks before
    // leaving the test clock so Windows can remove the preview directory.
    expect(
      await waitForRealIo(
        tester,
        () => !data.listSync(recursive: true).any((f) => f.path.endsWith('.tmp')),
      ),
      isTrue,
    );
  }, variant: TargetPlatformVariant.only(_phone ? TargetPlatform.android : TargetPlatform.windows));
}

void _expectNamedButtons(WidgetTester tester) {
  final root = tester.getSemantics(
    find.byKey(const ValueKey('preview-semantics')),
  );
  void visit(SemanticsNode node) {
    final data = node.getSemanticsData();
    if (!node.isMergedIntoParent && data.flagsCollection.isButton) {
      expect(
        [
          data.label,
          data.tooltip,
          data.value,
        ].any((name) => name.trim().isNotEmpty),
        isTrue,
        reason: 'Unlabeled button: $node',
      );
    }
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(root);
}

class _DesignPreviewBinding extends AutomatedTestWidgetsFlutterBinding {
  // Widget tests normally replace elevation shadows with solid outlines.
  @override
  bool get disableShadows => false;
}

Future<void> _loadPreviewFonts() async {
  final fonts = Directory(
    p.join(Platform.environment['WINDIR'] ?? 'C:/Windows', 'Fonts'),
  );
  final candidates = [
    for (final name in [
      'YuGothM.ttc',
      'YuGothR.ttc',
      'meiryo.ttc',
      'msgothic.ttc',
    ])
      File(p.join(fonts.path, name)),
  ];
  final japanese = candidates.firstWhere(
    (file) => file.existsSync(),
    orElse: () => throw StateError('Japanese font not found in ${fonts.path}'),
  );
  final bytes = ByteData.sublistView(await japanese.readAsBytes());
  // Windows Material typography uses Segoe UI. Roboto covers widgets that use
  // Material's default family directly.
  for (final family in ['Segoe UI', 'Roboto', 'Yu Gothic UI', 'Meiryo UI']) {
    await (FontLoader(family)..addFont(Future.value(bytes))).load();
  }
  // flutter_test does not register the app's own fonts.
  for (final (family, files) in [
    ('LINE Seed JP', ['LINESeedJP-Regular', 'LINESeedJP-Bold']),
    ('Mochiy Pop One', ['MochiyPopOne-Regular']),
  ]) {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(rootBundle.load('assets/fonts/$file.ttf'));
    }
    await loader.load();
  }

  final icons = await _materialIconsFile().readAsBytes();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(Future.value(ByteData.sublistView(icons)))).load();
  await (FontLoader('packages/lucide_icons_flutter/Lucide')..addFont(
        rootBundle.load('packages/lucide_icons_flutter/assets/lucide.ttf'),
      ))
      .load();
}

File _materialIconsFile() {
  File iconsIn(Directory root) => File(
    p.join(
      root.path,
      'bin',
      'cache',
      'artifacts',
      'material_fonts',
      'MaterialIcons-Regular.otf',
    ),
  );

  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null) {
    final icons = iconsIn(Directory(flutterRoot));
    if (icons.existsSync()) return icons;
  }
  var directory = File(Platform.resolvedExecutable).parent;
  while (true) {
    final icons = iconsIn(directory);
    if (icons.existsSync()) return icons;
    final parent = directory.parent;
    if (parent.path == directory.path) {
      throw StateError(
        'MaterialIcons-Regular.otf not found. Set FLUTTER_ROOT.',
      );
    }
    directory = parent;
  }
}

Map<int, MockStreamHandlerEventSink> _mockPlatform(
  WidgetTester tester,
  Directory data,
  Future<void> webViewReady,
) {
  FlutterSecureStorage.setMockInitialValues({
    'more_better_gakujo_setup_completed': 'true',
    'more_better_gakujo_starred_messages': jsonEncode([
      GakujoStarredMessage(
        keijitype: '1',
        genrecd: '1',
        seqNo: '1',
        title: '期末レポートの提出について',
        genre: '授業',
        sender: '情報科学入門',
        postedAt: '2026/12/21',
        starredAt: DateTime(2026, 12, 22),
      ).toJson(),
      GakujoStarredMessage(
        keijitype: '1',
        genrecd: '1',
        seqNo: '2',
        title: '冬季休業中の窓口時間',
        genre: 'お知らせ',
        sender: '教務課',
        postedAt: '2026/12/18',
        starredAt: DateTime(2026, 12, 19),
      ).toJson(),
    ]),
    'more_better_gakujo_download_history': jsonEncode([
      GakujoDownloadHistoryEntry(
        fileName: '講義資料.pdf',
        courseName: '情報科学入門',
        savedAt: DateUtils.dateOnly(DateTime.now()),
        location: 'C:/Downloads/情報科学入門/講義資料.pdf',
      ).toJson(),
      GakujoDownloadHistoryEntry(
        fileName: '演習問題.docx',
        courseName: '情報科学入門',
        savedAt: DateUtils.dateOnly(DateTime.now()),
        location: 'C:/Downloads/情報科学入門/演習問題.docx',
      ).toJson(),
      GakujoDownloadHistoryEntry(
        fileName: '配布資料.pdf',
        courseName: '日本国憲法',
        savedAt: DateUtils.dateOnly(DateTime.now()),
        location: 'C:/Downloads/日本国憲法/配布資料.pdf',
      ).toJson(),
    ]),
    'more_better_gakujo_cached_report_lists': jsonEncode([
      GakujoCachedReportList(
        title: 'レポート・小テスト・アンケート',
        url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do',
        capturedAt: DateTime(2026, 12, 21, 9),
        items: const [
          'レポート 第3回レポート（情報科学入門） 未提出 締切 2026/12/25 23:59',
          '小テスト 第10回確認テスト（日本国憲法） 未提出 締切 2026/12/26 17:00',
          'アンケート 授業アンケート（情報科学入門） 提出済 締切 2027/01/08 23:59',
        ],
      ).toJson(),
    ]),
    'more_better_gakujo_failed_downloads': jsonEncode([
      GakujoFailedDownloadEntry(
        id: 'preview-download',
        request: const GakujoDownloadRequest(
          url: 'https://gakujo.iess.niigata-u.ac.jp/campusweb/campusportal.do',
          method: 'GET',
          courseName: '情報科学入門',
          fileName: '課題の説明.pdf',
          formFields: {},
        ),
        failedAt: DateUtils.dateOnly(DateTime.now()),
        errorMessage: '通信がタイムアウトしました',
      ).toJson(),
    ]),
  });
  addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
  PackageInfo.setMockInitialValues(
    appName: 'More Better Gakujo',
    packageName: 'net.yoshida.morebettergakujo',
    version: '0.75.0',
    buildNumber: '86',
    buildSignature: '',
  );

  // Keep the real Windows WebView widget and return a blank test texture.
  const textureIds = [73, 74, 75, 76];
  final sinks = <int, MockStreamHandlerEventSink>{};
  var nextTexture = 0;
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (_) async => null,
  );
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  for (final id in textureIds) {
    final events = EventChannel('io.jns.webview.win/$id/events');
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(
        onListen: (_, sink) {
          sinks[id] = sink;
        },
      ),
    );
    addTearDown(() => messenger.setMockStreamHandler(events, null));
  }

  final handlers = <String, Future<Object?> Function(MethodCall)>{
    'io.jns.webview.win': (call) async {
      if (call.method != 'initialize') return null;
      await webViewReady;
      return {'textureId': textureIds[nextTexture++]};
    },
    for (final id in textureIds)
      'io.jns.webview.win/$id': (call) async => switch (call.method) {
        'addScriptToExecuteOnDocumentCreated' => 'preview-script',
        'executeScript' => '{}',
        _ => null,
      },
    'net.yoshida.morebettergakujo/notifications': (_) async => null,
    'net.yoshida.morebettergakujo/downloads': (_) async => {
      'isConfigured': false,
    },
    'net.yoshida.morebettergakujo/window': (_) async => null,
    'plugins.flutter.io/path_provider': (_) async => data.path,
  };
  for (final MapEntry(key: name, value: handler) in handlers.entries) {
    final channel = MethodChannel(name);
    messenger.setMockMethodCallHandler(channel, handler);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }
  return sinks;
}

class _PreviewPrefs extends Fake implements GakujoLocalPrefsStore {
  GakujoAppSettings? savedSettings;

  @override
  Future<void> saveAppSettings(GakujoAppSettings settings) async {
    savedSettings = settings;
  }

  @override
  Future<GakujoLocalPrefs?> load() async => null;

  @override
  Future<void> saveAppearance(GakujoAppearance appearance) async {}

  @override
  Future<void> saveUpdateCheck({
    DateTime? checkedAt,
    String? dismissedVersion,
  }) async {}
}

class _PreviewUpdates extends AppUpdateService {
  const _PreviewUpdates({required this.available});

  final bool available;

  @override
  Future<AppUpdateInfo> checkLatestRelease({
    required String currentVersion,
  }) async {
    return AppUpdateInfo(
      currentVersion: currentVersion,
      latestVersion: available ? '0.76.0' : currentVersion,
      releaseUrl: '',
      hasUpdate: available,
      assetNames: const ['MoreBetterGakujo-windows.zip', 'MoreBetterGakujo.apk'],
    );
  }
}

class _UnavailableSettings extends GakujoAppSettingsStore {
  @override
  Future<GakujoAppSettings> load() async => throw PlatformException(
    code: 'Unavailable',
    message: 'Windows 資格情報を読み込めませんでした',
  );
}

class _SignedOutGoogle extends Fake implements StarSyncGoogleAuth {
  @override
  String? get currentEmail => null;

  @override
  Future<String?> restore({String? expectedEmail}) async => null;

  @override
  void cancelPendingSignIn() {}
}
