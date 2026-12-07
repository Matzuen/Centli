import 'dart:async';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/icons/centli_chrome_icon.dart';
import '../../core/widgets/account_cascade_picker.dart';
import '../../core/widgets/glass.dart';
import '../../data/db/centli_database.dart';
import '../../data/db/database_provider.dart';
import '../../platform/notifications/ai_noti_trace.dart';
import '../../platform/notifications/notification_listener_stub.dart';
import '../../platform/notifications/notification_llm_parse.dart';
import '../../platform/notifications/notification_parse.dart';
import '../../platform/notifications/noti_template_store.dart';
import 'auto_capture_status_card.dart';
import 'preview_overlay_feedback.dart';

typedef _DeviceOptions = ({
  bool alerts,
  bool overlayAllowed,
  bool overlayEnabled,
  bool batteryExempt,
  bool recoveryScheduled,
});

/// Android notification capture and the review/import tools shared by all platforms.
class AutoCapturePage extends ConsumerStatefulWidget {
  const AutoCapturePage({super.key});

  @override
  ConsumerState<AutoCapturePage> createState() => _AutoCapturePageState();
}

class _AutoCapturePageState extends ConsumerState<AutoCapturePage>
    with WidgetsBindingObserver {
  bool get _supported => NotificationCaptureStub.supported;
  bool _busy = false;
  bool _reconnecting = false;
  bool _listenerReadFailed = false;
  ListenerConnectionStatus? _listenerStatus;
  Timer? _listenerPoll;
  int _statusRequest = 0;
  int _optionsRequest = 0;
  _DeviceOptions? _options;
  bool _optionsExpanded = false;
  bool _optionsReadFailed = false;
  bool _mappingsExpanded = false;
  bool _mappingsLoading = false;
  bool _mappingsReady = false;
  bool _diagnosticsExpanded = false;
  int _diagnosticsRequest = 0;
  Map<String, String> _accountMap = const {};
  List<Account> _accounts = const [];
  List<Ledger> _ledgers = const [];
  List<AssetType> _assetTypes = const [];
  List<DroppedNotification> _dropped = const [];
  Map<String, dynamic> _captureDiagnostics = const {};
  int _templateVersion = kNotiTemplateFallbackVersion;
  String? _templateUpdatedAt;
  String _templateSource = 'builtin';
  String? _aiTraceHint;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_supported) {
      NotificationCaptureStub.onListenerStatus = _onNativeListenerStatus;
      unawaited(_refreshListenerStatus());
      // Pushes are the fast path. Probe as a fallback only while this route is
      // visible, and never start a rebind from a periodic status check.
      _listenerPoll = Timer.periodic(const Duration(seconds: 5), (_) {
        if (WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed ||
            ModalRoute.isCurrentOf(context) == false ||
            _busy) {
          return;
        }
        unawaited(_refreshListenerStatus());
      });
    }
    unawaited(_loadRuleSummary());
  }

  @override
  void dispose() {
    _listenerPoll?.cancel();
    if (NotificationCaptureStub.onListenerStatus == _onNativeListenerStatus) {
      NotificationCaptureStub.onListenerStatus = null;
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !_supported) return;
    unawaited(_refreshListenerStatus());
    if (_optionsExpanded) unawaited(_refreshDeviceOptions());
    if (_diagnosticsExpanded) unawaited(_refreshDiagnostics());
  }

  void _onNativeListenerStatus(ListenerConnectionStatus status) {
    ++_statusRequest; // Do not let an in-flight poll overwrite a native event.
    _applyListenerStatus(status);
  }

  void _applyListenerStatus(ListenerConnectionStatus status) {
    if (!mounted) return;
    final old = _listenerStatus;
    if (!_listenerReadFailed &&
        old?.permission == status.permission &&
        old?.enabled == status.enabled &&
        old?.connected == status.connected &&
        old?.phase == status.phase) {
      return;
    }
    setState(() {
      _listenerReadFailed = false;
      _listenerStatus = status;
    });
  }

  Future<void> _refreshListenerStatus() async {
    if (!_supported) return;
    final request = ++_statusRequest;
    try {
      final status = await NotificationCaptureStub.getListenerStatus().timeout(
        const Duration(seconds: 4),
      );
      if (request == _statusRequest) _applyListenerStatus(status);
    } catch (_) {
      if (mounted && request == _statusRequest && !_listenerReadFailed) {
        setState(() => _listenerReadFailed = true);
      }
    }
  }

  Future<void> _refreshDeviceOptions() async {
    if (!_supported) return;
    final request = ++_optionsRequest;
    try {
      final (
        alerts,
        overlayAllowed,
        overlayEnabled,
        batteryExempt,
        scheduled,
      ) = await (
        NotificationCaptureStub.isPostNotificationsGranted(),
        NotificationCaptureStub.isOverlayPermissionGranted(),
        NotificationCaptureStub.isOverlayEnabled(),
        NotificationCaptureStub.isBatteryOptimizationIgnored(),
        NotificationCaptureStub.isResurrectScheduled(),
      ).wait.timeout(const Duration(seconds: 4));
      if (!mounted || request != _optionsRequest) return;
      setState(() {
        _optionsReadFailed = false;
        _options = (
          alerts: alerts,
          overlayAllowed: overlayAllowed,
          overlayEnabled: overlayEnabled,
          batteryExempt: batteryExempt,
          recoveryScheduled: scheduled,
        );
      });
    } catch (_) {
      if (mounted && request == _optionsRequest) {
        setState(() => _optionsReadFailed = true);
      }
    }
  }

  Future<void> _refreshDiagnostics() async {
    if (!_supported) return;
    final request = ++_diagnosticsRequest;
    try {
      final (dropped, diagnostics) = await (
        NotificationCaptureStub.getDroppedNotifications(),
        NotificationCaptureStub.getCaptureDiagnostics(),
      ).wait.timeout(const Duration(seconds: 4));
      if (!mounted || request != _diagnosticsRequest) return;
      setState(() {
        _dropped = dropped;
        _captureDiagnostics = diagnostics;
      });
    } catch (_) {
      // Keep the most recent snapshot; a manual refresh is always available.
    }
  }

  Future<void> _loadRuleSummary() async {
    final db = ref.read(databaseProvider);
    NotiTemplateStore.bindDatabase(db);
    try {
      final templates = await NotiTemplateStore.load();
      final trace = await AiNotiTrace.load(force: false);
      if (!mounted) return;
      final version = NotiTemplateStore.version;
      final aiCount = templates.where((t) => isDistillRuleId(t.id)).length;
      setState(() {
        _templateVersion = version;
        _templateUpdatedAt = NotiTemplateStore.updatedAt;
        _templateSource = NotiTemplateStore.source;
        _aiTraceHint = trace.isEmpty
            ? '模板 v$version · AI 规则 $aiCount 条'
            : 'AI 规则 $aiCount 条 · 最近：${trace.first.kindLabel}';
      });
      if (await db.getSetting('notification_template_version') != '$version') {
        await db.setSetting('notification_template_version', '$version');
      }
    } catch (_) {
      // The rules page remains available even if its summary cannot be read.
    }
  }

  Future<void> _loadMappings() async {
    if (!mounted || _mappingsLoading) return;
    setState(() => _mappingsLoading = true);
    final db = ref.read(databaseProvider);
    try {
      final (map, ledgers, accounts) = await (
        db.getCaptureAccountMap(),
        db.loadAllLedgers(),
        db.loadAllActiveAccounts(),
      ).wait;
      final assetTypes = await Future.wait(
        ledgers.map((ledger) => db.loadAssetTypes(ledger.id)),
      );
      if (!mounted) return;
      setState(() {
        _accountMap = map;
        _accounts = accounts;
        _ledgers = ledgers;
        _assetTypes = assetTypes.expand((types) => types).toList();
        _mappingsReady = true;
      });
    } catch (_) {
      if (mounted) setState(() => _mappingsReady = false);
    } finally {
      if (mounted) setState(() => _mappingsLoading = false);
    }
  }

  Future<void> _refreshPage() async {
    final ledgerId = ref.read(currentLedgerProvider).valueOrNull?.id;
    if (ledgerId != null) ref.invalidate(pendingCountProvider(ledgerId));
    await Future.wait([
      _refreshListenerStatus(),
      _loadRuleSummary(),
      if (_optionsExpanded) _refreshDeviceOptions(),
      if (_mappingsExpanded) _loadMappings(),
      if (_diagnosticsExpanded) _refreshDiagnostics(),
    ]);
  }

  Future<void> _runAction(
    Future<void> Function() action, {
    String failure = '操作未完成，请重试。',
  }) async {
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) showGlassSnackBar(context, failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setEnabled(bool enabled) => _runAction(() async {
    await NotificationCaptureStub.setAutoCaptureEnabled(enabled)
        .timeout(const Duration(seconds: 4));
    await _refreshListenerStatus();
    if (!mounted) return;
    final updated = _listenerStatus;
    if (updated?.enabled != enabled || _listenerReadFailed) {
      showGlassSnackBar(context, '未能确认开关状态，请重新检查。');
      return;
    }
    await ref
        .read(databaseProvider)
        .setSetting('auto_capture_enabled', '$enabled');
    if (_optionsExpanded) unawaited(_refreshDeviceOptions());
    if (enabled && updated?.permission == false && mounted) {
      showGlassSnackBar(context, '开关已开启，还需要授予通知使用权。');
    }
  });

  Future<void> _openPermission() => _runAction(() async {
    await context.push<bool>('/me/permission');
    if (mounted) await _refreshListenerStatus();
  });

  Future<void> _reconnect() => _runAction(() async {
    // Let a late native recovery finish without interrupting an active bind.
    await _refreshListenerStatus();
    if (!mounted || _listenerReadFailed) return;
    final status = _listenerStatus;
    if (status == null ||
        !status.enabled ||
        !status.permission ||
        status.connected ||
        status.phase == 'connecting') {
      return;
    }
    setState(() => _reconnecting = true);
    try {
      await NotificationCaptureStub.forceListenerRebind().timeout(
        const Duration(seconds: 4),
      );
      await NotificationCaptureStub.awaitListenerConnected(
        timeout: const Duration(seconds: 5),
      ).timeout(const Duration(seconds: 6));
    } finally {
      await _refreshListenerStatus();
      if (mounted) setState(() => _reconnecting = false);
    }
    if (!mounted || _listenerReadFailed) return;
    if (_listenerStatus?.connected == true) {
      showGlassSnackBar(context, '通知监听已重新连接。');
    } else if (_listenerStatus?.phase == 'disconnected') {
      showGlassSnackBar(context, '仍未连接，可检查通知使用权或稍后重试。');
    }
  }, failure: '重新连接未完成，请稍后再试。');

  Future<void> _requestPostNotifications() => _runAction(() async {
    final granted =
        await NotificationCaptureStub.requestPostNotificationsPermission();
    if (!mounted) return;
    await _refreshDeviceOptions();
    if (!granted && mounted) {
      showGlassSnackBar(context, '可在系统设置的 Centli 通知页面允许发送提醒。');
    }
  });

  Future<void> _openOverlayPermission() => _runAction(() async {
    await NotificationCaptureStub.openOverlayPermissionSettings();
    await _refreshDeviceOptions();
  });

  Future<void> _setOverlayEnabled(bool enabled) => _runAction(() async {
    await NotificationCaptureStub.setOverlayEnabled(enabled);
    await _refreshDeviceOptions();
  });

  Future<void> _openBattery() => _runAction(() async {
    await NotificationCaptureStub.openBatteryOptimizationSettings();
    await _refreshDeviceOptions();
  });

  Future<void> _rescheduleRecovery() => _runAction(() async {
    await NotificationCaptureStub.ensureListenerRebind();
    await Future.wait([_refreshDeviceOptions(), _refreshListenerStatus()]);
    if (!mounted) return;
    showGlassSnackBar(
      context,
      _options?.recoveryScheduled == true
          ? '已安排后台恢复，执行时机由系统决定。'
          : '未能确认恢复任务，请检查通知使用权和自动记账开关。',
    );
  });

  Future<void> _previewPaymentOverlay() => _runAction(() async {
    if (!_supported) {
      await presentUnsupportedPlatformPreview(context);
      return;
    }
    final outcome =
        await NotificationCaptureStub.previewPaymentOverlayDetailed();
    if (!mounted) return;
    await presentPreviewOverlayOutcome(context, outcome, onShown: _refreshPage);
  }, failure: '无法预览悬浮窗，请重试。');

  String _cascadeLabelFor(String? accountId) {
    final account = _accounts.where((item) => item.id == accountId).firstOrNull;
    if (account == null) return '自动（按资产账户名）';
    final ledgerName = _ledgers
        .where((ledger) => ledger.id == account.ledgerId)
        .firstOrNull
        ?.name;
    final typeName = _assetTypes
        .where((type) => type.id == account.type)
        .firstOrNull
        ?.name;
    return [
      if (ledgerName?.isNotEmpty == true) ledgerName!,
      if (typeName?.isNotEmpty == true) typeName!,
      account.name,
    ].join(' › ');
  }

  Future<void> _pickAppAccount(String hint) => _runAction(() async {
    final current = _accountMap[hint];
    final result = await showGlassAccountCascadePicker(
      context: context,
      ledgers: _ledgers,
      assetTypes: _assetTypes,
      accounts: _accounts,
      selectedAccountId: _accounts.any((a) => a.id == current) ? current : null,
      includeAuto: true,
      title: '选择默认资产账户',
    );
    if (result == null || !mounted) return;
    final db = ref.read(databaseProvider);
    await db.setCaptureAccountForHint(hint, result.accountId);
    final map = await db.getCaptureAccountMap();
    if (!mounted) return;
    setState(() => _accountMap = map);
    showGlassSnackBar(
      context,
      result.accountId == null ? '已恢复自动匹配' : '已保存默认资产账户',
    );
  });

  Future<void> _checkTemplateUpdate() => _runAction(() async {
    final result = await NotiTemplateStore.checkAndApplyUpdate();
    if (!mounted) return;
    await _loadRuleSummary();
    if (mounted) showGlassSnackBar(context, result.message);
  });

  Future<void> _clearPending(String ledgerId) => _runAction(() async {
    final ok = await showGlassDialog<bool>(
      context: context,
      builder: (ctx) => CentliGlassDialog(
        title: const Text('清空当前账本的待确认记录？'),
        content: const Text('只会删除待确认记录，不影响已入账或已忽略的记录。此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: centliDangerFilledStyle(ctx),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final db = ref.read(databaseProvider);
    final pending = await db.watchPendingCaptures(ledgerId).first;
    final count = await db.clearPendingCaptures(ledgerId);
    // A destructive action in one ledger should not remove reminders for others.
    await Future.wait(
      pending.map(
        (item) => NotificationCaptureStub.cancelPendingConfirm(item.id),
      ),
    );
    if (mounted) {
      showGlassSnackBar(context, count == 0 ? '没有待清空的记录' : '已清空 $count 条待确认记录');
    }
  });

  Future<void> _showTemplateVersion() async {
    final templates = NotiTemplateStore.peek();
    final apps = {
      for (final template in templates)
        for (final pkg in template.packages) _pkgLabel(pkg),
    };
    await showGlassDialog<void>(
      context: context,
      builder: (ctx) => CentliGlassDialog(
        title: const Text('解析模板'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('版本：$_templateVersion'),
              Text('来源：$_templateSource'),
              if (_templateUpdatedAt != null) Text('更新于：$_templateUpdatedAt'),
              const SizedBox(height: CentliSpacing.section),
              Text(
                '启用的模板：${templates.length} 条',
                style: Theme.of(ctx).textTheme.titleSmall,
              ),
              const SizedBox(height: CentliSpacing.item),
              for (final template in templates)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(template.displayName),
                  subtitle: Text(template.packages.map(_pkgLabel).join('、')),
                ),
              if (apps.isNotEmpty) Text('监听应用：${apps.join('、')}'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  String _pkgLabel(String pkg) {
    if (pkg.toLowerCase().contains('alipay')) return '支付宝';
    if (pkg.contains('tencent.mm')) return '微信';
    return pkg;
  }

  String _relativeTime(int whenMs) {
    if (whenMs <= 0) return '';
    final elapsed = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(whenMs),
    );
    if (elapsed.inMinutes < 1) return '刚刚';
    if (elapsed.inHours < 1) return '${elapsed.inMinutes} 分钟前';
    if (elapsed.inDays < 1) return '${elapsed.inHours} 小时前';
    return '${elapsed.inDays} 天前';
  }

  String _captureDiagnosticsSummary() {
    if (_captureDiagnostics.isEmpty) return '读取本机监听回调次数与最近时间';
    final count = _captureDiagnostics['callbackCount'] ?? 0;
    final last = _relativeTime(
      (_captureDiagnostics['lastCallbackAtMs'] as num?)?.toInt() ?? 0,
    );
    return last.isEmpty ? '本机回调 $count 次 · 尚无回调' : '本机回调 $count 次 · 最近 $last';
  }

  String _dropReason(String reason) => switch (reason) {
    'not_watched' => '应用未在监听范围内',
    'disabled' => '自动记账当时未开启',
    'blank' => '没有可读取的通知内容',
    'weak' => '未识别出账单信息',
    'exclude_rule' => '被排除规则过滤',
    _ => '未进入待确认',
  };

  Future<void> _joinWatch(DroppedNotification dropped) => _runAction(() async {
    NotiTemplateStore.bindDatabase(ref.read(databaseProvider));
    final result = await NotiTemplateStore.joinWatchPackage(
      dropped.pkg,
      displayTitle: _pkgLabel(dropped.pkg),
    );
    if (!mounted) return;
    showGlassSnackBar(context, result.message);
    await Future.wait([_loadRuleSummary(), _refreshDiagnostics()]);
  });

  Future<void> _clearDropped() => _runAction(() async {
    await NotificationCaptureStub.clearDroppedNotifications();
    await _refreshDiagnostics();
  });

  Widget _actionTile(
    CentliChromeIconData icon,
    String title,
    String subtitle,
    VoidCallback? onTap, {
    CentliChromeIconData trailing = CentliChromeIconData.chevRight,
    Key? key,
  }) => ListTile(
    key: key,
    leading: CentliChromeIcon(icon),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: onTap == null ? null : CentliChromeIcon(trailing, size: 18),
    onTap: onTap,
  );

  Widget _optionalSettings() {
    final options = _options;
    final ready =
        !_listenerReadFailed &&
        _listenerStatus?.enabled == true &&
        _listenerStatus?.permission == true;
    return _AutoCaptureGroup(
      key: const PageStorageKey('auto_capture_device_options'),
      icon: CentliChromeIconData.bell,
      title: '提醒与后台运行',
      subtitle: '可选 · 不影响授权和监听开关',
      onExpansionChanged: (expanded) {
        _optionsExpanded = expanded;
        if (expanded) unawaited(_refreshDeviceOptions());
      },
      children: [
        _actionTile(
          CentliChromeIconData.shield,
          '管理通知使用权',
          '查看授权状态或打开系统设置',
          _busy ? null : _openPermission,
        ),
        if (_optionsReadFailed)
          _actionTile(
            CentliChromeIconData.repeat,
            '重新读取设备设置',
            '暂时无法读取系统选项',
            _busy ? null : _refreshDeviceOptions,
          )
        else if (options == null)
          const Padding(
            padding: EdgeInsets.all(CentliSpacing.cardPad),
            child: LinearProgressIndicator(),
          )
        else ...[
          _actionTile(
            CentliChromeIconData.bell,
            '待确认提醒',
            options.alerts
                ? '已允许 Centli 发送通知；仍受系统通知和勿扰设置影响'
                : '未允许提醒 · 账单仍会进入待确认',
            _busy || options.alerts ? null : _requestPostNotifications,
          ),
          if (options.overlayAllowed)
            SwitchListTile(
              secondary: const CentliChromeIcon(CentliChromeIconData.widget),
              title: const Text('支付悬浮窗'),
              subtitle: const Text('识别到支付后可在悬浮窗快速确认'),
              value: options.overlayEnabled,
              onChanged: _busy ? null : _setOverlayEnabled,
            )
          else
            _actionTile(
              CentliChromeIconData.widget,
              '支付悬浮窗',
              '需要系统允许「显示在其他应用上层」',
              _busy ? null : _openOverlayPermission,
            ),
          _actionTile(
            CentliChromeIconData.bolt,
            '电池与后台设置',
            options.batteryExempt
                ? '已不受电池优化限制；其他后台限制由手机系统决定'
                : '监听常断开时，可检查 Centli 的电池、自启动和后台活动设置',
            _busy ? null : _openBattery,
          ),
          if (ready)
            _actionTile(
              CentliChromeIconData.repeat,
              '后台恢复',
              options.recoveryScheduled ? '已安排，执行时机由系统决定' : '尚未安排；点此尝试重新安排',
              _busy ? null : _rescheduleRecovery,
              trailing: CentliChromeIconData.repeat,
            ),
        ],
      ],
    );
  }

  Widget _diagnostics() => _AutoCaptureGroup(
    key: const PageStorageKey('auto_capture_diagnostics'),
    icon: CentliChromeIconData.history,
    title: '诊断与模板',
    subtitle: '检查接收记录，管理识别模板',
    onExpansionChanged: (expanded) {
      _diagnosticsExpanded = expanded;
      if (expanded) unawaited(_refreshDiagnostics());
    },
    children: [
      if (_supported) ...[
        _actionTile(
          CentliChromeIconData.bolt,
          '通知监听诊断',
          _captureDiagnosticsSummary(),
          _busy ? null : _refreshDiagnostics,
          trailing: CentliChromeIconData.repeat,
        ),
        if (_dropped.isNotEmpty) ...[
          ListTile(
            title: const Text('最近未入队的通知'),
            subtitle: const Text('加入监听只影响之后收到的通知。'),
            trailing: IconButton(
              tooltip: '清空诊断记录',
              onPressed: _busy ? null : _clearDropped,
              icon: const CentliChromeIcon(CentliChromeIconData.trash),
            ),
          ),
          for (final dropped in _dropped)
            ListTile(
              title: Text(
                dropped.title.isEmpty ? _pkgLabel(dropped.pkg) : dropped.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                [
                  _pkgLabel(dropped.pkg),
                  _dropReason(dropped.reason),
                  _relativeTime(dropped.whenMs),
                ].where((part) => part.isNotEmpty).join(' · '),
              ),
              trailing:
                  dropped.reason == 'not_watched' && dropped.pkg.isNotEmpty
                  ? IconButton(
                      tooltip: '加入监听',
                      onPressed: _busy ? null : () => _joinWatch(dropped),
                      icon: const CentliChromeIcon(CentliChromeIconData.plus),
                    )
                  : null,
            ),
        ],
      ],
      _actionTile(
        CentliChromeIconData.filter,
        '查看解析模板',
        'v$_templateVersion · $_templateSource',
        _busy ? null : _showTemplateVersion,
      ),
      _actionTile(
        CentliChromeIconData.import,
        '检查模板更新',
        '与安装包内置模板对比',
        _busy ? null : _checkTemplateUpdate,
      ),
      if (!kReleaseMode)
        _actionTile(
          CentliChromeIconData.widget,
          _supported ? '预览支付悬浮窗' : '预览悬浮窗界面',
          _supported ? '使用示例账单测试系统悬浮窗' : '仅预览界面，不监听通知',
          _busy ? null : _previewPaymentOverlay,
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final ledgerId = ref.watch(currentLedgerProvider).valueOrNull?.id;
    final pendingCount = ledgerId == null
        ? null
        : ref.watch(pendingCountProvider(ledgerId)).valueOrNull;
    return CentliGradientScaffold(
      appBar: AppBar(title: const Text('自动记账')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: RefreshIndicator(
              onRefresh: _refreshPage,
              child: ListView(
                padding: CentliSpacing.pagePadding,
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  AutoCaptureStatusCard(
                    supported: _supported,
                    status: _listenerStatus,
                    reconnecting: _reconnecting,
                    readFailed: _listenerReadFailed,
                    busy: _busy,
                    onToggle: _setEnabled,
                    onPermission: _openPermission,
                    onReconnect: _reconnect,
                    onRetry: _refreshListenerStatus,
                  ),
                  const SizedBox(height: CentliSpacing.section),
                  CentliSoftCard(
                    padding: EdgeInsets.zero,
                    child: _actionTile(
                      CentliChromeIconData.inbox,
                      '待确认账单',
                      switch (pendingCount) {
                        null => '查看识别结果和手动导入的账单',
                        0 => '当前账本暂无待确认账单',
                        final count => '当前账本有 $count 条待确认账单',
                      },
                      () => context.push('/home/pending'),
                      key: const Key('auto_capture_pending'),
                    ),
                  ),
                  const SizedBox(height: CentliSpacing.sectionLoose),
                  _AutoCaptureGroup(
                    key: const PageStorageKey('auto_capture_manual_import'),
                    icon: CentliChromeIconData.import,
                    title: '没有收到支付通知？',
                    subtitle: '分享账单、截图识别或从剪贴板导入',
                    children: [
                      _actionTile(
                        CentliChromeIconData.export,
                        '分享账单或使用快捷指令',
                        '把支持的账单文字或图片发送到 Centli',
                        () => context.push('/me/auto/manual-help'),
                      ),
                      _actionTile(
                        CentliChromeIconData.scan,
                        '从截图识别',
                        '在待确认页可从相册或相机导入',
                        () => context.push('/home/pending'),
                      ),
                      _actionTile(
                        CentliChromeIconData.clip,
                        '从剪贴板导入',
                        '复制账单文字，再在待确认页导入',
                        () => context.push('/home/pending'),
                      ),
                    ],
                  ),
                  const SizedBox(height: CentliSpacing.sectionLoose),
                  CentliSoftCard(
                    padding: EdgeInsets.zero,
                    child: _actionTile(
                      CentliChromeIconData.filter,
                      '识别规则',
                      _aiTraceHint ?? '管理规则与最近处理记录',
                      () async {
                        await context.push('/me/auto/rules');
                        if (mounted) await _loadRuleSummary();
                      },
                    ),
                  ),
                  if (_supported) ...[
                    const SizedBox(height: CentliSpacing.item),
                    _optionalSettings(),
                  ],
                  const SizedBox(height: CentliSpacing.item),
                  _AutoCaptureGroup(
                    key: const PageStorageKey('auto_capture_mappings'),
                    icon: CentliChromeIconData.wallet,
                    title: '应用与默认资产账户',
                    subtitle: '识别后预填账户，确认前仍可更改',
                    onExpansionChanged: (expanded) {
                      _mappingsExpanded = expanded;
                      if (expanded) unawaited(_loadMappings());
                    },
                    children: [
                      if (_mappingsLoading)
                        const Padding(
                          padding: EdgeInsets.all(CentliSpacing.cardPad),
                          child: LinearProgressIndicator(),
                        )
                      else if (!_mappingsReady)
                        _actionTile(
                          CentliChromeIconData.repeat,
                          '重新读取账户',
                          '检查当前账本和资产账户',
                          _loadMappings,
                        )
                      else
                        for (final def in kCaptureAppDefs)
                          _actionTile(
                            CentliChromeIconData.wallet,
                            def.label,
                            _cascadeLabelFor(_accountMap[def.hint]),
                            _busy ? null : () => _pickAppAccount(def.hint),
                            key: ValueKey('cap-map-${def.hint}'),
                          ),
                    ],
                  ),
                  const SizedBox(height: CentliSpacing.item),
                  _diagnostics(),
                  if (ledgerId != null &&
                      pendingCount != null &&
                      pendingCount > 0) ...[
                    const SizedBox(height: CentliSpacing.sectionLoose),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: _busy ? null : () => _clearPending(ledgerId),
                        icon: const CentliChromeIcon(
                          CentliChromeIconData.trash,
                        ),
                        label: const Text('清空待确认记录'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AutoCaptureGroup extends StatelessWidget {
  const _AutoCaptureGroup({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
    this.onExpansionChanged,
  });

  final CentliChromeIconData icon;
  final String title;
  final String subtitle;
  final List<Widget> children;
  final ValueChanged<bool>? onExpansionChanged;

  @override
  Widget build(BuildContext context) {
    return CentliSoftCard(
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        leading: CentliChromeIcon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        shape: const Border(),
        collapsedShape: const Border(),
        onExpansionChanged: onExpansionChanged,
        children: [const Divider(height: 1), ...children],
      ),
    );
  }
}
