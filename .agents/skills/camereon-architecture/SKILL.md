---
name: camereon-architecture
description: camereon（写真の個人情報を隠す Flutter アプリ）のコードをどこに書くか・どう分けるか・どうテストするか・コメントをどう書くかの決まり（View / ViewModel / UseCase / Repository / Service / Model）。lib/ 以下の Dart、Android（Kotlin）/ iOS（Swift）のネイティブ、テストを追加・変更・リファクタリング・レビューするときは必ず使う。「この処理どこに置く？」「新しい機能を足したい」「ViewModel を作りたい」「ネイティブの機能を呼びたい」「検出を増やしたい」「画面が大きくなった」「設定を追加」「テストを書きたい」「PR をレビューして」など、ファイル名や層の名前が出なくても camereon のコードに触るなら使う。
---

# camereon のアーキテクチャ

このアプリは写真の住所・電話番号・顔を隠してから SNS に投稿するためのもの。
**隠し漏れと、元写真やメタデータの流出がいちばん重い不具合**になる。設計の決まりの多くはこれを防ぐためにある。

常に守る要点はリポジトリ直下の `AGENTS.md`、背景の説明は `docs/architecture.md`。ここでは作業中に判断するための詳しい材料をまとめる。

## 層と依存の向き

```
View        features/<機能>/*_screen.dart, widgets/, ui/   表示と操作の受け付け
  ↓ 作って使う
ViewModel   features/<機能>/*_view_model.dart など          画面の状態と段取り（ChangeNotifier）
  ↓
UseCase     usecases/                                       複数の Service をまたぐ手順（状態を持たない）
  ↓
Repository  repositories/                                   アプリ全体で共有する状態（今は設定だけ）
  ↓
Service     services/                                       端末・ファイル・OCR・カメラ（MethodChannel はここだけ）
  ↓
Model       core/                                           データと判定ルール（住所・番号・顔）。他の層を知らない
```

- 依存は上から下への一方向。`test/architecture_test.dart` が層ごとの import を検査する。テストが落ちたら、テストを緩めるのではなく置き場所を見直す。
- 目的は**ロジックと認識を Widget なしでテストできるようにすること**。手間のかかる Widget テストは「表示と操作」だけにする（下の「テスト」）。

### 何をどこに置くか

| 書きたいもの | 層 | 例 |
|---|---|---|
| 写真・範囲・検出結果・設定のデータ型 | Model `core/` | `SourcePhoto`、`HideRegion`、`RegionCandidate`、`AppSettings` |
| 判定・計算（入出力なし）、認識のルール | Model `core/` | `japaneseAddressCandidates`、`japanesePhoneNumberCandidates`、`restoreFaceRegion` |
| 端末・ファイル・プラグインを呼ぶ処理 | Service `services/` | `PlatformTextRecognizer`、`PhotoLibraryService`、`CameraSessionService`、`FileSettingsStore` |
| アプリ全体で共有し、変化を知らせる状態 | Repository `repositories/` | `SettingsRepository` |
| 2つ以上の Service をまたぐ手順・使い回す手順 | UseCase `usecases/` | `LoadPhoto`（読み込み）、`SaveRedactedPhoto`（隠して保存） |
| 1画面の状態と段取り | ViewModel `features/<機能>/` | `CameraViewModel`、`PhotoEditorViewModel`、`LibraryViewModel`、`SettingsViewModel` |
| ViewModel の部品（大きくなった状態を分けたもの） | ViewModel `features/<機能>/` | `DetectionSession`、`MaskHistory`、`FrostedPatchCache`、`LibraryThumbnail` |
| 配置・ダイアログ・メッセージ・画面遷移 | View `features/<機能>/` | `CameraScreen`、`PhotoEditorScreen`、`widgets/` |
| 複数画面で使う見た目 | View `ui/` | `PhotoGlass`、`AppVersion` |

### 名前の付け方

