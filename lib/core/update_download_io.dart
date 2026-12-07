import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'update_check.dart';

const _timeout = Duration(seconds: 30);
bool _downloading = false;

Future<void> downloadUpdateApk(
  AppUpdateAsset asset,
  void Function(double progress) onProgress,
) async {
  if (_downloading) throw StateError('Update download already running');
  _downloading = true;
  final client = HttpClient()..connectionTimeout = _timeout;
  File? partial;
  try {
    final cache = await getTemporaryDirectory();
    final directory = Directory(path.join(cache.path, 'centli-update'));
    await directory.create(recursive: true);
    final apk = File(path.join(directory.path, 'update.apk'));
    partial = File('${apk.path}.part');
    if (await apk.exists()) await apk.delete();

    final response = await _downloadResponse(client, asset.url);
    if (response.statusCode != HttpStatus.ok ||
        (response.contentLength >= 0 && response.contentLength != asset.size)) {
      throw const FormatException('Unexpected APK response');
    }
    var received = 0;
    var lastPercentage = -1;
    final sink = partial.openWrite();
    try {
      await sink.addStream(
        response.timeout(_timeout).map((chunk) {
          received += chunk.length;
          if (received > asset.size) {
            throw const FormatException('APK exceeds expected size');
          }
          final percentage = received * 100 ~/ asset.size;
          if (lastPercentage != percentage) {
            lastPercentage = percentage;
            onProgress(received / asset.size);
          }
          return chunk;
        }),
      );
    } finally {
      await sink.close();
    }
    if (received != asset.size ||
        (asset.sha256 != null &&
            (await sha256.bind(partial.openRead()).first).toString() !=
                asset.sha256)) {
      throw const FormatException('APK verification failed');
    }
    await partial.rename(apk.path);
  } finally {
    client.close(force: true);
    try {
      if (partial != null && await partial.exists()) await partial.delete();
    } finally {
      _downloading = false;
    }
  }
}

Future<HttpClientResponse> _downloadResponse(HttpClient client, Uri url) async {
  var target = url;
  for (var hop = 0; hop < 5; hop++) {
    if (target.scheme != 'https' ||
        target.userInfo.isNotEmpty ||
        target.port != 443 ||
        !const {
          'github.com',
          'release-assets.githubusercontent.com',
          'objects.githubusercontent.com',
        }.contains(target.host)) {
      throw const FormatException('Untrusted APK download host');
    }
    final request = await client.getUrl(target).timeout(_timeout);
    request.followRedirects = false;
    final response = await request.close().timeout(_timeout);
    if (!response.isRedirect) return response;
    final location = response.headers.value(HttpHeaders.locationHeader);
    if (location == null) break;
    await response.drain<void>().timeout(_timeout);
    target = target.resolve(location);
  }
  throw const FormatException('Invalid APK download redirect');
}
