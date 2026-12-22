# チームでの開発

分担する前に [チームで分担するための共有事項](docs/team-development.md) を確認する。
共有済みの仕様、Issue ごとの担当範囲、並行して進める方法、着手時に決めることをまとめている。

## 開始する

README に沿って `mise install` で Flutter・JDK を入れ、Android の環境を用意する。
ツールのバージョンは `mise.toml`、依存バージョンは `pubspec.lock` を共有する。
Flutter を更新する PR では `mise.toml` と `pubspec.yaml` の両方を変更し、Android のビルド・起動テストを実行する。

## 変更する

Issue に目的と完了条件を書き、タスクごとのブランチで開発する。
PR には変更内容、確認方法、未確認の環境を記載する。別メンバー 1 人以上がレビューし、PR の解析・画面テストが成功したら `main` へ取り込む。
`main` へのマージ後はベータ版を自動公開する。[ベータ版の運用](docs/beta-releases.md) を確認する。

コードの層の分け方（View・ViewModel・UseCase・Repository・Service・Model）と写真の処理の流れは [アーキテクチャ](docs/architecture.md) を参照する。
層の向きは `test/architecture_test.dart` が検査する。

AI エージェント（Claude Code・Codex）向けの指示はリポジトリ直下の `AGENTS.md` にまとめている。Claude Code は `CLAUDE.md` からそれを読み込む。
詳しい手順は skill として `.agents/skills/` に置いている（Codex はここを、Claude Code はリンクの `.claude/skills/` を読む）。
`camereon-architecture` はコードの置き場所と守る不変条件、`camereon-pr-workflow` はブランチから PR・実機確認・マージまでの手順とコミットの書式、`camereon-review` はエージェントがレビューするときの観点。決まりを変えたら `AGENTS.md`・skill・`docs/architecture.md` を同じ PR で更新する。
skill を足す・直すときは skill-creator を使う（`AGENTS.md` の「skill を作る・直すとき」）。

機能をまたいで受け渡す型は `lib/core/photo/` に置く。

| 型 | 内容 |
| --- | --- |
| `SourcePhoto` | 編集の元画像。向きを正規化しメタデータを除いたバイト列と画素サイズ |
| `HideRegion` | 隠す範囲。`SourcePhoto` の画素座標の整数の外接矩形（外側へ丸める）と、形（長方形・楕円・多角形の頂点） |
| `RedactedJpeg` | 隠す塗りを焼き込んだ保存用 JPEG |
| `PhotoProcessor` | `normalize`（撮影画像 → `SourcePhoto`）と `redact`（→ `RedactedJpeg`） |
| `PhotoSaver` | `RedactedJpeg` をギャラリーに保存し、`SaveResult` を返す |

撮影 → `PhotoProcessor.normalize` → 編集画面で `HideRegion` を選ぶ → `PhotoProcessor.redact` → `PhotoSaver.save` の順に渡す。
検出機能（顔・テキスト）も候補を `HideRegion` で返す。

## PR 前の確認

```sh
dart format lib test integration_test web_preview
mise run check
```

画面の見た目と操作の流れは、PR に自動で付く「🖥️ 画面プレビュー（Web）」のリンクからブラウザで確かめられる。撮影・編集・設定・写真一覧が並び、スマホでも開ける。カメラと文字の読み取りはサンプルで代わりにしているので、端末での動きは確認用 APK で確かめる（[Web プレビュー](docs/web-preview.md)）。

Android・iOS のビルドは PR ごとに CI が行うので、ローカルでビルドしなくてよい。OS 固有の設定や依存を変更したら、CI のビルドが通ることと確認用 APK での動作を確かめる。
実機での確認は、PR に自動で付く「Android 確認用 APK」のリンクから入れて行う（[ベータ版の運用](docs/beta-releases.md)）。エミュレーターでの確認は必須にしない。
実機が手元にないときは、同じリポジトリ内の main 向け PR に `android-lab` ラベルを付ける。ビルドの前後どちらでもよい。ラベルが付いている間は push のたびに最新の確認用 APK を共有端末に配信する。PR の確認用 APK コメントから「Android Lab で PR を開く」を選び、開発チームの GitHub アカウントでログインする。ラベルの検出には通常約2分かかり、予約中なら終了まで待つ。コミットが一致したら「15分予約」を押す。別の PR に切り替わっていたらリンク先で再配信できる。

背面カメラには架空の配送ラベルが映る。試す画像は合成データを使う。利用後は「利用を終了」を押し、自動配信が不要になったらラベルを外す。
統合テストが必要なときはローカル（`mise run device-test`）で行う。
`.github/workflows/mobile.yml` は静的解析・画面テストとベータ版の公開を行う。
デモ APK は `.github/workflows/android-demo.yml` を手動実行する（ビルド設定を変える PR では自動実行）。
端末上の起動テストは PR に `device-test` ラベルを付けるか、`.github/workflows/android-device-tests.yml` を手動実行する。

署名鍵、SDK のローカルパス、画像に含まれる個人情報をコミットしない。
デモ配布・レビュー・結合確認の担当も、実装担当と同じように Issue に記録する。