名前の最後で層が分かるようにする。ファイル名はクラス名をスネークケースにしたもの（`CameraService` → `camera_service.dart`）。

| 層 | 名前 | 例 |
|---|---|---|
| View | `〜Screen`（部品は役割の名詞） | `CameraScreen`、`EditorDock` |
| ViewModel | `〜ViewModel`（部品は役割の名詞） | `CameraViewModel`、`DetectionSession`、`MaskHistory` |
| UseCase | 動詞で始める | `LoadPhoto`、`SaveRedactedPhoto` |
| Repository | `〜Repository` | `SettingsRepository` |
| Service | `〜Service` | `CameraService`、`PhotoLibraryService`、`SystemSettingsService` |
| Service（インターフェースの実装） | 何で実現するか ＋ インターフェース名 | `PlatformTextRecognizer`（`TextRecognizer` の実装）、`FileSettingsStore` |
| Model | 名詞 | `SourcePhoto`、`HideRegion`、`AppSettings` |

`〜Controller` は使わない。Flutter では Widget 1つを動かす部品の名前で（`AnimationController`・`TransformationController`）、camera プラグインの `CameraController` とも紛らわしいため。

迷ったら次の順に考える: BuildContext が要る → View。画面の状態や、ボタンが押せるかどうか → ViewModel。端末を呼ぶ → Service。入出力がない判定 → Model。複数の Service をつなぐ手順 → UseCase。

## View と ViewModel

- **1画面に ViewModel 1つ**。名前は `<画面>ViewModel`、ファイルは `<画面>_view_model.dart`。
- **View** は配置、ダイアログ、スナックバー、触覚フィードバック、画面遷移だけを担当する。判定や状態を持たない（選択中のツールなど、画面だけの見た目の状態は置いてよい）。
- **ViewModel** は `ChangeNotifier`。状態を getter で公開し（`canSave`、`busy`、`scanning`）、操作はメソッドで受ける。Widget・BuildContext・provider を import しない（architecture_test が検査する）。
- 操作は結果を返し、View がそれを見て知らせる。例: `save()` は `SaveOutcome`、`takePicture()` は失敗なら false を返し、メッセージは View が出す。
- 画面遷移が段取りの途中に入るとき（カメラを閉じる → 編集画面 → 開き直す）は、View が遷移の関数を渡す（`CameraViewModel.takePicture(EditPhoto edit)`）。ViewModel は Navigator を知らない。
- ViewModel は `.of(AppServices services, ...)` で作る。View は State のフィールドで `context.read<AppServices>()` を1回だけ呼び、ViewModel に渡す。View は UseCase や個別の Service を import しない。
- 非同期の結果は、破棄後や新しい処理の開始後に届くことがある。`_disposed` やエポック（世代番号）で古い結果を捨てる。
- `addListener` したものは `dispose` で外す。ViewModel が作った部品（`CameraSessionService` など）は ViewModel が `dispose` する。
- 1ファイルがおおむね 400 行を超えたら、責務で分けられないか考える。ViewModel が大きくなったら部品（`DetectionSession` のような ChangeNotifier や `MaskHistory` のような普通のクラス）に分ける。

## UseCase

- 2つ以上の Service をまたぐ手順、複数の ViewModel で使う手順だけを UseCase にする。1つの Service を呼ぶだけなら ViewModel から直接呼んでよい（例: 共有は `PhotoSharer` を直接呼ぶ）。
- クラス1つに手順1つ。`call` で実行し、状態を持たない。例外を投げず、結果の型（`LoadResult`、`SaveOutcome`）で返す。
- Service は `core/` のインターフェース（`PhotoProcessor`、`PhotoSaver` など）で受け取る。UseCase は `services/` を import しないので、偽物を渡すだけでテストできる。

## Repository

- アプリ全体で1つだけ持ち、複数の画面が見る状態を置く。今は設定（`SettingsRepository`）だけ。保存は Service（`SettingsStore`）に任せる。
- 画面ごとの状態は Repository に置かず ViewModel に置く。写真や検出結果は画面をまたがないので Repository は作らない。
- `main()` が作り、`AppScope` が provider で配る。

