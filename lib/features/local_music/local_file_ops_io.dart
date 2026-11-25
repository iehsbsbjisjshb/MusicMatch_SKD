import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<({String storedPath, int sizeBytes})?> copyAudioToAppStorage({
  required String sourcePath,
  required String trackId,
  required String extension,
}) async {
  final src = File(sourcePath);
  if (!await src.exists()) return null;

  final docsDir = await getApplicationDocumentsDirectory();
  final musicDir = Directory('${docsDir.path}${Platform.pathSeparator}musicmatch_local_tracks');
  if (!await musicDir.exists()) {
    await musicDir.create(recursive: true);
  }

  final cleanExt = extension.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toLowerCase();
  final ext = cleanExt.isEmpty ? 'mp3' : cleanExt;
  final destPath = '${musicDir.path}${Platform.pathSeparator}$trackId.$ext';
  final copied = await src.copy(destPath);
  final stat = await copied.stat();
  return (storedPath: copied.path, sizeBytes: stat.size);
}

Future<bool> localFileExists(String path) async {
  if (path.isEmpty) return false;
  return File(path).exists();
}

Future<void> deleteLocalFile(String path) async {
  if (path.isEmpty) return;
  try {
    final f = File(path);
    if (await f.exists()) {
      await f.delete();
    }
  } catch (_) {}
}
