import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/icons/centli_chrome_icon.dart';
import '../../platform/notifications/notification_listener_stub.dart';

enum AutoCapturePhase {
  unsupported,
  checking,
  unavailable,
  needsPermission,
  disabled,
  connecting,
  listening,
  disconnected,
}

/// System access, the user's preference, and a live service are separate facts.
AutoCapturePhase autoCapturePhase({
  required bool supported,
  required ListenerConnectionStatus? status,
  bool reconnecting = false,
  bool readFailed = false,
}) {
  if (!supported) return AutoCapturePhase.unsupported;
  if (readFailed) return AutoCapturePhase.unavailable;
  if (status == null) return AutoCapturePhase.checking;
  if (!status.permission) return AutoCapturePhase.needsPermission;
  if (!status.enabled) return AutoCapturePhase.disabled;
  if (status.connected) return AutoCapturePhase.listening;
  if (reconnecting || status.phase == 'connecting') {
    return AutoCapturePhase.connecting;
  }
  return AutoCapturePhase.disconnected;
}

class AutoCaptureStatusCard extends StatelessWidget {
  const AutoCaptureStatusCard({
    super.key,
    required this.supported,
    required this.status,
    required this.onToggle,
    required this.onPermission,
    required this.onReconnect,
    required this.onRetry,
    this.reconnecting = false,
    this.readFailed = false,
    this.busy = false,
  });

  final bool supported;
  final ListenerConnectionStatus? status;
  final ValueChanged<bool> onToggle;
  final VoidCallback onPermission;
  final VoidCallback onReconnect;
  final VoidCallback onRetry;
  final bool reconnecting;
  final bool readFailed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final phase = autoCapturePhase(
      supported: supported,
      status: status,
      reconnecting: reconnecting,
      readFailed: readFailed,
    );
    final (label, detail, icon, capsule, ink) = switch (phase) {
      AutoCapturePhase.unsupported => (
        '仅 Android 支持通知监听',
        '你仍可从待确认页面导入账单。',
        CentliChromeIconData.info,
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
      AutoCapturePhase.checking => (
        '正在检查监听状态',
        '无需退出此页，检查完成后会自动更新。',
        CentliChromeIconData.history,
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
      ),
      AutoCapturePhase.unavailable => (
        '暂时无法读取状态',
        '重新检查可确认通知使用权和监听连接。',
        CentliChromeIconData.info,
        scheme.errorContainer,
        scheme.onErrorContainer,
      ),
      AutoCapturePhase.needsPermission => (
        '需要通知使用权',
        '授权后，打开自动记账并连接成功，才能读取支付通知。',
        CentliChromeIconData.shield,
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
      ),
      AutoCapturePhase.disabled => (
        '自动记账已关闭',
        '通知使用权已授予。打开开关后开始连接。',
        CentliChromeIconData.bell,
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
      AutoCapturePhase.connecting => (
        '正在连接通知监听',
        '系统正在连接监听服务，连接成功后才会接收通知。',
        CentliChromeIconData.repeat,
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
      ),
      AutoCapturePhase.listening => (
        '正在监听支付通知',
        '识别到的账单会进入待确认，确认后才入账。',
        CentliChromeIconData.check,
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
      ),
      AutoCapturePhase.disconnected => (
        '通知监听已断开',
        '开关和权限仍开启，但目前收不到新通知。可尝试重新连接。',
        CentliChromeIconData.bolt,
        scheme.errorContainer,
        scheme.onErrorContainer,
      ),
    };
    final action = switch (phase) {
      AutoCapturePhase.needsPermission => ('授予通知使用权', onPermission),
      AutoCapturePhase.disconnected => ('重新连接', onReconnect),
      AutoCapturePhase.unavailable => ('重新检查', onRetry),
      _ => null,
    };

    return CentliSoftCard(
      key: const Key('auto_capture_status'),
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(CentliSpacing.cardPad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: capsule,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.all(10),
                      child: CentliChromeIcon(icon, color: ink, size: 22),
                    ),
                    const SizedBox(width: CentliSpacing.section),
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          label,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: CentliSpacing.item),
                Text(
                  detail,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(height: CentliSpacing.section),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.tonal(
                      key: const Key('auto_capture_status_action'),
                      onPressed: busy ? null : action.$2,
                      child: Text(action.$1),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (supported) ...[
            const Divider(height: 1),
            SwitchListTile(
              key: const Key('auto_capture_switch'),
              title: const Text('启用自动记账'),
              value: status?.enabled ?? false,
              onChanged: busy || status == null || readFailed ? null : onToggle,
            ),
          ],
        ],
      ),
    );
  }
}