## Service と AppServices

- `dart:io`・`package:path_provider/`・`package:camera/`・`rootBundle` は `lib/services/` で使う。A4 で移す既存箇所は `test/architecture_test.dart` に列挙している。
- MethodChannel を作るのは `services/` だけ。チャネル名は `dev.camereon/<機能名>`。camera などのプラグインを使うのも Service（`CameraSessionService`、`SamplePhotoService`）。
- すべての Service は `AppServices`（`services/app_services.dart`）にまとまっている。`main()` が実機用を1回だけ作り、`AppScope`（`lib/app.dart`）が provider で全画面に配る。新しく足すものも必ずここに入れる。
- 画面や写真ごとに状態を持つもの（`CameraSessionService`、`DeviceRotationService`、`FrostedPreviewer`）は、インスタンスではなく作る関数で持たせる（`camera(resolution:)`、`rotation()`、`previewer()`）。共有すると前の画面・写真の状態が残る。
- UseCase や Model が使う機能（OCR・顔検出・加工・保存・共有）は、インターフェースを `core/` に置き、実装を `services/` に置く。
- 新しいサービスの追加手順は `references/adding-a-service.md`。

## Model（core）と認識

- データ型と、入出力のない判定・計算を置く。他の層を import しない。
- 住所・番号・顔の範囲の判定は、OCR の結果や画素を受け取って `RegionCandidate` を返す純粋な関数にする。端末なしで単体テストできるので、隠し漏れの報告はまずここでテストにする。
- 検出の追加・変更の手順は `references/adding-a-detector.md`。

## 守る不変条件（プライバシー）

変更がこれらに触れるなら、PR に明記してテストを足す。

1. `SourcePhoto` は向きを画素に反映済みで、メタデータ（EXIF・GPS・テキスト）を含まない。作るのは `PhotoProcessor.normalize` だけ（`LoadPhoto` から呼ぶ）。
2. `HideRegion` は `SourcePhoto` の画素座標。検出用に縮小した画像の座標は、必ず元の画素座標に戻してから返す。
3. 保存・共有されるのは `RedactedJpeg`（隠す範囲を焼き込んだ JPEG）だけ（`SaveRedactedPhoto`）。元写真をギャラリーや共有に渡さない。
4. 撮影した一時ファイル（加工前の写真）は残さない。編集画面を閉じたとき（`PhotoEditorViewModel.dispose`）、編集画面が開けなかったとき（`CameraViewModel`）、次の起動時（`CaptureFilesService.deleteLeftovers`）に消す。消すのは camera プラグインが付ける名前（`CAP*.jpg`）のファイルだけなので、利用者の写真は消えない。
5. OCR の文字列や画像をログ・ファイルに出さない。`debugPrint` に出すのは例外の種類までにする。
6. 自動検出が終わるまで写真はぼかして表示し、保存もできない（隠し漏れのまま見せない・保存しない）。

## 写真の処理の流れと性能

```
入口（撮影・写真一覧・選択画面・サンプル）  CameraViewModel
  → LoadPhoto → FlutterPhotoProcessor.normalize → SourcePhoto（メタデータのない PNG は作り直さない）
  → analysisPixels（長辺2560pxの RGBA を1回だけ作り、OCR と顔検出で共有）
  → DetectionSession が候補を集め、設定に応じて自動で隠す       PhotoEditorViewModel
  → MaskHistory で編集（取り消し・やり直し）
  → SaveRedactedPhoto → PhotoProcessor.redact（別スレッド）→ PhotoSaver.save
```

- 検出器を足すときは、写真を自分でデコードせず `analysisPixels(photo)` を使う。フル解像度のデコードは1回で数百ms〜数秒かかる。
- 重い処理（画素の加工・エンコード）は `Isolate.run` か端末側で行い、UI スレッドで回さない。

## テスト

