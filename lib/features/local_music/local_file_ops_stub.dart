Future<({String storedPath, int sizeBytes})?> copyAudioToAppStorage({
  required String sourcePath,
  required String trackId,
  required String extension,
}) async =>
    null;

Future<bool> localFileExists(String path) async => false;

Future<void> deleteLocalFile(String path) async {}
