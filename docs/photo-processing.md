# 画像処理（Issue #10）

`FlutterPhotoProcessor` を撮影後画面の標準実装として使う。プレビュー・解析と同じ端末デコーダーで元解像度の画素と向きを確定し、個人情報のメタデータを引き継がないPNGを作る。大きさの上限はデコード前に検査する。隠す塗りと保存用JPEGは以下の `ImagePhotoProcessor` へ委譲する。

## 隠す塗り（2026-11-03）

`redact` は各 `HideRegion` の形（長方形・楕円・多角形）の内側を、周囲の画素だけから作った「すりガラス」の塗りで置き換える（`lib/core/photo/src/frosted_fill.dart`）。

- 形の内側の画素は一切参照しない。塗りは形の縁のすぐ外側（なじませ幅の帯）の色を、内側へなめらかにつないだ色場で、内側の内容は捨てる。黒塗りと同じく元に戻せない。
- 縁のすぐ外側の色だけを使うので、黒いスマホの画面に写った顔は画面の黒で、机の上の文字は机の色で埋まる（2026-12-22。以前は形の半分以上の広さを平均していたため、境目をまたぐと灰色になっていた）。
- 縁は形の短辺8%（2〜24px）だけ外側へ向けてなじませる。内側へはぼかさないので、隠す範囲が縮むことはない。
- 周囲の明るさのばらつきに応じた弱い決定的なノイズを加え、平坦になりすぎないようにする。同じ入力からは同じ出力になる。
- 色場は窓を長辺384px以下に縮小した格子で、縁の帯の色を縮小を重ねて集め、細かい段から順に足りないところを粗い段の色で補う（pull-push）。帯がほかの隠す範囲で埋まっているときは周りの窓全体の色を使い、写真全体を隠すなど周囲が無い場合は無彩色（128）で埋める。
- 編集画面の表示は `FrostedPreviewer` が同じ関数を表示用解像度（長辺2048px以下）の窓だけに適用し、1範囲につき1枚の静止画にする。保存時は元解像度で同じ計算をするので見た目が一致する。

`ImagePhotoProcessor` は既存の `PhotoProcessor` を実装する。
画面、カメラ、保存先、ファイル操作には依存しない。

## 受け渡し

```dart
final PhotoProcessor processor = ImagePhotoProcessor();
final source = await processor.normalize(capturedBytes);
// #9: source.bytes を表示し、source.width / height の画素座標で領域を選ぶ。
final jpeg = await processor.redact(source, regions);
// 保存前確認は jpeg.bytes を表示し、保存時は PhotoSaver.save(jpeg) に渡す。
```

- 入力は JPEG または静止 PNG。アニメーションやその他の形式は拒否する。
- `normalize` は EXIF の回転・反転を画素へ反映し、メタデータのない RGB PNG を返す。
- PNG の透過部分は白に合成する。ICC は引き継がず、広色域・HDR の色再現は保証しない。
- JPEG は image 4.12.0 のデコーダーが向きを補正する。PNG は同版が `eXIf` を解釈しないため、チャンクから TIFF を読み、`bakeOrientation` で補正する。
- JPEG の Orientation はデコーダーが消す前に検証し、不正な値と `redact` に渡された未正規化画像を拒否する。
- `redact` は `normalize` の結果を入力とする。新しい RGB 画像へ画素だけをコピーして、全領域（外接矩形・形・多角形の頂点）を検証後に上記の塗りで置き換える。右端・下端は含まない。
- 空リストも有効。毎回元の `SourcePhoto` から加工し、出力 JPEG を再加工の入力にしない。
- 最終 JPEG は品質 100・yuv444、正規化後の全解像度。向きによる縦横の交換以外に縮小・切り取りはしない。
- JPEG は非可逆圧縮なので、再読込後の境界の色には誤差がある。エンコード前の形の内側は周囲由来の塗りで完全に置き換える。
- 入力バイト列と領域リストは処理受付時にコピーする。出力バイト列は変更不可。
- デコードからエンコードまでは `Isolate.run` 内で行う。UI 側で重複操作を抑止し、画面破棄・選択変更後の古い結果は破棄する。処理のキャンセルは未対応。
- 既定の上限は 24,000,000 画素、入力 128 MiB。コンストラクターで変更可能。暫定の保護値であり、実機のメモリ・応答時間を保証する値ではない。超過時は縮小せず失敗する。

## エラー

`PhotoProcessingException.reason` で、画像不正、未対応形式、上限超過、
SourcePhoto の寸法不一致等、不正領域、エンコード失敗、worker 失敗を区別する。
画像・EXIF・元の例外文字列をログやエラーメッセージに載せない。
失敗時は未加工画像を返さず、呼び出し元の SourcePhoto と選択状態を保持する。
ファイル読み込みと削除の失敗は入力側、写真ライブラリへの保存失敗は保存側の責務。

## #9 の接続作業

1. 撮影後にバイト列を読み、`normalize` の完了後に編集を可能にする。
2. `SourcePhoto.bytes` を表示し、実際の表示位置・倍率・余白を考慮して画素座標へ変換する。
3. `HideRegion.fromRect` で作った同じ領域を、プレビューと `redact` に使用する。
4. 取り消し・リセットは領域リストを更新する。加工中の重複操作を止める。
5. 保存前確認には `RedactedJpeg.bytes` を表示する。エラー時は状態を保持し再試行を案内する。
6. 元の撮影ファイルの削除と、戻る・再撮影・画面破棄時の結果の破棄を接続する。

PR #26 で撮影後の編集画面へ接続した。`SourcePhoto` の表示矩形・倍率から
`HideRegion` に変換し、同じ領域をプレビューと JPEG 生成へ渡す。
Android 12 エミュレーターで、向き付き人工写真の編集・JPEG 生成・MediaStore 保存・
撮り直し時の一時ファイル削除を結合テストした。実機での最大画像の性能・メモリと
撮影操作は追加確認が必要。

## 単体テスト

`test/support/photo_fixtures.dart` が架空のカラーパターンとメタデータを生成する。
外部画像・実在の個人情報・バイナリの検体ファイルは使用しない。

- JPEG と PNG の Orientation 1〜8、Orientation なし、PNG 再正規化時の不変性。
- 縦横・正方形・奇数寸法・1画素画像での解像度維持。
- 四隅・右下端・1画素幅・重なり・隣接範囲を、圧縮前の全画素で検査。
- 選択範囲の元画素だけが違う画像から、同じ JPEG が生成されること。
- EXIF の GPS・日時・端末情報、EXIF/JFXX サムネイル、XMP・IPTC・コメント・末尾データを除去。
- PNG チャンクと JPEG セグメントをライブラリとは独立に検査。
- 入出力の変更防止、空領域、再加工、破損入力、未対応形式、上限、不正寸法・領域の失敗。

公式参照:
[image 4.12.0](https://pub.dev/packages/image/versions/4.12.0)、
[bakeOrientation](https://pub.dev/documentation/image/4.12.0/image/bakeOrientation.html)、
[fillRect](https://pub.dev/documentation/image/4.12.0/image/fillRect.html)、
[JpegEncoder](https://pub.dev/documentation/image/4.12.0/image/JpegEncoder/encode.html)、
[Isolate.run](https://api.dart.dev/dart-isolate/Isolate/run.html)。
