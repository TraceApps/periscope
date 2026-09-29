import '../../../core/settings/settings_store.dart';

/// The RDP desktop effects a host can set one by one, over what its Quality
/// preset chooses. Windows honors them; krdp streams its screen as it is.
enum DesktopEffect { wallpaper, animations, visualStyles, fontSmoothing }

extension QualityEffects on QualityPreset {
  /// Whether this preset has [effect] on. Kept in step with periscope-rdp's
  /// `preset_flags`, which is what the server is actually sent.
  bool effect(DesktopEffect effect) => switch (this) {
    QualityPreset.best => true,
    QualityPreset.auto => effect != DesktopEffect.animations,
    QualityPreset.balanced =>
      effect == DesktopEffect.visualStyles ||
          effect == DesktopEffect.fontSmoothing,
    QualityPreset.bandwidth => false,
  };
}
