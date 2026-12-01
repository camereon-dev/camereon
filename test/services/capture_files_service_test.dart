import 'dart:io';

import 'package:camera/camera.dart';
import 'package:camereon/services/capture_files_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('camereon-captures'));
  tearDown(() => dir.deleteSync(recursive: true));

  File file(String name) => File('${dir.path}/$name')..writeAsBytesSync([1]);

  test('leftover captures are deleted; other files stay', () async {
    final captures = [file('CAP123.jpg'), file('CAP_abc.jpg')];
    final others = [
      file('photo.jpg'),
      file('CAP123.png'),
      file('settings.json'),
    ];
    await CaptureFilesService(directory: () async => dir).deleteLeftovers();
    expect(captures.where((f) => f.existsSync()), isEmpty);
    expect(others.every((f) => f.existsSync()), isTrue);
  });

  test('deletes a capture, never a photo the user chose', () async {
    final service = CaptureFilesService(directory: () async => dir);
    final capture = file('CAP123.jpg');
    final chosen = file('IMG_0001.jpg');
    await service.delete(XFile.fromData(capture.readAsBytesSync()));
    await service.delete(XFile(capture.path));
    await service.delete(XFile(chosen.path));
    expect(capture.existsSync(), isFalse);
    expect(chosen.existsSync(), isTrue);
  });

  test('a missing directory is not an error', () async {
    await CaptureFilesService(
      directory: () async => Directory('${dir.path}/missing'),
    ).deleteLeftovers();
  });
}
