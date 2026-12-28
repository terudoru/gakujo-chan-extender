# 開発ガイド

このアプリは Flutter 製で、学情を WebView で開き、ページを読み込むたびに TypeScript から生成したスクリプトを注入して機能を追加しています。Android、iOS/iPadOS、macOS、Windows、Linux を同じコードベースで扱います。

## まず覚えること

1. Flutter 3.47.8 以降（Dart 3.13.7 以降）と Node.js 24 を使う
2. `lib/src/generated/*.g.dart` は手で編集しない。`web_scripts/src/` の TypeScript を直してから再生成する
3. `android/upload-keystore.jks`、`android/key.properties`、`android/local.properties` はコミットしない
4. 変更したら、`flutter analyze`、`flutter test`、`npm --prefix web_scripts run check` を実行し、エラーがないことを確かめる

初めての人は「開発環境」と「ビルドとテスト」を読んでください。ほかの節は、その部分を変更するときに開けば足ります。リリースの手順は [release.md](release.md) にあります。

## 開発環境

| 対象 | 必要なもの |
|---|---|
| 全体 | Flutter 3.47.8 以降（CI も 3.47.8 を使う）、Node.js 24 |
| Android | Android SDK。CI は Java 17 を使う |
| iOS/iPadOS・macOS | Xcode と CocoaPods。`xcode-select` がフルの Xcode を指していること（Command Line Tools だけを指していると `xcrun xcodebuild` が失敗する） |
| Windows | Windows ホスト、Visual Studio 2022 の C++ ワークロード、CMake 3.20 以降、Microsoft Edge WebView2 Runtime |
| Linux | Linux x64、`clang cmake ninja-build pkg-config libgtk-3-dev libwebkit2gtk-4.1-dev libsecret-1-dev liblzma-dev dpkg-dev`（Ubuntu/Debian のパッケージ） |

リポジトリのルートで依存関係を入れます。

```sh
flutter pub get
npm --prefix web_scripts ci
```

`flutter test` の一部は `node` を起動して TypeScript のテストを動かすので、Node.js にパスを通しておいてください。

## Nix flake（NixOS）

`flake.nix` で Linux 版をビルドできます。パッケージの定義は `nix/package.nix` です。

```sh
nix build   # ./result/bin/morebettergakujo
nix run
```

NixOS や Home Manager の flake からは、入力に追加して `packages.<system>.default` を入れます。

```nix
inputs.gakujo = {
  url = "github:sonidori98/gakujo-chan-extender";
  inputs.nixpkgs.follows = "nixpkgs";
};
```

- nixpkgs の Flutter に合わせて 3.47.4 でビルドします。ビルド内だけで `pubspec.yaml` の下限を下げています。下限を上げるときは `nix/package.nix` の `postPatch` も直してください
- Google OAuth のクライアント ID は渡していないので、Google ドライブ保存などの Google 連携は使えません
- アプリ内からの更新はできません。`nix flake update` で更新します
- 秘密の保存には Secret Service（gnome-keyring など）が必要です

## ビルドとテスト

```sh
flutter analyze
flutter test
npm --prefix web_scripts run check
flutter run -d android
flutter build apk --release
./android/gradlew -p android bundleRelease
flutter build ios --debug --no-codesign
flutter build macos --debug
flutter build windows --debug
flutter build linux --debug
```

- `flutter build windows` は Windows ホストでだけ動く
- macOS と iOS のビルドには、上の表の Xcode の条件が要る
- ローカルに Android の署名鍵がなければ、リリースビルドはデバッグ署名になる（[release.md](release.md) の「Android の署名」）

出力先は次のとおりです。

| 成果物 | 場所 |
|---|---|
| Android リリース APK | `build/app/outputs/flutter-apk/app-release.apk` |
| Android デバッグ APK | `build/app/outputs/flutter-apk/app-debug.apk` |
| Android リリース AAB | `build/app/outputs/bundle/release/app-release.aab` |
| macOS アプリ | `build/macos/Build/Products/Debug/More Better Gakujo.app` |
| Windows アプリ | `build/windows/x64/runner/Debug/morebettergakujo_flutter.exe` |
| Linux アプリ | `build/linux/x64/debug/bundle/` |

