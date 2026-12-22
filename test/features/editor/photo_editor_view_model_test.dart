import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:camereon/core/analysis/face_detection.dart';
import 'package:camereon/core/detection/address_detection_mode.dart';
import 'package:camereon/core/detection/email_detector.dart';
import 'package:camereon/core/detection/japanese_phone_number_detector.dart';
import 'package:camereon/core/detection/region_detector.dart';
import 'package:camereon/core/photo/stamp_image.dart';
import 'package:camereon/core/photo/hide_region.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:camereon/core/photo/photo_processing_exception.dart';
import 'package:camereon/core/photo/photo_saver.dart';
import 'package:camereon/features/editor/photo_editor_view_model.dart';
import 'package:camereon/services/app_services.dart';
import 'package:camereon/core/settings/app_settings.dart';
import 'package:camereon/core/detection/text_recognizer.dart';
import 'package:camereon/core/photo/analysis_pixels.dart';
import 'package:camereon/core/photo/frosted_preview.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/stamp_images.dart';
import '../../support/fake_services.dart';
import '../../support/photo_editor.dart';

class _Faces implements PhotoFaceDetector {
  final found = <FaceCandidate>[];
  @override
  Future<List<FaceCandidate>> detect(SourcePhoto source) async => found;
}

class _WordRecognizer implements TextRecognizer {
  @override
  Future<RecognizedText> recognize(RawPixels pixels) async => RecognizedText(
    lines: [
      [
        for (var i = 0; i < 7; i++)
          (text: 'ABCDEFG'[i], box: Rect.fromLTWH(i * 10.0, 10, 10, 16)),
      ],
    ],
  );
}

class _TooLarge extends FakeProcessor {
  _TooLarge() : super(200, 100);
  @override
  Future<SourcePhoto> normalize(Uint8List bytes) async =>
      throw const PhotoProcessingException(
        PhotoProcessingFailure.imageTooLarge,
      );
}

