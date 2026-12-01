# アーキテクチャ

アプリは Flutter（Dart）で書き、OCR・顔検出・写真の入出力だけを Android（Kotlin）/ iOS（Swift）で処理する。Dart のコードは次の4層に分ける。依存は上から下への一方向で、`test/architecture_test.dart` が守られているか検査する。

```
lib/
├─ features/   画面と、その状態を持つコントローラー
├─ ui/         画面をまたいで使う部品（ガラス調のボタン、バージョン表示）
├─ services/   端末の機能を使うクラス。MethodChannel はここにしか書かない
└─ core/       写真・隠す範囲・検出結果のデータと、純粋な判定処理
```

| 層 | 置くもの | 依存してよい層 |
|---|---|---|
| `core/` | `SourcePhoto`・`HideRegion` などのデータ、住所・番号・顔の範囲の判定、検出器や保存のインターフェース | 他の層には依存しない（Flutter の基本ライブラリと、`image` などの純粋な Dart パッケージは使う） |
| `services/` | `PlatformTextRecognizer`（OCR）、`PlatformFaceDetector`、`PlatformPhotoSaver`、`PlatformPhotoSharer`、`PhotoLibrary`、`PhotoPicker`、`SystemSettings`、`AppInfo`、`DeviceRotation` | `core/` |
| `ui/` | 複数の画面で使う見た目の部品 | `core/`、`services/` |
| `features/` | カメラ・編集・設定の各画面とコントローラー | すべて |

## 外部とのやり取り

端末の機能（OCR・顔検出・保存・共有・写真一覧など）と写真の加工は `AppServices` にまとまっている。`main()` が実機用の `AppServices` と設定（`SettingsController`）を1回だけ作り、`AppScope`（`lib/app.dart`）が [provider](https://pub.dev/packages/provider) で全画面に配る。

```dart
// 画面: 最初に1回だけ取り出す
late final _services = context.read<AppServices>();
// コントローラー: 引数で受け取る（provider も BuildContext も使わない）
PhotoEditorController(saver: _services.saver, ...)
```

- 画面は `context.read` で取り出し、コントローラーには引数で渡す。コントローラー・`core/`・`services/` は provider を使わない（`test/architecture_test.dart` が検査する）。
- 写真ごとに状態を持つもの（すりガラスの表示）は、`AppServices.previewer()` で写真ごとに作る。住所・番号の検出器は、設定の住所モードに合わせて `AppServices.textDetector(mode)` で作る。
- 編集画面が使う設定（自動で隠す種類・住所モード）は、カメラ画面が開くときの値を引数で渡す。編集画面は設定の機能（`features/settings`）に依存しない。
- テストは `test/support/app_scope.dart` の `withServices` で画面を包み、必要なものだけ偽物にした `AppServices` を渡す。

まだ `AppServices` を通っていないもの（既知の改善点、下記）:

- カメラ本体: `features/camera/camera_session.dart` が camera プラグインを直接使う。
- 端末の向き: `DeviceRotation` は `CameraScreen` が作る。
- 設定の保存: `features/settings/settings_store.dart` がファイルを直接読み書きする。
- アセット: 地名辞書（`core/detection/place_name_dictionary.dart`）とサンプル画像（`CameraScreen`）を `rootBundle` で読む。

## 画面の作り

画面（Widget）は配置・ダイアログ・メッセージ・触覚フィードバック・画面遷移だけを担当し、状態と段取りは `ChangeNotifier` のコントローラーに置く。コントローラーは BuildContext を持たないので Widget なしでテストできる。

- 編集画面: `PhotoEditorController` が読み込み・編集・保存・共有をまとめ、`MaskHistory`（隠す範囲と取り消し・やり直し）、`DetectionSession`（顔と文字の検出）、`FrostedPatchCache`（すりガラスの表示）を使う。
- カメラ画面: `CameraSession`（カメラの起動・終了・撮影）と `LibraryThumbnail`（左下のサムネイルと写真ライブラリの権限）。

## 写真の流れ

1. 入口（撮影・写真一覧・システムの選択画面・サンプル）から写真のバイト列を受け取る。
2. `FlutterPhotoProcessor.normalize` が向きを画素に反映し、メタデータのない PNG にする（`SourcePhoto`）。メタデータのない PNG（スクリーンショット、iOS が正規化した写真）は作り直さずそのまま使う。
3. 長辺2560pxの RGBA を1回だけ作り（`analysisPixels`）、OCR と顔検出で共有する。両方の検出が終わったら解放する。
4. 保存時に別スレッドで加工して JPEG にし、写真ライブラリへ新しい画像として保存する。

## 既知の改善点

2026-11-30 のアーキテクチャレビューで挙がったもの。直したらここから消す。

1. 依存の受け渡しの残り: 端末の向き（`DeviceRotation`）とカメラ本体も `AppServices` から受け取るようにする。写真の加工・すりガラス・検出器と、Widget の中の既定値は provider への移行で片付けた。
2. 入力写真を `PhotoInput`（読む・後始末する）として表し、一時ファイルを消すかどうかを入口ごとに決める。今は `XFile.path` が空でなければ消す、という暗黙の約束に頼っている。
3. `dart:io`・`path_provider`・`rootBundle`・camera プラグインを `services/` 以外で使わないようにし、`test/architecture_test.dart` で検査する。
4. `features/` 同士の依存（camera ↔ settings）をなくし、画面の組み立てをカメラ画面から切り離す。
5. 編集画面は通知シェードを引いただけ（inactive）でも顔検出を止め、戻っても自動で再開しない。止めるのはバックグラウンド（paused・hidden）のときだけにし、再試行は失敗した検出だけにする。