### 履修プランナー

`course_planner/` で `npm ci`、`npm run dev` を実行し、表示されたローカルURLを開きます。授業一覧は新潟大学の公開シラバスと2026年度の開設一覧から生成します。画面にはMetaのAstryxとNeutralテーマを使用しています。

`npm test` で単位計算と共有形式を確認できます。Chromeをインストールした環境では `npm run test:browser` でPC・スマートフォン幅の操作も検証できます。`npm run build` の出力先は `site/planner/` です。MBG の縦三点メニューにある「履修手帖」はアプリ内で開きます。任意で追加できる「履修手帖を開く」は `https://gakujo.terudoru.com/syllabus/` を外部ブラウザーで開きます。

本番ビルドを使って端末間同期を試すには、リポジトリ直下で `node course_planner/tools/check-planner-sync.mjs --dist site/planner` を実行します。学情の照会結果は MBG からクリップボードにコピーし、履修手帖の設定 →「More Better Gakujo から貼り付け」で取り込みます。

科目名と年度の照合、学情の帳票、同期先の設定には、それぞれ再現手順があります。[年度別シラバス](../course_planner/src/archive/README.md)・[帳票の取り込み](../course_planner/src/imports/README.md)・[端末間同期](../course_planner/sync/README.md)

## 不具合・要望の受付

アプリの設定画面と [報告ページ](../site/report/index.html) から GitHub の Issue フォーム、Discussions、wiki、Pull Request 作成画面を開きます。報告の本文や診断情報をアプリから送信する処理はありません。

Issue の入力欄は [.github/ISSUE_TEMPLATE](../.github/ISSUE_TEMPLATE) にあります。ファイル名を変える場合は、報告ページと `AppSupportButton` のリンクも更新してください。アプリから開く URL は `flutter test test/app_support_section_test.dart` で確認できます。

## WebView に注入するスクリプト

`web_scripts/src/` の TypeScript を、主に Dart の文字列として `lib/src/generated/*.g.dart` に書き出しています。生成したファイルもコミットします。TypeScript を変えたら、次のコマンドで再生成してからコミットしてください。

```sh
npm --prefix web_scripts run build
npm --prefix web_scripts run check
```

`check` は型検査をしたうえで、コミット済みの `.g.dart` が TypeScript の内容と一致しているかを確かめます。

## Android の2段階認証の QA

エミュレーターを起動した状態で実行します。

```sh
flutter build apk --debug
./scripts/flutter_android_local_2fa_qa.sh
```

1. デバッグ APK をインストールする
2. デバッグビルドだけで開ける `file:///android_asset/qa/two_factor.html` を開く
3. Intent extra でテスト用の Base32 秘密鍵を渡し、6桁のコードを logcat に出さずに自動入力と送信が行われるかを確かめる

スクリーンショット、UI の XML、logcat は `build/qa/` に出力されます。

## 学情まわりの基本の動き

- 表示モードに応じて、学情の `campusportal.do`（デスクトップ版）か `campussmart.do`（モバイル版）を開く
- ページの読み込みと自動入力を許すのは `https://gakujo.iess.niigata-u.ac.jp/` だけ。デバッグビルドでは QA 用の `file:///android_asset/qa/` も許す
- 画面の遷移は、学情に加えて、`niigata-u.ac.jp` とそのサブドメイン、`univcoop.jp` とそのサブドメイン、Google の一部のサービス、YouTube、Zoom、`forms.gle` を許す。許すホストの一覧は `lib/src/allowed_web_origins.dart` にある
- 2段階認証は、6桁のコードではなく Base32 の秘密鍵だけを保存し、Dart で TOTP のコードを作る。注入したスクリプトが `input[name="ninshoCode"]` に入力して送信する
- 秘密鍵は `flutter_secure_storage` で保存する。Android では Keystore、iOS/macOS ではキーチェーンに入る
- 科目名は、授業連絡、レポート・小テスト・アンケートの提出画面、科目情報の表、ファイル名などから推定する

