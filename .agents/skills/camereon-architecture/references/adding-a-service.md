# 端末の機能を呼ぶサービスを追加する

例として「端末の空き容量を調べる」機能を足す流れ。既存の `lib/services/system_settings_service.dart`（小さい例）と `lib/services/photo_library_service.dart`（権限と端末側のクラスを持つ例）を手本にする。クラス名は `〜Service`、ファイル名は `〜_service.dart` にする。

## 1. Dart のサービスを `lib/services/<名前>_service.dart` に作る

```dart
import 'package:flutter/services.dart';

/// 端末の空き容量。保存の前に足りるか確かめる。
class DeviceStorageService {
  const DeviceStorageService({
    this.channel = const MethodChannel('dev.camereon/device_storage'),
  });

  final MethodChannel channel;

  /// 空きバイト数。分からなければ null。
  Future<int?> availableBytes() async {
    try {
      return await channel.invokeMethod<int>('availableBytes');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null; // Widget テストや未対応の OS
    }
  }
}
```

- チャネルは引数で差し替えられるようにする（テストで別名のチャネルを使うため）。
- 端末からの応答は信用しない。型・件数・座標の範囲を確かめ、おかしければ例外にする（`PlatformTextRecognizer` が手本）。
- 失敗の伝え方を決める。画面が続行できるなら null / false、続行できないなら例外。
- 画像や OCR の文字列をログに出さない。

## 2. `core/` が使うならインターフェースを分ける

判定処理（`core/`）から呼ぶ場合は、インターフェースを `core/` に、実装を `services/` に置く。

```
lib/core/detection/text_recognizer.dart   abstract interface class TextRecognizer
lib/services/text_recognizer.dart         class PlatformTextRecognizer implements TextRecognizer
```

画面からしか使わないなら、インターフェースは作らなくてよい（`SystemSettingsService`、`PhotoPickerService`）。

## 3. `AppServices` に足して画面で取り出す

`lib/services/app_services.dart` にフィールドと既定値を足す。`AppScope` が provider で全画面に配るので、受け渡しのコードは要らない。

```dart
// ViewModel: .of() で AppServices から受け取る
factory SaveViewModel.of(AppServices services) =>
    SaveViewModel(storage: services.storage);
// View（State）: 最初に1回だけ取り出して ViewModel に渡す
late final _viewModel = SaveViewModel.of(context.read<AppServices>());
```

- Widget や ViewModel の奥で `DeviceStorageService()` を直接作らない（どこで端末を呼んでいるか追えなくなる）。
- ViewModel で `context.read` しない。ViewModel は BuildContext も provider も知らない。
- 2つ以上の Service をまたぐ手順になるなら UseCase（`lib/usecases/`）にし、Service は `core/` のインターフェースで受け取る。
- 写真ごとに状態を持つなら、インスタンスではなく作る関数を持たせる（`AppServices.previewer` が手本）。
- テストはまず ViewModel を `SaveViewModel.of(AppServices(storage: FakeStorage()))` で作って確かめる。画面の Widget テストは `withServices(画面, services: ...)` で包む。

## 4. Android 側

- 小さい処理は `MainActivity.configureFlutterEngine` に `MethodChannel(..., "dev.camereon/device_storage")` を足す。
- 状態や権限を持つ処理は `PhotoLibraryChannel.kt` のようにクラスを分け、`MainActivity` で作って `onDestroy` で `close()` する。
- 重い処理は別スレッド（Executor）で行い、結果は `runOnUiThread` で1回だけ返す。返し忘れ・二重返しに注意。
- 権限の結果は `MainActivity.onRequestPermissionsResult` から各クラスへ渡す（`photoLibrary?.onPermissionResult`）。リクエストコードは重複させない。
- 新しい権限は `AndroidManifest.xml` に用途のコメントつきで足す。

## 5. iOS 側

- 写真まわりは `ios/Runner/PhotoBridge.swift`、検出は `DetectionBridge.swift`、小さいものは `AppDelegate.didInitializeImplicitFlutterEngine` に足す。
- **新しい Swift ファイルを作ったら `ios/Runner.xcodeproj/project.pbxproj` に登録する**（PBXBuildFile・PBXFileReference・グループ・Sources の4か所）。登録漏れは iOS のビルドエラーになる。PR の CI（Build unsigned iOS release）で分かるが、往復に時間がかかるので、できれば既存ファイルに書く。
- 結果は main スレッドで返す（`DispatchQueue.main.async { result(...) }`）。
- 新しい権限は `Info.plist` に用途の文言（日本語）を足す。

## 6. テスト

`test/services/` にチャネルのモックで単体テストを書く（`test/services/photo_saver_test.dart` が手本）。

```dart
const channel = MethodChannel('test/device_storage');
final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
tearDown(() => messenger.setMockMethodCallHandler(channel, null));

test('空き容量を返し、未対応なら null', () async {
  messenger.setMockMethodCallHandler(channel, (call) async => 1024);
  expect(await DeviceStorageService(channel: channel).availableBytes(), 1024);
  messenger.setMockMethodCallHandler(channel, null);
  expect(await DeviceStorageService(channel: channel).availableBytes(), isNull);
});
```

最後に `flutter test test/architecture_test.dart` で層の決まりを確かめる。端末側の変更は Dart のテストでは確かめられないので、PR に「確認用 APK で〇〇を確認してほしい」と書く。
