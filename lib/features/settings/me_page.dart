import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_version.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/constants/currencies.dart';
import '../../data/db/centli_database.dart';
import '../../data/db/database_provider.dart';
import '../../platform/home_widget/centli_home_widget_sync.dart';
import '../../platform/notifications/notification_listener_stub.dart';

import '../../core/widgets/glass.dart';
import '../../core/icons/centli_chrome_icon.dart';
import 'app_update_tile.dart';

class MePage extends ConsumerWidget {
  const MePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ledgerAsync = ref.watch(currentLedgerProvider);
    final scheme = Theme.of(context).colorScheme;

    return CentliGradientScaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: CentliSpacing.pagePaddingNav,
          children: [
            Text(
              '我的',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: CentliSpacing.section),
            CentliSoftCard(
              onTap: () => context.push('/me/ledgers'),
              padding: const EdgeInsets.all(CentliSpacing.cardPad),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: CentliTheme.softBlue.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const CentliChromeIcon(
                      CentliChromeIconData.book,
                      size: 24,
                      color: CentliTheme.softBlue,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ledgerAsync.when(
                      loading: () => const Text('记账本 …'),
                      error: (e, _) => Text('记账本 · $e'),
                      data: (ledger) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ledger?.name ?? '记账本',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: CentliSpacing.dense),
                          Text(
                            ledger == null
                                ? '未初始化'
                                : '本位币 ${currencyLabel(ledger.baseCurrency)}',
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const CentliChromeIcon(CentliChromeIconData.chevRight),
                ],
              ),
            ),
            const SizedBox(height: CentliSpacing.section),
            const _QuickTiles(),
            const SizedBox(height: CentliSpacing.section),
            _sectionHeader(context, '通用'),
            CentliSoftCard(
              child: Column(
                children: [
                  Builder(
                    builder: (tileCtx) => _tile(
                      tileCtx,
                      icon: CentliChromeIconData.palette,
                      title: '主题',
                      subtitle: _themeLabel(ref),
                      onTap: () => _pickTheme(tileCtx, ref),
                    ),
                  ),
                  const Divider(height: 1),
                  _tile(
                    context,
                    icon: CentliChromeIconData.lock,
                    title: '安全',
                    subtitle: '资产锁 · PIN / 生物识别',
                    onTap: () => context.push('/me/security'),
                  ),
                  const Divider(height: 1),
                  _tile(
                    context,
                    icon: CentliChromeIconData.book,
                    title: '记账本管理',
                    onTap: () => context.push('/me/ledgers'),
                  ),
                  const Divider(height: 1),
                  _tile(
                    context,
                    icon: CentliChromeIconData.grid,
                    title: '分类管理',
                    subtitle: '支出 / 收入 / 转账分类',
                    onTap: () => context.push('/me/categories'),
                  ),
                  const Divider(height: 1),
                  _tile(
                    context,
                    icon: CentliChromeIconData.split,
                    title: '子交易管理',
                    subtitle: 'AA / 退款 / 手续费等附加类型',
                    onTap: () => context.push('/me/sub-transactions'),
                  ),
                  const Divider(height: 1),
                  _tile(
                    context,
                    icon: CentliChromeIconData.filter,
                    title: '记账偏好',
                    subtitle: '首页展示 · 记忆回填 · 删除确认',
                    onTap: () => context.push('/me/bookkeeping-prefs'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: CentliSpacing.section),
            _sectionHeader(context, '增强'),
            CentliSoftCard(
              child: Column(
                children: [
                  _tile(
                    context,
                    icon: CentliChromeIconData.widget,
                    title: '桌面小组件',
                    subtitle: CentliHomeWidgetSync.supported
                        ? '今日支出 · 待确认'
                        : '仅 Android 支持；可在桌面长按添加 Centli 小组件',
                    onTap: () async {
                      if (!CentliHomeWidgetSync.supported) {
                        if (context.mounted) {
                          showGlassSnackBar(context, '桌面小组件仅 Android 可用');
                        }
                        return;
                      }
                      await CentliHomeWidgetSync.sync(
                        ref.read(databaseProvider),
                      );
                      final pinned = await CentliHomeWidgetSync.requestPin();
                      if (!context.mounted) return;
                      showGlassSnackBar(
                        context,
                        pinned
                            ? '已请求添加到桌面，请在系统弹窗中确认'
                            : '请长按桌面空白处 → 小组件 → 选择 Centli',
                      );
                    },
                  ),
                  const Divider(height: 1),
                  _tile(
                    context,
                    icon: CentliChromeIconData.fx,
                    title: '汇率',
                    subtitle: '手动 + 远程日频；折算为本位币',
                    onTap: () => context.push('/me/fx'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: CentliSpacing.section),
            _sectionHeader(context, '备份'),
            CentliSoftCard(
              child: Column(
                children: [
                  _tile(
                    context,
                    icon: CentliChromeIconData.cloud,
                    title: '备份设置',
                    subtitle: '目录 · 频率 · 立即备份',
                    onTap: () => context.push('/me/backup'),
                  ),
                  const Divider(height: 1),
                  _tile(
                    context,
                    icon: CentliChromeIconData.export,
                    title: '导出',
                    subtitle: '手动 JSON / Excel 分享',
                    onTap: () => context.push('/me/export'),
                  ),
                  const Divider(height: 1),
                  _tile(
                    context,
                    icon: CentliChromeIconData.import,
                    title: '导入',
                    subtitle: '从 JSON 还原',
                    onTap: () => context.push('/me/import'),
                  ),
                  const Divider(height: 1),
                  _tile(
                    context,
                    icon: CentliChromeIconData.trash,
                    title: '回收站',
                    subtitle: '恢复已删除流水',
                    onTap: () => context.push('/me/recycle'),
                  ),
                  const Divider(height: 1),
                  _tile(
                    context,
                    icon: CentliChromeIconData.history,
                    title: '已忽略通知',
                    subtitle: '查看 / 恢复待确认',
                    onTap: () => context.push('/home/pending?tab=ignored'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: CentliSpacing.section),
            _sectionHeader(context, '关于'),
            CentliSoftCard(
              child: Column(
                children: [
                  FutureBuilder<String>(
                    future: loadDisplayAppVersion(),
                    builder: (context, snap) {
                      final v = snap.data ?? '…';
                      return _tile(
                        context,
                        icon: CentliChromeIconData.info,
                        title: '关于 Centli',
                        subtitle: '版本 $v',
                        onTap: () => context.push('/me/about'),
                      );
                    },
                  ),
                  const Divider(height: 1),
                  const AppUpdateTile(),
                  const Divider(height: 1),
                  _tile(
                    context,
                    icon: CentliChromeIconData.spark,
                    title: '重新查看引导',
                    subtitle: '记账本 → 资产账户 → 开自动记账',
                    onTap: () async {
                      await ref
                          .read(databaseProvider)
                          .setSetting('onboarding_done', 'false');
                      ref.invalidate(onboardingDoneProvider);
                      await ref.read(onboardingDoneProvider.future);
                      if (context.mounted) context.go('/onboarding');
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context, {
    required CentliChromeIconData icon,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
    bool threeLine = false,
  }) {
    return ListTile(
      leading: CentliChromeIcon(icon),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: const CentliChromeIcon(CentliChromeIconData.chevRight),
      isThreeLine: threeLine,
      onTap: onTap,
    );
  }
}

/// 「我的」顶部 2×2 常用入口：自动记账（带开关）/ 预算 / 周期记账 / AI 增强。
class _QuickTiles extends ConsumerStatefulWidget {
  const _QuickTiles();

  @override
  ConsumerState<_QuickTiles> createState() => _QuickTilesState();
}

class _QuickTilesState extends ConsumerState<_QuickTiles>
    with WidgetsBindingObserver {
  bool? _autoOn;
  bool _changingAuto = false;
  bool _openingAuto = false;
  int _autoRead = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refreshAuto());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refreshAuto());
  }

  Future<void> _refreshAuto() async {
    if (!NotificationCaptureStub.supported || _changingAuto) return;
    final request = ++_autoRead;
    try {
      final enabled = await NotificationCaptureStub.isAutoCaptureEnabled()
          .timeout(const Duration(seconds: 4));
      if (mounted && request == _autoRead && _autoOn != enabled) {
        setState(() => _autoOn = enabled);
      }
    } catch (_) {
      if (mounted && request == _autoRead) setState(() => _autoOn = null);
    }
  }

  Future<void> _openAuto() async {
    if (_openingAuto) return;
    _openingAuto = true;
    try {
      await context.push('/me/auto');
      if (mounted) await _refreshAuto();
    } finally {
      _openingAuto = false;
    }
  }

  Future<void> _toggleAuto(bool wantOn) async {
    if (_changingAuto || _openingAuto || !NotificationCaptureStub.supported) {
      return;
    }
    ++_autoRead;
    setState(() => _changingAuto = true);
    try {
      // Check system authorization before enabling from the shortcut; details
      // such as granting access or recovering a connection live on /me/auto.
      if (wantOn &&
          !await NotificationCaptureStub.isPermissionGranted().timeout(
            const Duration(seconds: 4),
          )) {
        if (mounted) await _openAuto();
        return;
      }
      await NotificationCaptureStub.setAutoCaptureEnabled(wantOn)
          .timeout(const Duration(seconds: 4));
      final enabled = await NotificationCaptureStub.isAutoCaptureEnabled()
          .timeout(const Duration(seconds: 4));
      if (!mounted) return;
      setState(() => _autoOn = enabled);
      await ref
          .read(databaseProvider)
          .setSetting('auto_capture_enabled', '$enabled');
      if (!mounted) return;
      showGlassSnackBar(
        context,
        enabled != wantOn
            ? '开关未能更新，请在自动记账里检查。'
            : (enabled ? '自动记账开关已开启' : '自动记账已关闭'),
      );
    } catch (_) {
      if (mounted) showGlassSnackBar(context, '开关未能更新，请稍后重试。');
    } finally {
      if (mounted) {
        setState(() => _changingAuto = false);
        unawaited(_refreshAuto());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final supported = NotificationCaptureStub.supported;
    final tiles = [
      _QuickTile(
        key: const Key('me_tile_auto'),
        icon: CentliChromeIconData.bell,
        colors: const [CentliTheme.brandGreen, CentliTheme.brandSea],
        title: '自动记账',
        subtitle: !supported
            ? '仅 Android'
            : switch (_autoOn) {
                null => '查看连接状态',
                true => '开关已开启',
                false => '已关闭',
              },
        onTap: _openAuto,
        trailing: !supported
            ? null
            : Tooltip(
                message: '启用自动记账',
                child: Switch(
                  key: const Key('me_tile_auto_switch'),
                  value: _autoOn ?? false,
                  onChanged: _changingAuto || _autoOn == null
                      ? null
                      : _toggleAuto,
                ),
              ),
      ),
      _QuickTile(
        key: const Key('me_tile_budget'),
        icon: CentliChromeIconData.pie,
        colors: const [CentliTheme.brandSea, CentliTheme.brandBlue],
        title: '预算',
        subtitle: '月度 · 分类',
        onTap: () => context.push('/me/budget'),
      ),
      _QuickTile(
        key: const Key('me_tile_recurring'),
        icon: CentliChromeIconData.repeat,
        colors: const [CentliTheme.brandBlue, CentliTheme.brandIndigo],
        title: '周期记账',
        subtitle: '工资 / 房租到点补记',
        onTap: () => context.push('/me/recurring'),
      ),
      _QuickTile(
        key: const Key('me_tile_ai'),
        icon: CentliChromeIconData.spark,
        colors: const [CentliTheme.brandIndigo, CentliTheme.brandPrimary],
        title: 'AI 增强',
        subtitle: '识别 · 智能填单',
        onTap: () => context.push('/me/smart-fill'),
      ),
    ];
    return Column(
      children: [
        for (var row = 0; row < 2; row++) ...[
          if (row > 0) const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: tiles[row * 2]),
                const SizedBox(width: 10),
                Expanded(child: tiles[row * 2 + 1]),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({
    super.key,
    required this.icon,
    required this.colors,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
  });

  final CentliChromeIconData icon;
  final List<Color> colors;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CentliSoftCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: colors,
                  ),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: CentliChromeIcon(icon, size: 20, color: Colors.white),
              ),
              const Spacer(),
              ?trailing,
            ],
          ),
          const SizedBox(height: 10),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

String _themeLabel(WidgetRef ref) {
  final mode = ref.watch(themeModeProvider).valueOrNull ?? ThemeMode.system;
  switch (mode) {
    case ThemeMode.light:
      return '浅色';
    case ThemeMode.dark:
      return '深色';
    case ThemeMode.system:
      return '跟随系统';
  }
}

Future<void> _pickTheme(BuildContext context, WidgetRef ref) async {
  final cur = ref.read(themeModeProvider).valueOrNull ?? ThemeMode.system;
  final picked = await showGlassMenu<ThemeMode>(
    context: context,
    anchorContext: context,
    alignEnd: true,
    items: [
      CentliMenuItem(
        value: ThemeMode.system,
        label: '跟随系统',
        selected: cur == ThemeMode.system,
      ),
      CentliMenuItem(
        value: ThemeMode.light,
        label: '浅色',
        selected: cur == ThemeMode.light,
      ),
      CentliMenuItem(
        value: ThemeMode.dark,
        label: '深色',
        selected: cur == ThemeMode.dark,
      ),
    ],
  );
  if (picked == null) return;
  final key = switch (picked) {
    ThemeMode.light => 'light',
    ThemeMode.dark => 'dark',
    ThemeMode.system => 'system',
  };
  await ref.read(databaseProvider).setSetting('theme_mode', key);
}

Future<void> showLedgerEditor(
  BuildContext context,
  WidgetRef ref, {
  required Ledger ledger,
}) async {
  final nameCtrl = TextEditingController(text: ledger.name);
  var base = ledger.baseCurrency;
  if (!supportedCurrencies.contains(base)) {
    base = 'CNY';
  }

  final saved = await showGlassDialog<bool>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setLocal) {
          return CentliGlassDialog(
            title: const Text('记账本设置'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: '记账本名称',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(14)),
                      ),
                    ),
                  ),
                  const SizedBox(height: CentliSpacing.section),
                  CentliGlassDropdownField<String>(
                    labelText: '本位币',
                    helperText: '影响首页/统计/资产汇总币种；外币按汇率折算',
                    valueText: currencyLabel(base),
                    items: [
                      for (final c in supportedCurrencies)
                        CentliMenuItem(
                          value: c,
                          label: currencyLabel(c),
                          selected: c == base,
                        ),
                    ],
                    onSelected: (v) => setLocal(() => base = v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('确定'),
              ),
            ],
          );
        },
      );
    },
  );

  if (saved != true) {
    nameCtrl.dispose();
    return;
  }

  final name = nameCtrl.text.trim();
  nameCtrl.dispose();
  if (name.isEmpty) {
    if (context.mounted) {
      showGlassSnackBar(context, '请输入记账本名称');
    }
    return;
  }

  await ref
      .read(databaseProvider)
      .updateLedger(id: ledger.id, name: name, baseCurrency: base);
}
