# 層ごとのテストの書き方

ロジックと認識は Widget なしの単体テストで確かめる。Widget テストは表示と操作だけにする。
どれも `flutter test <ファイル>` で単体で実行できる。

## Model（認識・判定）: `test/core/`

入力を作って関数を呼ぶだけ。隠すべき例と、隠さない例（一般語・日付・金額など）を両方書く。

```dart
test('「普通」に続く口座番号を隠す', () {
  final found = japanesePhoneNumberCandidates([line('普通 1234567')], 1000, 300);
  expect(found.single.automaticallySelected, isTrue);
});

test('一般語は地名として隠さない', () {
  expect(hidden('本日の予定'), isEmpty);
});
```

- OCR の文字の位置は、テスト用の関数（`line()`、`glyphs()`）で1文字ずつ並べて作る。
- 実際の写真で漏れた例は、文字列と並びを再現してここに足す。個人情報の写った写真はリポジトリに入れない。

## UseCase: `test/usecases/`

`core/` のインターフェースの偽物を渡す。成功と、失敗の種類ごとの結果を確かめる。

```dart
test('加工に失敗したら、何も保存しない', () async {
  final processor = FakeProcessor(200, 100)..fail = true;
  final saver = FakeSaver();
  final result = await SaveRedactedPhoto(processor, saver)(processor.source, regions);
  expect(result, (outcome: SaveOutcome.processingFailed, jpeg: null));
  expect(saver.calls, 0);
});
```

## ViewModel: `test/features/<機能>/`

`AppServices` に偽物を入れて `.of()` で作る。Widget は作らない。非同期は `await pumpEventQueue()` で進める。

```dart
test('撮影中は編集画面のあいだカメラを閉じ、閉じたら開き直す', () async {
  CameraPlatform.instance = FakeCameraPlatform();
  final viewModel = CameraViewModel.of(
    AppServices(library: FakeLibrary(), picker: FakePicker(), sample: FakeSample()),
    SettingsRepository(MemorySettingsStore()),
    thumbnailSide: 48,
  );
  addTearDown(viewModel.dispose);
  viewModel.openCamera();
  await pumpEventQueue();

  await viewModel.takePicture((photo, {placeholder}) async {
    expect(viewModel.preview, isNull); // 編集中はカメラを閉じている
  });
  await pumpEventQueue();
  expect(viewModel.preview, isNotNull);
});
```

編集画面は `editorServices(processor, saver: ..., faces: ..., addresses: ...)` で偽物の `AppServices` を作れる。

```dart
final viewModel = PhotoEditorViewModel.of(
  editorServices(processor, addresses: FakeDetector()..candidates.add(address)),
  photo: XFile.fromData(processor.source.bytes),
  addressMode: AddressDetectionMode.placeNames,
  autoHideKinds: const {CandidateKind.address},
);
await viewModel.load();
viewModel.startDetection(active: true);
await pumpEventQueue();
expect(viewModel.selected, {address});
```

## View（Widget テスト）: `test/*_test.dart`

確かめるのは次のことだけ。

- 文言・アイコン・ボタンの有無と、押せるかどうか
- タップやジェスチャーが ViewModel の操作につながるか（枠をタップすると切り替わる、など）
- ダイアログ・スナックバー・画面遷移
- 文字サイズ2倍や小さい画面（320×568）で崩れないか

画面は `withServices()` で包む（`test/support/app_scope.dart`）。アプリ全体は `testApp()`。

```dart
await tester.pumpWidget(
  withServices(
    const MaterialApp(home: SettingsScreen()),
    settings: SettingsRepository(MemorySettingsStore()),
  ),
);
```

ViewModel のテストで確かめられることを Widget テストで繰り返さない。たとえば「自動で隠す種類」の規則は ViewModel のテストにあり、Widget テストでは「枠をタップすると隠れる」だけを見る。
