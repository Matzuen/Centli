import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/deep_link.dart';
import '../../app/theme.dart';
import '../../core/icons/centli_chrome_icon.dart';
import '../../core/widgets/glass.dart';
import '../../data/db/database_provider.dart';
import '../../platform/notifications/notification_listener_stub.dart';

/// Explains system notification access without treating it as opt-in to capture.
class PermissionExplainPage extends ConsumerStatefulWidget {
  const PermissionExplainPage({
    super.key,
    this.openSettingsOnEntry = false,
    this.finishOnboarding = false,
  });

  final bool openSettingsOnEntry;
  final bool finishOnboarding;

  @override
  ConsumerState<PermissionExplainPage> createState() =>
      _PermissionExplainPageState();
}

class _PermissionExplainPageState extends ConsumerState<PermissionExplainPage>
    with WidgetsBindingObserver {
  bool? _granted;
  bool _readFailed = false;
  bool _busy = false;
  int _readRequest = 0;

  bool get _supported => NotificationCaptureStub.supported;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_supported) {
      unawaited(_refresh());
      if (widget.openSettingsOnEntry) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_openSettings());
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _supported) {
      unawaited(_refresh());
    }
  }

  Future<void> _refresh() async {
    final request = ++_readRequest;
    try {
      final granted = await NotificationCaptureStub.isPermissionGranted()
          .timeout(const Duration(seconds: 4));
      if (!mounted || request != _readRequest) return;
      setState(() {
        _granted = granted;
        _readFailed = false;
      });
    } catch (_) {
      if (!mounted || request != _readRequest) return;
      setState(() => _readFailed = true);
    }
  }

  Future<void> _openSettings() async {
    if (_busy || !_supported) return;
    setState(() => _busy = true);
    try {
      await NotificationCaptureStub.openPermissionSettings().timeout(
        const Duration(seconds: 4),
      );
      // Some system screens return immediately. The resume callback will probe
      // again after a normal round-trip to settings.
      if (mounted) await _refresh();
    } catch (_) {
      if (mounted) showGlassSnackBar(context, '请在系统设置中搜索「通知使用权」。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _continue() async {
    if (_busy) return;
    if (!widget.finishOnboarding) {
      if (context.canPop()) {
        context.pop(_granted);
      } else {
        context.go('/me/auto');
      }
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(databaseProvider).setSetting('onboarding_done', 'true');
      if (!mounted) return;
      ref.invalidate(onboardingDoneProvider);
      await ref.read(onboardingDoneProvider.future);
      if (mounted) context.go(PendingDeepLink.take() ?? '/me/auto');
    } catch (_) {
      if (mounted) showGlassSnackBar(context, '暂时无法完成设置，请重试。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final granted = _granted == true && !_readFailed;
    final title = !_supported
        ? '仅 Android 支持通知监听'
        : _readFailed
        ? '暂时无法读取授权状态'
        : switch (_granted) {
            null => '正在检查通知使用权',
            true => '已授予通知使用权',
            false => '授予通知使用权',
          };
    final description = !_supported
        ? '你仍可在「待确认账单」中导入账单。'
        : granted
        ? '授权不会自动开始监听。请回到自动记账，打开开关并确认监听已连接。'
        : '打开系统设置，在「通知使用权」或「通知访问权限」中找到 Centli 并开启。返回应用后会重新检查状态。';

    return CentliGradientScaffold(
      appBar: AppBar(
        title: const Text('通知使用权'),
        automaticallyImplyLeading: !widget.finishOnboarding,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: CentliSpacing.pagePadding,
              children: [
                CentliSoftCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: CentliChromeIcon(
                              CentliChromeIconData.shield,
                              size: 24,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: CentliSpacing.section),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          title,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: CentliSpacing.item),
                      Text(
                        description,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_supported) ...[
                  const SizedBox(height: CentliSpacing.section),
                  CentliSoftCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('这个权限用来做什么？', style: theme.textTheme.titleSmall),
                        const SizedBox(height: CentliSpacing.item),
                        const Text(
                          'Centli 用它从支付通知中提取金额和商户，把识别结果放入待确认。'
                          '只有你确认后才会写入流水。悬浮窗和发送提醒不属于这个权限。',
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: CentliSpacing.sectionLoose),
                if (_supported && !granted) ...[
                  FilledButton(
                    onPressed: _busy ? null : _openSettings,
                    child: const Text('打开系统设置'),
                  ),
                  const SizedBox(height: CentliSpacing.item),
                  TextButton(
                    onPressed: _busy ? null : _continue,
                    child: Text(widget.finishOnboarding ? '稍后再说' : '返回'),
                  ),
                ] else ...[
                  FilledButton(
                    onPressed: _busy ? null : _continue,
                    child: Text(widget.finishOnboarding ? '继续设置' : '返回自动记账'),
                  ),
                  if (granted)
                    TextButton(
                      onPressed: _busy ? null : _openSettings,
                      child: const Text('管理系统授权'),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
