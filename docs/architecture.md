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
| `core/` | `SourcePhoto`・`HideRegion` などのデータ、住所・番号・顔の範囲の判定、検出器や保存のインターフェース | なし（Flutter の基本ライブラリのみ） |
| `services/` | `PlatformTextRecognizer`（OCR）、`PlatformFaceDetector`、`PlatformPhotoSaver`、`PlatformPhotoSharer`、`PhotoLibrary`、`PhotoPicker`、`SystemSettings`、`AppInfo`、`DeviceRotation` | `core/` |
| `ui/` | 複数の画面で使う見た目の部品 | `core/`、`services/` |
| `features/` | カメラ・編集・設定の各画面とコントローラー | すべて |

## 外部とのやり取り

端末の機能はすべて `AppServices` にまとまっている。`main()` が実機用を作り、`CamereonApp` → `CameraScreen` → 各画面へ渡す。テストは必要なものだけ偽物に差し替える。例外はカメラで、`features/camera/CameraSession` が camera プラグインを直接使う。

## 画面の作り

画面（Widget）は配置・ダイアログ・メッセージ・触覚フィードバック・画面遷移だけを担当し、状態と段取りは `ChangeNotifier` のコントローラーに置く。コントローラーは BuildContext を持たないので Widget なしでテストできる。

- 編集画面: `PhotoEditorController` が読み込み・編集・保存・共有をまとめ、`MaskHistory`（隠す範囲と取り消し・やり直し）、`DetectionSession`（顔と文字の検出）、`FrostedPatchCache`（すりガラスの表示）を使う。
- カメラ画面: `CameraSession`（カメラの起動・終了・撮影）と `LibraryThumbnail`（左下のサムネイルと写真ライブラリの権限）。

## 写真の流れ

1. 入口（撮影・写真一覧・システムの選択画面・サンプル）から写真のバイト列を受け取る。
2. `FlutterPhotoProcessor.normalize` が向きを画素に反映し、メタデータのない PNG にする（`SourcePhoto`）。メタデータのない PNG（スクリーンショット、iOS が正規化した写真）は作り直さずそのまま使う。
3. 長辺2560pxの RGBA を1回だけ作り（`analysisPixels`）、OCR と顔検出で共有する。両方の検出が終わったら解放する。
4. 保存時に別スレッドで加工して JPEG にし、写真ライブラリへ新しい画像として保存する。
