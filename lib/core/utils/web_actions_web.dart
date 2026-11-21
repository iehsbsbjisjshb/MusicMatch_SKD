// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'dart:js_interop';
import 'dart:typed_data';

import 'web_actions_types.dart';

@JS('openOwnerPanel')
external set _openOwnerPanel(JSFunction fn);

Future<bool> triggerFileDownload(String url, String filename) async {
  try {
    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', filename)
      ..style.display = 'none';
    html.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    return true;
  } catch (_) {
    return false;
  }
}

Future<bool> triggerBytesDownload(Uint8List bytes, String filename) async {
  try {
    final blob = html.Blob([bytes]);
    final url = html.Url.createObjectUrlFromBlob(blob);
    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', filename)
      ..style.display = 'none';
    html.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    html.Url.revokeObjectUrl(url);
    return true;
  } catch (_) {
    return false;
  }
}

Future<PickedFileResult?> pickFileBytes({required String accept}) {
  final completer = Completer<PickedFileResult?>();
  final input = html.FileUploadInputElement()
    ..accept = accept
    ..multiple = false;

  void finish(PickedFileResult? result) {
    if (!completer.isCompleted) {
      completer.complete(result);
    }
    input.remove();
  }

  input.onChange.listen((_) {
    final files = input.files;
    if (files == null || files.isEmpty) {
      finish(null);
      return;
    }
    final file = files.first;
    final reader = html.FileReader();
    reader.onLoadEnd.listen((_) {
      final result = reader.result;
      Uint8List? bytes;
      if (result is Uint8List) {
        bytes = result;
      } else if (result is ByteBuffer) {
        bytes = result.asUint8List();
      } else if (result is List<int>) {
        bytes = Uint8List.fromList(result);
      }
      if (bytes == null) {
        finish(null);
      } else {
        finish(PickedFileResult(
          name: file.name,
          bytes: bytes,
          mimeType: file.type,
        ));
      }
    });
    reader.onError.listen((_) => finish(null));
    reader.readAsArrayBuffer(file);
  });

  // Завершаем с null, если пользователь закрыл системный диалог без выбора файла
  late StreamSubscription<html.Event> focusSub;
  focusSub = html.window.onFocus.listen((_) {
    focusSub.cancel();
    Future.delayed(const Duration(milliseconds: 400), () {
      if (!completer.isCompleted && (input.files == null || input.files!.isEmpty)) {
        finish(null);
      }
    });
  });

  input.style.display = 'none';
  html.document.body?.append(input);
  input.click();

  return completer.future;
}

void registerOwnerConsoleCommand(void Function(String? key) onOpen) {
  try {
    _openOwnerPanel = ((JSAny? key) {
      final k = key?.toString();
      onOpen(k == 'null' || k == 'undefined' ? null : k);
      return 'Открываю панель владельца...'.toJS;
    }).toJS;
  } catch (_) {}
}
