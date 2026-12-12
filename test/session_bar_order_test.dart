// One order for a remote desktop's toolbar across the app, the web
// console's desktop page and the agent's browser viewer: the signal, View
// Only while watching, Touch Mode (touch screens), the view (Monitors,
// Fit, Full Screen), the keyboard and Special Keys, then
// Picture-in-Picture, Draw, Chat and the microphone (parity17 R6, dev18). On a
// phone the bar keeps only the quality, one button for the moment, Special
// Keys and More, and More lists what it left out in that same order.
//
// Read from the three sources, so a change to one that breaks the order
// fails here.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Where each marker first appears in [text], in the order given; fails
/// (with the markers) if one is missing or out of order.
void expectInOrder(String text, List<String> markers, String where) {
  var at = -1;
  for (final m in markers) {
    final i = text.indexOf(m, at + 1);
    expect(i, greaterThan(at), reason: '$where: "$m" missing or out of order in $markers');
    at = i;
  }
}

String between(String text, String from, String to) {
  final a = text.indexOf(from);
  expect(a, greaterThanOrEqualTo(0), reason: 'no "$from"');
  final b = text.indexOf(to, a);
  expect(b, greaterThan(a), reason: 'no "$to" after "$from"');
  return text.substring(a, b);
}

void main() {
  final app = File('lib/features/session/remote_session_screen.dart').readAsStringSync();
  final web = File('rust/crates/periscope-server/web/src/pages/Screen.svelte').readAsStringSync();
  final viewer = File('rust/crates/periscope-agent/src/viewer.html').readAsStringSync();

  test('the app: the wide bar, and a phone\'s More in the same order', () {
    final wide = between(app, 'return <Widget>[\n      ?qualityBtn', 'more,\n    ];');
    expectInOrder(wide, <String>['?qualityBtn', '?viewOnlyBtn', '?touchBtn', '?monitorsBtn', 'fitBtn', 'FullScreenButton', '?keyboardBtn', 'keysBtn', 'pictureInpicture', '?drawBtn', '?chatBtn', '?micBtn'], 'app bar');
    final phone = between(app, "// On a phone, what the bar leaves out", "// A phone's own buttons");
    expectInOrder(phone, <String>['_SessionAction.touchMode', '_SessionAction.monitors', '_SessionAction.fit', '_SessionAction.fullScreen', '_SessionAction.keyboard', '_SessionAction.pictureInPicture', '_SessionAction.draw', '_SessionAction.chat', '_SessionAction.microphone'], 'app phone More');
  });

  test('the web console\'s desktop page, the same', () {
    final bar = between(web, '{#if coarse && wide}', '{#if menuOpen}');
    expectInOrder(bar, <String>["t('sessionTouchTrackpad')", "t('sessionFitToWindow')", "t('sessionFullScreen')", "t('keyBarShowKeyboard')", "t('sessionShowKeys')", "t('sessionPictureInPicture')", 'micShown && wide}{@render micButton()}'], 'web bar');
    // A phone's bar: one button for the moment (View Only, else the
    // microphone) before Special Keys, then More, as the app's.
    final phoneBar = between(web, '<div class="bar"', '{#if menuOpen}');
    expectInOrder(phoneBar, <String>['{#if !wide && micShown && !viewOnly}', '{@render micButton()}', "t('sessionShowKeys')", "t('commonMore')"], 'web phone bar');
    expect(web.contains("t('settingsMicrophone')"), isTrue);
    final phone = between(web, '{#if !wide}', '<hr>');
    expectInOrder(phone, <String>['toggleTouch()', 'toggleZoom()', 'fullscreen()', 'toggleKeyboard()', 'pip()', 'micMuted = !micMuted'], 'web phone More');
  });

  test('the agent\'s browser viewer, the same', () {
    final bar = between(viewer, '<div id="bar"', '</div>');
    expectInOrder(bar, <String>['id="signalBtn"', 'id="viewOnlyBtn"', 'id="touchBtn"', 'id="monitorsBtn"', 'id="fitBtn"', 'id="full"', 'id="keyboardBtn"', 'id="keysBtn"', 'id="pipBtn"', 'id="chatBtn"'], 'viewer bar');
    final phone = between(viewer, 'function phoneRows()', '// A phone\'s own buttons');
    expectInOrder(phone, <String>["'Touch Mode: Direct'", "label: 'Monitors'", "getElementById('fitBtn').title", 'full.title', 'keyboardBtn.title', "label: 'Picture-in-Picture'", "label: 'Chat'"], 'viewer phone More');
  });

  // More's input group: View Only, Capture Mouse, Ctrl+Alt+Del, Type
  // Clipboard Text, Block Keyboard and Mouse, Privacy Mode and Lock on
  // Disconnect (agent only, the owner's or an admin's), then Copy the
  // Computer's Clipboard.
  test('More\'s input group, the same on every side', () {
    final appMenu = between(app, '_SessionAction.viewOnly,\n', '_SessionAction.sendFiles');
    expectInOrder(appMenu, <String>['l.sessionViewOnly', 'l.sessionCaptureMouse', 'l.sessionCtrlAltDel', 'l.sessionTypeClipboard', 'l.sessionBlockInput', 'l.sessionPrivacyMode', 'l.sessionLockOnLeave', 'l.sessionCopyRemoteClipboard'], 'app More');
    final webMenu = between(web, "t('sessionTakeControl')", "t('sessionCopyRemoteClipboard')");
    expectInOrder(webMenu, <String>["t('sessionCaptureMouse')", "t('sessionCtrlAltDel')", "t('sessionTypeClipboard')"], 'web More');
    final viewerMenu = between(viewer, "label: 'View Only'", "label: 'Send Files'");
    expectInOrder(viewerMenu, <String>["label: 'Capture Mouse'", "label: 'Send Ctrl+Alt+Del'", "label: 'Type Clipboard Text'", "'Block Keyboard and Mouse'", '...privacyRow()', "label: 'Lock on Disconnect'", "label: \"Copy the Computer's Clipboard\""], 'viewer More');
  });
}
