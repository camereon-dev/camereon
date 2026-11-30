---
name: camereon-pr-workflow
description: camereon の変更をブランチ作成から確認・PR・実機確認・マージまで進める手順。「PR 作って」「コミットして」「マージして」「確認用 APK」「実機で確かめたい」「CI が落ちた」「リリースされた？」など、camereon の変更を共有・取り込み・配布するときは必ず使う。エミュレーターで確かめるべきか迷ったときや、iOS の確認をどうするか決めるときにも使う。
---

# camereon の変更の進め方

チームは Android を持つメンバーが1人、ほかは iPhone。エミュレーターでの確認より、**PR ごとに配られる APK を実機で試す**ことを優先する。常に守る要点は `AGENTS.md`、コードの置き場所や設計の決まりは `camereon-architecture` skill を参照する。

## 1. ブランチを切る

```sh
git fetch origin
git checkout -b <種類>/<内容> origin/main   # 例: feat/address-labels, fix/face-edge
```

- `main` に直接コミットしない。`main` へのマージで自動的にベータ版が公開されるため。
- 種類は `feat`（機能）、`fix`（不具合）、`refactor`（挙動を変えない整理）、`test`、`docs`、`ci`、`chore`。

## 2. 変更したら確かめる

```sh
dart format lib test integration_test
mise run check        # pub get・format の検査・flutter analyze・flutter test
```

- `mise` がなければ `flutter analyze` と `flutter test` を直接実行する。
- Android の Kotlin・Manifest・Gradle を変えたら、ローカルでビルドが通るか確かめる: `flutter build apk --release --target-platform android-arm64`
- iOS の Swift・Info.plist・Podfile を変えたら:
  - Swift ファイルを足した・消したなら `ios/Runner.xcodeproj/project.pbxproj` も直す。
  - Xcode のある Mac で `flutter build ios --no-codesign` か実機インストール（`docs/ios-development.md`）を iOS メンバーに頼み、PR にそう書く。Xcode がない環境では iOS は「未ビルド」と明記する。
- エミュレーターは既定では使わない。統合テスト（`integration_test/`）が必要なときだけ、PR に `device-test` ラベルを付けるか `mise run device-test` を使う。

## 3. コミットする

形式: `<種類>(<範囲>): 日本語の要約`。本文に箇条書きで「何を・なぜ」を書く。

```
fix(face): 見切れた顔を端で切った形で隠す

- 画像内に切り詰めてから楕円を描いていたため、見切れた顔が小さな丸になっていた
- 元の大きさの楕円を画像の端で切り取る
```

- コミットしないもの: 署名鍵とパスワード（`android/app/preview.p12` だけは確認用アプリ専用に公開している例外）、`ios/Flutter/Signing.xcconfig`、`.claude/settings.local.json`、個人情報が写った写真。テスト用の写真は合成画像か架空の住所を使う。
- 共有ブランチで `git push --force` や履歴の書き換えをしない。

## 4. PR を作る

```sh
git push -u origin <ブランチ>
gh pr create --base main --title "<日本語のタイトル>" --body-file <本文ファイル>
```

本文は次の形にする。読むのは学生のチームメンバーなので、専門用語には短い説明をつける。

```markdown
## 概要
何のための変更か（1〜3行）

## 変更点
- 箇条書き

## 確認
- `mise run check` の結果（テスト件数）
- 実機・ビルドで確かめたこと / 確かめていないこと（iOS、Android 実機など）

## 判断が必要なこと（あれば）
```

## 5. 確認用 APK で実機確認する

- 同じリポジトリのブランチから PR を作ると、push のたびに **PR APK** ワークフローがビルドし、PR に「📱 Android 確認用 APK」コメント（ダウンロードリンク）が付く。約4分かかる。
- アプリ名は「camereon PR」。ベータ版とは別アプリとして入り、どの PR のビルドでも上書き更新できる。
- 状況の確認: `gh pr checks <番号> --watch`。リンクの取得: `gh pr view <番号> --json comments --jq '.comments[].body'`
- 端末側（Kotlin / Swift）や画像処理を変えた PR は、何を試してほしいかを具体的に書く（例: 「見切れた顔の写真で、顔の形に沿って隠れるか」）。
- 実機で見た結果は PR のコメントに残す。

## 6. レビューとマージ

- 別のメンバー1人以上がレビューする。観点は `camereon-architecture` の「レビューの観点」。
- CI（Format, analyze and widget tests）が通り、必要な実機確認が済んでからマージする。
- マージはマージコミットで行う: `gh pr merge <番号> --merge`
- 同じファイルに触る PR が複数あるときは、順番を決めて1つずつマージする。後の PR は `main` を取り込んで（`git merge origin/main`）競合を解消し、テストを通してから push する。
- PR を閉じると確認用 APK の Release は自動で消える。

## 7. マージ後

- `main` へのマージで **Checks and beta release** が走り、署名済みのベータ版（`v0.1.0-beta.<番号>`）が GitHub Releases のプレリリースとして公開される。ベータ版は上書き更新でき、取得済みのデータも残る。
- 公開の確認: `gh release list --limit 3`
- iOS には自動配布の仕組みがない（TestFlight は未導入）。iOS メンバーは Mac から `docs/ios-development.md` の手順で入れる。

## CI が落ちたとき

- **Format, analyze and widget tests**: ローカルで `mise run check` を実行して同じエラーを出し、直してから push する。`dart format` の差分だけなら `dart format lib test integration_test`。
- **Build PR APK / Build Android demo APK**: Kotlin のコンパイルエラーや Manifest の衝突が多い。ローカルで `flutter build apk --release --target-platform android-arm64` を実行して確かめる。
- テストを消したり緩めたりして通すのは最後の手段。消すなら、そのテストが確かめていた挙動がもう存在しない理由を PR に書く。
