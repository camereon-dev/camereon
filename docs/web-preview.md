# Web プレビュー

PR ごとに、撮影・編集・設定・写真一覧の画面をブラウザで並べて確かめるためのもの。Android を持っていないメンバーも、iPhone やパソコンのブラウザで見た目と操作の流れを確かめられる。

端末での動き（OCR・顔検出の精度、カメラ、権限、保存先）は確かめられない。それは PR に付く Android 確認用 APK と iPhone で確かめる。

## 開く

PR を出すと **PR web preview** がビルドし、PR に「🖥️ 画面プレビュー（Web）」のコメントが付く。リンク先は `https://camereon-dev.github.io/camereon/pr/<番号>/`。

- ビルドが終わってから **Deploy website** が反映するまで数分かかる。ページ上部のコミットが PR の最新か確かめる。
- 開いている PR の一覧は `https://camereon-dev.github.io/camereon/pr/`。
- パソコンでは端末を横に並べる。上部で端末の大きさ（iPhone・Android・小さい画面 320×568）と文字の大きさ（100%・150%・200%）を切り替えられる。横にはみ出した分は Shift＋ホイールかスクロールバーで見る。
- スマホで開くとアプリ1台を全画面で出す。画面はアプリのボタンで移る（設定の「サンプルで試す」で編集画面も開ける）。
- 「最初から」で全部の端末を起動し直す。

手元では `mise run web-preview`（Chrome で開く）。

## 何を本物で動かし、何を代わりにしているか

画面（View）・ViewModel・UseCase・検出の判定（`lib/core/`）はアプリと同じコードを動かす。端末の機能だけを `web_preview/preview_services.dart` で代わりのものに差し替える。

| 機能 | Web プレビューでは |
|---|---|
| カメラ | サンプル写真（`assets/sample/parcel_ja.png`）を映し、撮るとその写真を返す（`SampleCameraPlatform`） |
| 写真一覧・写真の選択 | どれもサンプル写真 |
| 文字の読み取り（ML Kit） | サンプル写真の正解データ（`assets/sample/parcel_ja.json` と同じ文字と枠）を1文字ずつの枠にして返す。住所・番号・メールの判定は本物の検出器が行う |
| 顔検出（ML Kit） | 何も見つけない |
| 写真の読み込み | Web の画像デコーダーは寸法を先に読めないので、書き出しと同じ Dart の処理（`ImagePhotoProcessor`）で読む |
| 保存・共有 | 書き出した JPEG を「書き出した画像」の欄に出す。端末には何も保存しない |
| 重い画素の処理 | Web には isolate がないので同じスレッドで動かす（`lib/core/photo/src/background_web.dart`）。大きな写真では一瞬止まる |

画面は端末ごとに別のアプリとして動き、設定も端末ごとに持つ。どの端末もカメラ画面の上に目的の画面を開くので、閉じるとカメラに戻る。

## 公開の仕組み

1. **PR web preview**（`.github/workflows/pr-web.yml`）が PR の push ごとに `flutter build web -t web_preview/main.dart` を実行し、成果物 `camereon-web-preview` を30日残す。フォークと Dependabot の PR はビルドしない。
2. その完了で **Deploy website**（`.github/workflows/pages.yml`）が main のコードで動き、`site/web_previews.py` が開いている PR（main 向け・同じリポジトリのブランチ・更新の新しい20件）の成果物を `/pr/<番号>/` に置いて、サイトと一緒に公開する。成果物は静的ファイルとして置くだけで、CI の中では実行しない。
3. PR を閉じると、次の公開でそのプレビューは消える。

GitHub Pages は main からしか公開できない設定なので、PR のワークフローから直接は公開しない。プレビューの取得に失敗しても、紹介サイトの公開は止めない。

## 画面や Service を足したとき

- 新しい画面を並べたいときは `web_preview/preview_phone.dart` の `PreviewScreen` に足し、`_PreviewPhoneState._open` で開き方を書く。
- MethodChannel やプラグインを使う Service を足したら、Web で動かない場合は `previewServices` に代わりを足す。足さないと、その機能を使う操作がプレビューで失敗する。
- `web_preview/` はプレビュー専用。`lib/` から import しない（`lib/` からは参照できない場所に置いている）。
