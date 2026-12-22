# 開発に参加する

## 書く場所

| 内容 | 場所 |
|---|---|
| 不具合、具体的な要望 | [Issue](https://github.com/terudoru/gakujo-chan-extender/issues/new/choose) |
| 使い方の質問 | [Discussions の Q&A](https://github.com/terudoru/gakujo-chan-extender/discussions/categories/q-a) |
| 実装の相談、まだまとまっていない案 | [Discussions](https://github.com/terudoru/gakujo-chan-extender/discussions) の「開発」「アイデア」 |
| 脆弱性 | [非公開の報告](SECURITY.md) |

## 変更を送る

1. 小さな修正はそのまま Pull Request にする。画面や保存形式が変わるもの、数日かかるものは、書き始める前に Issue か Discussions の「開発」で相談する。
2. 既存の Issue に取り組むときは、重複を防ぐため、始めることをコメントする。
3. リポジトリを fork し、`main` からブランチを1本切る。未マージのブランチの上に次のブランチを作らない。
4. 変更し、下のテストを通す。準備は[開発ガイド](docs/development.md#開発環境)にある。
5. `terudoru/gakujo-chan-extender` の `main` に Pull Request を送る。途中で意見がほしいときは Draft にする。

```sh
flutter analyze lib test
flutter test
npm --prefix web_scripts run check
```

このリポジトリは `koji-genba/gakujo-chan-extender` の fork なので、Pull Request の送り先に上流が選ばれることがあります。`gh` では送り先を指定してください。

```sh
gh pr create --repo terudoru/gakujo-chan-extender --base main
```

## Pull Request の決まり

- 1つの Pull Request で扱う目的は1つにする。
- `lib/src/generated/*.g.dart` は手で直さず、`web_scripts/src/` を直して `npm --prefix web_scripts run build` で作り直し、一緒にコミットする。
- 署名鍵とパスワードをコミットしない。テストデータやスクリーンショットに、氏名、学籍番号、成績など学情の個人データを入れない。
- 手元でビルドできない OS は CI に任せ、試していないことを本文に書く。
- 使い方が変わるときは、[wiki](https://github.com/terudoru/gakujo-chan-extender/wiki) に書く内容も本文に添える。

CI は Android、iOS、macOS、Windows、Linux でビルドします。はじめての人の Pull Request では、メンテナーが承認するまで CI は始まりません。すべて通ったら、メンテナーが確認してマージします。

AI エージェントを使うときは [AGENTS.md](AGENTS.md) を読ませてください。