## プラットフォームごとの実装

プラットフォームによる分岐は `lib/src/platform/platform_service.dart` に集め、WebView は `lib/src/web_view_service.dart` の `GakujoWebViewService` で抽象化しています。

| プラットフォーム | WebView | ダウンロードと保存先 |
|---|---|---|
| Android | `webview_flutter` | 既存の MethodChannel のダウンロード処理を使う |
| iOS/iPadOS | `webview_flutter` | Dart でファイルを取得し、ネイティブのブリッジで「ファイル」アプリのフォルダ選択か書き出しに渡す。フォルダ選択には iOS/iPadOS 14 以降が要る |
| macOS | `webview_flutter` | Dart でダウンロードする。Sandbox で `network.client` と、利用者が選んだファイルの読み書きの entitlement を付け、保存先フォルダは security-scoped bookmark として持つ |
| Windows | 同梱の `webview_flutter_windows` 1.2.0 | Dart でダウンロードする |

学情に固有の処理は Dart と注入スクリプトに置き、Swift などのネイティブ側には移しません。

### Windows の WebView

- 選択メニューを WebView の表示位置に合わせるため、`webview_windows` 0.4.0 から、座標の通知とフォーカスの処理を直した同系統の `webview_flutter_windows` に移った
- `third_party/webview_flutter_windows` に同梱した 1.2.0 には、タッチパッドのスクロールの修正を入れている
- 上流はキャンセルできる `NavigationStarting` を公開していないので、同梱版に `setNavigationAllowlist` を追加した。`AllowedWebOrigins.navigationHosts` と `navigationHostSuffixes` にないホストへのメインフレームの遷移とリダイレクトを、リクエストを送る前にネイティブ側で取り消す
- `SourceChanged` のあとに `stop()` で止める処理も、二重の防御として残している
- `flutter_inappwebview` への移行も検討したが、Windows で実際にビルドできる構成を優先して見送った。将来差し替えるときは、`lib/src/web_view_service.dart` と `lib/src/platform/platform_service.dart` を直す

### Android のレンダラー終了

`webview_flutter_android`（4.14.1 の時点）は `WebViewClient.onRenderProcessGone` を実装していません。メモリ不足で WebView のレンダラーが終了されると、Android の既定の動きでアプリも終了します。カメラなど別のアプリに切り替えたあとに起きやすい現象です。

プラグインが管理する WebView はアプリ側で作り直せないので、いまは再起動後に前回のページを復元し、レポート本文は下書きの自動保存で守っています。上流が対応したら、レンダラーが終了したときに WebView を作り直して再読み込みするように直してください。

## 機能と実装ファイル

`lib/src/gakujo_web_app.dart` は、`gakujo_web_app_*.dart` の part ファイルに分かれています。下の表で `gakujo_web_app.dart` と書いた機能は、その part ファイルにある場合もあります。元のブラウザ拡張にあった機能は、どれも `GakujoWebApp` がページの読み込みを終えたときに WebView に注入します。

### 元のブラウザ拡張にあった機能

