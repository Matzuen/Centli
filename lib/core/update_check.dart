import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_version.dart';

/// GitHub 仓库（remote `github` → Matzuen/Centli）。
/// 优先读 Releases；若无 Release（常见于仅打 tag），回退到 tags。
const String kCentliGithubOwner = 'Matzuen';
const String kCentliGithubRepo = 'Centli';

Uri get kCentliGithubReleasesPage => Uri.parse(
  'https://github.com/$kCentliGithubOwner/$kCentliGithubRepo/releases',
);

Uri get kCentliGithubTagsPage =>
    Uri.parse('https://github.com/$kCentliGithubOwner/$kCentliGithubRepo/tags');

class AppUpdateCheckResult {
  const AppUpdateCheckResult({
    required this.localVersion,
    required this.hasUpdate,
    required this.message,
    this.remoteVersion,
    this.openUrl,
    this.androidApk,
    this.releaseNotes,
  });

  final String localVersion;
  final bool hasUpdate;
  final String message;
  final String? remoteVersion;

  /// 浏览器打开的发布页 / tag 页。
  final Uri? openUrl;
  final AppUpdateAsset? androidApk;
  final String? releaseNotes;
}

class AppUpdateAsset {
  const AppUpdateAsset(this.url, this.size, this.sha256, this.version);

  final Uri url;
  final int size;
  final String? sha256;
  final String? version;
}

AppUpdateAsset? _selectApk(
  Object? assets,
  String tag,
  List<String> androidAbis,
) {
  if (assets is! List || androidAbis.isEmpty) return null;
  const abis = ['arm64-v8a', 'armeabi-v7a', 'x86_64', 'x86'];
  final officialName = RegExp(
    r'^centli-(\d+\.\d+\.\d+)-(\d+)(?:-(arm64-v8a|armeabi-v7a|x86_64|x86|universal))?-release\.apk$',
  );
  final candidates = <String, AppUpdateAsset>{};
  for (final asset in assets) {
    if (asset is! Map || asset['state'] != 'uploaded') continue;
    final name = asset['name'];
    final rawUrl = asset['browser_download_url'];
    final size = asset['size'];
    if (name is! String || rawUrl is! String || size is! int || size <= 0) {
      continue;
    }
    final lower = name.toLowerCase();
    final versioned = officialName.firstMatch(lower);
    final isGeneric =
        lower == 'app-release.apk' ||
        abis.any((abi) => lower == 'app-$abi-release.apk');
    if (versioned == null && !isGeneric) {
      continue;
    }
    if (versioned != null && compareAppVersions(versioned[1]!, tag) != 0) {
      continue;
    }
    final expectedUrl = Uri(
      scheme: 'https',
      host: 'github.com',
      pathSegments: [
        kCentliGithubOwner,
        kCentliGithubRepo,
        'releases',
        'download',
        tag,
        name,
      ],
    );
    if (Uri.tryParse(rawUrl) != expectedUrl) continue;
    final digest = asset['digest'];
    final checksum =
        digest is String && RegExp(r'^sha256:[a-fA-F0-9]{64}$').hasMatch(digest)
        ? digest.substring(7).toLowerCase()
        : null;
    if (digest != null && checksum == null) continue;
    final abi =
        versioned?[3] ??
        abis.where((abi) => lower == 'app-$abi-release.apk').firstOrNull ??
        'universal';
    final version = versioned == null
        ? null
        : '${versioned[1]}+${versioned[2]}';
    candidates.putIfAbsent(
      abi,
      () => AppUpdateAsset(expectedUrl, size, checksum, version),
    );
  }
  for (final abi in androidAbis) {
    if (candidates.containsKey(abi)) return candidates[abi];
  }
  return candidates['universal'];
}

final _stableVersionPattern = RegExp(r'^[vV]?\d+\.\d+\.\d+(?:\+\d+)?$');

/// 比较两个版本名（可带 `v` 前缀与 `+build`）。返回 >0 / 0 / <0。
int compareAppVersions(String a, String b) {
  List<int> parts(String raw) {
    var s = raw.trim();
    if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
    final plus = s.indexOf('+');
    if (plus >= 0) s = s.substring(0, plus);
    final out = <int>[];
    for (final p in s.split('.')) {
      out.add(int.tryParse(p.replaceAll(RegExp(r'[^0-9].*$'), '')) ?? 0);
    }
    while (out.length < 3) {
      out.add(0);
    }
    return out;
  }

  final pa = parts(a);
  final pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final d = pa[i] - pb[i];
    if (d != 0) return d;
  }
  return 0;
}

Future<String> _loadLocalVersionName() async {
  try {
    final info = await PackageInfo.fromPlatform();
    final name = info.version.trim();
    final build = info.buildNumber.trim();
    if (name.isNotEmpty) return build.isEmpty ? name : '$name+$build';
  } catch (_) {}
  return kAppVersionFallback;
}

