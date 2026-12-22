# アーキテクチャ

アプリは Flutter（Dart）で書き、OCR・顔検出・写真の入出力だけを Android（Kotlin）/ iOS（Swift）で処理する。Dart のコードは次の層に分ける。依存は上から下への一方向で、`test/architecture_test.dart` が層ごとの import を検査する。

Flutter 公式が勧める MVVM（View・ViewModel）に、クリーンアーキテクチャの考え方を一部取り入れた形（UseCase と、外部をインターフェース越しに使う Model）。目的は、**ロジックと認識を Widget なしの単体テストで確かめ、Widget テストは表示と操作だけにする**こと。

```
View        features/<機能>/*_screen.dart, widgets/, ui/   表示と操作の受け付け
  ↓
ViewModel   features/<機能>/*_view_model.dart など          画面の状態と段取り（ChangeNotifier）
  ↓
UseCase     usecases/                                       複数の Service をまたぐ手順
  ↓
Repository  repositories/                                   アプリ全体で共有する状態
  ↓
Service     services/                                       端末・ファイル・OCR・カメラ
  ↓
Model       core/                                           データと判定ルール
```

| 層 | 置くもの | 依存してよい層 | テスト |
|---|---|---|---|
| View | 画面（`CameraScreen`・`LibraryScreen`・`PhotoEditorScreen`・`SettingsScreen`）と部品（`widgets/`、`ui/`） | ViewModel。`services/` からは `AppServices` だけ（ViewModel に渡すため） | Widget テスト（表示と操作だけ） |
| ViewModel | 1画面に1つ（`CameraViewModel`・`LibraryViewModel`・`PhotoEditorViewModel`・`SettingsViewModel`）と、その部品（`DetectionSession`・`MaskHistory`・`FrostedPatchCache`・`StampCache`・`StampSelection`・`LibraryThumbnail`） | UseCase・Repository・Service・Model。Widget・BuildContext・provider は使わない | 単体テスト（`test/features/`） |
| UseCase | `LoadPhoto`（読み込み）、`SaveRedactedPhoto`（隠して保存） | Model だけ（Service は `core/` のインターフェースで受け取る） | 単体テスト（`test/usecases/`） |
| Repository | `SettingsRepository`（今の設定を持ち、変化を知らせ、保存を Service に任せる） | Service・Model | 単体テスト |
| Service | `PlatformTextRecognizer`（OCR）、`PlatformFaceDetector`、`PlatformPhotoSaver`、`PlatformPhotoSharer`、`PhotoLibraryService`、`PhotoPickerService`、`FlutterStampRenderer`、`CameraSessionService`、`DeviceRotationService`、`FileSettingsStore`、`SamplePhotoService`、`SystemSettingsService`、`AppInfoService` | Model | チャネルのモックで単体テスト（`test/services/`） |
| Model | `SourcePhoto`・`HideRegion`・`AppSettings` などのデータ、住所・番号・メールアドレス・顔の範囲の判定、検出器や保存のインターフェース | なし（Flutter の基本ライブラリと、`image` などの純粋な Dart パッケージは使う） | 単体テスト（`test/core/`） |

UseCase は「2つ以上の Service をまたぐ手順・使い回す手順」だけに作る。1つの Service を呼ぶだけなら ViewModel から直接呼ぶ（共有は `PhotoSharer` を直接呼ぶ）。Repository は画面をまたいで共有する状態だけに作るので、今は設定だけ。

## 外部とのやり取り

端末・ファイル・アセットへのアクセス（`dart:io`、`package:path_provider/`、`package:camera/`、`rootBundle`）は `lib/services/` に置く。A4 で移す既存箇所は `test/architecture_test.dart` にファイルとルールの組で列挙している。