| 元の README の機能 | このアプリでの実装 | 実装ファイル |
| --- | --- | --- |
| 時間制限120分ぐらいまで自動延長 | 残り時間が約11分以下になったら時計のアイコンに相当する要素をクリックする。URL ごとに最大10回まで延長する | `lib/src/gakujo_session_extender_script.dart` |
| レポートを提出期間順にソート | レポートの表が表示されたら自動で提出期間順に並べ、ボタンも追加する | `lib/src/gakujo_report_sorter_script.dart` |
| レポートをタイトルでソート | `タイトルでソート` ボタンを追加する | `lib/src/gakujo_report_sorter_script.dart` |
| レポートを開講番号でソート | `開講番号でソート` ボタンを追加する | `lib/src/gakujo_report_sorter_script.dart` |
| 一時保存レポートを青字表示 | `一時保存` / `Temporarily saved` のセルを青字にする | `lib/src/gakujo_report_sorter_script.dart` |
| 成績を得点順にソート | `得点でソート` ボタンを追加する | `lib/src/gakujo_gpa_display_script.dart` |
| 成績を開講番号順にソート | `開講番号でソート` ボタンを追加する | `lib/src/gakujo_gpa_display_script.dart` |
| 成績を No. 順にソート | `No.でソート` ボタンを追加する | `lib/src/gakujo_gpa_display_script.dart` |
| GPA 計算 | `main-frame-if` の中の `#taniReferListForm+table` を優先して探し、GP 列の見出しの下に `GPA:xxxx` を表示する | `lib/src/gakujo_gpa_display_script.dart` |
| 連絡通知一括既読 | `指定した個数を既読にする` ボタンと個数の入力欄を追加し、上から指定した数の通知の URL を開いて既読にする | `lib/src/gakujo_message_reader_script.dart` |
| 二段階認証自動化 | 保存した Base32 秘密鍵から TOTP を作り、`ninshoCode` に入力して送信する | `lib/src/two_factor_autofill_script.dart` |

連絡通知の一括既読は、ブラウザ拡張のように別のタブを開く代わりに、同じ WebView の中で `fetch` を使い、だめなら非表示の `iframe` で開きます。学情が既読にするために別の操作を求めるように変わったら、対応が必要です。

### このアプリで加えた機能

