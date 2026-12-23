import 'dart:async';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../l10n/l10n.dart';
import 'app_updates.dart';

const MethodChannel _channel = MethodChannel('app.periscope/updates');

/// Where downloaded APKs wait for the installer: the app's external files
/// dir, which the FileProvider shares with the system installer.
Future<Directory> _updateDir() async =>
    await getExternalStorageDirectory() ?? await getTemporaryDirectory();

/// The downloaded APK for [version]. Named by version so a download that
/// hasn't been installed yet can be told apart from one that has, and reused
/// rather than fetched again when the install screen is left and reopened.
File _apkFile(Directory dir, String version) =>
    File('${dir.path}${Platform.pathSeparator}periscope-$version.apk');

/// Downloaded APKs: this naming, and the fixed name before it.
final _stagedName = RegExp(r'^periscope-(.+)\.apk$');
const _legacyStagedName = 'periscope_update.apk';

/// Whether a file in the update folder is a downloaded APK Periscope no
/// longer needs: the old fixed-name file, one for [currentVersion] or older
/// (already installed), or one left more than a week. Anything that isn't a
/// downloaded APK is never touched.
@visibleForTesting
bool stagedApkIsSpent(
  String name, {
  required String currentVersion,
  required DateTime modified,
  required DateTime now,
}) {
  if (name == _legacyStagedName) return true;
  final staged = _stagedName.firstMatch(name);
  if (staged == null) return false;
  return compareSemver(staged.group(1)!, currentVersion) <= 0 ||
      now.difference(modified) > const Duration(days: 7);
}

/// Removes downloaded APKs that are no longer needed, at launch. A download
/// for a newer version is kept, so backing out of the install screen doesn't
/// mean fetching it all again. Best effort, Android only, never throws.
Future<void> cleanUpdateArtifacts(String currentVersion) async {
  if (Platform.isWindows) {
    // A Windows update's old folder, when its helper couldn't remove it.
    final appDir = File(Platform.resolvedExecutable).parent.path;
    for (final leftover in <String>['$appDir.old', '$appDir.failed']) {
      try {
        final d = Directory(leftover);
        if (await d.exists()) await d.delete(recursive: true);
      } catch (_) {}
    }
    return;
  }
  if (!Platform.isAndroid) return;
  try {
    final now = DateTime.now();
    await for (final f in (await _updateDir()).list()) {
      if (f is! File) continue;
      if (stagedApkIsSpent(
        f.uri.pathSegments.last,
        currentVersion: currentVersion,
        modified: await f.lastModified(),
        now: now,
      )) {
        await f.delete();
      }
    }
  } catch (_) {}
}

/// Whether the APK for [version] is already downloaded and complete, going by
/// its size alone: cheap enough for the Updates screen to label its button
/// Install. The full check, checksum included, runs at install.
Future<bool> isUpdateStaged(ReleaseAsset asset, String version) async {
  if (!Platform.isAndroid || asset.size <= 0) return false;
  try {
    final apk = _apkFile(await _updateDir(), version);
    return await apk.exists() && await apk.length() == asset.size;
  } catch (_) {
    return false;
  }
}

/// Whether [file] is exactly the release asset: the right size and, when
/// GitHub lists one, the right SHA-256. A copy that isn't is never reused.
@visibleForTesting
Future<bool> fileMatchesAsset(File file, ReleaseAsset asset) async {
  try {
    if (!await file.exists()) return false;
    if (asset.size > 0 && await file.length() != asset.size) return false;
    final want = asset.sha256;
    if (want == null) return !repoPublic && asset.size > 0;
    return (await sha256.bind(file.openRead()).first).toString() == want;
  } catch (_) {
    return false;
  }
}

