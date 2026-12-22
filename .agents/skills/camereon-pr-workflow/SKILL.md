---
name: camereon-pr-workflow
description: camereon の変更をブランチ作成からコミット・PR・CI・実機確認・マージまで進める手順と、コミットの分け方・メッセージの書式。「PR 作って」「コミットして」「コミットまとめて」「マージして」「確認用 APK」「実機で確かめたい」「CI が落ちた」「リリースされた？」「レビューの指摘を直して push して」など、camereon の変更を記録・共有・取り込み・配布するときは必ず使う。ビルドやエミュレーターで確かめるべきか迷ったとき、iOS の確認をどうするか決めるときにも使う。
---

# camereon の変更の進め方

チームは学生で、Android を持つのは1人、ほかは iPhone。だから確認は**CI のビルドと、PR ごとに配られる APK を実機で試すこと**を中心にする。コードの決まりは `camereon-architecture`、レビューは `camereon-review` skill を見る。

PR は**マージコミットで取り込む**ので、ブランチのコミットがそのまま `main` の履歴に残る。コミットを目的ごとに分け、メッセージをそろえるのはそのため。

## 1. ブランチを切る

```sh
git fetch origin
git switch -c <種類>/<内容> origin/main   # 例: feat/address-labels, fix/face-edge
```

- `main` に直接コミットしない。`main` へのマージで自動的にベータ版が公開されるため。
- `<種類>` はコミットと同じ（下の表）。`<内容>` は英小文字とハイフンで短く。

## 2. 変更したら確かめる

```sh
dart format lib test integration_test web_preview
mise run check        # pub get・format の検査・flutter analyze・flutter test
```

- `mise` がなければ `flutter analyze` と `flutter test` を直接実行する。
- **APK・iOS のビルドはローカルで行わない。** PR を出すと CI が両方ビルドする（下の「5. CI」）。ローカルで数分かけても CI と同じことしか分からない。Kotlin・Swift のコンパイルエラーも CI で分かる。
  - 例外は、CI のビルドが落ちて、ログだけでは原因が分からないとき。そのときだけ `flutter build apk --release --target-platform android-arm64` を使う。
- Swift ファイルを足した・消したら `ios/Runner.xcodeproj/project.pbxproj` も直す（Xcode の外で足すと登録されず、iOS のビルドが壊れる）。
- エミュレーターは使わない。統合テスト（`integration_test/`）が要るときだけ、PR に `device-test` ラベルを付ける。

## 3. コミットする

### メッセージの書式

```
<種類>(<範囲>): <日本語の要約>

- 何を変えたか・なぜか（箇条書き。要約で足りれば省く）
- 前はどうなっていて何が困ったか

Refs #74
```

- 要約は「〜する」で終わる文で、句点なし、おおむね40字以内。何が良くなるかが分かるように書く（✕「修正」「対応」だけ）。
- 本文は「なぜ」を中心に。コードを読めば分かる手順は書かない。
- Issue に関係するなら最後に `Refs #番号`、閉じるなら `Closes #番号`。
- エージェントの `Co-Authored-By` などの末尾行は、各ツールの決まりに従って付けてよい。

| 種類 | 使うとき |
|---|---|
| `feat` | できることが増える・変わる |
| `fix` | 不具合を直す（隠し漏れ・流出の修正もこれ） |
| `refactor` | 挙動を変えない整理・名前の変更 |
| `test` | テストだけを足す・直す |
| `docs` | 文書・skill・`AGENTS.md`・コメントだけ |
| `ci` | `.github/` のワークフローや Actions |
| `chore` | 依存の更新・設定・その他 |

`<範囲>` は変えた場所を1語で。よく使うもの: `camera`・`editor`・`library`・`settings`（画面）、`address`・`phone`・`face`・`redaction`（検出と隠し方）、`privacy`（流出対策）、`android`・`ios`（端末側）、`deps`、`skills`。全体にわたるなら省く（`refactor: ...`）。

```
fix(face): 見切れた顔を端で切った形で隠す

- 画像内に切り詰めてから楕円を描いていたため、見切れた顔が小さな丸になっていた
- 元の大きさの楕円を画像の端で切り取る
```

### コミットの分け方

**1コミット = 1つの目的**にし、それぞれでテストが通る状態にする。あとで `git revert` や `git bisect`（どのコミットで壊れたか探すこと）をしやすくするため。

- 分ける: 挙動の変更と、それに先立つ整理（`refactor` を先に）／依存の更新と、それに合わせたコードの変更／目的の違う2つの修正／大量の `dart format` だけの差分。
- まとめる: 機能と、そのテスト／途中の「wip」「typo」「やっぱり戻す」／レビュー指摘の小さな直し（push 前なら元のコミットへ）。
- `AGENTS.md`・skill・`docs/architecture.md` は、決まりを変えたコードと同じ PR に入れる（別コミットでよい）。