**ロジックと認識は単体テスト、Widget テストは表示と操作だけ**にする。Widget テストは書くのも直すのも時間がかかるので、ロジックの確認に使わない。

| 層 | テストの場所 | やり方 |
|---|---|---|
| Model（認識・判定） | `test/core/` | 入力を作って関数を呼ぶだけ。隠すべき例と隠さない例の両方を書く |
| Service | `test/services/` | チャネルのモックで応答を返す |
| Repository・UseCase | `test/services/settings_store_test.dart`（設定）、`test/usecases/` | `core/` のインターフェースの偽物を渡す |
| ViewModel | `test/features/<機能>/` | `AppServices(...)` に偽物を入れて `.of()` で作る。Widget は作らない |
| View | `test/*_test.dart` | 文言・ボタンの有無・タップで ViewModel が呼ばれるか・ダイアログ・文字サイズ2倍や小さい画面で崩れないか |

- 偽物は `test/support/` にある: `editorServices()`・`FakeProcessor`・`FakeSaver`・`FakeDetector`（編集）、`FakeCameraPlatform`（カメラ）、`FakeLibrary`・`FakePicker`・`FakeSample`（写真の入口）、`withServices()`・`testApp()`（Widget テスト用の包み）。
- 新しい振る舞いは、まず ViewModel か UseCase のテストで書く。Widget テストを足すのは、その振る舞いが画面の見え方や操作に関わるときだけ。
- 書き方の例は `references/testing.md`。
- 端末側（Kotlin / Swift）を変えたら、Dart のテストでは確かめられないことを PR に書き、確認用 APK や iPhone で確かめてもらう。

## コメント

コメントは**日本語で、1行に短く**書く。読む人が知りたいのは「なぜそうするのか」「何のためか」で、「何をしているか」はコードを読めば分かる。

- `///`（クラス・公開メソッド）: それが何か・何のためにあるかを1行で。前提や注意があれば2行目に書く。
- `//`（処理の途中）: その書き方を選んだ理由、やらないと何が起きるかを1行で。理由のない処理には書かない。
- 長い説明が要るなら、コメントではなく `docs/` か PR の説明に書く。
- 英語のコメントが残っているファイルは、触るときにそのファイルの分だけ日本語にする（コメントだけの大きな変更はしない）。

```dart
/// 撮影・写真一覧・選択画面・サンプルから写真を受け取り、編集画面へ渡す。
class CameraViewModel extends ChangeNotifier {

// 権限の確認を出し直さないよう、閉じているカメラはここでは開き直さない
if (... && !_camera.closed) openCamera();

// ✕ カメラを開く   ← コードを読めば分かる
// ✕ Opens the camera.   ← 英語
```

## UI の決まり

- 文言は日本語。メインのカメラ画面には説明文やテキストボタンを置かず、アイコンと形で伝える（ユーザーの要望）。
- 文字サイズ2倍・小さい画面（320×568）で崩れないことを Widget テストで確かめている。新しい画面も同じテストを足す。
- 色やガラス調の部品は `lib/ui/glass_photo_chrome.dart`（`glassMint`、`PhotoGlass`、`GlassIconButton`）を使う。

## レビューの観点

PR をレビューするときは、上の決まりに加えて次を確かめる。

- 層の向きと置き場所（`flutter test test/architecture_test.dart`）
- 不変条件 1〜6 への影響と、その場合のテスト
- View に判定や状態が入っていないか、ViewModel に Widget・BuildContext・Navigator が入っていないか
- ロジックの確認を Widget テストでしていないか（ViewModel・UseCase・Model のテストにできないか）
- 非同期処理の破棄後の扱い、`dispose` 漏れ
- 端末側の変更があるのに実機確認の記載がないもの
- iOS の Swift ファイルを足した・消したのに `ios/Runner.xcodeproj/project.pbxproj` を変えていないもの（ビルドが壊れる）
- 新しく書いたコメントが日本語の1行で、「なぜ・何のため」になっているか
