// Every transfer on every side: progress, a Cancel that stops the bytes at
// both ends, nothing half written kept, queued uploads listed and going to
// the folder they were picked in, and the same words. The app, the web
// console and the browser viewer are read here, so a change to one side
// that drops a rule fails.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _body(String source, String start) {
  final at = source.indexOf(start);
  expect(at, isNot(-1), reason: start);
  final rest = source.substring(at + start.length);
  final next = RegExp(r'\n  (Future<|void |String |List<|bool |Widget |static )').firstMatch(rest);
  return next == null ? rest : rest.substring(0, next.start);
}

void main() {
  final files = File('lib/features/files/files_screen.dart').readAsStringSync();
  final session = File('lib/features/session/remote_session_screen.dart').readAsStringSync();
  final sftp = File('lib/features/files/sftp_browser.dart').readAsStringSync();
  const web = 'rust/crates/periscope-server/web/src';
  final browser = File('$web/lib/FileBrowser.svelte').readAsStringSync();
  final screen = File('$web/pages/Screen.svelte').readAsStringSync();
  final terminal = File('$web/pages/TerminalSession.svelte').readAsStringSync();
  final viewer = File('rust/crates/periscope-agent/src/viewer.html').readAsStringSync();

  test('queued uploads keep the folder they were picked in, listed with Cancel', () {
    expect(files, contains('_queue.add((transfer, file, SftpBrowser.join(folder, name)));'));
    expect(files, contains('TransferState.waiting'));
    expect(File('lib/features/files/transfer_row.dart').readAsStringSync(), contains('l.filesWaiting'));
    expect(browser, contains('sendOne(row, row.folder)'));
    expect(browser, contains('<TransferRow name={x.name}'));
    expect(File('$web/lib/TransferRow.svelte').readAsStringSync(), contains("t('filesWaiting')"));
    expect(viewer, contains('function upload(files, dir)'));
    expect(viewer, contains('queue(f, name, dir)'));
    // Each says Waiting until its turn, the viewer too.
    expect(files, contains('..waiting = true'));
    expect(browser, contains("state: big ? 'failed' : 'waiting'"));
    expect(viewer, contains("(t.waiting ? 'Waiting' : formatBytes(t.done))"));
    expect(viewer, contains('t.waiting = true;'));
    // Once all are through, what went is said on every side.
    expect(files, contains('_toastSent(sent, first);'));
    expect(browser, contains("if (sent === 1) toast(t('filesSentTo', { file: first, host: name }));"));
    expect(browser, contains("else if (sent > 1) toast(t('fileClipSent', { count: sent }));"));
    expect(viewer, contains(r"if (sent === 1) notice(`${firstSent} sent to ${COMPUTER}.`);"));
    expect(viewer, contains(r"else if (sent > 1) notice(`${sent} files sent`);"));
    // A dropped folder is left out and said, on every side.
    expect(files, contains('if (folders) _toast(tr.filesFoldersSkipped);'));
    expect(browser, contains("toast(t('filesFoldersSkipped'))"));
    expect(viewer, contains("notice('Folders were left out: send the files in them instead.')"));
    // The app's Shared Files as the web console's Send Files: one at a
    // time with how far along and Cancel, the rest Waiting with theirs,
    // skipped ones counted, Do the Same for the Rest only when a later one
    // clashes too, and how many went said once all are in.
    final shared = File('lib/features/transfer/shared_files_sheet.dart').readAsStringSync();
    expect(shared, contains('more: picked.skip(i + 1).any((x) => taken.has(safeFileName(x.name))),'));
    expect(screen, contains('picked.slice(i + 1).some((f) => taken.has(f.name))'));
    expect(shared, contains('l.filesSkipped(conflicts.skipped)'));
    expect(screen, contains("say(t('filesSkipped', { count: conflicts.skipped }))"));
    // Each in the file browser's transfer row: icon, bar, X.
    expect(shared, contains('TransferRow('));
    expect(shared, contains('? TransferState.going'));
    expect(shared, contains(': TransferState.waiting'));
    expect(screen, contains('<TransferRow name={sending.name} state="going"'));
    expect(screen, contains('state="waiting" total={f.size} onCancel={() => unqueue(f)}'));
    expect(shared, contains('l.sessionFilesSentToDrive(sent)'));
    expect(screen, contains("say(t('sessionFilesSentToDrive', { count: done }))"));
    expect(shared, contains('SnackBar(content: Text(l.filesCanceled))'));
    expect(screen, contains("say(t('filesCanceled'))"));
    // The web console's Send Files lists what waits, each cancellable.
    expect(screen, contains('{#each sendQueue as f'));
    expect(screen, contains('onCancel={() => unqueue(f)}'));
  });

  test('a file that would replace one is asked about on every side, never replaced unasked', () {
    // Each side asks what is in the folder now, then for every name taken:
    // Skip, Keep Both or Replace (upload_conflicts.dart, uploads.js and the
    // viewer's copy, the same cases in their tests).
    expect(_body(files, 'Future<void> _sendAll('), contains('await conflicts.nameFor('));
    expect(_body(files, 'Future<String?> _copyToRemote('), contains('await _conflicts().nameFor('));
    expect(_body(files, 'Future<void> _copyFolder('), contains('conflicts.nameFor(name, taken,'));
    // One send placed at a time on every side, each seeing what's already
    // on its way to the folder: the same new name sent twice is asked about.
    expect(_body(files, 'Future<void> _sendAll('), contains('await _oneAtATime('));
    expect(_body(files, 'Future<String?> _copyToRemote('), contains('await _oneAtATime('));
    expect(_body(files, 'Future<FolderNames> _namesIn('), contains('names.add(t.target!.\$2)'));
    expect(browser, contains('placing = placing.then(() => place(files, folder))'));
    expect(browser, contains('if (x.folder === folder && !settled(x)) taken.add(x.name)'));
    expect(viewer, contains("if (t.upload && t.dir === dir && t.state === 'going') taken.add(t.name)"));
    expect(files, contains('askUploadConflict('));
    expect(browser, contains('await conflicts.nameFor(file.name, taken,'));
    expect(viewer, contains('await conflicts.nameFor(f.name, taken,'));
    final ask = File('lib/features/files/upload_conflicts.dart').readAsStringSync();
    // The same words, in the same order, Replace last.
    int order(String source, List<String> marks) {
      var at = 0;
      for (final m in marks) {
        final next = source.indexOf(m, at);
        expect(next, isNot(-1), reason: '$m out of order');
        at = next;
      }
      return at;
    }

    order(ask, <String>['l.filesConflictRest', 'l.filesSkip', 'l.filesKeepBoth', 'l.filesReplace']);
    order(browser, <String>["t('filesConflictRest')", "t('filesSkip')", "t('filesKeepBoth')", "t('filesReplace')"]);
    order(viewer, <String>['Do the Same for the Rest', '>Skip<', '>Keep Both<', '>Replace<']);
    expect(files, contains('tr.filesSkipped('));
    expect(browser, contains("t('filesSkipped'"));
    expect(viewer, contains('files skipped'));
  });

  test('a folder is one transfer in the app: counted, and Cancel stops all of it', () {
    // (Only the app copies folders in its file browser; the web console's
    // and the viewer's take files.)
    final folder = _body(files, 'Future<void> _copyFolder(');
    // One row and one cancel for the lot, checked between files and handed
    // to each file's own transfer.
    expect(RegExp(r'_track\(').allMatches(folder), hasLength(1));
    expect(folder, contains('final cancel = transfer.cancel;'));
    expect(RegExp(r'cancel: cancel,').allMatches(folder), hasLength(2));
    expect(RegExp(r'cancel\.check\(\);').allMatches(folder).length, greaterThanOrEqualTo(3));
    expect(folder, contains('tr.filesSomeFailed('));
    expect(files, contains('context.l10n.filesCountOf('));
    expect(files, contains('context.l10n.filesCounting'));
  });

  test('a lost connection says so with Reconnect, in the app as on the web', () {
    expect(files, contains('_connectionLost(client)'));
    expect(files, contains('_error = tr.sessionConnectionLost;'));
    expect(files, contains('retryLabel: _lost ? context.l10n.sessionReconnect : null'));
    expect(_body(files, 'Future<void> _reconnect('), contains('_connect(reopen:'));
    final hostFiles = File('$web/pages/HostFiles.svelte').readAsStringSync();
    expect(hostFiles, contains("t('sessionConnectionLost')"));
    // Its Reconnect is the ended page's (SessionState, as the terminal's).
    expect(hostFiles, contains("onRetry={stage === 'failed' ? () => connect(null) : again}"));
    expect(File('$web/lib/SessionState.svelte').readAsStringSync(), contains("t('sessionReconnect')"));
  });

  test('the viewer writes a download to disk as it comes, and asks before one too big for memory', () {
    // (The app and the web console save through the system and the
    // browser's own download; only the viewer's bytes pass through its page.)
    final saver = viewer.substring(viewer.indexOf('async function saver('), viewer.indexOf('async function download('));
    // In order: a picked file, the page's own storage, memory with a question.
    var at = 0;
    for (final mark in <String>['showSaveFilePicker(', 'navigator.storage.estimate()', "title: 'Large Download'", 'new Blob(parts)']) {
      final next = saver.indexOf(mark, at);
      expect(next, isNot(-1), reason: '$mark out of order');
      at = next;
    }
    expect(saver, contains('size > BIG'));
    final download = viewer.substring(viewer.indexOf('async function download('), viewer.indexOf('// <upload-conflicts>'));
    expect(download, contains('await saver(name, size)'));
    expect(download, isNot(contains('new Blob')));
    expect(download, contains('link.cancel(id); out.discard();'));
    expect(viewer, contains('download(full, e.name, e.size)'));
  });

  test('a new name that\'s taken is refused on every side, in the same words', () {
    expect(files, contains('_problem = context.l10n.filesNameTaken'));
    expect(files, contains('on NameTaken {'));
    expect(RegExp(r"error = t\('filesNameTaken'\)").allMatches(browser), hasLength(2), reason: 'rename and new folder');
    expect(viewer, contains("check: n => taken(n, e.name)"));
    expect(viewer, contains("confirm: 'Create', check: taken"));
  });

  test('leaving mid-transfer is asked about, and what goes stops', () {
    expect(files, contains('_askToLeave()'));
    expect(_body(files, 'void dispose() {'), contains('t.cancel.cancel();'));
    expect(browser, contains('watchTransfers('));
    expect(browser, contains("if (x.state === 'going') x.stop?.();"));
    expect(screen, contains('watchTransfers('));
    // The terminal's Files panel stays in place (hidden) while the session
    // lasts, its transfers going on, as the viewer's Browse Files.
    expect(terminal, contains('hidden={!filesOpen}'));
    expect(terminal, isNot(contains('{#key filesAt}')));
    expect(viewer, contains("addEventListener('beforeunload'"));
  });

  test('the same words: titles, names refused, sent, drops', () {
    expect(files, contains('context.l10n.filesTitle(widget.host.label)'));
    for (final page in <String>['HostFiles', 'ComputerFiles']) {
      expect(File('$web/pages/$page.svelte').readAsStringSync(), contains("t('filesTitle', { host:"));
    }
    expect(files, contains('context.l10n.filesNameNoSlash'));
    expect(browser, contains("t('filesNameNoSlash')"));
    expect(files, contains('tr.filesSentTo(first, widget.host.label)'));
    expect(browser, contains("t('filesSentTo', { file: first, host: name })"));
    expect(files, contains('context.l10n.filesDropHere(host)'));
    expect(files, contains('tr.filesFoldersSkipped'));
  });

  test('a file over the server\'s limit fails before a byte goes', () {
    expect(browser, contains('overLimit(file.size, uploadMost)'));
    expect(browser, contains("t('filesUploadTooBig'"));
  });

  test('a session\'s transfer notices can\'t be lost, and every one has Cancel', () {
    for (final name in <String>['_agentCopy(', '_agentDrop(', '_agentCopiedThere(', '_saveAgentCopied(']) {
      final body = _body(session, 'Future<void> $name');
      expect(body, contains('TransferNotice('), reason: name);
      expect(body, contains('cancel: cancel'), reason: name);
      expect(body, isNot(contains('Duration(minutes: 5)')), reason: name);
    }
    // Saving the computer's copied files: the count moves.
    expect(_body(session, 'Future<void> _saveAgentCopied('), contains('onFile: onFile'));
  });

  test('nothing half written is kept, and the other end is told', () {
    // The viewer tells the agent on any failure, as the app does.
    final write = viewer.substring(viewer.indexOf('async write(path, file, progress, stopped)'));
    expect(write.substring(0, write.indexOf('\n  }\n')), contains('this.cancel(id);\n      throw e;'));
    // A save picker's file goes when the download stops or fails.
    expect(viewer, contains('await handle.remove?.()'));
    expect(viewer, contains('await dir.removeEntry(key)'));
    // A copied file saved into a folder goes on any failure: always one
    // the save made, under a name free there (agent_files_test.dart and
    // web/tests/uploads.test.mjs run both).
    expect(viewer, contains('try { await dir.removeEntry(parts.at(-1)); } catch {}\n      for (const [parent, name] of made.reverse())'));
    // Names inside a folder free too, and folders made as files need them.
    expect(viewer, contains('const names = innerNames(entries.map(e => e.name));'));
    expect(viewer, contains('if (root) for (const rel of empty) await folderAt(root, rel.split(\'/\'));'));
    expect(viewer, contains('const tops = root ? await freeNames(root, files.map(f => f.name))'));
    expect(viewer, contains('await writeInto(root, f.rel.split(\'/\'),'));
    final agentFiles = File('lib/features/files/agent_files.dart').readAsStringSync();
    expect(agentFiles, contains('savedName(dir, p.posix.basename(there), claimed)'));
    expect(agentFiles, contains('savedName(here, child.name, claimed)'));
    expect(agentFiles, contains('await File(here).create(exclusive: true)'));
    // One part name everywhere, left out of listings.
    // Hidden, the agent's part name, with the upload's own tag (two at once
    // to one place never share one), on the app's SFTP and the web terminal's.
    expect(sftp, contains("'\${path.substring(0, i + 1)}.\${path.substring(i + 1)}\$own.periscope-part'"));
    expect(sftp, contains('partPath(remotePath, tag: partTag())'));
    expect(sftp, contains('!isPart(n.filename)'));
    // Every upload tells the size.
    expect(_body(files, 'Future<String?> _copyToRemote('), contains('size: entry.size'));
  });
}
