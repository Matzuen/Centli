import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../data/db/centli_database.dart';
import '../../data/db/database_provider.dart';
import '../icons/centli_chrome_icon.dart';
import 'glass.dart';

final ledgerSwitcherLedgersProvider = StreamProvider<List<Ledger>>((ref) {
  return ref.watch(databaseProvider).watchAllLedgers();
});

const _manageValue = '__manage_ledgers__';

/// 切到 [id] 账本；各选项卡都订阅 [currentLedgerProvider]，会一起刷新。
Future<void> switchCurrentLedger(WidgetRef ref, String id) async {
  await ref.read(databaseProvider).setCurrentLedgerId(id);
  ref.invalidate(currentLedgerProvider);
}

/// 弹出账本菜单：全部未归档账本 + 「管理记账本」。
Future<void> showLedgerSwitcherMenu(
  BuildContext context,
  WidgetRef ref, {
  required BuildContext anchorContext,
  bool alignEnd = false,
}) async {
  final current = ref.read(currentLedgerProvider).valueOrNull;
  final ledgers =
      ref.read(ledgerSwitcherLedgersProvider).valueOrNull ?? const <Ledger>[];
  final picked = await showGlassMenu<String>(
    context: context,
    anchorContext: anchorContext,
    alignEnd: alignEnd,
    maxWidth: 260,
    items: [
      for (final l in ledgers)
        CentliMenuItem(
          value: l.id,
          label: l.name,
          chromeIcon: CentliChromeIconData.book,
          selected: l.id == current?.id,
        ),
      const CentliMenuItem(
        value: _manageValue,
        label: '管理记账本',
        chromeIcon: CentliChromeIconData.filter,
      ),
    ],
  );
  if (picked == null || !context.mounted) return;
  if (picked == _manageValue) {
    context.push('/me/ledgers');
    return;
  }
  if (picked == current?.id) return;
  await switchCurrentLedger(ref, picked);
}

/// 页头里的账本切换入口。
///
/// [CentliLedgerSwitcher.title] 用作页面大标题（首页）；
/// [CentliLedgerSwitcher.pill] 是紧凑胶囊，跟在统计 / 资产 / 我的标题旁。
class CentliLedgerSwitcher extends ConsumerWidget {
  const CentliLedgerSwitcher.title({super.key}) : _pill = false;

  const CentliLedgerSwitcher.pill({super.key}) : _pill = true;

  final bool _pill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 预热列表，点开菜单时无需等待。
    ref.watch(ledgerSwitcherLedgersProvider);
    final ledger = ref.watch(currentLedgerProvider).valueOrNull;
    final name = ledger?.name ?? '记账本';
    final scheme = Theme.of(context).colorScheme;

    return Builder(
      builder: (anchorCtx) {
        void open() => showLedgerSwitcherMenu(
              context,
              ref,
              anchorContext: anchorCtx,
            );
        if (!_pill) {
          return Tooltip(
            message: '切换记账本',
            child: InkWell(
              key: const Key('ledger_switcher'),
              borderRadius: BorderRadius.circular(8),
              onTap: open,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    const SizedBox(width: 2),
                    CentliChromeIcon(
                      CentliChromeIconData.chevDown,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        return Tooltip(
          message: '切换记账本',
          child: Material(
            color: CentliTheme.brandPrimary.withValues(alpha: 0.10),
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const Key('ledger_switcher'),
              onTap: open,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CentliChromeIcon(
                      CentliChromeIconData.book,
                      size: 15,
                      color: CentliTheme.brandPrimary,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              color: CentliTheme.brandPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    const CentliChromeIcon(
                      CentliChromeIconData.chevDown,
                      size: 16,
                      color: CentliTheme.brandPrimary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
