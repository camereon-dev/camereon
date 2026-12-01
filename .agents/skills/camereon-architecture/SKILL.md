---
name: camereon-architecture
description: camereon（写真の個人情報を隠す Flutter アプリ）のコードをどこに書くか・どう分けるかの決まり。lib/ 以下の Dart、Android（Kotlin）/ iOS（Swift）のネイティブ、テストを追加・変更・リファクタリング・レビューするときは必ず使う。「この処理どこに置く？」「新しい機能を足したい」「ネイティブの機能を呼びたい」「検出を増やしたい」「画面が大きくなった」「設定を追加」「PR をレビューして」など、ファイル名や層の名前が出なくても camereon のコードに触るなら使う。
---

# camereon のアーキテクチャ

このアプリは写真の住所・電話番号・顔を隠してから SNS に投稿するためのもの。
**隠し漏れと、元写真やメタデータの流出がいちばん重い不具合**になる。設計の決まりの多くはこれを防ぐためにある。

常に守る要点はリポジトリ直下の `AGENTS.md`、背景の説明は `docs/architecture.md`。ここでは作業中に判断するための詳しい材料をまとめる。

## 4つの層と依存の向き

```
features/  画面と、その状態を持つコントローラー   → core / services / ui を使う
ui/        画面をまたいで使う部品                   → core / services を使う
services/  端末の機能（MethodChannel はここだけ）   → core を使う
core/      データと純粋な判定処理                   → 他の層に依存しない
```

`test/architecture_test.dart` がこの向きを検査する。テストが落ちたら、テストを緩めるのではなく置き場所を見直す。
理由: 判定処理（住所・番号・顔の範囲）を Widget や端末から切り離しておくと、隠し漏れを単体テストで再現・修正できる。

### 何をどこに置くか

| 書きたいもの | 置き場所 | 例 |
|---|---|---|
| 写真・範囲・検出結果のデータ型 | `lib/core/photo/`、`lib/core/detection/` | `SourcePhoto`、`HideRegion`、`RegionCandidate` |
| 判定・計算（入出力なし） | `lib/core/` | `japaneseAddressCandidates`、`restoreFaceRegion`、`candidatesAt` |
| 端末の機能を呼ぶ処理 | `lib/services/` | `PlatformTextRecognizer`、`PhotoLibrary`、`SystemSettings` |
| 画面の状態と段取り | `lib/features/<機能>/` のコントローラー | `PhotoEditorController`、`CameraSession` |
| 画面の配置 | `lib/features/<機能>/` の Screen と `widgets/` | `PhotoEditorScreen`、`EditorDock` |
| 複数画面で使う見た目 | `lib/ui/` | `PhotoGlass`、`AppVersion` |

迷ったら「BuildContext が要るか」「端末を呼ぶか」で決める。どちらも要らないなら `core/`、端末を呼ぶなら `services/`、BuildContext が要るなら Widget。

## 画面とコントローラーの分け方

- **画面（Widget）**: 配置、ダイアログ、スナックバー、触覚フィードバック、画面遷移だけを担当する。
- **コントローラー（`ChangeNotifier`）**: 状態と段取りを持つ。BuildContext を持たない。
- 操作メソッドは結果を返し、画面がそれを見て知らせる。例: `save()` は `SaveOutcome` を返し、メッセージは画面が出す。`toggle()` は変化があったかを返し、触覚フィードバックは画面が出す。
- 状態の数値やフラグを画面側に二重に持たない（`canSave` などはコントローラーの getter から読む）。画面だけの UI 状態（選択中のツール、押している間だけの表示など）は画面に置いてよい。
- 非同期の結果は、破棄後や新しい処理の開始後に届くことがある。`_disposed` やエポック（世代番号）で古い結果を捨てる既存のやり方に合わせる。
- `addListener` したものは `dispose` で外す。
- 1ファイルがおおむね 400 行を超えたら、責務で分けられないか考える。旧 `CapturedPhotoScreen`（1,500行）は状態・検出・描画が混ざって直しにくくなった。

## 端末とのやり取り（services）

- MethodChannel を作るのは `lib/services/` だけ。チャネル名は `dev.camereon/<機能名>`。
- 端末の機能と写真の加工は `AppServices` にまとまっている。`main()` が実機用と設定（`SettingsController`）を1回だけ作り、`AppScope`（`lib/app.dart`）が provider で全画面に配る。新しく足すものは必ずここに入れる。
- 画面は `context.read<AppServices>()` を State のフィールドで1回だけ呼び、コントローラーには引数で渡す。`context.watch` や `Consumer` で画面全体を作り直さない（状態の変化はコントローラーの `ChangeNotifier` で伝える）。
- コントローラー（`ChangeNotifier`）・`core/`・`services/` は provider を使わない。`test/architecture_test.dart` が検査する。理由: コントローラーを Widget なしでテストできるようにするため。
- 写真ごとに状態を持つもの（`FrostedPreviewer`）は `AppServices` にインスタンスではなく作る関数で持たせる（`previewer()`）。共有すると前の写真の画素が残る。
- 画面どうしで値を渡すとき（編集画面の「自動で隠す種類」など）は、設定の機能に依存させず、開く側が引数で渡す。
- まだ `AppServices` を通っていないもの（カメラ本体、端末の向き、設定ファイル、アセット読み込み）は `docs/architecture.md` の「既知の改善点」にある。真似して増やさず、触るついでに寄せられるなら寄せる。
- `core/` がその機能を必要とするとき（OCR・顔検出・保存・共有など）は、インターフェースを `core/` に置き、実装を `services/` に置く。
- 新しいサービスの追加手順は `references/adding-a-service.md`。