すべての Service は `AppServices` にまとまっている。`main()` が実機用の `AppServices` と `SettingsRepository` を1回だけ作り、`AppScope`（`lib/app.dart`）が [provider](https://pub.dev/packages/provider) で全画面に配る。

```dart
// View: 最初に1回だけ取り出して ViewModel を作る
late final _camera = CameraViewModel.of(
  context.read<AppServices>(),
  context.read<SettingsRepository>(),
  thumbnailSide: ...,
);
// ViewModel: .of() で必要な Service と UseCase を組み立てる（provider も BuildContext も使わない）
```

- 画面や写真ごとに状態を持つもの（カメラ、端末の向き、すりガラスの表示）は、`AppServices` の作る関数で画面・写真ごとに作る（`camera(resolution:)`、`rotation()`、`previewer()`）。住所・番号・メールアドレスの検出器は、設定の住所モードに合わせて `textDetector(mode)` で作る。
- 編集画面が使う設定（自動で隠す種類・住所モード）は、カメラ画面が開くときの値を引数で渡す。編集画面は設定に依存しない。
- 段取りの途中で画面遷移が要るとき（撮影 → 編集画面 → カメラを開き直す）は、View が遷移の関数を ViewModel に渡す（`CameraViewModel.takePicture(EditPhoto edit)`）。
- テストは `AppServices(...)` に偽物を入れて ViewModel を作る。Widget テストは `test/support/app_scope.dart` の `withServices` で画面を包む。
- PR の Web プレビュー（`web_preview/`、[説明](web-preview.md)）も同じ仕組みで、端末の機能だけを代わりのものにした `AppServices` で本物の画面を動かす。`lib/` の外に置き、アプリからは使わない。重い画素の処理は `core/photo/src/background.dart` の `runInBackground` を通し、端末では isolate、Web では同じスレッドで動かす。

まだ `AppServices` を通っていないもの（既知の改善点、下記）:

- アセット: 地名辞書（`core/detection/place_name_dictionary.dart`）を `rootBundle` で読む。

## 画面の作り

- カメラ画面: `CameraViewModel` が、カメラの開閉（`CameraSessionService`）、左下のサムネイルと写真ライブラリの権限（`LibraryThumbnail`）、撮影・写真一覧・選択画面・サンプルの4つの入口、編集画面を開いている間のカメラの解放、アプリが裏に回ったときの処理をまとめる。
- 写真一覧: `LibraryViewModel` がページごとの読み込みを持つ。
- 編集画面: `PhotoEditorViewModel` が読み込み（`LoadPhoto`）・検出・編集・保存（`SaveRedactedPhoto`）・共有をまとめ、`MaskHistory`（隠す範囲と取り消し・やり直し）、`DetectionSession`（顔と文字の検出）、`FrostedPatchCache`（すりガラスの表示）、`StampSelection`（置き換える枠と準備中の操作）、`StampCache`（枠に重ねる絵文字・写真）を使う。
- 設定画面: `SettingsViewModel` が `SettingsRepository` を読み書きする。

## 写真の流れ

1. 入口（撮影・写真一覧・システムの選択画面・サンプル）から写真のバイト列を受け取る。
2. `FlutterPhotoProcessor.normalize` が向きを画素に反映し、メタデータのない PNG にする（`SourcePhoto`）。メタデータのない PNG（スクリーンショット、iOS が正規化した写真）は作り直さずそのまま使う。
3. 長辺2560pxの RGBA を1回だけ作り（`analysisPixels`）、OCR と顔検出で共有する。両方の検出が終わったら解放する。
4. 保存時に別スレッドで加工して JPEG にし、写真ライブラリへ新しい画像として保存する。

### 隠す範囲と置き換え

住所・番号・メールアドレスは、端末の OCR が返す四隅や文字の並びを元写真の座標に戻し、共通の `textRegion` で行に沿った `HideRegion` を作る。顔には輪郭や楕円を使う。斜めの隣り合う行を区別するため、`DetectionSession` での重複判定とタップ位置の判定には枠の形を使う。

顔と文字のどちらも、枠ごとにすりガラス・絵文字・写真を切り替えられる。`StampSelection` が対象を1件または同じ種類の全件に絞り、選び直すと準備中の古い操作を無効にする。`FlutterStampRenderer` が絵文字や写真を画素だけの `StampImage` にする。写真は中央を丸く切り抜き、選んだ写真のメタデータは残さない。

表示と保存は `protectedRegions` で隠す順序をそろえる。画像を重ねる枠は消しゴムの後で隠し、その上に画像を描く。透明な部分にもすりガラスが残る。文字の場合は行全体を隠し、重ねる画像の四隅はその帯に収める。

### 画面サイズへの対応

編集画面の `EditorLayout` は安全領域と操作バーを除いたスペースを写真とルーペに渡す。高さが限られるときは操作を横に並べる。撮影画面は縦横の余白に合わせてボタンを配置し、写真一覧は画面幅から列数を決める。

## 既知の改善点

2026-11-30 のアーキテクチャレビューで挙がったもの。直したらここから消す。

1. 依存の受け渡しの残り: 地名辞書のアセットを `rootBundle` で読んでいる（`core/` から）。カメラ・端末の向き・設定ファイル・サンプル写真は Service になった。
2. 入力写真を `PhotoInput`（読む・後始末する）として表し、一時ファイルを消すかどうかを入口ごとに決める。今は `CaptureFilesService` が名前（`CAP*.jpg`）で撮影ファイルを見分けて消している。
3. `dart:io`・`rootBundle`・camera プラグインを `services/` 以外で使わないようにし、`test/architecture_test.dart` で検査する。残り: ViewModel が camera プラグインの型（`XFile`・`CameraController`）を使う、地名辞書（1）。
4. カメラ画面の View が、画面遷移のために編集・設定画面の View を import している。ViewModel どうしの依存はない。画面が増えたら遷移を1か所にまとめる。
5. ロジックを Widget テストで確かめているテストが残っている（`address_only_editor_test.dart`・`automatic_detection_interaction_test.dart`・`captured_photo_screen_test.dart`・`capture_editor_flow_test.dart`・`camera_screen_test.dart` の一部）。ViewModel のテストに移し、Widget テストは表示と操作だけにする。手本は `auto_hide_setting_editor_test.dart`・`phone_number_editor_test.dart` を `test/features/editor/photo_editor_view_model_test.dart` に移した変更。
