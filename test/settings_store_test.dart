import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/settings/settings_store.dart';

void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('periscope_settings_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('defaults are sensible before anything is saved', () async {
    final s = SettingsStore(directoryOverride: tmp);
    await s.load();
    expect(s.themeMode, ThemeMode.system);
    expect(s.probeOnLaunch, isTrue);
    expect(s.confirmBeforeWake, isFalse);
  });

  test('settings survive a restart', () async {
    final a = SettingsStore(directoryOverride: tmp);
    await a.load();
    await a.setThemeMode(ThemeMode.dark);
    await a.setProbeOnLaunch(false);
    await a.setConfirmBeforeWake(true);

    final b = SettingsStore(directoryOverride: tmp);
    await b.load();
    expect(b.themeMode, ThemeMode.dark);
    expect(b.probeOnLaunch, isFalse);
    expect(b.confirmBeforeWake, isTrue);
  });

  test('a damaged file falls back to defaults instead of throwing', () async {
    File('${tmp.path}${Platform.pathSeparator}settings.json')
        .writeAsStringSync('not json at all');

    final s = SettingsStore(directoryOverride: tmp);
    await s.load();
    expect(s.isLoaded, isTrue);
    expect(s.themeMode, ThemeMode.system);
  });

  test('setting the same value does not notify', () async {
    final s = SettingsStore(directoryOverride: tmp);
    await s.load();
    var notifications = 0;
    s.addListener(() => notifications++);
    await s.setThemeMode(ThemeMode.system);
    expect(notifications, 0);
    await s.setThemeMode(ThemeMode.light);
    expect(notifications, 1);
  });

  test('frame pacing and the video codec are kept on this device', () async {
    final a = SettingsStore(directoryOverride: tmp);
    await a.load();
    expect(a.framePacing, 'lowest');
    // Automatic, as the browser viewer's: H.265 where both ends do it.
    expect(a.videoCodec, 'auto');
    await a.setFramePacing('smooth');
    await a.setVideoCodec('h265');

    final b = SettingsStore(directoryOverride: tmp);
    await b.load();
    expect(b.framePacing, 'smooth');
    expect(b.videoCodec, 'h265');
    // The browser viewer keeps them per browser; they don't sync.
    expect(SettingsStore.synced, isNot(contains('framePacing')));
    expect(SettingsStore.synced, isNot(contains('videoCodec')));
  });

  test('an unknown frame pacing or codec reads as the default', () async {
    File('${tmp.path}/settings.json')
        .writeAsStringSync('{"framePacing": "warp", "videoCodec": "av1"}');
    final s = SettingsStore(directoryOverride: tmp);
    await s.load();
    expect(s.framePacing, 'lowest');
    expect(s.videoCodec, 'auto');
  });
}