| 機能 | 内容 | 実装ファイル |
| --- | --- | --- |
| ログイン ID/パスワードの自動入力 | | `lib/src/login_autofill_assist_script.dart` |
| 資料ダウンロードの捕捉 | | `lib/src/gakujo_download_capture_script.dart` |
| 保存先の選択と自動仕分け | Android/macOS/iOS/Windows 向け | `lib/src/file_system_gakujo_download_service.dart`, `lib/src/download_file_name_policy.dart`, `lib/src/gakujo_download_service.dart` |
| デスクトップの WebView のズーム調整 | | `lib/src/desktop_page_zoom_script.dart` |
| ダウンロード履歴 | 保存した資料名、推定した授業名、保存日時、保存場所をアプリ内で確かめられる | `lib/src/gakujo_download_history_store.dart`, `lib/src/gakujo_web_app.dart` |
| 授業ごとの資料一覧 | ダウンロード履歴を授業名ごとにまとめて表示する | `lib/src/gakujo_download_history_store.dart`, `lib/src/gakujo_web_app.dart` |
| 設定のエクスポート/インポート | 「バックアップを作成」で JSON を保存し、「バックアップから復元」の「ファイルから読み込み」で復元する | `lib/src/widgets/app_data_sections.dart` |
| ログイン状態からの復帰 | ログイン後に前回のページへ戻れるよう、保存したページを復帰の候補にする | `lib/src/gakujo_last_page_store.dart`, `lib/src/gakujo_web_app.dart` |
| 提出期限の抽出 | ページ本文から、期限・締切・提出を含む日付の行を取り出し、アプリ内の期限リストに出す | `lib/src/gakujo_activity_store.dart`, `lib/src/gakujo_web_app.dart` |
| お気に入り | 今のページをお気に入りに入れ、あとでツールバーから開く | `lib/src/gakujo_activity_store.dart`, `lib/src/gakujo_web_app.dart` |
| 今のページの URL の操作 | URL のコピーと、外部ブラウザでの表示 | `lib/src/gakujo_web_app.dart` |
| セッション切れの検知 | ログインやタイムアウトの URL に移ったとき、ステータスに警告を出す。セッションの残り時間がなくなると自動でページを開き直す（未保存の入力があるとき、プレビュー表示中、アプリがバックグラウンドにあるときを除く） | `lib/src/gakujo_web_app.dart` |
| ダウンロード失敗の再試行キュー | 保存に失敗したダウンロードの要求を残し、メニューから再試行できる | `lib/src/gakujo_download_history_store.dart`, `lib/src/gakujo_web_app.dart` |
| セッション切れからの復帰ガイド | セッション切れらしい画面に移ったとき、再ログイン後に直前のページへ戻る案内を出す | `lib/src/gakujo_web_app.dart` |
| ダウンロード後のクイック操作 | 保存場所が分かる環境では、保存完了の通知からファイルを外部アプリで開ける | `lib/src/gakujo_web_app.dart` |
| 課題・レポート一覧のローカル保存 | レポートや小テストのページから課題の行を取り出し、あとでアプリ内から見られるよう保存する | `lib/src/gakujo_activity_store.dart`, `lib/src/gakujo_web_app.dart` |
| 初回セットアップ | 初回起動時に、表示モード、保存方式、保存先、機能のオン/オフをまとめて設定する | `lib/src/gakujo_app_settings.dart`, `lib/src/gakujo_web_app.dart` |
| 機能のオン/オフ | ダウンロードの捕捉、GPA 表示、並べ替え、自動入力などを個別に切り替える | `lib/src/gakujo_app_settings.dart`, `lib/src/gakujo_web_app.dart` |
| 保存先の状態の確認 | 設定画面と保存の直前に保存先を確かめ、設定し直しが必要なら案内する | `lib/src/gakujo_web_app.dart`, `lib/src/file_system_gakujo_download_service.dart` |
| 学情メニューへのクイックジャンプ | 成績、レポート、連絡通知、ダウンロード、シラバス、スケジュールへメニューから移る | `lib/src/gakujo_web_app.dart` |
| バックアップ対象の拡張 | ログイン情報と2段階認証の秘密鍵を除いたまま、機能の設定、履歴、お気に入り、課題のキャッシュも移せる | `lib/src/gakujo_app_settings.dart`, `lib/src/gakujo_activity_store.dart`, `lib/src/gakujo_download_history_store.dart`, `lib/src/gakujo_web_app.dart` |
| アプリ内の更新確認 | GitHub Releases の最新版を1日1回自動で確認し、新しい版があればバナーから配布ページを開ける。手動でも確認できる | `lib/src/app_update_service.dart`, `lib/src/gakujo_web_app.dart`, `lib/src/widgets/app_update_banner.dart` |
| 自動バックアップ | 設定、履歴、お気に入り、課題のキャッシュを定期的にローカルの JSON に保存する。機能の設定でオフにできる | `lib/src/gakujo_app_settings.dart`, `lib/src/gakujo_web_app.dart` |
| 課題の期限の OS 通知 | 新しい提出期限を見つけたら OS の通知を出す。Android/iOS/macOS はネイティブの通知、Windows はトーストで通知し、必要に応じてタスクトレイのバルーン通知を使う。機能の設定でオフにできる | `lib/src/gakujo_app_settings.dart`, `lib/src/gakujo_notification_service.dart`, `android/app/src/main/kotlin/net/yoshida/morebettergakujo/MainActivity.kt`, `ios/Runner/AppDelegate.swift`, `macos/Runner/AppDelegate.swift`, `windows/runner/flutter_window.cpp` |
| 診断情報を端末に保存 | 設定の「このアプリについて」で軽量版か詳細版を選び、端末に JSON ファイルを保存する | `lib/src/gakujo_web_app_diagnostics.dart` |
| データ管理画面 | 履歴、失敗キュー、お気に入り、期限、課題のキャッシュの件数を見て、まとめて削除できる | `lib/src/gakujo_web_app.dart` |
| 端末間の同期 | 設計は [star-sync.md](star-sync.md) | `lib/src/star_sync/`, `lib/src/widgets/star_sync_section.dart` |

## ファイルプレビュー

`web_scripts/preview/preview.ts` がファイルを1件受け取り、形式に合ったビューアを読み込みます。最初は閲覧用に開きます。

