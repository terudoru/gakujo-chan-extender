# 通知事項

このアプリは、独立したFlutterリポジトリとして公開しています。

このアプリは More-Better-Gakujo / Gakujo-chan-extender 系のアイデアを参考にし、
Flutter の WebView 向けに実装したものです。Android、iOS/iPadOS、Windows、macOS、Linux で動きます。

このアプリ自体のコードは MIT License で公開しています（[LICENSE.md](LICENSE.md)）。
以下の同梱物には、それぞれのライセンスが適用されます。

主な上流プロジェクト:

- https://github.com/koji-genba/gakujo-chan-extender

関連するフォーク:

- https://github.com/yangniao23/gakujo-chan-extender

上流のブラウザ拡張機能のREADMEには、元の作者が2024年4月1日以降は
メンテナンスできない旨が記載されています。そのため、このアプリは
公式の上流リリースではなく、非公式な独立継続版として扱ってください。

このアプリは、新潟大学および元のブラウザ拡張機能の作者と関係ありません。

同梱しているサードパーティのコード:

- `third_party/webview_flutter_windows`: webview_flutter_windows 1.2.0
  （BSD 3-Clause、https://github.com/omar-hanafy/webview_flutter_windows）。
  タッチパッドのスクロール処理を修正しています。ライセンスは同ディレクトリの
  `LICENSE` を参照してください。
- `third_party/webview_flutter_linux`: webview_all_linux 1.4.9
  （MIT、https://github.com/abandoft/webview_all）。
  webview_flutter 向けに移植しています。ライセンスは同ディレクトリの
  `LICENSE` を参照してください。
- `assets/js/upload_compression/`: 添付ファイル圧縮に使う pdf.js 3.11.174
  （Apache-2.0、Mozilla）、pdf-lib 1.17.1（MIT）、JSZip 3.10.1（MIT）。
  qpdf 12.4.4 の WebAssembly 版（Apache-2.0、Emscripten 4.0.14 でビルド）は
  zlib 1.4 と IJG libjpeg 9f を含みます。This software is based in part on the work
  of the Independent JPEG Group.
  pdf.js の動的な字形評価を無効化し、worker の注釈、フォント対応表、
  シェーディング解析に処理量の上限と診断転送を追加しています。
  IJG 9f の README は `LICENSE.libjpeg-9f`、その他のライセンスは
  同ディレクトリの `LICENSE.*` を参照してください。

- `third_party/flutter_secure_storage_darwin`: flutter_secure_storage_darwin 0.3.2
  （BSD 3-Clause）。macOS のキーチェーンでの `readAll` を修正しています。
  ライセンスは同ディレクトリの `LICENSE` を参照してください。
- `third_party/flutter_secure_storage_windows`: flutter_secure_storage_windows 4.2.2
  （BSD 3-Clause）。Windows でのデータ消失を防ぐ修正をしています。
  ライセンスは同ディレクトリの `LICENSE` を参照してください。
- `assets/preview/` は EmbedPDF 3.9.0（Apache-2.0、PDFium ベースの WebAssembly を含む）、
  PhotoSwipe 5.4.4（MIT）、CodeMirror 6（MIT）を使用しています。
  Office の表示と編集には docx-vanilla-viewer、pptx-vanilla-viewer、xlsx-vanilla-viewer（Apache-2.0）、
  画像の編集には Cropper.js（MIT）、Markdown と CSV の表示には markdown-it、Papa Parse、
  github-markdown-css（いずれも MIT）、音声と動画の処理には Mediabunny（MPL-2.0）を使用しています。
  EmbedPDF のリンクとコピーの処理はアプリの機能に接続し、永続ストレージを無効にしています。
  ライセンスと第三者の告知は `assets/preview/NOTICES` と `assets/licenses/pdfium/` にあります。
- `assets/preview/` に含まれる次のライブラリは MPL-2.0 です。どちらも変更せずに結合・圧縮しています。
  ソースコードは次の場所から入手できます。
  - Mediabunny 1.66.8: https://github.com/Vanilagy/mediabunny （npm: https://www.npmjs.com/package/mediabunny/v/1.66.8）
  - mtx-decompressor 1.9.0: https://github.com/ChristopherVR/mtx-decompressor （npm: https://www.npmjs.com/package/mtx-decompressor/v/1.9.0）
- アプリの標準フォントに [LINE Seed JP](https://seed.line.me/index_jp.html)（© LY Corporation、SIL OFL 1.1）を使用しています。
  ライセンスは `assets/licenses/LINESeedJP-OFL.txt` にあります。
- kawaii テーマに [Mochiy Pop One](https://github.com/fontdasu/Mochiypop)（Copyright 2020 The Mochiypop Project Authors、SIL OFL 1.1）を使用しています。
  ライセンスは `assets/licenses/MochiyPopOne-OFL.txt` にあります。
- PDF の代替フォントに Noto Sans CJK と GNU Unifont 18.0.01（SIL OFL 1.1）を使用しています。
  ライセンスは `assets/licenses/` にあります。
- macOS 版のアプリ内更新に Sparkle 2.9.6（MIT、https://github.com/sparkle-project/Sparkle）を使用しています。
  bsdiff、sais-lite、Ed25519 などの第三者のコードを含みます。ライセンスは `assets/licenses/Sparkle.txt` にあります。

アプリ内では「設定 > このアプリについて > オープンソースライセンス」でこれらと依存パッケージのライセンスを表示できます。
