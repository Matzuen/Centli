import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/icons/centli_chrome_icon.dart';
import '../../core/update_check.dart';
import '../../core/update_download.dart';
import '../../core/widgets/glass.dart';

const _channel = MethodChannel('com.centli.centli/app_update');

class AppUpdateTile extends StatefulWidget {
  const AppUpdateTile({super.key});

  @override
  State<AppUpdateTile> createState() => _AppUpdateTileState();
}

class _AppUpdateTileState extends State<AppUpdateTile> {
  bool _checking = false;

  Future<void> _check() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      var abis = const <String>[];
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          abis = await _channel.invokeListMethod<String>('supportedAbis') ?? [];
        } on Exception {
          // Keep the release page available if this build has no APK installer.
        }
      }
      final result = await checkForAppUpdate(androidAbis: abis);
      if (!mounted) return;
      if (!result.hasUpdate) {
        showGlassSnackBar(context, result.message);
        return;
      }
      await showGlassDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _UpdateDialog(result: result),
      );
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: _checking
          ? const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const CentliChromeIcon(CentliChromeIconData.import),
      title: const Text('检查更新'),
      subtitle: Text(_checking ? '正在检查…' : '查看 Centli 新版本'),
      trailing: const CentliChromeIcon(
        CentliChromeIconData.chevRight,
        size: 20,
      ),
      onTap: _checking ? null : _check,
    );
  }
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.result});

  final AppUpdateCheckResult result;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _busy = false;
  bool _downloaded = false;
  bool _needsPermission = false;
  double? _progress;
  String? _status;

  Future<void> _openRelease() async {
    try {
      if (await openAppUpdatePage(widget.result.openUrl)) return;
    } on Exception {
      // An external browser is not available on every platform.
    }
    if (mounted) setState(() => _status = '无法打开下载页，请稍后重试。');
  }

  Future<void> _downloadAndInstall(AppUpdateAsset apk) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _needsPermission = false;
      _status = null;
      _progress = _downloaded ? null : 0;
    });
    try {
      if (!_downloaded) {
        await downloadUpdateApk(apk, (progress) {
          if (mounted) setState(() => _progress = progress);
        });
        _downloaded = true;
      }
      if (!mounted) return;
      setState(() => _progress = null);
      final outcome = await _channel.invokeMethod<String>('install');
      if (!mounted) return;
      setState(() {
        _needsPermission = outcome == 'permission';
        if (outcome == 'missing') _downloaded = false;
        _status = switch (outcome) {
          'permission' => '请在系统设置中允许 Centli 安装应用，返回后点「继续安装」。',
          'opened' => '请在系统安装界面确认更新。',
          'incompatible' => '安装包与当前版本不兼容，请查看发布页。',
          'missing' => '安装包缓存已清除，请重新下载。',
          _ => '无法打开系统安装界面，请稍后重试。',
        };
      });
    } on Object {
      if (mounted) {
        setState(() {
          _status = _downloaded
              ? '无法打开系统安装界面，请稍后重试。'
              : '下载或校验失败，请检查网络和存储空间后重试。';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  Future<void> _openInstallSettings() async {
    try {
      await _channel.invokeMethod<void>('openInstallSettings');
    } on Exception {
      if (mounted) setState(() => _status = '无法打开安装权限设置，请查看发布页。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final apk = widget.result.androidApk;
    final notes = widget.result.releaseNotes;
    final progress = _progress;
    return PopScope(
      canPop: !_busy,
      child: CentliGlassDialog(
        title: const Text('发现新版本'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.result.message),
              if (notes != null && notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(notes, maxLines: 8, overflow: TextOverflow.ellipsis),
              ],
              if (progress != null) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(value: progress),
                const SizedBox(height: 6),
                Text(
                  progress == 1
                      ? '正在校验安装包…'
                      : '下载中 ${(progress * 100).floor()}%',
                ),
              ],
              if (_status case final status?) ...[
                const SizedBox(height: 12),
                Text(status),
              ],
              if (_needsPermission)
                TextButton(
                  onPressed: _openInstallSettings,
                  child: const Text('打开系统设置'),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
          if (apk != null)
            TextButton(
              onPressed: _busy ? null : _openRelease,
              child: const Text('发布页'),
            ),
          FilledButton(
            onPressed: _busy
                ? null
                : apk == null
                ? _openRelease
                : () => _downloadAndInstall(apk),
            child: Text(
              apk == null
                  ? '查看下载'
                  : _downloaded
                  ? '继续安装'
                  : '下载并安装',
            ),
          ),
        ],
      ),
    );
  }
}
