// The session surfaces kept alike from the 2026-10-28 parity audit: the app
// (remote_session_screen.dart), the web console's desktop page
// (Screen.svelte) and terminal (TerminalSession.svelte), and the agent's
// browser viewer (viewer.html). Read from the sources, so a change to one
// that drifts from the others fails here.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final app = File('lib/features/session/remote_session_screen.dart').readAsStringSync();
  final manager = File('lib/features/sessions/session_manager.dart').readAsStringSync();
  final web = File('rust/crates/periscope-server/web/src/pages/Screen.svelte').readAsStringSync();
  final terminal = File('rust/crates/periscope-server/web/src/pages/TerminalSession.svelte').readAsStringSync();
  final card = File('rust/crates/periscope-server/web/src/lib/RemoteDesktopCard.svelte').readAsStringSync();
  final prefs = File('rust/crates/periscope-server/web/src/lib/session-prefs.js').readAsStringSync();
  final viewer = File('rust/crates/periscope-agent/src/viewer.html').readAsStringSync();

  test('Performance and the recording badge sit below the toolbar at the left', () {
    // The app: 68 below the status bar, 12 in; Performance under the badge.
    expect(app, contains('top: MediaQuery.paddingOf(context).top + 68,'));
    // Recorded (kept on the server) under Recording; Performance under both.
    expect(app, contains('(_recording ? 36 : 0) +\n                            (_serverRecorded ? 36 : 0),'));
    expect(viewer, contains('#rec { position: fixed; top: calc(env(safe-area-inset-top, 0px) + 68px); left: 12px;'));
    expect(viewer, contains('#stats { position: fixed; left: 12px; top: calc(env(safe-area-inset-top, 0px) + 68px);'));
    expect(viewer, contains('body.recording #stats, body.recorded #stats { top: calc(env(safe-area-inset-top, 0px) + 104px); }'));
    expect(viewer, contains('body.recording.recorded #stats { top: calc(env(safe-area-inset-top, 0px) + 140px); }'));
    expect(viewer, contains('body.recording #recorded { top: calc(env(safe-area-inset-top, 0px) + 104px); }'));
    expect(viewer, isNot(contains('bottom: 59px')));
    // The web page's, the same 68 (its toolbar 8 down, as the others').
    expect(web, contains('.rec { position: absolute; top: 68px; left: 12px;'));
    expect(web, contains('.perf { position: absolute; left: 12px; top: 68px;'));
    expect(web, contains('.perf.below-rec { top: 104px; }'));
  });

  test('the frames-a-second trace: a line with a soft fill, newest at the right', () {
    expect(web, contains('start = W - step * (v.length - 1)'));
    expect(viewer, contains('start = 64 - step * (fpsTrace.length - 1)'));
    expect(viewer, contains('fill: color-mix(in srgb, var(--accent) 18%, transparent)'));
    expect(viewer, isNot(contains('<polyline')));
  });

  test('the collapsed tab is neutral without a quality report', () {
    final overlay = File('lib/features/session/widgets/session_overlay.dart').readAsStringSync();
    expect(overlay, contains('color: c.textPrimary.withValues(alpha: 0.55),'));
    final tab = RegExp(r'\.tab::before \{[^}]*\}').firstMatch(web)!.group(0)!;
    expect(tab, contains('var(--text) 55%'));
    expect(tab, isNot(contains('accent')));
  });

  test('a virtual display is offered only in control', () {
    expect(app, contains('_agentVirtualDisplay && !_viewOnly'));
    expect(viewer, contains("const virtualOffered = () => !!about.virtual_display && !viewOnly;"));
    expect(viewer, contains('monitorsBtn.hidden = monitorList.length < 2 && !virtualOffered();'));
    expect(viewer, contains('...(virtualOffered() ? [{'));
    expect(viewer, isNot(contains('about.virtual_display ? [{')));
    // View Only switched: the bar follows.
    expect(viewer, contains("if (!monitorsBtn.classList.contains('pending')) showMonitorsBtn();"));
  });

  test('Disconnect goes back to the computers where there are some', () {
    expect(app, contains('case _SessionAction.disconnect:'));
    // Closed, then back (once Browse Files has gone, so leaving doesn't ask
    // again).
    expect(web, matches(RegExp(r'close\(\);\s*(//[^\n]*\s*)*await tick\(\);\s*onBack\(\);')));
    // Files on their way are asked about before anything closes, everywhere.
    expect(web, contains("if (transfersGoing()) {\n      if (!mayLeave(t('filesLeaveBody'))) return;"));
    expect(viewer, contains('if (go && files) stopFiles();'));
    expect(viewer, contains("act: async () => { if (await askLeave()) disconnect({ home: true }); }"));
    expect(viewer, contains('if (home && signedIn) {'));
    // Once a recording is handed to the browser to save, or it's lost
    // with the page (the app and the web save it as the session ends).
    expect(viewer, contains('const saved = stopRecording();'));
    expect(viewer, contains("Promise.race([saved, new Promise(ok => setTimeout(ok, 10000))])\n      .then(() => setTimeout(() => location.assign('/devices'), 150));"));
  });

  test('a stop while a recording starts wins, and a second Record does '
      'nothing, on every side', () {
    // The app (session_media_test.dart runs RecordingStart) and the
    // viewer (web/tests/viewer-recording.test.mjs runs startRecording).
    // The web desktop page starts at once, with nothing to wait for.
    expect(app, contains('if (id == null || _recording || _recordingStart.starting) return;'));
    expect(app, contains('if (_recordingStart.stop()) return;'));
    expect(viewer, contains('if (r.starting) return r.saved;'));
    expect(web, contains('  function startRecording() {'));
  });

  test('a phone\'s bar keeps Chat while its panel is open', () {
    expect(app, contains('_chat.unread > 0 || _chatShown ? chatBtn : null'));
    // View Only on the bar has the slot; watching (Together) leaves it to
    // unread Chat, as the app's (its viewOnlyBtn is null then).
    expect(viewer, contains('#bar #chatBtn:not([data-unread]):not([data-open]), #bar.viewslot #chatBtn { display: none; }'));
    expect(viewer, contains("bar.classList.toggle('viewslot', !viewOnlyBtn.hidden);"));
    expect(viewer, contains("button.toggleAttribute('data-open', on);"));
  });

  test('"Waiting for the first picture" on every side', () {
    expect(app, contains('_pendingStage = SessionStage.firstPicture;'));
    expect(web, contains("status={stage === 'screen' ? t('sessionStageFirstPicture')"));
    expect(web, contains("{#if stage === 'connecting' || (stage === 'screen' && !pictured)}"));
    expect(viewer.split("'Waiting for the first picture'").length - 1, greaterThanOrEqualTo(2));
  });

  test('the web terminal keeps the last try\'s reason behind Details', () {
    expect(terminal, contains('technical = lastTry;'));
    expect(terminal, contains("if (reconnecting && m.network) { lastTry = [plain, m.error].filter(Boolean).join('\\n'); lastAsleep = mayBeAsleep(m.error); return; }"));
    expect(terminal, isNot(contains("technical={stage === 'failed' ? technical : ''}")));
  });

  test('Touch Mode and Show Key Bar are one choice in this browser', () {
    expect(card, contains("keep('periscope-viewer-touch', v)"));
    expect(viewer, contains("localStorage.getItem('periscope-viewer-touch')"));
    expect(web, contains("const TOUCH_KEY = 'periscope-viewer-touch';"));
    expect(web, contains('localStorage.setItem(TOUCH_KEY, touchMode)'));
    expect(viewer, contains("localStorage.getItem('periscope-special-keys') === '0'"));
  });

  test('Confirm Before Disconnecting, Pointer Speed, Magnifier and Natural Scrolling', () {
    // One set of keys, read by the web console and the viewer alike.
    for (final key in <String>['periscope-confirm-disconnect', 'periscope-pointer-speed', 'periscope-magnifier', 'periscope-natural-scroll']) {
      expect(prefs, contains("'$key'"));
      expect(viewer, contains("sessionPref('$key')"), reason: key);
    }
    // The app's defaults: off, 1x in 0.5 to 2, on, on.
    expect(viewer, contains("sessionPref('periscope-confirm-disconnect') === '1'"));
    expect(viewer, contains('Math.min(2, Math.max(0.5, n)) : 1'));
    expect(viewer, contains("sessionPref('periscope-magnifier') !== '0'"));
    expect(viewer, contains("sessionPref('periscope-natural-scroll') !== '0' ? 1 : -1"));
    // Honored where they act.
    expect(app, contains('* speed;'));
    expect(web, contains('* speed;'));
    expect(viewer, contains('* pointerSpeed;'));
    expect(web, contains('scrollSign * dy / 40'));
    expect(viewer, contains('-scrollSign * d.y / 40'));
    expect(web, contains('const loupeWanted = () => magnifierOn &&'));
    expect(viewer, contains('const loupeWanted = () => magnifierOn &&'));
    // Disconnect asks first, in the app's words, on every side.
    expect(manager, contains('Future<bool> confirmDisconnect('));
    expect(app, contains('await confirmDisconnect(context, _host.label)'));
    expect(web, contains('if (askBeforeLeaving) { confirming = true; return; }'));
    expect(viewer, contains('Disconnect from \${COMPUTER}?'));
    // Settings > Remote Desktop has them, with the app's words.
    for (final key in <String>['settingsConfirmDisconnect', 'settingsPointerSpeed', 'settingsMagnifier', 'settingsNaturalScroll']) {
      expect(card, contains("t('$key')"), reason: key);
    }
  });
}