/// Downloads [asset] and installs it.
///
/// Android: hands the APK to the system installer, which asks the user to
/// confirm (and, the first time, to allow installs from Periscope). Linux:
/// replaces the running AppImage and relaunches. Windows: a helper script
/// waits for Periscope to exit, unpacks the new build over its folder and
/// relaunches it, since Windows locks a running exe. The desktop paths do
/// not return on success.
///
/// [token] is needed only while the repository is private. [onProgress]
/// reports 0 to 1. Throws a [StateError] with a readable reason on failure.
Future<void> downloadAndInstall(
  ReleaseAsset asset, {
  required String version,
  String? token,
  void Function(double progress)? onProgress,
}) async {
  if (Platform.isLinux) {
    return _installAppImage(asset, token: token, onProgress: onProgress);
  }
  if (Platform.isWindows) {
    return _installWindowsZip(asset, token: token, onProgress: onProgress);
  }
  if (!Platform.isAndroid) {
    throw UnsupportedError('In-app install is not supported here.');
  }
  final dir = await _updateDir();
  final file = _apkFile(dir, version);
  if (await fileMatchesAsset(file, asset)) {
    // Already downloaded, intact: straight to the installer.
    onProgress?.call(1);
  } else {
    // Clear the way: older downloads, and a partial or damaged copy of this
    // one, so abandoned APKs don't pile up.
    await for (final f in dir.list()) {
      final name = f.uri.pathSegments.last;
      if (f is File &&
          (name == _legacyStagedName || _stagedName.hasMatch(name))) {
        try {
          await f.delete();
        } catch (_) {}
      }
    }
    await _download(asset, file, token: token, onProgress: onProgress);
    await _verify(file, asset);
  }
  try {
    await _channel.invokeMethod<void>('installApk', file.path);
  } on PlatformException catch (e) {
    throw StateError(tr.updateErrorInstaller('${e.message}'));
  }
}

/// How long a download may go without a byte before it counts as stopped
/// (as the agent's own updater): a connection gone quiet otherwise holds
/// Install at the same percent for good.
const downloadIdleLimit = Duration(seconds: 60);

Future<void> _download(
  ReleaseAsset asset,
  File to, {
  String? token,
  void Function(double)? onProgress,
}) => downloadAsset(asset, to, token: token, onProgress: onProgress);

/// [asset] into [to], following GitHub's redirects. Throws a [StateError]
/// with words when it's refused or stops ([idle] without a byte).
@visibleForTesting
Future<void> downloadAsset(
  ReleaseAsset asset,
  File to, {
  String? token,
  void Function(double)? onProgress,
  Duration idle = downloadIdleLimit,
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
      final request = await client.getUrl(uri).timeout(idle);
      request.followRedirects = false;
      headers.forEach(request.headers.set);
      response = await request.close().timeout(idle);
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
      await for (final chunk in response.timeout(idle)) {
        sink.add(chunk);
        received += chunk.length;
        if (onProgress != null && total > 0) onProgress(received / total);
      }
    } finally {
      await sink.close();
    }
  } on TimeoutException {
    throw StateError(tr.updateErrorStopped(tr.updateErrorQuiet));
  } on SocketException catch (e) {
    throw StateError(tr.updateErrorStopped(e.message));
  } on HttpException catch (e) {
    throw StateError(tr.updateErrorStopped(e.message));
  } finally {
    client.close(force: true);
  }
}

/// Words for an install that failed with something other than a
/// [StateError] (which already has them): a folder that can't be written,
/// say, rather than "FileSystemException: ... errno = 13".
String installFailureWords(Object e) {
  if (e is StateError) return e.message;
  if (e is FileSystemException) return tr.updateErrorCantWrite(e.path ?? '');
  if (e is TimeoutException) return tr.updateErrorStopped(tr.updateErrorQuiet);
  if (e is SocketException) return tr.updateErrorStopped(e.message);
  if (e is HttpException) return tr.updateErrorStopped(e.message);
  return tr.updateErrorFailed;
}

/// Refuses a download that does not match the release's own size: a
/// truncated APK would fail in the installer with a far less useful message.
Future<void> _verify(File file, ReleaseAsset asset) =>
    verifyDownload(file, asset);

/// Checks a finished download before anything installs it: its size, and
/// its SHA-256 against the one GitHub recorded for the release file. A
/// mismatch deletes it and keeps the current version. The checksum comes
/// from the API over its own connection, so a download altered on its way
/// from the file host is caught.
@visibleForTesting
Future<void> verifyDownload(File file, ReleaseAsset asset) async {
  Future<Never> reject(String why) async {
    try {
      await file.delete();
    } catch (_) {}
    throw StateError(why);
  }

  final length = await file.length();
  if (asset.size > 0 && length != asset.size) {
    await reject(tr.updateErrorIncomplete('$length', '${asset.size}'));
  }
  final want = asset.sha256;
  // A public release always carries GitHub's checksum for each file: one
  // without it is turned away, never installed on its size alone.
  if (want == null) {
    if (repoPublic) await reject(tr.updateErrorChecksum);
    return;
  }
  final got = (await sha256.bind(file.openRead()).first).toString();
  if (got != want) await reject(tr.updateErrorChecksum);
}

