# 隠す対象の検出を追加・変更する

検出はどれも「写真のどこを隠すか」を `RegionCandidate`（種類 + `HideRegion`）で返す。編集画面は種類ごとにチップを出し、設定に応じて最初から隠す。

## どの流れに乗せるか

| 判定の材料 | 乗せる場所 | 例 |
|---|---|---|
| OCR の文字列と位置 | `lib/core/detection/japanese_address_detector.dart` の `detect` | 住所、電話番号 |
| 画像そのもの | `core/` にインターフェース、`services/` に端末側の実装 | 顔（`PhotoFaceDetector` / `PlatformFaceDetector`） |

文字から判定するものは、OCR をもう一度走らせず、同じ認識結果から判定を足す（`japanesePhoneNumberCandidates` が手本）。

## 手順

1. **種類を足す**: `lib/core/detection/region_detector.dart` の `CandidateKind` に値と表示名を足す。編集画面のアイコンは `lib/features/editor/widgets/editor_dock.dart` の `_kindIcons`。
2. **判定を純粋な関数で書く**: 入力は文字と位置（または画素）、出力は `RegionCandidate` のリスト。端末や Widget に依存させない。`test/core/detection/` に、隠すべき例と隠さない例の両方をテストで書く。
3. **座標を元の写真に戻す**: 検出は `analysisPixels(photo)`（長辺2560pxの RGBA）で行う。結果の座標は `photo.width / pixels.width` などで `SourcePhoto` の画素座標へ戻す。戻し忘れると、表示はずれ、保存画像では隠れない。
4. **編集画面へ流す**:
   - 文字から判定するもの: `DetectionSession` の `textKinds` に種類を足す（足さないと候補が捨てられる）。
   - 画像から判定するもの: `DetectionSession` に検出器を足し、`scanning` / `incomplete` / `canRetry` に反映する。どれかが失敗したら「一部を検出できませんでした」を出し、保存の前に確認を挟む流れを保つ。
5. **自動で隠すか**: 設定の `autoHideChoices`（`lib/features/settings/app_settings.dart`）に足すと、設定画面にスイッチが出る。既定はオン。
6. **重複**: 再検出で同じ枠が返っても、ユーザーが解除した枠を戻さない（`DetectionSession` の重複判定）。種類をまたぐ重なり（住所の中の番号など）は `JapaneseAddressDetector` 内で整理する。

## 判定ルールの考え方

- 見逃し（隠し漏れ）のほうが誤検出より重い。迷う表記は隠す側に倒し、ユーザーがタップで解除できるようにする。
- 誤検出を減らす変更は、見逃しが増えないことをテストで示す。
- 実際の写真での確認は確認用 APK で行い、結果を PR に書く。個人情報が写った写真はリポジトリに入れない（合成画像や架空の住所を使う）。

## 性能

- 写真を自分でデコードしない。`analysisPixels` を使えば OCR・顔検出と1回のデコードを共有できる。
- 端末側で推論する場合も、RGBA を受け取る形にする（`MlKitFaceDetectionHandler.kt`、`DetectionBridge.swift` の `PixelImage`）。エンコード済み画像を送ると、端末側でもう一度フル解像度でデコードすることになる。
