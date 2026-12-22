import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:camereon/core/analysis/face_detection.dart';
import 'package:camereon/core/detection/address_detection_mode.dart';
import 'package:camereon/core/detection/japanese_phone_number_detector.dart';
import 'package:camereon/core/detection/region_detector.dart';
import 'package:camereon/core/photo/hide_region.dart';
import 'package:camereon/core/photo/photo_images.dart';
import 'package:camereon/core/photo/photo_processing_exception.dart';
import 'package:camereon/core/photo/photo_saver.dart';
import 'package:camereon/features/editor/photo_editor_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/photo_editor.dart';

class _Faces implements PhotoFaceDetector {
  final found = <FaceCandidate>[];
  @override
  Future<List<FaceCandidate>> detect(SourcePhoto source) async => found;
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

  setUp(() {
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
      editorServices(processor, saver: saver, faces: faces, addresses: text),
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
}
