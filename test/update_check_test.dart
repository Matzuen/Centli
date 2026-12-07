import 'dart:convert';

import 'package:centli/core/update_check.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';

const _releaseBase = 'https://github.com/Matzuen/Centli/releases/download';
const _digest =
    'dc1f62c87137a96f9761f771f6cc6629f1548a97a25e24990d2bd1ac69b30ec9';

Map<String, Object> _asset(String tag, String name, {String? url}) => {
  'name': name,
  'state': 'uploaded',
  'size': 29427702,
  'digest': 'sha256:$_digest',
  'browser_download_url': url ?? '$_releaseBase/$tag/$name',
};

MockClient _release(
  String tag,
  List<Object> assets, {
  bool prerelease = false,
}) {
  return MockClient((request) async {
    if (request.url.path.endsWith('/tags')) return http.Response('[]', 200);
    return http.Response(
      jsonEncode({
        'tag_name': tag,
        'body': '更新说明',
        'prerelease': prerelease,
        'assets': assets,
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Centli',
      packageName: 'com.centli.centli',
      version: '2.1.4',
      buildNumber: '2047',
      buildSignature: '',
    );
  });

  test(
    'picks the preferred device ABI and returns the release digest',
    () async {
      const tag = 'v2.1.5';
      final result = await checkForAppUpdate(
        androidAbis: const ['arm64-v8a', 'armeabi-v7a'],
        client: _release(tag, [
          _asset(tag, 'app-release.apk'),
          _asset(tag, 'Centli-2.1.5-48-armeabi-v7a-release.apk'),
          _asset(tag, 'Centli-2.1.5-48-arm64-v8a-release.apk'),
        ]),
      );
      expect(result.hasUpdate, isTrue);
      expect(result.androidApk?.url.path, endsWith('arm64-v8a-release.apk'));
      expect(result.androidApk?.sha256, _digest);
      expect(result.releaseNotes, '更新说明');
    },
  );

  test('same release version needs a newer app build', () async {
    const tag = 'v2.1.4';
    for (final build in [47, 48]) {
      final result = await checkForAppUpdate(
        androidAbis: const ['arm64-v8a'],
        client: _release(tag, [
          _asset(tag, 'Centli-2.1.4-$build-arm64-v8a-release.apk'),
        ]),
      );
      expect(result.hasUpdate, build == 48);
      expect(result.androidApk != null, build == 48);
    }
  });

  test(
    'ineligible assets still leave the official release page available',
    () async {
      const tag = 'v2.1.5';
      final result = await checkForAppUpdate(
        androidAbis: const ['x86_64'],
        client: _release(tag, [
          _asset(tag, 'Centli-2.1.5-48-arm64-v8a-release.apk'),
          _asset(tag, 'Centli-2.1.5-48-x86_64-debug.apk'),
          _asset(tag, 'Centli-2.1.6-49-release.apk'),
          _asset(
            tag,
            'app-release.apk',
            url: 'https://example.com/app-release.apk',
          ),
        ]),
      );
      expect(result.hasUpdate, isTrue);
      expect(result.androidApk, isNull);
      expect(result.openUrl?.path, '/Matzuen/Centli/releases/tag/$tag');
    },
  );

  test('a prerelease does not become an installable update', () async {
    const tag = 'v2.1.5';
    final result = await checkForAppUpdate(
      androidAbis: const ['arm64-v8a'],
      client: _release(tag, [_asset(tag, 'app-release.apk')], prerelease: true),
    );
    expect(result.hasUpdate, isFalse);
    expect(result.androidApk, isNull);
  });
}
