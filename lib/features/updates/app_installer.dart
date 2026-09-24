import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../l10n/l10n.dart';
import 'app_updates.dart';

const MethodChannel _channel = MethodChannel('app.periscope/updates');

/// Where the downloaded APK waits for the installer. One fixed name, so each
/// download replaces the last instead of piling up.
Future<File> _apkFile() async {
  final dir =
      await getExternalStorageDirectory() ?? await getTemporaryDirectory();
  return File('${dir.path}${Platform.pathSeparator}periscope_update.apk');
}

/// Removes the APK a previous update left behind. By the next launch the
/// installer has either used it or been canceled, so it is spent either
/// way. Best effort, Android only, never throws.
Future<void> cleanUpdateArtifacts() async {
  if (!Platform.isAndroid) return;
  try {
    final file = await _apkFile();
    if (file.existsSync()) await file.delete();
  } catch (_) {}
}

/// Downloads [asset] and hands it to the system installer, which asks the
/// user to confirm (and, the first time, to allow installs from Periscope).
///
/// [token] is needed only while the repository is private. [onProgress]
/// reports 0 to 1. Throws a [StateError] with a readable reason on failure.
Future<void> downloadAndInstall(
  ReleaseAsset asset, {
  String? token,
  void Function(double progress)? onProgress,
}) async {
  if (!Platform.isAndroid) {
    throw UnsupportedError('In-app install is Android only for now.');
  }
  final file = await _apkFile();
  await _download(asset, file, token: token, onProgress: onProgress);
  await _verify(file, asset);
  try {
    await _channel.invokeMethod<void>('installApk', file.path);
  } on PlatformException catch (e) {
    throw StateError(tr.updateErrorInstaller('${e.message}'));
  }
}

Future<void> _download(
  ReleaseAsset asset,
  File to, {
  String? token,
  void Function(double)? onProgress,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final private = token != null && token.isNotEmpty;
    var uri = Uri.parse(private ? asset.apiUrl : asset.url);
    var headers = githubHeaders(token: token, binary: true);
    HttpClientResponse response;
    // GitHub answers an asset request with a redirect to its file host,
    // which rejects a request that still carries the token. Follow the
    // redirects by hand and drop the token when leaving GitHub's API.
    for (var hops = 0; ; hops++) {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      headers.forEach(request.headers.set);
      response = await request.close();
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (!response.isRedirect || location == null || hops >= 5) break;
      await response.drain<void>();
      uri = uri.resolve(location);
      if (uri.host != 'api.github.com') {
        headers = githubHeaders(binary: true);
      }
    }
    if (response.statusCode != 200) {
      await response.drain<void>();
      throw StateError(tr.updateErrorRefused('${response.statusCode}'));
    }
    final total = asset.size > 0 ? asset.size : response.contentLength;
    final sink = to.openWrite();
    var received = 0;
    try {
      await for (final chunk in response) {
        sink.add(chunk);
        received += chunk.length;
        if (onProgress != null && total > 0) onProgress(received / total);
      }
    } finally {
      await sink.close();
    }
  } on SocketException catch (e) {
    throw StateError(tr.updateErrorStopped(e.message));
  } finally {
    client.close();
  }
}

/// Refuses a download that does not match the release's own size: a
/// truncated APK would fail in the installer with a far less useful message.
Future<void> _verify(File file, ReleaseAsset asset) async {
  final length = await file.length();
  if (asset.size > 0 && length != asset.size) {
    try {
      await file.delete();
    } catch (_) {}
    throw StateError(tr.updateErrorIncomplete('$length', '${asset.size}'));
  }
}
