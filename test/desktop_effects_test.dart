import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/hosts/model/desktop_effects.dart';
import 'package:periscope/features/hosts/model/host.dart';

void main() {
  test('each preset turns the effects on and off as periscope-rdp does', () {
    // (wallpaper, animations, visual styles, font smoothing), from
    // preset_flags in rust/crates/periscope-rdp/src/lib.rs.
    const expected = <QualityPreset, List<bool>>{
      QualityPreset.best: <bool>[true, true, true, true],
      QualityPreset.auto: <bool>[true, false, true, true],
      QualityPreset.balanced: <bool>[false, false, true, true],
      QualityPreset.bandwidth: <bool>[false, false, false, false],
    };
    for (final MapEntry(key: preset, value: on) in expected.entries) {
      expect(
        <bool>[for (final e in DesktopEffect.values) preset.effect(e)],
        on,
        reason: preset.name,
      );
    }
  });

  test('a host keeps its effects through JSON, and follows Quality unset', () {
    const host = Host(
      id: 'a',
      label: 'Office PC',
      address: '198.51.100.30',
      protocol: Protocol.rdp,
      port: 3389,
      wallpaper: false,
      fontSmoothing: true,
    );
    final back = Host.fromJson(host.toJson());
    expect(back.wallpaper, isFalse);
    expect(back.fontSmoothing, isTrue);
    expect(back.animations, isNull);
    expect(host.copyWith(clearWallpaper: true).wallpaper, isNull);
  });
}
