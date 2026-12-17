import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io' show Platform;

import 'package:http/http.dart' as http;

/// Where Periscope's releases are published.
const String releaseRepo = 'TraceApps/periscope';

/// Whether that repository is public. While it was private the updater
/// signed in with a GitHub token from Updates; public, it never sends one
/// (a token kept from then, expired or revoked, would only get a refusal),
/// and Settings > Support shows the GitHub places too.
const bool repoPublic = true;

/// A downloadable file attached to a release.
class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.url,
    required this.apiUrl,
    required this.size,
    this.sha256,
  });

  factory ReleaseAsset.fromJson(Map<String, dynamic> j) => ReleaseAsset(
    name: j['name'] as String? ?? '',
    url: j['browser_download_url'] as String? ?? '',
    apiUrl: j['url'] as String? ?? '',
    size: (j['size'] as num?)?.toInt() ?? 0,
    sha256: switch (j['digest']) {
      final String d when d.startsWith('sha256:') =>
        d.substring(7).toLowerCase(),
      _ => null,
    },
  );

  final String name;

  /// The public download link. Works without signing in only while the
  /// repository is public.
  final String url;

  /// The API address of the same file, which a token can download from a
  /// private repository.
  final String apiUrl;

  /// Bytes, to check the download against.
  final int size;

  /// The SHA-256 GitHub recorded when the file was uploaded (lowercase hex),
  /// to check the download against; null for files from before GitHub kept
  /// one.
  final String? sha256;
}

/// A published release, from the GitHub Releases API.
class GithubRelease {
  const GithubRelease({
    required this.tagName,
    required this.version,
    required this.name,
    required this.body,
    required this.htmlUrl,
    required this.prerelease,
    this.assets = const <ReleaseAsset>[],
  });

  factory GithubRelease.fromJson(Map<String, dynamic> j) {
    final tag = (j['tag_name'] as String? ?? '').trim();
    final title = (j['name'] as String? ?? '').trim();
    return GithubRelease(
      tagName: tag,
      version: tag.startsWith('v') ? tag.substring(1) : tag,
      name: title.isNotEmpty ? title : tag,
      body: (j['body'] as String? ?? '').trim(),
      htmlUrl: j['html_url'] as String? ?? '',
      prerelease: j['prerelease'] as bool? ?? false,
      assets: <ReleaseAsset>[
        for (final a in (j['assets'] as List?) ?? const <Object>[])
          if (a is Map) ReleaseAsset.fromJson(a.cast<String, dynamic>()),
      ],
    );
  }

  final String tagName;

  /// The tag without its `v`, e.g. `1.0.0-dev02`.
  final String version;
  final String name;

  /// Release notes, in Markdown.
  final String body;
  final String htmlUrl;
  final bool prerelease;
  final List<ReleaseAsset> assets;

  /// The file this device would install, or null when the release has none.
  ReleaseAsset? get platformAsset => assetFor(Abi.current());

  /// [platformAsset] for a given ABI, for tests.
  ReleaseAsset? assetFor(Abi abi) {
    ReleaseAsset? pick(bool Function(String) test) {
      for (final a in assets) {
        if (test(a.name.toLowerCase())) return a;
      }
      return null;
    }

    // Desktop: the AppImage for this machine's architecture on Linux, the
    // portable zip on Windows (the shapes CI attaches to a release).
    switch (abi) {
      case Abi.linuxX64:
        return pick((n) => n.endsWith('x86_64.appimage'));
      case Abi.linuxArm64:
        return pick((n) => n.endsWith('aarch64.appimage'));
      case Abi.windowsX64:
        return pick((n) => n.endsWith('.zip') && n.contains('windows'));
      default:
        break;
    }
    final android =
        abi == Abi.androidArm64 ||
        abi == Abi.androidArm ||
        abi == Abi.androidX64 ||
        abi == Abi.androidIA32;
    if (!android) return null;
    // A split APK for this device's ABI when a release carries them, then a
    // universal one, then any APK at all.
    final tags = switch (abi) {
      Abi.androidArm64 => const <String>['arm64', 'aarch64'],
      Abi.androidArm => const <String>['armeabi', 'armv7', 'arm-v7', 'arm32'],
      Abi.androidX64 => const <String>['x86_64', 'x64'],
      _ => const <String>[],
    };
    for (final t in tags) {
      final m = pick((n) => n.endsWith('.apk') && n.contains(t));
      if (m != null) return m;
    }
    return pick(
          (n) =>
              n.endsWith('.apk') &&
              !n.contains('arm') &&
              !n.contains('aarch64') &&
              !n.contains('x86'),
        ) ??
        pick((n) => n.endsWith('.apk'));
  }
}