bool _isNewer(String remote, String local, {bool androidSplit = false}) {
  final comparison = compareAppVersions(remote, local);
  if (comparison != 0) return comparison > 0;
  final remoteBuild = int.tryParse(remote.split('+').last);
  final localBuild = int.tryParse(local.split('+').last);
  if (remoteBuild == null || localBuild == null) return false;
  // Flutter adds an ABI prefix to the Android versionCode for split APKs.
  return remoteBuild >
      (androidSplit && localBuild >= 1000 ? localBuild % 1000 : localBuild);
}

Future<AppUpdateCheckResult> checkForAppUpdate({
  http.Client? client,
  Duration timeout = const Duration(seconds: 12),
  List<String> androidAbis = const [],
}) async {
  final localFull = await _loadLocalVersionName();
  final local = displayAppVersion(localFull);
  final c = client ?? http.Client();
  final owned = client == null;
  try {
    final headers = {
      'Accept': 'application/vnd.github+json',
      'User-Agent': 'Centli-UpdateCheck',
    };

    // 1) Latest GitHub Release
    final releaseUri = Uri.parse(
      'https://api.github.com/repos/$kCentliGithubOwner/$kCentliGithubRepo/releases/latest',
    );
    final releaseResp = await c
        .get(releaseUri, headers: headers)
        .timeout(timeout);
    if (releaseResp.statusCode == 200) {
      final map = jsonDecode(releaseResp.body);
      if (map is Map<String, dynamic>) {
        final rawTag = map['tag_name'];
        final tag = rawTag is String ? rawTag.trim() : '';
        if (_stableVersionPattern.hasMatch(tag) &&
            map['draft'] != true &&
            map['prerelease'] != true) {
          final tagName = tag.startsWith('v') || tag.startsWith('V')
              ? tag.substring(1)
              : tag;
          final remoteShown = displayAppVersion(tagName);
          final apk = _selectApk(map['assets'], tag, androidAbis);
          final newer = _isNewer(
            apk?.version ?? tag,
            localFull,
            androidSplit: androidAbis.isNotEmpty,
          );
          final body = map['body'];
          return AppUpdateCheckResult(
            localVersion: local,
            remoteVersion: remoteShown,
            hasUpdate: newer,
            openUrl: Uri(
              scheme: 'https',
              host: 'github.com',
              pathSegments: [
                kCentliGithubOwner,
                kCentliGithubRepo,
                'releases',
                'tag',
                tag,
              ],
            ),
            androidApk: newer ? apk : null,
            releaseNotes: body is String ? body.trim() : null,
            message: newer ? '发现新版本 $remoteShown（当前 $local）' : '已是最新版本（$local）',
          );
        }
      }
    } else if (releaseResp.statusCode != 404) {
      return AppUpdateCheckResult(
        localVersion: local,
        hasUpdate: false,
        message: '检查更新失败（HTTP ${releaseResp.statusCode}）',
      );
    }

    // 2) Fallback: newest tag
    final tagsUri = Uri.parse(
      'https://api.github.com/repos/$kCentliGithubOwner/$kCentliGithubRepo/tags?per_page=20',
    );
    final tagsResp = await c.get(tagsUri, headers: headers).timeout(timeout);
    if (tagsResp.statusCode != 200) {
      return AppUpdateCheckResult(
        localVersion: local,
        hasUpdate: false,
        message: '检查更新失败（无法读取 GitHub tags，HTTP ${tagsResp.statusCode}）',
      );
    }
    final list = jsonDecode(tagsResp.body);
    if (list is! List || list.isEmpty) {
      return AppUpdateCheckResult(
        localVersion: local,
        hasUpdate: false,
        openUrl: kCentliGithubTagsPage,
        message: '远端暂无版本标签（当前 $local）',
      );
    }

    String? bestTag;
    for (final item in list) {
      if (item is! Map) continue;
      final rawName = item['name'];
      final name = rawName is String ? rawName.trim() : '';
      if (!_stableVersionPattern.hasMatch(name)) continue;
      if (bestTag == null || _isNewer(name, bestTag)) {
        bestTag = name;
      }
    }
    if (bestTag == null) {
      return AppUpdateCheckResult(
        localVersion: local,
        hasUpdate: false,
        openUrl: kCentliGithubTagsPage,
        message: '远端暂无有效版本标签（当前 $local）',
      );
    }

    final remoteName = displayAppVersion(
      bestTag.startsWith('v') || bestTag.startsWith('V')
          ? bestTag.substring(1)
          : bestTag,
    );
    final newer = _isNewer(
      bestTag,
      localFull,
      androidSplit: androidAbis.isNotEmpty,
    );
    return AppUpdateCheckResult(
      localVersion: local,
      remoteVersion: remoteName,
      hasUpdate: newer,
      openUrl: kCentliGithubTagsPage,
      message: newer ? '发现新版本 $remoteName（当前 $local）' : '已是最新版本（$local）',
    );
  } on Exception catch (_) {
    return AppUpdateCheckResult(
      localVersion: local,
      hasUpdate: false,
      message: '检查更新失败：网络异常，请稍后重试',
    );
  } finally {
    if (owned) c.close();
  }
}

Future<bool> openAppUpdatePage(Uri? url) async {
  final target = url ?? kCentliGithubReleasesPage;
  return launchUrl(target, mode: LaunchMode.externalApplication);
}
