import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:camereon/services/capture_files_service.dart';
import 'package:camereon/services/photo_library_service.dart';
import 'package:camereon/services/photo_picker_service.dart';
import 'package:camereon/services/sample_photo_service.dart';

/// A photo library of [total] photos, newest first.
class FakeLibrary implements PhotoLibraryService {
  FakeLibrary({this.total = 0, this.access = LibraryAccess.unknown});

  int total;
  LibraryAccess access;
  bool fail = false;
  int pages = 0;

  @override
  Future<({LibraryAccess access, Uint8List? bytes})> latestThumbnail({
    required int size,
    required bool request,
  }) async => (access: access, bytes: null);

  @override
  Future<({LibraryAccess access, List<String> ids})> recent({
    int offset = 0,
    int limit = 120,
  }) async {
    pages++;
    if (fail) throw StateError('library');
    final end = (offset + limit).clamp(0, total);
    return (
      access: access,
      ids: [for (var i = offset; i < end; i++) 'photo-$i'],
    );
  }

  @override
  Uint8List? cachedThumbnail(String id) => null;

  @override
  Future<Uint8List?> thumbnail(String id, {int size = 256}) async =>
      Uint8List(0);

  @override
  Future<Uint8List> image(String id) async => Uint8List.fromList([1, 2, 3]);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The system picker: returns [result], or throws when [fail].
class FakePicker implements PhotoPickerService {
  Uint8List? result;
  bool fail = false;

  @override
  Future<Uint8List?> pick() async {
    if (fail) throw StateError('picker');
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeSample implements SamplePhotoService {
  bool fail = false;

  @override
  Future<XFile> load() async {
    if (fail) throw StateError('sample');
    return XFile.fromData(Uint8List.fromList([1]), name: 'sample.png');
  }
}

/// 消した撮影ファイルを覚えておく。
class FakeCaptures implements CaptureFilesService {
  final deleted = <XFile>[];

  @override
  Future<void> delete(XFile photo) async => deleted.add(photo);

  @override
  Future<void> deleteLeftovers() async {}
}
