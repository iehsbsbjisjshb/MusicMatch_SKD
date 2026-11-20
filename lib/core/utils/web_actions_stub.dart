import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

import 'web_actions_types.dart';

Future<bool> triggerFileDownload(String url, String filename) async {
  try {
    final dir = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
    final safeName = filename.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final savePath = '${dir.path}${Platform.pathSeparator}$safeName';
    await Dio().download(url, savePath);
    return true;
  } catch (_) {
    return false;
  }
}

Future<bool> triggerBytesDownload(Uint8List bytes, String filename) async {
  try {
    final dir = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
    final safeName = filename.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final savePath = '${dir.path}${Platform.pathSeparator}$safeName';
    await File(savePath).writeAsBytes(bytes);
    return true;
  } catch (_) {
    return false;
  }
}

Future<PickedFileResult?> pickFileBytes({required String accept}) async {
  try {
    final isImageOnly = accept.contains('image/*') && !accept.contains('.pdf');
    final result = await FilePicker.platform.pickFiles(
      type: isImageOnly ? FileType.image : FileType.any,
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.first;
    Uint8List? bytes = file.bytes;
    if (bytes == null && file.path != null) {
      bytes = await File(file.path!).readAsBytes();
    }
    if (bytes == null) return null;
    final ext = (file.extension ?? '').toLowerCase();
    final mimeType = switch (ext) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'pdf' => 'application/pdf',
      'mp3' => 'audio/mpeg',
      'm4a' => 'audio/mp4',
      _ => 'application/octet-stream',
    };
    return PickedFileResult(
      name: file.name,
      bytes: bytes,
      mimeType: mimeType,
    );
  } catch (_) {
    return null;
  }
}