## 守る不変条件（プライバシー）

変更がこれらに触れるなら、PR に明記してテストを足す。

1. `SourcePhoto` は向きを画素に反映済みで、メタデータ（EXIF・GPS・テキスト）を含まない。作るのは `PhotoProcessor.normalize` だけ。
2. `HideRegion` は `SourcePhoto` の画素座標。検出用に縮小した画像の座標は、必ず元の画素座標に戻してから返す。
3. 保存・共有されるのは `RedactedJpeg`（隠す範囲を焼き込んだ JPEG）だけ。元写真をギャラリーや共有に渡さない。
4. 撮影した一時ファイルは編集画面を閉じると消える（`PhotoEditorController.dispose`。今は `XFile.path` が空でないものを消すので、実在するユーザーのファイルを `XFile(path)` で渡さない）。起動時にも残りを消す（`services/capture_files.dart`）。
5. OCR の文字列や画像をログ・ファイルに出さない。`debugPrint` に出すのは例外の種類までにする。
6. 自動検出が終わるまで写真はぼかして表示し、保存もできない（隠し漏れのまま見せない・保存しない）。

## 写真の処理の流れと性能

```
入口（撮影・写真一覧・選択画面・サンプル）
  → FlutterPhotoProcessor.normalize → SourcePhoto（メタデータのない PNG は作り直さない）
  → analysisPixels（長辺2560pxの RGBA を1回だけ作り、OCR と顔検出で共有）
  → DetectionSession が候補を集め、設定に応じて自動で隠す
  → MaskHistory で編集（取り消し・やり直し）
  → PhotoProcessor.redact（別スレッド）→ PhotoSaver.save
```

- 検出器を足すときは、写真を自分でデコードせず `analysisPixels(photo)` を使う。フル解像度のデコードは1回で数百ms〜数秒かかる。
- 重い処理（画素の加工・エンコード）は `Isolate.run` か端末側で行い、UI スレッドで回さない。

## 検出の追加・変更

- 検出結果は `RegionCandidate`（種類 `CandidateKind` と `HideRegion`）で返す。
- 文字から判定するもの（住所・番号）は `JapaneseAddressDetector` の流れに乗せる。画像から判定するもの（顔など）は `PhotoFaceDetector` のようにインターフェースを `core/`、実装を `services/` に置く。
- 判定ルールは、見逃し（隠し漏れ）より誤検出のほうがまし、という前提で調整する。
- 詳しい手順は `references/adding-a-detector.md`。

## テスト

- 判定・計算は `test/core/` で単体テストする。コントローラーや `MaskHistory`・`DetectionSession` は Widget なしでテストできる（`test/features/editor/`）。
- 画面の Widget テストは `test/support/app_scope.dart` の `withServices` で包み、偽物にしたいものだけ `AppServices(...)` に渡す。アプリ全体は `testApp()`。
- 編集画面の Widget テストは `test/support/photo_editor.dart` の `open()`（中で `editorServices` を使う）と `FakeDetector`・`FakeProcessor`・`FakeSaver` を使う。
- カメラ画面のテストは `test/camera_screen_test.dart` の `FakeCameraPlatform` とチャネルのモックを使う。
- 端末側（Kotlin / Swift）を変えたら、Dart のテストでは確かめられないことを PR に書き、確認用 APK や iPhone で確かめてもらう。

## UI の決まり

- 文言は日本語。メインのカメラ画面には説明文やテキストボタンを置かず、アイコンと形で伝える（ユーザーの要望）。
- 文字サイズ2倍・小さい画面（320×568）で崩れないことを Widget テストで確かめている。新しい画面も同じテストを足す。
- 色やガラス調の部品は `lib/ui/glass_photo_chrome.dart`（`glassMint`、`PhotoGlass`、`GlassIconButton`）を使う。

## レビューの観点

PR をレビューするときは、上の決まりに加えて次を確かめる。

- 層の向きと置き場所（`flutter test test/architecture_test.dart`）
- 不変条件 1〜6 への影響と、その場合のテスト
- コントローラーに BuildContext やダイアログが入っていないか、画面に判定や状態が入っていないか
- 非同期処理の破棄後の扱い、`dispose` 漏れ
- 端末側の変更があるのに実機確認の記載がないもの
- iOS の Swift ファイルを足した・消したのに `ios/Runner.xcodeproj/project.pbxproj` を変えていないもの（ビルドが壊れる）