/// Linux: the new AppImage goes beside the running one, is checked, and is
/// renamed over it (the running process keeps the old file until it exits),
/// then started in its place.
Future<void> _installAppImage(
  ReleaseAsset asset, {
  String? token,
  void Function(double)? onProgress,
}) async {
  final appImage = Platform.environment['APPIMAGE'];
  if (appImage == null || appImage.isEmpty) {
    throw StateError(tr.updateErrorNotAppImage);
  }
  final staged = File('$appImage.new');
  await _download(asset, staged, token: token, onProgress: onProgress);
  await _verify(staged, asset);
  await _verifyElf(staged);
  await Process.run('chmod', <String>['+x', staged.path]);
  await staged.rename(appImage);
  // Started once this one has gone: Periscope runs one instance at a time,
  // so a new one starting now would hand over to this one and quit.
  await Process.start('/bin/sh', <String>[
    '-c',
    'while kill -0 $pid 2>/dev/null; do sleep 0.2; done; exec "\$1"',
    'periscope-update',
    appImage,
  ], mode: ProcessStartMode.detached);
  exit(0);
}

/// Never renames a file over the running app unless it is an executable for
/// this machine: a wrong-architecture AppImage would leave nothing to run.
Future<void> _verifyElf(File file) async {
  final head = <int>[];
  await for (final chunk in file.openRead(0, 20)) {
    head.addAll(chunk);
  }
  const emX8664 = 0x3E, emAarch64 = 0xB7;
  final elf =
      head.length >= 20 &&
      head[0] == 0x7F &&
      head[1] == 0x45 &&
      head[2] == 0x4C &&
      head[3] == 0x46;
  final machine = elf ? head[18] | head[19] << 8 : -1;
  final want = Abi.current() == Abi.linuxArm64 ? emAarch64 : emX8664;
  if (machine != want) {
    try {
      await file.delete();
    } catch (_) {}
    throw StateError(tr.updateErrorWrongFile);
  }
}

/// Windows: the new build is unpacked beside the app's folder (`<folder>.new`)
/// before this process leaves, so a damaged zip or a folder that can't be
/// written is said here and nothing changes. Then a helper waits for this
/// process to exit and swaps the folders by renaming them ([windowsSwap],
/// keeping the old one as `<folder>.old` until the new one has started), and
/// relaunches. Whatever fails, the old build is put back and started again,
/// and what happened is written to a note the next start shows
/// ([takeWindowsUpdateNote]).
Future<void> _installWindowsZip(
  ReleaseAsset asset, {
  String? token,
  void Function(double)? onProgress,
}) async {
  final appDir = File(Platform.resolvedExecutable).parent.path;
  final exe = File(Platform.resolvedExecutable).uri.pathSegments.last;
  final tmp = (await getTemporaryDirectory()).path;
  final zip = File('$tmp\\periscope_update.zip');
  final script = '$tmp\\periscope_update.ps1';
  final log = '$tmp\\periscope_update.log';
  final next = '$appDir.new';
  await _download(asset, zip, token: token, onProgress: onProgress);
  await _verify(zip, asset);
  // Unpacked now, while this build still runs: a failure here changes nothing.
  final unpack = await Process.run('powershell', <String>[
    '-NoProfile',
    '-ExecutionPolicy',
    'Bypass',
    '-Command',
    windowsUnpackCommand(zip: zip.path, next: next, exe: exe),
  ]);
  try {
    await zip.delete();
  } catch (_) {}
  if (unpack.exitCode != 0) {
    throw StateError(
      unpack.exitCode == 3
          ? tr.updateErrorWrongFile
          : tr.updateErrorCantWrite(next),
    );
  }
  await File(script).writeAsString(
    windowsScriptBytes(
      windowsSwapScript(
        appDir: appDir,
        exe: exe,
        pid: pid,
        log: log,
        note: windowsUpdateNotePath(tmp),
      ),
    ),
  );
  // Through `cmd /c start`, so the helper outlives this process and stays in
  // the user's session (the relaunched window has to appear there); from the
  // temp folder, since a process inside the app's folder would hold it.
  await Process.start(
    'cmd.exe',
    <String>[
      '/c',
      'start',
      '',
      'powershell',
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-WindowStyle',
      'Hidden',
      '-File',
      script,
    ],
    workingDirectory: tmp,
    mode: ProcessStartMode.detached,
  );
  exit(0);
}

/// PowerShell string literals: a single quote inside one is doubled, so a
/// folder such as C:\Users\O'Brien doesn't end the string early.
String _q(String v) => "'${v.replaceAll("'", "''")}'";