/// Whether this install can update itself: on Android by handing the new
/// APK to the system installer, on Linux by replacing its own AppImage, and
/// on Windows by replacing its own folder. A Linux build run any other way
/// (from source, or a distribution package) links to the release instead.
bool get canSelfInstall =>
    Platform.isAndroid ||
    Platform.isWindows ||
    (Platform.isLinux &&
        (Platform.environment['APPIMAGE']?.isNotEmpty ?? false));

/// Headers for GitHub's API. It refuses requests without a User-Agent, and
/// dart:io sends none on Windows.
Map<String, String> githubHeaders({
  String? token,
  bool binary = false,
}) => <String, String>{
  'Accept': binary ? 'application/octet-stream' : 'application/vnd.github+json',
  'User-Agent': 'Periscope',
  if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
};

/// Why a check could not be completed, as opposed to finding nothing newer.
class UpdateCheckException implements Exception {
  const UpdateCheckException(this.status);

  /// The HTTP status, or 0 when GitHub could not be reached at all.
  final int status;

  /// GitHub answers 404 for a private repository to anyone not signed in.
  /// Never once the repository is public.
  bool get needsToken => !repoPublic && (status == 404 || status == 401);

  @override
  String toString() => 'UpdateCheckException($status)';
}

/// The newest release for the channel: stable ones only, or pre-releases
/// too. Null when there is none. Throws [UpdateCheckException] when GitHub
/// cannot be reached or refuses, so the caller can tell that apart.
Future<GithubRelease?> fetchLatestRelease({
  required bool includePrereleases,
  String? token,
  http.Client? client,
}) async {
  final c = client ?? http.Client();
  try {
    final res = await c
        .get(
          Uri.https('api.github.com', '/repos/$releaseRepo/releases', {
            'per_page': '30',
          }),
          headers: githubHeaders(token: token),
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) throw UpdateCheckException(res.statusCode);
    final list = jsonDecode(res.body);
    final releases =
        (list is List ? list : const <Object>[])
            .whereType<Map>()
            .map((e) => GithubRelease.fromJson(Map<String, dynamic>.from(e)))
            .where((r) => r.version.isNotEmpty && _isSemver(r.version))
            .where((r) => includePrereleases || !r.prerelease)
            .toList()
          ..sort((a, b) => compareSemver(b.version, a.version));
    return releases.firstOrNull;
  } on UpdateCheckException {
    rethrow;
  } catch (_) {
    throw const UpdateCheckException(0);
  } finally {
    if (client == null) c.close();
  }
}

/// Tags that are not versions (a floating `dev-latest`, say) are for people,
/// not the updater.
bool _isSemver(String v) => RegExp(r'^\d+\.\d+\.\d+').hasMatch(v);

/// Compares two semver strings: above zero when [a] is newer. A release
/// outranks the same version's pre-releases (1.0.0 > 1.0.0-dev02), and
/// pre-release fields compare one by one, numbers by value. Build metadata
/// after `+` is ignored.
int compareSemver(String a, String b) {
  final pa = _parse(a);
  final pb = _parse(b);
  for (var i = 0; i < 3; i++) {
    final c = pa.nums[i].compareTo(pb.nums[i]);
    if (c != 0) return c;
  }
  if (pa.pre.isEmpty && pb.pre.isEmpty) return 0;
  if (pa.pre.isEmpty) return 1;
  if (pb.pre.isEmpty) return -1;
  final n = pa.pre.length < pb.pre.length ? pa.pre.length : pb.pre.length;
  for (var i = 0; i < n; i++) {
    final ai = pa.pre[i];
    final bi = pb.pre[i];
    final an = int.tryParse(ai);
    final bn = int.tryParse(bi);
    final int c;
    if (an != null && bn != null) {
      c = an.compareTo(bn);
    } else if (an != null) {
      c = -1;
    } else if (bn != null) {
      c = 1;
    } else {
      c = ai.compareTo(bi);
    }
    if (c != 0) return c;
  }
  return pa.pre.length.compareTo(pb.pre.length);
}

({List<int> nums, List<String> pre}) _parse(String v) {
  var s = v.trim();
  if (s.startsWith('v')) s = s.substring(1);
  final plus = s.indexOf('+');
  if (plus >= 0) s = s.substring(0, plus);
  final dash = s.indexOf('-');
  final core = dash >= 0 ? s.substring(0, dash) : s;
  final pre = dash >= 0 ? s.substring(dash + 1) : '';
  final parts = core.split('.');
  int at(int i) => i < parts.length ? (int.tryParse(parts[i]) ?? 0) : 0;
  return (
    nums: <int>[at(0), at(1), at(2)],
    pre: pre.isEmpty ? <String>[] : pre.split('.'),
  );
}
