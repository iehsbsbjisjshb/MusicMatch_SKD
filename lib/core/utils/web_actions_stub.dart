import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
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
  return null;
}