| 形式 | 表示と編集 |
| --- | --- |
| PDF | EmbedPDF で注釈を追加 |
| DOCX・XLSX・PPTX | [OOXML](https://github.com/ChristopherVR/ooxml) の各エディターで編集。狭い画面では Word の本文を折り返し、Excel は列と図の幅に合わせて最大50%まで縮小します。Office と書式やフォントが異なる場合があります |
| DOCM・XLSM・PPTM | VBA などを除いた一時コピーを閲覧専用で表示。Office 文書のレイアウトを読み込めない場合は本文の抽出を試みます |
| JPEG・PNG・WebP | PhotoSwipe で表示し、Cropper.js で切り抜きと回転 |
| テキスト | CodeMirror で編集し UTF-8 で保存 |
| CSV・TSV | 原文で開き、「表で表示」で Papa Parse を使って表に切り替えます。1万行、512列、10万セルまでが目安です |
| Markdown（.md・.markdown） | 原文で開き、「プレビュー」で markdown-it と GitHub Markdown CSS を使って表示します。HTML は文字として扱い、外部画像は読み込みません |
| 音声・動画 | WebView の再生コントロールと Mediabunny による区間の切り出し。保存できる形式は端末のコーデックに依存します |

CSV・TSV・Markdown の表示用ライブラリは初めて切り替えたときに読み込みます。編集中も表示を切り替えられます。共有や添付には原文を使います。拡張子がなくても MIME タイプで判別できる場合は表示を切り替えられますが、閲覧のみです。

「添付欄に反映」は元のファイルそのものを変更せず、選択中のファイルだけを置き換えます。「再提出用に保持」は配布・提出済みファイルの編集結果を端末内でアカウントとページごとに発行する書き込み専用 URL に送ってアプリに渡します。メモリに保持できるのは1件、最長30分です。ログイン画面に戻ったときやアカウント変更時にも破棄します。提出先で「編集したファイルを添付」を選んで確認すると、その欄にコピーが入ります。提出操作は利用者が行います。

「共有」は閲覧中なら元のファイル、編集中なら現在の内容を書き出したコピーを渡します。元の PDF は 512 MiB、その他の対応形式と編集後のコピーは 64 MiB が上限です。共有後も編集を続けられます。添付欄と再提出用のコピーは変わりません。

Android・iOS・macOS・Windows は [share_plus](https://pub.dev/packages/share_plus) で共有画面を開き、Linux は既定のメールアプリで宛先のない下書きを開き、添付を確認するよう案内します。メールアプリが未設定の場合、ブラウザーが設定されている場合、または共有用コピーのパスにカンマやアポストロフィが含まれる場合は、ファイルマネージャーでコピーを表示します。アプリの共有用キャッシュは受け渡し後、遅くとも1時間後に削除を試みます。終了中に期限を過ぎた分は次回のプレビュー起動時に削除します。プラグインと共有先が作成したコピーはこの処理の対象外です。

### ビルドと動作確認

```sh
npm --prefix web_scripts ci
npm --prefix web_scripts run build
npm --prefix web_scripts run check
node --test web_scripts/preview/media_trim.test.mjs
```

Linux では `python3 -m unittest discover -s test -p check_appimage_test.py` で、AppImage の起動確認が他のアプリの WebKit を誤検出しないことも確認します。

入口は `assets/preview/index.html` です。同じディレクトリの JS、CSS、WebAssembly、ライセンスは `web_scripts/preview/build.mjs` が生成します。依存パッケージを更新したら、生成物とライセンスもコミットしてください。

実際のループバックサーバーとブラウザーで確認するには、初回に `web_scripts/` で `npx playwright-core install chromium webkit` を実行し、リポジトリのルートから次のテストを実行します。

```sh
flutter test test/preview_browser.dart
```

既定は Chromium の sandbox 付き iframe です。環境変数 `PREVIEW_BROWSER=webkit` で Apple 版と同じポップアップ経路を確認できます。テキストの検索、リンク、画像の QR と回転、音声の切り取り、PDF の閲覧位置復元と最終ページの描画を検証します。模擬の提出画面では、編集中の戻る操作、日本語 CSV の BOM、複数選択時の差し替え、提出済みファイルの編集と選んだ欄への再添付を確認します。

共有テストでは、共有画面を開く直前にファイルを受け取って内容を検証します。外部送信はありません。PDF は各ページに 1 MiB のグレースケール画像を含み、既定で100ページです。`PREVIEW_PAGES` は4～511の整数で、上限付近の検証には数 GiB の空きメモリと共有用キャッシュの空き容量が必要です。

### ファイルとメモリの扱い

- アプリはランダムなトークンで保護したループバック URL から同梱資産だけを配信します。文書は `postMessage` で渡します。ビューアは外部の文書サービスや CDN を使いません。
- Linux では HTTPS ページ内の HTTP フレームを WebKitGTK がブロックするため、専用の `mbg-preview:` スキームを使います。ポータルの WebView に登録した URL 配下の GET だけをループバックに転送します。フレームの権限は `sandbox="allow-scripts"` のままです。
- Linux のコピー、外部リンク、共有、再提出用の保持はスクリプトチャネルを使います。Dart が最大 1 MiB ずつデータを取得し、画面やアカウントが変わったら中止します。Linux の共有は PDF も含めて 64 MiB までです。
- 編集対象と保存結果の上限は64 MiBです。Office は32 MiB、テキストは4 MiBまで読み込めます。
- PDF の上限は 512 MiB、2,000ページ、1回の描画は1,600万画素です。16 MiB 以上では親画面から File を渡します。EmbedPDF で開くときに全体をメモリに読み込み、ArrayBuffer の所有権を描画用 worker に渡します。プロセス全体のメモリ使用量はこの上限を超えます。閲覧位置の保存は従来どおり 64 MiB 以下の配布 PDF が対象です。
- 日本語の代替フォントは同梱の `NotoSansCJK-Regular.ttc` の先頭の JP フェイスをメモリ上で取り出し、GNU Unifont と併用します。フォントが埋め込まれていない文書では、元の字形や組版と異なることがあります。
- Linux 以外では、選択したテキストのコピーは `POST clipboard`、外部リンクは `POST open-link` を経由し、トークンと Origin を検証します。全環境でコピーできるのは UTF-8 で16 MiB、400万 UTF-16 コード単位までです。リンクはユーザー情報のない絶対 HTTP・HTTPS URL に限ります。

## 端末間同期のテスト

通常の `flutter test` では、偽の Google ドライブ API を使い、通信と2端末間の同期を確かめます。

## `scripts/` の一覧

| スクリプト | 用途 |
|---|---|
| `flutter_android_local_2fa_qa.sh` | Android の2段階認証の QA（上の節） |
| `package_ios_ipa.sh` / `generate_altstore_source.sh` | iOS の IPA と SideStore の source を作る（[release.md](release.md)） |
| `package_windows_inno.ps1` | Windows のインストーラーを作る（[release.md](release.md)） |
| `package_linux.sh` | Linux の tar.gz と deb を作る（[release.md](release.md)） |
| `build_appimage.sh` / `check_appimage.sh` | Linux の AppImage を作り、起動を確かめる（[release.md](release.md)） |
| `staged_release.py` | リリース workflow から GitHub Release を公開する |
| `verify_android_signature.py` / `verify_macos_release.sh` | リリース workflow で、APK の署名と macOS アプリの起動を確かめる |
| `test_darwin_secure_storage.sh` | 同梱の `flutter_secure_storage_darwin` のキーチェーン処理を、Swift のテストで確かめる |
| `build_qpdf_wasm.sh` / `build_pdfjs_cmaps.py` | 添付ファイルの圧縮に使う qpdf の WebAssembly 版と、pdf.js のファイルを作る |

同梱しているサードパーティのコードと、そこに入れた修正は [NOTICE.md](../NOTICE.md) にあります。再配布するときや、大きく変更したものを配布するときは、`LICENSE.md` と `NOTICE.md` を含めてください。
