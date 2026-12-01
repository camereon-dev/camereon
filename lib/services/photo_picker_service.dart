import 'package:flutter/services.dart';

/// The system photo picker: grants access to one photo the user chooses,
/// without any library permission.
class PhotoPickerService {
  const PhotoPickerService({
    this.channel = const MethodChannel('dev.camereon/photo_picker'),
  });

  final MethodChannel channel;

  /// The chosen photo's bytes, or null when the user cancelled. Throws when
  /// the photo cannot be read.
  Future<Uint8List?> pick() => channel.invokeMethod<Uint8List>('pick');
}
