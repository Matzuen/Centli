import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/db/database_provider.dart';
import '../features/ledger/bookkeeping_sheet.dart' deferred as bookkeeping;
import '../features/ledger/quick_bookkeeping_sheet.dart' deferred as quick_bk;
import 'theme.dart';
import '../core/icons/centli_chrome_icon.dart';
import '../core/widgets/glass.dart';

/// Flat shell: 首页 / 统计 / 记一笔 pill / 资产 / 我的
/// 中央「+ 记一笔」短按手记 sheet、长按快记；非 NavigationBar 假 Tab 图标。
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  static final _entryOpen = Expando<bool>();

  static Future<void> openBookkeeping(BuildContext context) =>
      _openEntry(context, quick: false);

  static Future<void> openQuickBookkeeping(BuildContext context) =>
      _openEntry(context, quick: true);

  static Future<void> _openEntry(
    BuildContext context, {
    required bool quick,
  }) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    if (_entryOpen[navigator] == true) return;
    _entryOpen[navigator] = true;
    try {
      if (quick) {
        await quick_bk.loadLibrary();
        if (context.mounted) await quick_bk.showQuickBookkeepingSheet(context);
      } else {
        await bookkeeping.loadLibrary();
        if (context.mounted) await bookkeeping.showBookkeepingSheet(context);
      }
    } finally {
      _entryOpen[navigator] = null;
    }
  }

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  DateTime? _lastBackAt;

  void _onRootBack() {
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
      return;
    }
    final now = DateTime.now();
    if (_lastBackAt != null &&
        now.difference(_lastBackAt!) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBackAt = now;
    showGlassSnackBar(
      context,
      '再按一次退出应用',
      tone: GlassSnackTone.warning,
      duration: const Duration(seconds: 2),
    );
  }

  void _goBranch(int branchIndex) {
    widget.navigationShell.goBranch(
      branchIndex,
      initialLocation: branchIndex == widget.navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    final ledgerAsync = ref.watch(currentLedgerProvider);
    final ledgerId = ledgerAsync.valueOrNull?.id;
    final pendingCount = ledgerId == null
        ? 0
        : (ref.watch(pendingCountProvider(ledgerId)).valueOrNull ?? 0);
    // Branch 2 is the placeholder for 记一笔; keep prior tab highlighted while sheet is open.
    final rawIndex = navigationShell.currentIndex;
    final selectedBranch = rawIndex == 2 ? 0 : rawIndex;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _onRootBack();
      },
      child: CentliGradientScaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: CentliSpacing.tabMaxWidth,
            ),
            child: navigationShell,
          ),
        ),
        bottomNavigationBar: keyboardOpen
            ? null
            : _CentliMainBar(
                selectedBranch: selectedBranch,
                pendingCount: pendingCount,
                onBranch: _goBranch,
                onBookkeeping: () => AppShell.openBookkeeping(context),
                onBookkeepingLongPress: () =>
                    AppShell.openQuickBookkeeping(context),
              ),
      ),
    );
  }
}

/// 五槽底栏：首页 · 统计 · 记一笔 pill · 资产 · 我的（路由分支仍为 0/1/2占位/3/4）。
class _CentliMainBar extends StatelessWidget {
  const _CentliMainBar({
    required this.selectedBranch,
    required this.pendingCount,
    required this.onBranch,
    required this.onBookkeeping,
    required this.onBookkeepingLongPress,
  });

  final int selectedBranch;
  final int pendingCount;
  final ValueChanged<int> onBranch;
  final VoidCallback onBookkeeping;
  final VoidCallback onBookkeepingLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final height = 50 + MediaQuery.textScalerOf(context).scale(12);

    return Material(
      key: const Key('centli_main_bar'),
      color: theme.colorScheme.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(6, 0, 6, 4),
          child: Align(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: CentliSpacing.tabMaxWidth,
              ),
              child: SizedBox(
                height: height,
                child: Row(
                  children: [
                    _TabItem(
                      icon: CentliChromeIconData.home,
                      label: '首页',
                      selected: selectedBranch == 0,
                      onTap: () => onBranch(0),
                      badge: pendingCount,
                    ),
                    _TabItem(
                      icon: CentliChromeIconData.stats,
                      label: '统计',
                      selected: selectedBranch == 1,
                      onTap: () => onBranch(1),
                    ),
                    Expanded(
                      flex: 2,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 152),
                          child: _BookkeepingPill(
                            onTap: onBookkeeping,
                            onLongPress: onBookkeepingLongPress,
                          ),
                        ),
                      ),
                    ),
                    _TabItem(
                      icon: CentliChromeIconData.wallet,
                      label: '资产',
                      selected: selectedBranch == 3,
                      onTap: () => onBranch(3),
                    ),
                    _TabItem(
                      icon: CentliChromeIconData.me,
                      label: '我的',
                      selected: selectedBranch == 4,
                      onTap: () => onBranch(4),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BookkeepingPill extends StatelessWidget {
  const _BookkeepingPill({required this.onTap, required this.onLongPress});

  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      hint: '长按打开快速记账',
      button: true,
      child: Material(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('centli_bookkeeping_entry'),
          onTap: onTap,
          onLongPress: onLongPress,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CentliChromeIcon(
                        CentliChromeIconData.plus,
                        size: 20,
                        color: scheme.onPrimary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '记一笔',
                        style: TextStyle(
                          color: scheme.onPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge = 0,
  });

  final CentliChromeIconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected
        ? scheme.onPrimaryContainer
        : scheme.onSurfaceVariant;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        label: badge > 0 ? '$label，$badge 笔待确认' : label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: ExcludeSemantics(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: selected
                        ? scheme.primaryContainer
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 2,
                    ),
                    child: Badge(
                      isLabelVisible: badge > 0,
                      child: CentliChromeIcon(icon, size: 22, color: color),
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.15,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
