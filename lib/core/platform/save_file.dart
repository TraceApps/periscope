import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/lock/app_lock.dart';

/// Saves [bytes] where the user picks: Android's file picker, which can put
/// it in Drive as easily as Downloads, or a desktop save dialog. Resolves to
/// the name it was saved under, or null when canceled.
///
/// [typeLabel] and [extension] describe the file to the desktop dialog;
/// [mime] to Android's.
Future<String?> saveFileAs(
  Uint8List bytes,
  String name, {
  required String mime,
  required String typeLabel,
  required String extension,
}) async {
  final temp = File(
    '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}$name',
  );
  await temp.writeAsBytes(bytes, flush: true);
  try {
    if (Platform.isAndroid) {
      return await leavingBriefly(
        () => const MethodChannel('app.periscope/documents')
            .invokeMethod<String>('create', <String, String>{
              'path': temp.path,
              'name': name,
              'mime': mime,
            }),
      );
    }
    final location = await leavingBriefly(
      () => getSaveLocation(
        suggestedName: name,
        acceptedTypeGroups: <XTypeGroup>[
          XTypeGroup(label: typeLabel, extensions: <String>[extension]),
        ],
      ),
    );
    if (location == null) return null;
    await temp.copy(location.path);
    return location.path;
  } finally {
    try {
      await temp.delete();
    } catch (_) {}
  }
}
