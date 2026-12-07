import 'update_check.dart';

Future<void> downloadUpdateApk(
  AppUpdateAsset asset,
  void Function(double progress) onProgress,
) async {
  throw UnsupportedError('APK updates require Android');
}