void main() {
  final address = candidate(
    CandidateKind.address,
    const Rect.fromLTRB(10, 10, 60, 30),
  );
  final optionalNumber = PhoneNumberCandidate(
    region: region(const Rect.fromLTRB(10, 40, 60, 50)),
    automaticallySelected: false,
  );
  final face = FaceCandidate(
    'face',
    region(const Rect.fromLTRB(100, 10, 140, 60)),
  );

  late FakeProcessor processor;
  late FakeSaver saver;
  late FakeDetector text;
  late _Faces faces;
  late FakeStamps stamps;
  late FakePicker picker;

  setUp(() {
    stamps = FakeStamps();
    picker = FakePicker();
    processor = FakeProcessor(200, 100);
    saver = FakeSaver();
    text = FakeDetector()..candidates.addAll([address, optionalNumber]);
    faces = _Faces()..found.add(face);
  });

  PhotoEditorViewModel create({
    Set<CandidateKind> autoHide = const {
      CandidateKind.address,
      CandidateKind.phone,
      CandidateKind.face,
    },
    XFile? photo,
    List<RegionCandidate> Function(SourcePhoto)? initialCandidates,
  }) {
    final viewModel = PhotoEditorViewModel.of(
      editorServices(
        processor,
        saver: saver,
        faces: faces,
        addresses: text,
        stamps: stamps,
        picker: picker,
      ),
      photo: photo ?? XFile.fromData(processor.source.bytes),
      addressMode: AddressDetectionMode.placeNames,
      autoHideKinds: autoHide,
      initialCandidates: initialCandidates,
    );
    addTearDown(viewModel.dispose);
    return viewModel;
  }

  Future<PhotoEditorViewModel> detected({
    Set<CandidateKind> autoHide = const {
      CandidateKind.address,
      CandidateKind.phone,
      CandidateKind.face,
    },
    List<RegionCandidate> Function(SourcePhoto)? initialCandidates,
  }) async {
    final viewModel = create(
      autoHide: autoHide,
      initialCandidates: initialCandidates,
    );
    await viewModel.load();
    viewModel.startDetection(active: true);
    await pumpEventQueue();
    return viewModel;
  }

  group('automatic hiding', () {
    RegionCandidate faceFrame(PhotoEditorViewModel viewModel) =>
        viewModel.candidates.singleWhere((c) => c.kind == CandidateKind.face);

    test('hides what detection finds, by kind and by number rule', () async {
      final viewModel = await detected(
        autoHide: const {CandidateKind.address, CandidateKind.phone},
      );
      expect(viewModel.candidates, hasLength(3));
      expect(viewModel.selected.map((c) => c.kind), [CandidateKind.address]);
      expect(viewModel.edited, isFalse, reason: 'automatic, not an edit');
    });

    test('重なった登録語を個別に保持し、再検出後も解除・履歴・保存に反映する', () async {
      final first = candidate(
        CandidateKind.customWord,
        const Rect.fromLTRB(0, 10, 60, 30),
      );
      final second = candidate(
        CandidateKind.customWord,
        const Rect.fromLTRB(10, 10, 70, 30),
      );
      text.candidates
        ..clear()
        ..addAll([first, second]);
      text.partial = true;
      final vm = await detected(autoHide: const {});
      expect(vm.regions, [first.region, second.region]);
      vm.toggle({first});
      text.candidates[0] = candidate(
        CandidateKind.customWord,
        const Rect.fromLTRB(1, 10, 61, 30),
      );
      vm.retry();
      await pumpEventQueue();
      expect(vm.regions, [second.region]);
      vm.undo();
      expect(vm.regions, [
        region(const Rect.fromLTRB(0, 10, 61, 30)),
        second.region,
      ]);
      vm.redo();
      expect(await vm.save(), SaveOutcome.saved);
      expect(processor.received, [second.region]);
    });

    test('AppServices 経由の登録語が OCR 文字枠から保存用画像の加工に届く', () async {
      final settings = const AppSettings(addressMode: AddressDetectionMode.off)
          .withCustomWords(['ＡＢＣ DEF', 'bcdefg']);
      final vm = PhotoEditorViewModel.of(
        AppServices(
          processor: processor,
          saver: saver,
          faces: NoFaces(),
          text: _WordRecognizer(),
          previewer: FrostedPreviewer.none,
        ),
        photo: XFile.fromData(processor.source.bytes),
        addressMode: settings.addressMode,
        autoHideKinds: const {},
        customWords: settings.customWords,
      );
      addTearDown(vm.dispose);
      await vm.load();
      final ready = Completer<void>();
      vm.addListener(() {
        if (vm.canEdit && !ready.isCompleted) ready.complete();
      });
      vm.startDetection(active: true);
      await ready.future;
      expect(vm.scanIncomplete, isFalse);
      expect(vm.selected.single.kind, CandidateKind.customWord);
      expect(await vm.save(), SaveOutcome.saved);
      expect(processor.received, [region(const Rect.fromLTRB(0, 10, 70, 26))]);
      expect(saver.received, same(processor.jpeg));
    });

    test('登録ワードは自動で隠し、設定の種類スイッチには依存しない', () async {
      final word = candidate(
        CandidateKind.customWord,
        const Rect.fromLTRB(10, 60, 80, 80),
      );
      text.candidates.add(word);
      final viewModel = await detected(autoHide: const {});
      expect(viewModel.selected, contains(word));
      expect(viewModel.regions, contains(word.region));
    });

    test(
      'a kind not hidden automatically is framed but starts visible',
      () async {
        final viewModel = await detected(
          autoHide: const {CandidateKind.address},
        );
        final face = faceFrame(viewModel);
        expect(viewModel.selected, {address});
        expect(viewModel.toggle({face}), isTrue);
        expect(viewModel.selected, {address, face});
        viewModel.undo();
        expect(await viewModel.save(), SaveOutcome.saved);
        expect(processor.received, [address.region]);
      },
    );

    test('addresses can start visible while faces are hidden', () async {
      final initial = candidate(
        CandidateKind.address,
        const Rect.fromLTRB(20, 60, 80, 80),
      );
      final viewModel = await detected(
        autoHide: const {CandidateKind.face},
        initialCandidates: (_) => [initial],
      );
      expect(
        viewModel.candidates.where((c) => c.kind == CandidateKind.address),
        [initial, address],
      );
      expect(viewModel.selected.map((c) => c.kind), [CandidateKind.face]);
      viewModel.toggle({address});
      await viewModel.save();
      expect(
        processor.received,
        unorderedEquals([address.region, face.region]),
      );
    });

    test('with every kind off, saving starts unmasked', () async {
      final viewModel = await detected(autoHide: const {});
      expect(viewModel.candidates, hasLength(3));
      expect(viewModel.selected, isEmpty);
      await viewModel.save();
      expect(processor.received, isEmpty);
    });

    for (final auto in [true, false]) {
      test('メールの自動選択が $auto のときも、2件を個別に切り替えて保存できる', () async {
        final first = candidate(
          CandidateKind.email,
          const Rect.fromLTRB(10, 60, 80, 75),
        );
        final second = candidate(
          CandidateKind.email,
          const Rect.fromLTRB(100, 60, 180, 75),
        );
        text.candidates.addAll([first, second]);
        final viewModel = await detected(
          autoHide: {if (auto) CandidateKind.email else CandidateKind.phone},
        );
        expect(
          viewModel.candidates.where((c) => c.kind == CandidateKind.email),
          [first, second],
        );
        expect(viewModel.selected, auto ? {first, second} : isEmpty);
        viewModel.toggle({auto ? first : second});
        expect(viewModel.selected, {second});
        expect(await viewModel.save(), SaveOutcome.saved);
        expect(processor.received, [second.region]);
        expect(saver.received, same(processor.jpeg));
      });
    }

    test('full numbers hide; optional ones only on request', () async {
      final full = PhoneNumberCandidate(
        region: region(const Rect.fromLTRB(10, 60, 90, 75)),
        automaticallySelected: true,
      );
      text.candidates.add(full);
      final viewModel = await detected(
        autoHide: const {CandidateKind.address, CandidateKind.phone},
      );
      expect(viewModel.selected, {address, full});
      viewModel.toggle({full});
      expect(viewModel.selected, {address});
      viewModel.toggle({full});
      viewModel.toggle({optionalNumber});
      expect(viewModel.selected, {address, full, optionalNumber});
      viewModel.undo();
      expect(viewModel.selected, {address, full});
      viewModel.toggleKind(CandidateKind.phone);
      expect(viewModel.selected, {address, full, optionalNumber});
      await viewModel.save();
      expect(processor.received, [
        address.region,
        full.region,
        optionalNumber.region,
      ]);
    });

    test(
      'with numbers off, found numbers can still be hidden by hand',
      () async {
        final viewModel = await detected(
          autoHide: const {CandidateKind.address, CandidateKind.face},
        );
        expect(viewModel.selected.map((c) => c.kind).toSet(), {
          CandidateKind.address,
          CandidateKind.face,
        });
        viewModel.toggle({optionalNumber});
        expect(viewModel.selected, contains(optionalNumber));
      },
    );

    test('a retry does not hide again a number the user revealed', () async {
      final full = PhoneNumberCandidate(
        region: region(const Rect.fromLTRB(10, 60, 90, 75)),
        automaticallySelected: true,
      );
      text
        ..candidates.add(full)
        ..partial = true;
      final viewModel = await detected(
        autoHide: const {CandidateKind.address, CandidateKind.phone},
      );
      viewModel.toggle({full});
      text
        ..partial = false
        ..candidates[2] = PhoneNumberCandidate(
          region: region(const Rect.fromLTRB(11, 60, 91, 75)),
          automaticallySelected: true,
        );
      viewModel.retry();
      await pumpEventQueue();
      expect(text.calls, 2);
      expect(viewModel.candidates.where((c) => c.kind == CandidateKind.phone), [
        optionalNumber,
        full,
      ]);
      expect(viewModel.selected, {address});
    });
  });

  test('読み込み後、検出を始める前に裏に回っても元の写真を表示・保存できない', () async {
    final viewModel = create();
    await viewModel.load();
    expect(viewModel.scanning, isTrue);
    expect(viewModel.canEdit, isFalse);
    viewModel.startDetection(active: false);
    expect(viewModel.scanning, isTrue);
    expect(await viewModel.save(), isNull);
    expect(saver.calls, 0);
    viewModel.startDetection(active: true);
    await pumpEventQueue();
    expect(viewModel.scanning, isFalse);
    expect(viewModel.canSave, isTrue);
  });

  test('nothing can be edited or saved until detection ends', () async {
    final pending = Completer<RegionDetection>();
    text.pending = pending;
    final viewModel = create();
    await viewModel.load();
    viewModel.startDetection(active: true);
    await pumpEventQueue();
    expect(viewModel.scanning, isTrue);
    expect(viewModel.canSave, isFalse);
    expect(viewModel.toggle({address}), isFalse);
    expect(await viewModel.save(), isNull);

    pending.complete(RegionDetection(candidates: [address]));
    await pumpEventQueue();
    expect(viewModel.canSave, isTrue);
  });

  test('edits can be undone and redone; an edit needs a new save', () async {
    final viewModel = await detected();
    final hidden = viewModel.regions;
    expect(viewModel.toggle({address}), isTrue);
    expect(viewModel.regions, hasLength(hidden.length - 1));
    expect(viewModel.undo(), isTrue);
    expect(viewModel.regions, hidden);
    expect(viewModel.redo(), isTrue);

    expect(await viewModel.save(), SaveOutcome.saved);
    expect(viewModel.saved, isTrue);
    expect(viewModel.canShare, isTrue);
    viewModel.toggleKind(CandidateKind.face);
    expect(viewModel.saved, isFalse);
    expect(viewModel.canShare, isFalse);
  });

  test('saves the masks as they were when saving started', () async {
    final viewModel = await detected();
    final pending = Completer<SaveResult>();
    saver.pending = pending;
    final saving = viewModel.save();
    await pumpEventQueue();
    expect(viewModel.busy, isTrue);
    expect(viewModel.toggle({address}), isFalse);
    pending.complete(const SaveSucceeded());
    expect(await saving, SaveOutcome.saved);
    expect(processor.received, hasLength(2));
  });

  test('a pen stroke is added; an eraser over nothing is dropped', () async {
    final viewModel = await detected(autoHide: const {});
    HideRegion stroke({bool reveal = false}) => HideRegion.stroke(
      [const Offset(170, 80)],
      8,
      imageWidth: 200,
      imageHeight: 100,
      reveal: reveal,
    )!;
    expect(viewModel.addStroke(stroke(reveal: true)), isFalse);
    final pen = stroke();
    expect(viewModel.addStroke(pen), isTrue);
    expect(viewModel.regions, [pen]);
  });

  test('says why a photo could not be opened', () async {
    processor = _TooLarge();
    final tooLarge = create();
    await tooLarge.load();
    expect(tooLarge.loadError, LoadFailure.tooLarge);
    expect(tooLarge.canEdit, isFalse);

    processor = FakeProcessor(200, 100)..failLoad = true;
    final unreadable = create();
    await unreadable.load();
    expect(unreadable.loadError, LoadFailure.unreadable);
  });

  test('closing deletes a captured temporary file', () async {
    final dir = await Directory.systemTemp.createTemp('camereon-test');
    addTearDown(() => dir.delete(recursive: true));
    final capture = File('${dir.path}/CAP_test.jpg')
      ..writeAsBytesSync(processor.source.bytes);
    final viewModel = PhotoEditorViewModel.of(
      editorServices(processor, saver: saver),
      photo: XFile(capture.path),
      addressMode: AddressDetectionMode.placeNames,
      autoHideKinds: const {},
    );
    await viewModel.load();
    viewModel.dispose();
    await pumpEventQueue();
    expect(capture.existsSync(), isFalse);
  });

  group('face stamps', () {
    final second = FaceCandidate(
      'second',
      region(const Rect.fromLTRB(150, 20, 190, 70)),
    );

    Future<PhotoEditorViewModel> withTwoFaces({
      Set<CandidateKind> autoHide = const {CandidateKind.face},
    }) async {
      faces.found.add(second);
      return detected(autoHide: autoHide);
    }

    test('前の絵文字の準備中に対象を変えても、別の顔に重ねない', () async {
      final viewModel = await withTwoFaces();
      viewModel.targetFrame(viewModel.stampGroup.first);
      final pending = viewModel.stampEmoji('🐱');
      viewModel.targetFrame(viewModel.stampGroup.last);
      expect(await pending, isFalse);
      expect(viewModel.stamps, isEmpty);
    });

    test('画像の準備中は保存できず、すりガラスを選び直すと古い要求は無効になる', () async {
      final viewModel = await withTwoFaces();
      final pending = viewModel.stampEmoji('🐱');
      expect(viewModel.canSave, isFalse);
      viewModel.applyStamp(null);
      expect(await pending, isFalse);
      expect(viewModel.stamps, isEmpty);
      expect(viewModel.canSave, isTrue);
    });

    test('写真を選ぶ間に別の絵文字を選んだら、最後の指定だけを反映する', () async {
      final viewModel = await withTwoFaces();
      picker.result = Uint8List.fromList([1, 2, 3]);
      final pending = viewModel.stampPhoto();
      expect(await viewModel.stampEmoji('😎'), isTrue);
      expect(await pending, isNull);
      expect(viewModel.targetStamp?.emoji, '😎');
      expect(viewModel.photoStamps, hasLength(1));
      viewModel.undo();
      expect(viewModel.stamps, isEmpty);
    });

    test('斜めのメールを写真に切り替えても行全体を同じ形で隠して保存する', () async {
      const email = 'abc@example.org';
      final angled = emailCandidates(
        [
          [
            for (var i = 0; i < email.length; i++)
              (
                text: email[i],
                bounds: Rect.fromLTWH(12 + 10.0 * i, 10 + 4.0 * i, 10, 12),
              ),
          ],
        ],
        200,
        100,
      ).single;
      expect(angled.region.shape, HideShape.polygon);
      text.candidates.add(angled);
      final vm = await detected(autoHide: {CandidateKind.email});
      expect(vm.selected, {angled});
      expect(vm.targetFrame(angled), isTrue);
      picker.result = Uint8List.fromList([1, 2, 3]);
      expect(await vm.stampPhoto(), StampPhotoOutcome.applied);
      expect(vm.regions, [angled.region]);
      expect(await vm.save(), SaveOutcome.saved);
      expect(processor.received, [angled.region]);
      final stamp = processor.receivedStamps!.single;
      expect(stamp.region, angled.region);
      final path = angled.region.toPath();
      for (final corner in [
        stamp.rect.topLeft,
        stamp.rect.topRight,
        stamp.rect.bottomLeft,
        stamp.rect.bottomRight,
      ]) {
        expect(
          path.contains(Offset.lerp(corner, stamp.rect.center, .001)!),
          isTrue,
        );
      }
      expect(vm.applyStamp(null), isTrue);
      expect(vm.stamps, isEmpty);
      expect(vm.regions, [angled.region]);
      expect(vm.canShare, isFalse);
    });

    test('顔と番号を別々に置き換え、住所と番号の隠す範囲も保存する', () async {
      final vm = await detected();
      await vm.stampEmoji('😎');
      final faceFrame = vm.stampGroup.single;
      vm.targetFrame(optionalNumber);
      expect(vm.stampTargets, {optionalNumber});
      picker.result = Uint8List.fromList([1, 2, 3]);
      expect(await vm.stampPhoto(), StampPhotoOutcome.applied);
      expect(vm.stampedFrames, {faceFrame, optionalNumber});
      expect(vm.selected, containsAll([faceFrame, address, optionalNumber]));
      expect(await vm.save(), SaveOutcome.saved);
      expect(
        processor.received,
        containsAll([address.region, optionalNumber.region, faceFrame.region]),
      );
      expect(processor.receivedStamps!.last.region, optionalNumber.region);
      expect(
        processor.receivedStamps!.last.rect.height,
        optionalNumber.region.height,
      );
      expect(vm.applyStamp(null), isTrue);
      expect(vm.stampedFrames, {faceFrame});
      expect(vm.selected, contains(optionalNumber));
      expect(vm.canShare, isFalse);
      expect(vm.undo(), isTrue);
      expect(vm.stampedFrames, {faceFrame, optionalNumber});
    });

    test('顔がなくても同じ種類の枠を一件ずつ、またはまとめて置き換えられる', () async {
      faces.found.clear();
      final second = candidate(
        CandidateKind.address,
        const Rect.fromLTRB(5, 60, 110, 88),
      );
      text.candidates.add(second);
      final vm = await detected();
      expect(vm.stampTargets, {address, second});
      expect(vm.targetFrame(second), isTrue);
      await vm.stampEmoji('😎');
      expect(vm.stampedFrames, {second});
      vm.targetGroup();
      await vm.stampEmoji('🐱');
      expect(vm.stampedFrames, {address, second});
      expect(vm.selected, isNot(contains(optionalNumber)));
    });

    test('絵文字を選ぶと、すべての顔を隠して上に重ねる', () async {
      final viewModel = await withTwoFaces(autoHide: const {});
      expect(viewModel.selected, isEmpty);
      expect(viewModel.canStamp, isTrue);
      expect(viewModel.stampsWholeGroup, isTrue);
      expect(await viewModel.stampEmoji('🐱'), isTrue);
      final frames = viewModel.stampGroup;
      expect(viewModel.selected, containsAll(frames));
      expect(viewModel.stamps.map((s) => s.stamp.emoji), ['🐱', '🐱']);
      expect(viewModel.stamps.map((s) => s.rect), [
        for (final f in frames) stampRect(f.region),
      ]);
      expect(viewModel.targetStamp?.emoji, '🐱');
      expect(viewModel.edited, isTrue);
      expect(await viewModel.stampEmoji('🐱'), isFalse, reason: '同じなら変えない');
      expect(stamps.emojis, ['🐱'], reason: '同じ絵文字は作り直さない');
      viewModel.undo();
      expect(viewModel.stamps, isEmpty);
      expect(viewModel.selected, isEmpty);
    });

    test('顔をひとつ選ぶと、その顔だけを置き換える', () async {
      final viewModel = await withTwoFaces();
      final [first, other] = viewModel.stampGroup;
      await viewModel.stampEmoji('🐱');
      expect(viewModel.targetFrame(other), isTrue);
      expect(viewModel.stampTargets, {other});
      expect(viewModel.stampsWholeGroup, isFalse);
      await viewModel.stampEmoji('🐶');
      expect(
        {for (final s in viewModel.stamps) s.rect: s.stamp.emoji},
        {stampRect(first.region): '🐱', stampRect(other.region): '🐶'},
      );
      expect(viewModel.targetStamp?.emoji, '🐶');

      viewModel.targetFrame(other);
      expect(viewModel.stampsWholeGroup, isTrue, reason: 'もう一度で全員に戻る');
      expect(viewModel.targetStamp, isNull, reason: '顔ごとに違う');
      viewModel.targetFrame(first);
      expect(viewModel.targetGroup(), isTrue);
      expect(viewModel.stampTargets, {first, other});
    });

    test('すりガラスに戻しても顔は隠したまま', () async {
      final viewModel = await withTwoFaces();
      await viewModel.stampEmoji('🐱');
      expect(viewModel.targetsFrosted, isFalse);
      expect(viewModel.applyStamp(null), isTrue);
      expect(viewModel.stamps, isEmpty);
      expect(viewModel.selected, containsAll(viewModel.stampGroup));
      expect(viewModel.targetsFrosted, isTrue);
    });

    test('見せた顔からは重ねた画像も外れる', () async {
      final viewModel = await withTwoFaces();
      final [first, _] = viewModel.stampGroup;
      await viewModel.stampEmoji('🐱');
      viewModel.toggle({first});
      expect(viewModel.selected, isNot(contains(first)));
      expect(viewModel.stamps, hasLength(1));
    });

    test('保存すると、隠す範囲と重ねた画像を一緒に焼き込む', () async {
      final viewModel = await withTwoFaces();
      await viewModel.stampEmoji('😎');
      expect(await viewModel.save(), SaveOutcome.saved);
      expect(processor.receivedStamps, viewModel.stamps);
      expect(processor.receivedStamps, hasLength(2));
      expect(
        processor.received,
        containsAll([for (final f in viewModel.stampGroup) f.region]),
        reason: '重ねた画像の下でも顔は隠す',
      );
      expect(viewModel.saved, isTrue);
      viewModel.applyStamp(null);
      expect(viewModel.saved, isFalse, reason: '変えたらもう一度保存できる');
    });

    test('選んだ写真を重ね、一覧に残す', () async {
      final viewModel = await withTwoFaces();
      picker.result = Uint8List.fromList([7, 7, 7]);
      expect(await viewModel.stampPhoto(), StampPhotoOutcome.applied);
      expect(stamps.photos.single, [7, 7, 7]);
      final photo = viewModel.photoStamps.single;
      expect(viewModel.stamps.map((s) => s.stamp), [photo, photo]);
      expect(viewModel.targetStamp, same(photo));
    });

    test('写真を選ばなかった・読めなかったときは何も変えない', () async {
      final viewModel = await withTwoFaces();
      picker.result = null;
      expect(await viewModel.stampPhoto(), StampPhotoOutcome.cancelled);
      picker.result = Uint8List.fromList([1]);
      stamps.unreadable = true;
      expect(await viewModel.stampPhoto(), StampPhotoOutcome.unreadable);
      stamps.unreadable = false;
      picker.fail = true;
      expect(await viewModel.stampPhoto(), StampPhotoOutcome.unreadable);
      expect(viewModel.stamps, isEmpty);
      expect(viewModel.photoStamps, isEmpty);
      expect(viewModel.edited, isFalse);
    });

    test('検出が終わるまで、また候補がなければ置き換えられない', () async {
      final scanning = create();
      await scanning.load();
      expect(scanning.canStamp, isFalse);
      expect(await scanning.stampEmoji('🐱'), isFalse);
      expect(await scanning.stampPhoto(), isNull);

      faces.found.clear();
      text.candidates.clear();
      final noFaces = await detected();
      expect(noFaces.canStamp, isFalse);
      expect(noFaces.applyStamp(null), isFalse);
    });
  });
}