/// Unpacks [zip] to [next] (beside the app's folder), checking [exe] is in it.
/// Exits 0 when it's ready, 2 when it couldn't be written, 3 when it isn't a
/// Periscope build.
@visibleForTesting
String windowsUnpackCommand({
  required String zip,
  required String next,
  required String exe,
}) =>
    '''
\$ErrorActionPreference = 'Stop'
try {
  if (Test-Path -LiteralPath ${_q(next)}) { Remove-Item -LiteralPath ${_q(next)} -Recurse -Force }
  \$x = ${_q('$next.unzip')}
  if (Test-Path -LiteralPath \$x) { Remove-Item -LiteralPath \$x -Recurse -Force }
  Expand-Archive -LiteralPath ${_q(zip)} -DestinationPath \$x -Force
  \$src = Join-Path \$x 'Periscope'
  if (-not (Test-Path -LiteralPath \$src)) { \$src = \$x }
  Move-Item -LiteralPath \$src -Destination ${_q(next)}
  if (Test-Path -LiteralPath \$x) { Remove-Item -LiteralPath \$x -Recurse -Force }
} catch { exit 2 }
if (-not (Test-Path -LiteralPath (Join-Path ${_q(next)} ${_q(exe)}))) { Remove-Item -LiteralPath ${_q(next)} -Recurse -Force -ErrorAction SilentlyContinue; exit 3 }
exit 0
''';

/// Where the helper leaves what happened, for the next start.
String windowsUpdateNotePath(String tmp) =>
    '$tmp${Platform.pathSeparator}periscope_update_result.txt';

/// What the helper does, as steps on a file system: the plan
/// [windowsSwapScript] writes out in PowerShell, kept here so it can be
/// tested without Windows.
abstract class SwapSystem {
  /// Whether process [pid] has gone within [limit].
  Future<bool> exited(int pid, Duration limit);

  /// Copies the installer's own files (its uninstaller, `unins*`) from the
  /// app's folder into [to], so Settings > Apps can still remove Periscope.
  /// Whether it worked (there being none is fine).
  Future<bool> copyInstallerFiles(String from, String to);

  /// Renames a folder, trying for a few seconds (a scanner may hold a file in
  /// it for a moment). Whether it was renamed.
  Future<bool> rename(String from, String to);
  Future<void> remove(String path);

  /// Starts [exe]; whether it's still running a little later (a build that
  /// can't start on this computer exits at once).
  Future<bool> start(String exe, String dir);
  Future<void> note(String what);
}

/// The swap: wait for the old build to leave, bring the installer's files
/// over, move the old folder aside, move the new one in, start it and see it
/// keep running; on any failure put the old one back and start it, so there
/// is always a Periscope to open. Returns what it noted.
Future<String> windowsSwap(
  SwapSystem fs, {
  required String appDir,
  required String exe,
  required int pid,
}) async {
  final next = '$appDir.new', old = '$appDir.old', failed = '$appDir.failed';
  final run = '$appDir\\$exe';
  Future<String> done(String what) async {
    await fs.note(what);
    return what;
  }

  if (!await fs.exited(pid, const Duration(seconds: 60))) {
    // Still running: nothing was touched, and it's there to use.
    await fs.remove(next);
    return done('failed: still-running');
  }
  await fs.remove(old);
  await fs.remove(failed);
  if (!await fs.copyInstallerFiles(appDir, next)) {
    await fs.remove(next);
    await fs.start(run, appDir);
    return done('failed: installer');
  }
  if (!await fs.rename(appDir, old)) {
    await fs.remove(next);
    await fs.start(run, appDir);
    return done('failed: in-use');
  }
  if (!await fs.rename(next, appDir)) {
    if (!await fs.rename(old, appDir)) {
      // The old build is still whole, under its other name: started from there.
      await fs.start('$old\\$exe', old);
      return done('failed: lost');
    }
    await fs.remove(next);
    await fs.start(run, appDir);
    return done('failed: swap');
  }
  if (await fs.start(run, appDir)) {
    await fs.remove(old);
    return done('ok');
  }
  // The new build didn't keep running: the old one back in its place.
  if (await fs.rename(appDir, failed) && await fs.rename(old, appDir)) {
    await fs.remove(failed);
    await fs.start(run, appDir);
    return done('failed: crashed');
  }
  await fs.start('$old\\$exe', old);
  return done('failed: lost');
}

