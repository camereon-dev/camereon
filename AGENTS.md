# camereon — AI エージェント向けの指示

Claude Code・Codex など、このリポジトリで作業するエージェントが最初に読むファイル。人間向けの説明は `README.md` と `CONTRIBUTING.md`。

## このアプリ

写真に写った日本の住所・電話番号・顔を、端末内で検出して隠してから保存・共有する Flutter アプリ（Android / iOS）。
**隠し漏れと、元写真やメタデータ（EXIF・GPS）の流出がいちばん重い不具合**。迷ったら隠す側・流出しない側に倒す。

チームは学生。Android を持つのは1人で、ほかは iPhone。ユーザーへの返答、コミット、PR、Issue、画面の文言は日本語で書く。

## コマンド

```sh
mise run check                     # format の検査・flutter analyze・flutter test（PR 前に必ず）
dart format lib test integration_test web_preview
flutter test test/architecture_test.dart   # 層の決まりの検査
mise run web-preview               # 撮影・編集・設定・写真一覧を Chrome で並べて開く
```

APK・iOS のビルドとエミュレーターでの確認は、ローカルでは行わない。PR を出すと CI が Android・iOS をビルドし、実機確認は PR に自動で付く「Android 確認用 APK」で行う。画面の見た目と操作の流れは、PR に付く「画面プレビュー（Web）」でも確かめられる（`docs/web-preview.md`）。

## コードの置き場所

```
View        lib/features/<機能>/*_screen.dart, widgets/, lib/ui/   表示と操作の受け付け
ViewModel   lib/features/<機能>/*_view_model.dart                画面の状態と段取り（1画面に1つ）
UseCase     lib/usecases/        複数の Service をまたぐ手順（状態を持たない）
Repository  lib/repositories/    アプリ全体で共有する状態（今は設定だけ）
Service     lib/services/        端末・ファイル・OCR・カメラ。MethodChannel はここにしか書かない
Model       lib/core/            データと判定ルール（住所・番号・顔）。他の層に依存しない
Web 確認用  web_preview/         PR の Web プレビュー。端末の機能を代わりに差し替えて画面を並べる。lib/ からは使わない
```

- `dart:io`・`package:path_provider/`・`package:camera/`・`rootBundle` は `lib/services/` で使う。A4 で移す既存箇所は `test/architecture_test.dart` に列挙している。
- 依存は上から下へ一方向。`test/architecture_test.dart` が検査する。テストが落ちたら置き場所を見直す。
- View は配置・ダイアログ・メッセージ・触覚フィードバック・画面遷移だけ。状態と段取りは ViewModel に置く。ViewModel は Widget・BuildContext・provider を知らない。
- ロジックと認識は ViewModel・UseCase・Model の単体テストで確かめる。Widget テストは表示と操作だけにする。
- 端末の機能と写真の加工は `AppServices`（`lib/services/app_services.dart`）にまとめ、`AppScope`（`lib/app.dart`）が provider で全画面に配る。新しく足すものも必ずここに入れる。Web で動かないもの（MethodChannel・プラグイン）は `web_preview/preview_services.dart` に代わりを足す。
- View は `context.read<AppServices>()` で最初に1回だけ取り出し、`XxxViewModel.of(services, ...)` に渡す。View は UseCase や個別の Service を import しない。Widget の中で `PlatformPhotoSaver()` のように実物を作らない。
- 写真の解析は `analysisPixels(photo)` を使い、自分でデコードし直さない。
- 名前の最後で層が分かるようにする: `〜Screen`・`〜ViewModel`・`〜Repository`・`〜Service`、UseCase は動詞（`LoadPhoto`）。`〜Controller` は使わない。
- コメントは日本語で、1行に短く。「なぜ・何のため」を書き、コードを読めば分かる「何をしているか」は書かない。
- 詳しくは `docs/architecture.md`。まだ決まりどおりになっていない箇所は、その「既知の改善点」と Issue #74 にある。

## 守ること

1. `SourcePhoto` は向きを画素に反映済みで、メタデータを含まない。作るのは `PhotoProcessor.normalize` だけ。
2. `HideRegion` は `SourcePhoto` の画素座標。縮小画像で検出した座標は必ず元に戻す。
3. 保存・共有するのは隠す範囲を焼き込んだ `RedactedJpeg` だけ。
4. 撮影の一時ファイル（加工前の写真）は残さない（`CaptureFilesService`）。OCR の文字列や画像をログ・ファイルに出さない。
5. 自動検出が終わるまで写真はぼかし、保存もさせない。
6. 署名鍵・パスワード・個人情報が写った写真をコミットしない（`android/app/preview.p12` だけは確認用アプリ専用に公開している例外）。
7. `main` に直接コミットしない。`git push --force` や共有履歴の書き換えをしない。

## Skills

作業の種類に応じて、該当する skill を読んでから進める。本体は `.agents/skills/`（Codex が読む場所）にあり、`.claude/skills` はそこへのリンク（Claude Code が読む場所）。

| skill | 読むとき |
|---|---|
| `.agents/skills/camereon-architecture/SKILL.md` | `lib/`・ネイティブ・テストを追加・変更・リファクタリング・レビューするとき |
| `.agents/skills/camereon-pr-workflow/SKILL.md` | ブランチ・コミット・PR・実機確認・マージ・CI の対応をするとき。コミットの分け方とメッセージの書式もここ |
| `.agents/skills/camereon-review/SKILL.md` | PR やブランチの変更をレビューするとき、PR を出す前に見直すとき |

決まりを変えたら、このファイル・該当する skill・`docs/architecture.md` を同じ PR で更新する。

### skill を作る・直すとき

skill-creator を使う（Claude Code は `skill-creator` プラグイン、Codex は組み込みの `skill-creator`）。手順を思いつきで書くと、呼ばれない skill や、読んでも動けない skill になりやすいため。

- 置き場所は `.agents/skills/<camereon-〜>/SKILL.md`。長い手順や例は同じ場所の `references/` に分け、SKILL.md からいつ読むかを書く。
- `description` に「何をするか」と「いつ使うか」を、ユーザーが実際に言いそうな言い回しつきで書く。skill が呼ばれるかどうかはここだけで決まる。空白の後の `#`（「PR #12」など）は YAML のコメントになり、そこから後ろが消えるので書かない。
- 本文は日本語で、命令だけでなく理由を書く。`AGENTS.md` や他の skill と同じことを繰り返さず、参照する。
- 足したら上の表と `CONTRIBUTING.md` の一覧に加える。
- 作ったら、実際の PR やブランチを題材にサブエージェントで1回使わせ、迷った点を聞いて直す。