**PR を出す前に必ず整える。** `git log --format='%h %s' origin/main..HEAD` と `git diff --stat origin/main...HEAD` を見て、上の決まりに合うか確かめる。直し方（対話なしでできる手順）は `references/commits.md`。

- push 済みのコミットは書き換えない（`git push --force` をしない）。push 後の直しは新しいコミットで足す。
- コミットしないもの: 署名鍵とパスワード（`android/app/preview.p12` だけは確認用アプリ専用に公開している例外）、`ios/Flutter/Signing.xcconfig`、`.claude/settings.local.json`、個人情報が写った写真。テスト用の写真は合成画像か架空の住所を使う。

## 4. PR を作る

```sh
git push -u origin <ブランチ>
gh pr create --base main --title "<種類>(<範囲>): <日本語の要約>" --body-file <本文ファイル>
```

- タイトルはコミットと同じ書式。コミットが1つならその要約と同じでよい。
- 出す前に `camereon-review` の観点でセルフレビューする。

本文は次の形にする。読むのは学生のチームメンバーなので、専門用語には短い説明をつける。

```markdown
## 概要
何のための変更か（1〜3行）

## 変更点
- 箇条書き（コミットごとの内容が分かるように）

## 確認
- `mise run check` の結果（テスト件数）
- CI でのビルド（Android・iOS）の結果。出した直後なら「CI 待ち」
- 実機で確かめたこと / 確かめていないこと

## 実機で確かめてほしいこと（あれば）
- 例: 見切れた顔の写真で、顔の形に沿って隠れるか（Android の確認用 APK）

## 判断が必要なこと（あれば）
```

## 5. CI と確認用 APK

PR を出すと、push のたびに次が走る。`gh pr checks <番号> --watch` で待つ。

| チェック | 内容 |
|---|---|
| Format, analyze and widget tests | format・analyze・全テスト |
| Build PR APK | 確認用 APK（約4分）。PR に「📱 Android 確認用 APK」のリンクが付く |
| Build web preview | 画面を並べた Web プレビュー。PR に「🖥️ 画面プレビュー（Web）」のリンクが付き、Deploy website の反映後に開ける |
| Build unsigned iOS release | 署名なしの iOS ビルド（Swift のコンパイル・pbxproj の登録漏れが分かる） |
| Build Android demo APK | `android/`・依存・ビルドスクリプトを変えたときだけ |

- 確認用 APK のアプリ名は「camereon PR」。ベータ版とは別アプリとして入り、どの PR のビルドでも上書き更新できる。リンクは `gh pr view <番号> --json comments --jq '.comments[].body'`。
- 端末側（Kotlin / Swift）や画像処理を変えた PR は、何を試してほしいかを具体的に書く。実機で見た結果は PR のコメントに残す。
- 画面の見た目・文言・操作の流れだけを変えた PR は、Web プレビューで見てほしい画面と大きさ（小さい画面・文字 200% など）を書く。iPhone しか持たないメンバーもブラウザで確かめられる。カメラ・OCR・顔検出はサンプルで代わりにしているので、それらの動きは確認用 APK で確かめる（`docs/web-preview.md`）。
- iOS の実機確認は、Mac を持つメンバーが `docs/ios-development.md` の手順で入れて行う（TestFlight は未導入）。できなければ PR に「iOS 実機は未確認」と書く。

## 6. レビューとマージ

- 別のメンバー1人以上がレビューする。エージェントのレビューは `camereon-review` に従う。
- CI がすべて通り、必要な実機確認が済んでからマージする: `gh pr merge <番号> --merge`
- 同じファイルに触る PR が複数あるときは、順番を決めて1つずつマージする。後の PR は `git merge origin/main` で取り込み、競合を解消してテストを通してから push する（rebase して force push しない）。
- PR を閉じると確認用 APK の Release は自動で消える。

## 7. マージ後

- `main` へのマージで **Checks and beta release** が走り、署名済みのベータ版（`v0.1.0-beta.<番号>`）が GitHub Releases のプレリリースとして公開される。確認: `gh release list --limit 3`

## CI が落ちたとき

- **Format, analyze and widget tests**: ローカルで `mise run check` を実行して同じエラーを出し、直してから push する。format だけなら `dart format lib test integration_test`。
- **Build PR APK / Build Android demo APK / Build unsigned iOS release**: まず `gh run view <run-id> --log-failed` でログを読む。Kotlin・Swift のコンパイルエラー、Manifest の衝突、pbxproj の登録漏れが多い。ログで分からないときだけローカルでビルドする。
- テストを消したり緩めたりして通すのは最後の手段。消すなら、そのテストが確かめていた挙動がもうない理由を PR に書く。