/// [windowsSwap] in PowerShell, step for step. Written with a byte order mark
/// (see [windowsScriptBytes]): Windows PowerShell 5.1 reads a file without one
/// in the system's ANSI code page, which mangles a path such as C:\Users\Zoë.
@visibleForTesting
String windowsSwapScript({
  required String appDir,
  required String exe,
  required int pid,
  required String log,
  required String note,
}) {
  final next = '$appDir.new', old = '$appDir.old', failed = '$appDir.failed';
  return '''
Set-Location -LiteralPath \$env:TEMP
\$log = ${_q(log)}
function Log(\$m) { "[\$(Get-Date -Format o)] \$m" | Out-File -FilePath \$log -Append -Encoding utf8 }
function Note(\$m) { \$m | Out-File -FilePath ${_q(note)} -Encoding utf8; Log \$m }
function Rename(\$from, \$to) {
  for (\$i = 0; \$i -lt 10; \$i++) {
    try { Rename-Item -LiteralPath \$from -NewName (Split-Path \$to -Leaf) -ErrorAction Stop; return \$true } catch { Log "rename \${from}: \$_"; Start-Sleep -Seconds 1 }
  }
  return \$false
}
function Remove(\$p) { if (Test-Path -LiteralPath \$p) { Remove-Item -LiteralPath \$p -Recurse -Force -ErrorAction SilentlyContinue } }
function Installer(\$from, \$to) {
  try { Get-ChildItem -LiteralPath \$from -Filter 'unins*' -File -ErrorAction Stop | Copy-Item -Destination \$to -Force -ErrorAction Stop; return \$true } catch { Log "installer files: \$_"; return \$false }
}
function Run(\$dir) {
  try { \$p = Start-Process -FilePath (Join-Path \$dir ${_q(exe)}) -WorkingDirectory \$dir -PassThru -ErrorAction Stop } catch { Log "start: \$_"; return \$false }
  Start-Sleep -Seconds 15
  return -not \$p.HasExited
}
Log "waiting for PID $pid"
\$n = 0
while ((Get-Process -Id $pid -ErrorAction SilentlyContinue) -and (\$n -lt 200)) { Start-Sleep -Milliseconds 300; \$n++ }
if (Get-Process -Id $pid -ErrorAction SilentlyContinue) { Remove ${_q(next)}; Note 'failed: still-running'; exit }
Remove ${_q(old)}
Remove ${_q(failed)}
if (-not (Installer ${_q(appDir)} ${_q(next)})) { Remove ${_q(next)}; Run ${_q(appDir)} | Out-Null; Note 'failed: installer'; exit }
if (-not (Rename ${_q(appDir)} ${_q(old)})) { Remove ${_q(next)}; Run ${_q(appDir)} | Out-Null; Note 'failed: in-use'; exit }
if (-not (Rename ${_q(next)} ${_q(appDir)})) {
  if (-not (Rename ${_q(old)} ${_q(appDir)})) { Run ${_q(old)} | Out-Null; Note 'failed: lost'; exit }
  Remove ${_q(next)}; Run ${_q(appDir)} | Out-Null; Note 'failed: swap'; exit
}
if (Run ${_q(appDir)}) { Remove ${_q(old)}; Note 'ok'; exit }
if ((Rename ${_q(appDir)} ${_q(failed)}) -and (Rename ${_q(old)} ${_q(appDir)})) { Remove ${_q(failed)}; Run ${_q(appDir)} | Out-Null; Note 'failed: crashed'; exit }
Run ${_q(old)} | Out-Null
Note 'failed: lost'
''';
}

/// A PowerShell script as it's written to disk: UTF-8 with a byte order mark,
/// which Windows PowerShell 5.1 needs to read anything but ASCII correctly.
@visibleForTesting
String windowsScriptBytes(String script) => '\uFEFF$script';

/// What the last Windows update's helper noted, in words (null when it went
/// well or there's nothing), and the note gone. The app's start shows it.
Future<String?> takeWindowsUpdateNote({Directory? tmp}) async {
  if (!Platform.isWindows && tmp == null) return null;
  try {
    final dir = tmp ?? await getTemporaryDirectory();
    final f = File(windowsUpdateNotePath(dir.path));
    if (!await f.exists()) return null;
    final what = await f.readAsString();
    await f.delete();
    return windowsUpdateNoteWords(what);
  } catch (_) {
    return null;
  }
}

/// Words for a helper's note: null when the update went in.
@visibleForTesting
String? windowsUpdateNoteWords(String what) {
  final w = what.replaceAll('\uFEFF', '').trim();
  if (!w.startsWith('failed')) return null;
  return switch (w) {
    'failed: still-running' => tr.updateWinStillRunning,
    'failed: lost' => tr.updateWinLost,
    'failed: crashed' => tr.updateWinCrashed,
    _ => tr.updateWinInUse,
  };
}
