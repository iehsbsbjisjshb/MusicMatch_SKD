import 'dart:typed_data';

class PickedFileResult {
  final String name;
  final Uint8List bytes;
  final String mimeType;

  const PickedFileResult({
    required this.name,
    required this.bytes,
    required this.mimeType,
  });
}
