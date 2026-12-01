import 'package:camera/camera.dart';
import 'package:flutter/services.dart';

/// The bundled sample photo, for trying the app without a camera.
class SamplePhoto {
  const SamplePhoto();

  Future<XFile> load() async {
    final data = await rootBundle.load('assets/sample/parcel_ja.png');
    return XFile.fromData(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      mimeType: 'image/png',
      name: 'camereon_sample.png',
    );
  }
}
