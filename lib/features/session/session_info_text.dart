// Session Info's System and Desktop rows for a Periscope computer, worded as
// the agent's browser viewer words them (viewer.html sessionInfo), so the
// two read the same: test/session_info_text_test.dart checks both.

/// The system's name with its version once: "Windows 11 Pro 24H2", but
/// "Ubuntu 24.04.3 LTS" as it is, since its name already says the version.
String? agentSystemText(String? name, String? version) {
  final n = (name ?? '').trim(), v = (version ?? '').trim();
  final text = v.isNotEmpty && !n.contains(v)
      ? [n, v].where((s) => s.isNotEmpty).join(' ')
      : n;
  return text.isEmpty ? null : text;
}

/// The desktop with its kind of session after it: "KDE (wayland)".
String? agentDesktopText(String? desktop, String? session) {
  final d = (desktop ?? '').trim(), s = (session ?? '').trim();
  if (d.isEmpty) return null;
  return s.isEmpty ? d : '$d ($s)';
}
