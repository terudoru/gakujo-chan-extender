# More Better Gakujo

新潟大学の学務情報システム（学情）をアプリの中で開き、ログイン、2段階認証、資料の保存などを楽にする非公式アプリです。Android、iOS/iPadOS、Windows、macOS、Linux に対応します。Slop。

[最新版をダウンロード](https://github.com/terudoru/gakujo-chan-extender/releases/latest)

| ログインを自動入力 | 資料を授業ごとに保存 | 使うページへすぐ移動 | 連絡通知にスター |
|---|---|---|---|
| <img src="docs/images/login.png" width="200" alt="ログインIDとパスワード、2段階認証の秘密鍵を保存する設定画面"> | <img src="docs/images/downloads.png" width="200" alt="資料を授業ごとのフォルダに仕分けて保存する設定画面"> | <img src="docs/images/menu.png" width="200" alt="成績、レポート、連絡通知などが並ぶメニュー"> | <img src="docs/images/starred.png" width="200" alt="スターを付けた連絡通知の一覧"> |

画面の内容は架空の例です。

## 使い方

| ページ | 内容 |
|---|---|
| [インストールと更新](https://github.com/terudoru/gakujo-chan-extender/wiki/インストールと更新) | OS ごとの入れ方と更新、Linux での使い方 |
| [はじめての設定](https://github.com/terudoru/gakujo-chan-extender/wiki/はじめての設定) | ログイン、2段階認証、資料の保存先 |
| [機能一覧](https://github.com/terudoru/gakujo-chan-extender/wiki/機能一覧) | 全機能の索引 |
| [授業カレンダー連携](https://github.com/terudoru/gakujo-chan-extender/wiki/授業カレンダー連携) | 授業の予定をカレンダーに入れる |
| [コネクタ](https://github.com/terudoru/gakujo-chan-extender/wiki/コネクタ) | 授業予定や課題、連絡、資料のテキストなどを選んでコピーする。MCP・REST API で共有する場合は[自分でサーバーを用意する（セルフホスト）](connector/README.md#セルフホスト) |
| [同期とバックアップ](https://github.com/terudoru/gakujo-chan-extender/wiki/同期とバックアップ) | 端末間の同期、バックアップ、データの削除 |
| [困ったとき](https://github.com/terudoru/gakujo-chan-extender/wiki/困ったとき) | 症状ごとの直し方と、不具合・要望の送り方 |

コネクタには一般向けの公式サーバーがありません。サーバーを用意せずに使う場合は、「内容を確認」→「コピー」でほかのアプリに渡せます。[共有できる項目と接続手順](connector/README.md)もご覧ください。コネクタは v0.80.1 には含まれていません。

## 開発

参加のしかたは [CONTRIBUTING.md](CONTRIBUTING.md) にあります。相談は [Discussions](https://github.com/terudoru/gakujo-chan-extender/discussions) へどうぞ。

| 資料 | 内容 |
|---|---|
| [wiki の「開発に参加する」](https://github.com/terudoru/gakujo-chan-extender/wiki/開発に参加する) | はじめてのビルド、アプリの仕組み |
| [docs/development.md](docs/development.md) | 開発環境、ビルド、テスト、コードの構成 |
| [docs/release.md](docs/release.md) | リリースの手順、署名、配布ファイル、Google OAuth クライアント |
| [docs/star-sync.md](docs/star-sync.md) | 端末間同期の設計 |
| [LICENSE.md](LICENSE.md) / [NOTICE.md](NOTICE.md) | ライセンス、上流プロジェクト、同梱しているサードパーティのコード |
