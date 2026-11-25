import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/constants/pref_keys.dart';
import '../settings/budget_warn_service.dart';
import '../../core/widgets/centli_error_state.dart';
import '../../core/utils/date_range.dart';
import '../../core/widgets/date_range_control.dart';
import '../../core/widgets/txn_grouped_list.dart';
import '../../core/widgets/centli_trend_chart.dart';
import '../../core/utils/money.dart';
import '../../core/utils/fx.dart';
import '../../data/db/centli_database.dart';
import '../../data/db/database_provider.dart';
import '../capture/capture_intake_actions.dart';
import '../ledger/bookkeeping_sheet.dart';
import '../security/app_lock_controller.dart';
import '../../platform/notifications/notification_listener_stub.dart';
import '../../platform/notifications/notification_parse.dart';
import '../../platform/notifications/noti_template_store.dart';
import '../pending/pending_confirm_sheet.dart';
import '../pending/quick_exclude_filter.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/ledger_switcher.dart';

/// 首页轮播：只收「解析成功、可直接确认」的待入账。
final _homePendingOkProvider =
    StreamProvider.family<List<PendingCapture>, String>((ref, ledgerId) {
      ref.watch(pendingExternalWriteTickProvider);
      return ref.watch(databaseProvider).watchPendingOkCaptures(ledgerId);
    });

/// 解析失败条数：首页用条幅入口，不和可确认项混在同一轮播里。
final _homeParseFailedCountProvider = StreamProvider.family<int, String>((
  ref,
  ledgerId,
) {
  ref.watch(pendingExternalWriteTickProvider);
  return ref
      .watch(databaseProvider)
      .watchParseFailedCaptures(ledgerId)
      .map((rows) => rows.length);
});

final _homeMonthBudgetsProvider = StreamProvider.family<List<Budget>, String>((
  ref,
  ledgerId,
) {
  return ref
      .watch(databaseProvider)
      .watchBudgetsForMonth(ledgerId, budgetYearMonth());
});

final _homeBudgetProgressProvider =
    FutureProvider.family<
      MonthBudgetProgress,
      ({String ledgerId, String base})
    >((ref, args) async {
      await ref.watch(fxBookProvider.future);
      await ref.watch(txnWriteSignalProvider(args.ledgerId).future);
      await ref.watch(_homeMonthBudgetsProvider(args.ledgerId).future);
      return ref
          .watch(databaseProvider)
          .monthBudgetProgress(args.ledgerId, budgetYearMonth(), args.base);
    });

final homeRangeProvider = StateProvider<DateRangeWindow>((ref) {
  return DateRangeWindow.lastDays(days: 30);
});

/// 首页预算条开关（跟随 app_settings 流，设置页改完即生效）。
final homeShowBudgetCardProvider = StreamProvider<bool>((ref) {
  return ref
      .watch(databaseProvider)
      .watchSetting(PrefKeys.homeShowBudgetCard)
      .map(prefBool);
});

final _rangeBaseProvider =
    FutureProvider.family<
      BaseRangeSummary,
      ({String ledgerId, String key, int startMs, int endMs, String base})
    >((ref, args) async {
      // Signal only — list may be truncated; always re-query untruncated.
      await ref.watch(txnWriteSignalProvider(args.ledgerId).future);
      await ref.watch(fxBookProvider.future);
      final db = ref.watch(databaseProvider);
      return db.rangeSummaryInBase(
        args.ledgerId,
        args.startMs,
        args.endMs,
        args.base,
      );
    });

final _rangeTxProvider =
    StreamProvider.family<
      List<Transaction>,
      ({String ledgerId, String key, int startMs, int endMs})
    >((ref, args) {
      // Native 悬浮窗入账不经 Drift；必须听外部 tick，否则流水列表不刷新。
      ref.watch(pendingExternalWriteTickProvider);
      final db = ref.watch(databaseProvider);
      return db.watchTransactionsInRange(
        args.ledgerId,
        args.startMs,
        args.endMs,
        limit: 0, // 概览列出选中区间全部流水
      );
    });

final _netWorthHomeProvider =
    FutureProvider.family<BaseNetWorth, ({String ledgerId, String base})>((
      ref,
      args,
    ) async {
      await ref.watch(txnWriteSignalProvider(args.ledgerId).future);
      // Opening balance lives on accounts — refresh when accounts change.
      await ref.watch(_homeAccountsProvider(args.ledgerId).future);
      await ref.watch(fxBookProvider.future);
      return ref
          .read(databaseProvider)
          .netWorthInBase(args.ledgerId, args.base);
    });

/// All-time income / expense in base currency (总收入 / 总支出).
final _lifetimeTotalsProvider =
    FutureProvider.family<
      ({int incomeMinor, int expenseMinor}),
      ({String ledgerId, String base})
    >((ref, args) async {
      await ref.watch(txnWriteSignalProvider(args.ledgerId).future);
      await ref.watch(fxBookProvider.future);
      return ref
          .read(databaseProvider)
          .lifetimeTotalsInBase(args.ledgerId, args.base);
    });

final _homeAccountsProvider = StreamProvider.family<List<Account>, String>((
  ref,
  ledgerId,
) {
  return ref.watch(databaseProvider).watchActiveAccounts(ledgerId);
});

final _homeBalancesProvider = StreamProvider.family<Map<String, int>, String>((
  ref,
  ledgerId,
) {
  ref.watch(pendingExternalWriteTickProvider);
  return ref.watch(databaseProvider).watchAccountBalances(ledgerId);
});

final _dailyExpenseProvider =
    FutureProvider.family<
      List<({DateTime dayLocal, int totalMinor})>,
      ({String ledgerId, String key, int startMs, int endMs, String base})
    >((ref, args) async {
      await ref.watch(txnWriteSignalProvider(args.ledgerId).future);
      await ref.watch(fxBookProvider.future);
      return ref
          .read(databaseProvider)
          .dailySeriesInBase(
            args.ledgerId,
            args.startMs,
            args.endMs,
            kind: 'out',
            baseCurrency: args.base,
          );
    });

final _dailyIncomeProvider =
    FutureProvider.family<
      List<({DateTime dayLocal, int totalMinor})>,
      ({String ledgerId, String key, int startMs, int endMs, String base})
    >((ref, args) async {
      await ref.watch(txnWriteSignalProvider(args.ledgerId).future);
      await ref.watch(fxBookProvider.future);
      return ref
          .read(databaseProvider)
          .dailySeriesInBase(
            args.ledgerId,
            args.startMs,
            args.endMs,
            kind: 'in',
            baseCurrency: args.base,
          );
    });

/// Test aliases (same instances as private providers above).
/// Test-only public aliases for private providers (B1 refresh tests).
@visibleForTesting
final homeRangeBaseProvider = _rangeBaseProvider;
@visibleForTesting
final homeNetWorthProvider = _netWorthHomeProvider;
@visibleForTesting
final homeDailyExpenseProvider = _dailyExpenseProvider;
@visibleForTesting
final homeDailyIncomeProvider = _dailyIncomeProvider;

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  /// 0 = 概览, 1 = 日历
  int _mode = 0;
  DateTime? _calendarDay;

  /// 流水筛选：all / out / in / transfer。
  String _txnFilter = 'all';

  /// Local month for calendar grid; independent of [homeRangeProvider].
  DateTime? _calendarMonth;

  final _selectedTxnIds = <String>{};
  var _selectingTxns = false;

  void _exitTxnSelect() {
    setState(() {
      _selectingTxns = false;
      _selectedTxnIds.clear();
    });
  }

  void _toggleTxnSelect(String id) {
    setState(() {
      if (_selectedTxnIds.contains(id)) {
        _selectedTxnIds.remove(id);
        if (_selectedTxnIds.isEmpty) _selectingTxns = false;
      } else {
        _selectedTxnIds.add(id);
        _selectingTxns = true;
      }
    });
  }

  void _enterTxnSelect(String id) {
    setState(() {
      _selectingTxns = true;
      _selectedTxnIds.add(id);
    });
  }

  void _selectAllTxns(List<Transaction> items) {
    setState(() {
      _selectingTxns = true;
      _selectedTxnIds
        ..clear()
        ..addAll(items.map((t) => t.id));
    });
  }

  Future<void> _batchSoftDeleteTxns() async {
    final ids = _selectedTxnIds.toList();
    if (ids.isEmpty) return;
    final ok = await showGlassConfirmDialog(
      context: context,
      title: '删除账单',
      content: '确定删除选中的 ${ids.length} 笔账单？可在「回收站」恢复。',
      confirmLabel: '删除',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final db = ref.read(databaseProvider);
    final n = await db.softDeleteTransactions(ids);
    if (!mounted) return;
    _exitTxnSelect();
    showGlassUndoSnackBar(
      context,
      message: n == 1 ? '已删除' : '已删除 $n 笔',
      onUndo: () {
        db.undeleteTransactions(ids);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ledgerAsync = ref.watch(currentLedgerProvider);
    final hide = ref.watch(hideAmountProvider);
    final lockOn = ref.watch(appLockEnabledProvider).valueOrNull ?? false;
    final range = ref.watch(homeRangeProvider);
    final scheme = Theme.of(context).colorScheme;

    final homeLedger = ledgerAsync.valueOrNull;
    if (homeLedger != null) {
      final warnLedgerId = homeLedger.id;
      final warnBase = homeLedger.baseCurrency;
      ref.listen<AsyncValue<MonthBudgetProgress>>(
        _homeBudgetProgressProvider((ledgerId: warnLedgerId, base: warnBase)),
        (prev, next) {
          final p = next.valueOrNull;
          if (p == null) return;
          unawaited(
            BudgetWarnService(db: ref.read(databaseProvider))
                .evaluate(ledgerId: warnLedgerId, progress: p),
          );
        },
      );
    }

    return PopScope(
      canPop: !_selectingTxns,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selectingTxns) _exitTxnSelect();
      },
      child: CentliGradientScaffold(
        body: SafeArea(
          bottom: false,
          child: ledgerAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => CentliErrorState(error: e, compact: true),
            data: (ledger) {
              if (ledger == null) {
                return const Center(child: Text('尚未初始化记账本'));
              }
              final ledgerId = ledger.id;
              final base = ledger.baseCurrency;
              final args = (
                ledgerId: ledgerId,
                key: range.key,
                startMs: range.startMs,
                endMs: range.endMs,
              );
              final baseArgs = (
                ledgerId: ledgerId,
                key: range.key,
                startMs: range.startMs,
                endMs: range.endMs,
                base: base,
              );
              final recent = ref.watch(_rangeTxProvider(args));
              final nw = ref.watch(
                _netWorthHomeProvider((ledgerId: ledgerId, base: base)),
              );
              final homeAccounts =
                  ref.watch(_homeAccountsProvider(ledgerId)).valueOrNull ??
                  const <Account>[];
              final homeBalances =
                  ref.watch(_homeBalancesProvider(ledgerId)).valueOrNull ??
                  const <String, int>{};
              final fxBook = ref.watch(fxBookProvider).valueOrNull;
              final alSplit = fxBook == null
                  ? null
                  : assetLiabilityInBase(
                      accounts: [
                        for (final a in homeAccounts)
                          (
                            currency: a.currency,
                            balanceMinor:
                                homeBalances[a.id] ?? a.openingBalanceMinor,
                          ),
                      ],
                      book: fxBook,
                      baseCurrency: base,
                      onDay: FxBook.todayLocal(),
                    );
              final expenseSeries = ref.watch(_dailyExpenseProvider(baseArgs));
              final incomeSeries = ref.watch(_dailyIncomeProvider(baseArgs));
              final nowLocal = DateTime.now();
              final calMonth =
                  _calendarMonth ?? DateTime(nowLocal.year, nowLocal.month);
              final calRange = DateRangeWindow.forMonth(
                calMonth.year,
                calMonth.month,
              );
              final calArgs = (
                ledgerId: ledgerId,
                key: calRange.key,
                startMs: calRange.startMs,
                endMs: calRange.endMs,
              );
              final calBaseArgs = (
                ledgerId: ledgerId,
                key: calRange.key,
                startMs: calRange.startMs,
                endMs: calRange.endMs,
                base: base,
              );
              // 概览模式不订阅日历月的流水，避免和所选区间各扫一遍。
              final calExpenseSeries = _mode == 1
                  ? ref.watch(_dailyExpenseProvider(calBaseArgs))
                  : AsyncValue<
                      List<({DateTime dayLocal, int totalMinor})>
                    >.data(const []);
              final calIncomeSeries = _mode == 1
                  ? ref.watch(_dailyIncomeProvider(calBaseArgs))
                  : AsyncValue<
                      List<({DateTime dayLocal, int totalMinor})>
                    >.data(const []);
              final calRecent = _mode == 1
                  ? ref.watch(_rangeTxProvider(calArgs))
                  : const AsyncValue<List<Transaction>>.data([]);
              final lifetime = ref.watch(
                _lifetimeTotalsProvider((ledgerId: ledgerId, base: base)),
              );
              final nowMonth = DateRangeWindow.forMonth(
                nowLocal.year,
                nowLocal.month,
              );
              final monthSummary = ref.watch(
                _rangeBaseProvider((
                  ledgerId: ledgerId,
                  key: nowMonth.key,
                  startMs: nowMonth.startMs,
                  endMs: nowMonth.endMs,
                  base: base,
                )),
              );

              // 待确认 / 解析失败：都为 0 时整块（含间距）不渲染，
              // 保证概览卡→图表与图表→账单的间距完全一致。
              final pendingOk =
                  ref.watch(_homePendingOkProvider(ledgerId)).valueOrNull ??
                  const <PendingCapture>[];
              final parseFailedCount =
                  ref
                      .watch(_homeParseFailedCountProvider(ledgerId))
                      .valueOrNull ??
                  0;
              final pendingCount =
                  ref.watch(pendingCountProvider(ledgerId)).valueOrNull ?? 0;
              final budgetProgress = ref.watch(
                _homeBudgetProgressProvider((ledgerId: ledgerId, base: base)),
              );
              final showBudget =
                  ref.watch(homeShowBudgetCardProvider).valueOrNull ?? true;
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                    child: Row(
                      children: [
                        const Flexible(child: CentliLedgerSwitcher.title()),
                        const Spacer(),
                        IconButton(
                          key: const Key('home_pending_entry'),
                          tooltip: pendingCount > 0
                              ? '待确认 ($pendingCount)'
                              : '待确认',
                          onPressed: () =>
                              context.push('/home/pending?tab=pending'),
                          icon: Badge(
                            isLabelVisible: pendingCount > 0,
                            label: Text(
                              pendingCount > 99 ? '99+' : '$pendingCount',
                            ),
                            child: const Icon(Icons.pending_actions_outlined),
                          ),
                        ),
                        IconButton(
                          tooltip: '截图记账',
                          onPressed: () =>
                              importCaptureFromScreenshot(context, ref),
                          icon: const Icon(Icons.document_scanner_outlined),
                        ),
                        IconButton(
                          tooltip: '搜索账单',
                          onPressed: () => context.push('/home/search'),
                          icon: const Icon(Icons.search_rounded),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    // 底部留白收窄：净资产卡片稍微上移。
                    padding: const EdgeInsets.fromLTRB(
                      CentliSpacing.pageH,
                      CentliSpacing.item,
                      CentliSpacing.pageH,
                      CentliSpacing.dense,
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest.withValues(
                          alpha: 0.55,
                        ),
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _ModeTab(
                              label: '概览',
                              selected: _mode == 0,
                              onTap: () => setState(() {
                                _mode = 0;
                                _selectingTxns = false;
                                _selectedTxnIds.clear();
                              }),
                            ),
                          ),
                          Expanded(
                            child: _ModeTab(
                              label: '日历',
                              selected: _mode == 1,
                              onTap: () {
                                final now = DateTime.now();
                                setState(() {
                                  _mode = 1;
                                  _calendarDay = null;
                                  _calendarMonth ??= DateTime(
                                    now.year,
                                    now.month,
                                  );
                                  _selectingTxns = false;
                                  _selectedTxnIds.clear();
                                });
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: () async {
                        // 先推 Drift / tick，再 invalidate，否则 native 已写入的流水仍读旧快照。
                        notifyExternalSqliteWrite(
                          ref.read(databaseProvider),
                          ref.read(pendingExternalWriteTickProvider.notifier),
                        );
                        ref.invalidate(
                          _rangeTxProvider((
                            ledgerId: ledgerId,
                            key: range.key,
                            startMs: range.startMs,
                            endMs: range.endMs,
                          )),
                        );
                        ref.invalidate(_rangeBaseProvider(baseArgs));
                        ref.invalidate(_dailyExpenseProvider(baseArgs));
                        ref.invalidate(_dailyIncomeProvider(baseArgs));
                        ref.invalidate(currentLedgerProvider);
                        ref.invalidate(
                          _netWorthHomeProvider((
                            ledgerId: ledgerId,
                            base: base,
                          )),
                        );
                        ref.invalidate(
                          _lifetimeTotalsProvider((
                            ledgerId: ledgerId,
                            base: base,
                          )),
                        );
                        ref.invalidate(_homeBalancesProvider(ledgerId));
                        ref.invalidate(_homePendingOkProvider(ledgerId));
                        await Future<void>.delayed(
                          const Duration(milliseconds: 50),
                        );
                      },
                      child: ListView(
                        key: ValueKey(_mode),
                        padding: const EdgeInsets.fromLTRB(
                          CentliSpacing.pageH,
                          0,
                          CentliSpacing.pageH,
                          CentliSpacing.pageBottomNav,
                        ),
                        children: [
                          if (_mode == 0) ...[
                            _LedgerSummaryCard(
                              ledgerName: ledger.name,
                              base: base,
                              hide: hide,
                              // 不开资产锁就不显示眼睛：没东西可藏。
                              showAmountEye: lockOn,
                              onToggleAmountVisibility: () =>
                                  _toggleHomeAmountVisibility(
                                    context,
                                    ref,
                                    currentlyHidden: hide,
                                  ),
                              netWorth: nw,
                              assetLiability: alSplit,
                              lifetime: lifetime,
                              monthSummary: monthSummary,
                              budgetProgress: budgetProgress,
                              showBudgetCard: showBudget,
                            ),
                            const SizedBox(height: CentliSpacing.section),
                            Row(
                              children: [
                                for (final action in const [
                                  (
                                    type: 'out',
                                    label: '支出',
                                    icon: Icons.north_east_rounded,
                                  ),
                                  (
                                    type: 'in',
                                    label: '收入',
                                    icon: Icons.south_west_rounded,
                                  ),
                                  (
                                    type: 'transfer',
                                    label: '转账',
                                    icon: Icons.swap_horiz_rounded,
                                  ),
                                ]) ...[
                                  if (action.type != 'out')
                                    const SizedBox(width: 8),
                                  Expanded(
                                    child: SizedBox(
                                      height: 48,
                                      child: action.type == 'out'
                                          ? FilledButton.icon(
                                              onPressed: () =>
                                                  showBookkeepingSheet(
                                                    context,
                                                    initialType: action.type,
                                                  ),
                                              icon: Icon(action.icon, size: 18),
                                              label: Text(action.label),
                                            )
                                          : OutlinedButton.icon(
                                              onPressed: () =>
                                                  showBookkeepingSheet(
                                                    context,
                                                    initialType: action.type,
                                                  ),
                                              icon: Icon(action.icon, size: 18),
                                              label: Text(action.label),
                                            ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            // 待确认 / 解析失败都空时「间距 + 卡片」整体不出现，
                            // 概览卡到图表的距离才和图表到账单的一致。
                            if (pendingOk.isNotEmpty ||
                                parseFailedCount > 0) ...[
                              const SizedBox(
                                height: CentliSpacing.sectionLoose,
                              ),
                              _HomePendingSection(
                                okItems: pendingOk,
                                parseFailedCount: parseFailedCount,
                                hide: hide,
                              ),
                            ],
                            const SizedBox(height: CentliSpacing.sectionLoose),
                            _NetChangeChartCard(
                              ledgerId: ledgerId,
                              base: base,
                              hide: hide,
                              incomeSeries: incomeSeries,
                              expenseSeries: expenseSeries,
                              netWorth: nw,
                            ),
                            const SizedBox(height: CentliSpacing.sectionLoose),
                            // SoftCard 包住整块；区间保留内边距，流水行左右贴满卡片。
                            CentliSoftCard(
                              padding: EdgeInsets.zero,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      CentliSpacing.cardPad,
                                      CentliSpacing.cardPad,
                                      CentliSpacing.cardPad,
                                      CentliSpacing.dense,
                                    ),
                                    child: DateRangeControl(
                                      range: range,
                                      onChanged: (next) {
                                        ref
                                                .read(
                                                  homeRangeProvider.notifier,
                                                )
                                                .state =
                                            next;
                                      },
                                    ),
                                  ),
                                  _TxnTypeFilterBar(
                                    value: _txnFilter,
                                    onChanged: (v) => setState(() {
                                      _txnFilter = v;
                                      _selectingTxns = false;
                                      _selectedTxnIds.clear();
                                    }),
                                  ),
                                  recent.when(
                                    loading: () => const Padding(
                                      padding: EdgeInsets.all(
                                        CentliSpacing.cardPad,
                                      ),
                                      child: Center(
                                        child: CircularProgressIndicator(),
                                      ),
                                    ),
                                    error: (e, _) => Padding(
                                      padding: const EdgeInsets.all(
                                        CentliSpacing.cardPad,
                                      ),
                                      child: CentliErrorState(
                                        error: e,
                                        compact: true,
                                      ),
                                    ),
                                    data: (txns) {
                                      if (txns.isEmpty) {
                                        return Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            CentliSpacing.cardPad,
                                            CentliSpacing.item,
                                            CentliSpacing.cardPad,
                                            CentliSpacing.cardPad,
                                          ),
                                          child: Column(
                                            children: [
                                              Icon(
                                                Icons.receipt_long_outlined,
                                                size: 40,
                                                color: scheme.outline,
                                              ),
                                              const SizedBox(
                                                height: CentliSpacing.item,
                                              ),
                                              Text(
                                                '还没有流水',
                                                style: TextStyle(
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              const SizedBox(
                                                height: CentliSpacing.dense,
                                              ),
                                              Text(
                                                '支付优先开自动记账；现金或漏记用「记一笔」。',
                                                textAlign: TextAlign.center,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall
                                                    ?.copyWith(
                                                      color: scheme
                                                          .onSurfaceVariant,
                                                    ),
                                              ),
                                              const SizedBox(
                                                height: CentliSpacing.section,
                                              ),
                                              Wrap(
                                                alignment: WrapAlignment.center,
                                                spacing: 8,
                                                runSpacing: 8,
                                                children: [
                                                  FilledButton.tonal(
                                                    onPressed: () => context
                                                        .push('/me/auto'),
                                                    child: const Text('开自动记账'),
                                                  ),
                                                  FilledButton(
                                                    onPressed: () =>
                                                        showBookkeepingSheet(
                                                          context,
                                                        ),
                                                    child: const Text('记第一笔'),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        );
                                      }
                                      final shown = _txnFilter == 'all'
                                          ? txns
                                          : [
                                              for (final t in txns)
                                                if (t.type == _txnFilter) t,
                                            ];
                                      if (shown.isEmpty) {
                                        return Padding(
                                          padding: const EdgeInsets.all(
                                            CentliSpacing.cardPad,
                                          ),
                                          child: Text(
                                            '这段时间没有符合条件的账单',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        );
                                      }
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          TxnGroupedSection(
                                            txns: shown,
                                            hide: hide,
                                            selecting: _selectingTxns,
                                            selectedIds: _selectedTxnIds,
                                            onToggleSelect: _toggleTxnSelect,
                                            onEnterSelect: _enterTxnSelect,
                                          ),
                                          const SizedBox(
                                            height: CentliSpacing.dense,
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ] else ...[
                            _CalendarCard(
                              month: calMonth,
                              hide: hide,
                              base: base,
                              selectedDay: _calendarDay,
                              incomeSeries: calIncomeSeries,
                              expenseSeries: calExpenseSeries,
                              onMonthChanged: (m) {
                                setState(() {
                                  _calendarMonth = m;
                                  _calendarDay = null;
                                });
                              },
                              onSelectDay: (d) {
                                setState(() => _calendarDay = d);
                                _openCalendarDaySheet(
                                  day: d,
                                  hide: hide,
                                  base: base,
                                  monthTxns: calRecent,
                                );
                              },
                            ),
                            const SizedBox(height: CentliSpacing.section),
                            _DailyTrendCard(
                              month: calMonth,
                              base: base,
                              hide: hide,
                              expenseSeries: calExpenseSeries,
                              incomeSeries: calIncomeSeries,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (_selectingTxns)
                    Padding(
                      // 抬到底栏上方，不被玻璃 NavigationBar 盖住；盖住底栏区域也可接受
                      padding: const EdgeInsets.only(
                        bottom: CentliSpacing.pageBottomNav - 40,
                      ),
                      child: Material(
                        color: scheme.surface.withValues(alpha: 0.96),
                        elevation: 6,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(4, 6, 8, 6),
                          child: Row(
                            children: [
                              TextButton(
                                onPressed: _exitTxnSelect,
                                child: const Text('取消'),
                              ),
                              Expanded(
                                child: Text(
                                  '已选 ${_selectedTxnIds.length} 项',
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.titleSmall
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                              TextButton(
                                onPressed: () {
                                  final list =
                                      recent.valueOrNull ??
                                      const <Transaction>[];
                                  _selectAllTxns(list);
                                },
                                child: const Text('全选'),
                              ),
                              FilledButton(
                                style: centliDangerFilledStyle(context),
                                onPressed: _selectedTxnIds.isEmpty
                                    ? null
                                    : _batchSoftDeleteTxns,
                                child: const Text('删除'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _openCalendarDaySheet({
    required DateTime day,
    required bool hide,
    required String base,
    required AsyncValue<List<Transaction>> monthTxns,
  }) async {
    final dayTxns = _txnsOnLocalDay(monthTxns.valueOrNull ?? const [], day);
    await showGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) {
        final maxH = MediaQuery.sizeOf(sheetContext).height * 0.6;
        final scheme = Theme.of(sheetContext).colorScheme;
        var incomeMinor = 0;
        var expenseMinor = 0;
        for (final txn in dayTxns) {
          if (txn.type == 'in') {
            incomeMinor += txn.amountMinor;
          } else if (txn.type == 'out') {
            expenseMinor += txn.amountMinor;
          }
        }
        return SizedBox(
          height: maxH,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${day.month}月${day.day}日 · ${_weekdayCn(day)}',
                        style: Theme.of(sheetContext).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    IconButton(
                      tooltip: '补记',
                      onPressed: () async {
                        Navigator.pop(sheetContext);
                        final saved = await showBookkeepingSheet(
                          context,
                          initialHappenAt: day,
                        );
                        if (!mounted) return;
                        if (saved == true) {
                          await Future<void>.delayed(
                            const Duration(milliseconds: 80),
                          );
                          if (!mounted) return;
                          final ledger = ref
                              .read(currentLedgerProvider)
                              .valueOrNull;
                          if (ledger == null) return;
                          final nowLocal = DateTime.now();
                          final calMonth =
                              _calendarMonth ??
                              DateTime(nowLocal.year, nowLocal.month);
                          final calRange = DateRangeWindow.forMonth(
                            calMonth.year,
                            calMonth.month,
                          );
                          final fresh = await ref.read(
                            _rangeTxProvider((
                              ledgerId: ledger.id,
                              key: calRange.key,
                              startMs: calRange.startMs,
                              endMs: calRange.endMs,
                            )).future,
                          );
                          if (!mounted) return;
                          setState(() => _calendarDay = day);
                          await _openCalendarDaySheet(
                            day: day,
                            hide: hide,
                            base: base,
                            monthTxns: AsyncValue.data(fresh),
                          );
                        }
                      },
                      icon: Icon(Icons.add_circle, color: scheme.primary),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  '支出 ${formatMinor(base, expenseMinor, hide: hide)}'
                  ' · 收入 ${formatMinor(base, incomeMinor, hide: hide)}',
                  style: Theme.of(sheetContext).textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: dayTxns.isEmpty
                    ? CentliEmptyState(
                        icon: Icons.event_busy_outlined,
                        title: '这天没有记录',
                        message: '点右上角 + 补记这一天',
                        padding: const EdgeInsets.all(CentliSpacing.cardPad),
                      )
                    : SingleChildScrollView(
                        child: TxnGroupedSection(txns: dayTxns, hide: hide),
                      ),
              ),
            ],
          ),
        );
      },
    );
    if (mounted) setState(() => _calendarDay = null);
  }
}

String _weekdayCn(DateTime d) {
  const names = ['一', '二', '三', '四', '五', '六', '日'];
  return '周${names[d.weekday - 1]}';
}

List<Transaction> _txnsOnLocalDay(List<Transaction> txns, DateTime day) {
  return [
    for (final txn in txns)
      if (_isSameLocalDay(txn, day)) txn,
  ];
}

bool _isSameLocalDay(Transaction txn, DateTime day) {
  final local = DateTime.fromMillisecondsSinceEpoch(
    txn.happenAt,
    isUtc: true,
  ).toLocal();
  return local.year == day.year &&
      local.month == day.month &&
      local.day == day.day;
}

class _TxnTypeFilterBar extends StatelessWidget {
  const _TxnTypeFilterBar({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        CentliSpacing.cardPad,
        0,
        CentliSpacing.cardPad,
        CentliSpacing.item,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (type, label) in const [
              ('all', '全部'),
              ('out', '支出'),
              ('in', '收入'),
              ('transfer', '转账'),
            ]) ...[
              ChoiceChip(
                key: Key('home_txn_filter_$type'),
                label: Text(label),
                selected: value == type,
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onChanged(type),
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    );
  }
}

class _ModeTab extends StatelessWidget {
  const _ModeTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Selected pill must keep label contrast in dark mode (white + onSurface was unreadable).
    final bg = !selected
        ? Colors.transparent
        : (dark ? scheme.primaryContainer : Colors.white);
    final fg = !selected
        ? scheme.onSurfaceVariant
        : (dark ? scheme.onPrimaryContainer : scheme.onSurface);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _toggleHomeAmountVisibility(
  BuildContext context,
  WidgetRef ref, {
  required bool currentlyHidden,
}) async {
  // 只在资产锁开启时才会显示眼睛（见 showAmountEye），所以这里只有两种状态：
  // 隐藏中 → 验证后临时显示；显示中 → 直接收起，不需要验证。
  if (!currentlyHidden) {
    ref.read(amountsRevealedProvider.notifier).conceal();
    return;
  }
  final ok = await authenticateSensitiveAction(context, ref);
  if (ok) ref.read(amountsRevealedProvider.notifier).reveal();
}

/// 概览卡（对齐参考稿）：
///
/// ```
/// 记账本名                            👁
/// ¥9,862.9                    ▴ ¥3,822.03   ← 本月结余
/// ─────────────────────────────
/// 资产              │  负债
/// ¥9,888.16         │  ¥25.26
/// 月收入：¥…        │  月支出：¥…
/// 总收入：¥…        │  总支出：¥…
/// ```
class _LedgerSummaryCard extends StatelessWidget {
  const _LedgerSummaryCard({
    required this.ledgerName,
    required this.base,
    required this.hide,
    required this.showAmountEye,
    required this.onToggleAmountVisibility,
    required this.netWorth,
    required this.assetLiability,
    required this.lifetime,
    required this.monthSummary,
    required this.budgetProgress,
    this.showBudgetCard = true,
  });

  final String ledgerName;
  final String base;
  final bool hide;
  final bool showAmountEye;
  final VoidCallback onToggleAmountVisibility;
  final AsyncValue<BaseNetWorth> netWorth;
  final BaseAssetLiability? assetLiability;
  final AsyncValue<({int incomeMinor, int expenseMinor})> lifetime;
  final AsyncValue<BaseRangeSummary> monthSummary;
  final AsyncValue<MonthBudgetProgress> budgetProgress;
  final bool showBudgetCard;

  String _money(int minor) => formatMinor(base, minor, hide: hide);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final loading = netWorth.isLoading || monthSummary.isLoading;
    final failed = netWorth.hasError || monthSummary.hasError;
    final nw = netWorth.valueOrNull;
    final net = nw?.totalMinor ?? 0;
    final asset = assetLiability?.assetMinor ?? (net > 0 ? net : 0);
    final liability = assetLiability?.liabilityMinor ?? (net < 0 ? -net : 0);
    final month = monthSummary.valueOrNull;
    final life = lifetime.valueOrNull;
    final monthBalance = month == null
        ? null
        : (month.incomeMinor - month.expenseMinor);

    if (failed) {
      return CentliSoftCard(
        padding: const EdgeInsets.all(CentliSpacing.cardPad),
        child: CentliErrorState(
          error: netWorth.error ?? monthSummary.error,
          compact: true,
        ),
      );
    }
    if (loading && nw == null && month == null) {
      return CentliSoftCard(
        padding: const EdgeInsets.all(CentliSpacing.cardPad),
        child: SizedBox(
          height: 120,
          child: Center(
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: scheme.primary,
            ),
          ),
        ),
      );
    }

    const ink = Colors.white;
    final muted = Colors.white.withValues(alpha: 0.78);
    final hairline = Colors.white.withValues(alpha: 0.22);
    final titleStyle = theme.textTheme.bodyMedium?.copyWith(
      color: muted,
      fontWeight: FontWeight.w600,
    );
    final netStyle = theme.textTheme.headlineMedium?.copyWith(
      letterSpacing: -0.6,
      fontWeight: FontWeight.w800,
      color: ink,
    );
    final colTitle = theme.textTheme.bodyMedium?.copyWith(
      color: muted,
      fontWeight: FontWeight.w500,
    );
    final colAmount = theme.textTheme.titleLarge?.copyWith(
      fontWeight: FontWeight.w700,
      color: ink,
      letterSpacing: -0.3,
    );
    final subStyle = theme.textTheme.bodySmall?.copyWith(
      color: muted,
      fontSize: 11.5,
      height: 1.35,
    );

    Widget column({
      required String title,
      required String amount,
      required String monthLine,
      required String lifeLine,
      Color? amountColor,
    }) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: colTitle),
          const SizedBox(height: 4),
          Text(
            amount,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: amountColor == null
                ? colAmount
                : colAmount?.copyWith(color: amountColor),
          ),
          const SizedBox(height: CentliSpacing.item),
          Text(
            monthLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: subStyle,
          ),
          const SizedBox(height: 2),
          Text(
            lifeLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: subStyle,
          ),
        ],
      );
    }

    final balancePositive = (monthBalance ?? 0) >= 0;
    final balanceColor = balancePositive
        ? const Color(0xFFB9F5E6)
        : const Color(0xFFFFD0CC);

    return DecoratedBox(
      key: const Key('home_hero_card'),
      decoration: BoxDecoration(
        gradient: CentliTheme.heroGrad(context),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: CentliTheme.brandPrimary.withValues(alpha: 0.16),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(CentliSpacing.cardPad + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    ledgerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle,
                  ),
                ),
                if (showAmountEye)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    tooltip: hide ? '验证后显示金额' : '隐藏金额',
                    onPressed: onToggleAmountVisibility,
                    icon: Icon(
                      hide
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 20,
                      color: muted,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: CentliSpacing.dense),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    _money(net),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: netStyle,
                  ),
                ),
                if (monthBalance != null) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      '${balancePositive ? '▴' : '▾'} ${_money(monthBalance.abs())}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: balanceColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (nw != null && nw.hasUnconverted) ...[
              const SizedBox(height: CentliSpacing.item),
              Text(
                '未折算：${nw.unconvertedByCcy.entries.map((e) => '${e.key} ${formatMinor(e.key, e.value, hide: hide)}').join('、')}',
                style: subStyle,
              ),
            ],
            const SizedBox(height: CentliSpacing.section),
            Divider(
              height: 1,
              thickness: CentliTheme.cardDividerThickness,
              color: hairline,
            ),
            const SizedBox(height: CentliSpacing.section),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: column(
                      title: '资产',
                      amount: _money(asset),
                      monthLine:
                          '月收入：${month == null ? '—' : _money(month.incomeMinor)}',
                      lifeLine:
                          '总收入：${life == null ? '—' : _money(life.incomeMinor)}',
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: VerticalDivider(
                      width: 1,
                      thickness: CentliTheme.cardDividerThickness,
                      color: hairline,
                    ),
                  ),
                  Expanded(
                    child: column(
                      title: '负债',
                      amount: _money(liability),
                      monthLine:
                          '月支出：${month == null ? '—' : _money(month.expenseMinor)}',
                      lifeLine:
                          '总支出：${life == null ? '—' : _money(life.expenseMinor)}',
                    ),
                  ),
                ],
              ),
            ),
            if (showBudgetCard)
              _HomeBudgetStrip(
                progress: budgetProgress.valueOrNull,
                base: base,
                hide: hide,
              ),
          ],
        ),
      ),
    );
  }
}

/// 概览卡底部：有月度总预算时展示已用 / 剩余（或超支）。
class _HomeBudgetStrip extends StatelessWidget {
  const _HomeBudgetStrip({
    required this.progress,
    required this.base,
    required this.hide,
  });

  final MonthBudgetProgress? progress;
  final String base;
  final bool hide;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final limit = p?.totalLimitMinor;
    if (p == null || limit == null || limit <= 0) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final spent = p.spentTotalMinor;
    final remain = limit - spent;
    final over = remain < 0;
    final ratio = (spent / limit).clamp(0.0, 1.5);
    final muted = Colors.white.withValues(alpha: 0.78);
    final barColor = over
        ? const Color(0xFFFFB4AB)
        : ratio >= 0.8
        ? const Color(0xFFFFE08A)
        : Colors.white;
    final remainLabel = over
        ? '超支 ${formatMinor(base, -remain, hide: hide)}'
        : '剩余 ${formatMinor(base, remain, hide: hide)}';
    final now = DateTime.now();
    final daysLeft = DateTime(now.year, now.month + 1, 0).day - now.day + 1;
    final dailyLabel = over
        ? null
        : '日均可花 ${formatMinor(base, remain ~/ daysLeft, hide: hide)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: CentliSpacing.section),
        Divider(height: 1, color: Colors.white.withValues(alpha: 0.22)),
        InkWell(
          onTap: () => context.push('/me/budget'),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.only(top: CentliSpacing.item),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '本月预算',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: muted,
                        ),
                      ),
                    ),
                    Text(
                      remainLabel,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: over ? barColor : Colors.white,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(Icons.chevron_right, size: 18, color: muted),
                  ],
                ),
                const SizedBox(height: CentliSpacing.dense),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: ratio.clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: Colors.white.withValues(alpha: 0.22),
                    color: barColor,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '已用 ${formatMinor(base, spent, hide: hide)}'
                        ' / ${formatMinor(base, limit, hide: hide)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                    if (dailyLabel != null)
                      Text(
                        dailyLabel,
                        key: const Key('home_daily_allowance'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 11.5,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 净资产变化卡：折线 + 右上「账单列表 / 分类占比」两个入口。
class _NetChangeChartCard extends StatelessWidget {
  const _NetChangeChartCard({
    required this.ledgerId,
    required this.base,
    required this.hide,
    required this.incomeSeries,
    required this.expenseSeries,
    required this.netWorth,
  });

  final String ledgerId;
  final String base;
  final bool hide;
  final AsyncValue<List<({DateTime dayLocal, int totalMinor})>> incomeSeries;
  final AsyncValue<List<({DateTime dayLocal, int totalMinor})>> expenseSeries;
  final AsyncValue<BaseNetWorth> netWorth;

  @override
  Widget build(BuildContext context) {
    final loading =
        incomeSeries.isLoading || expenseSeries.isLoading || netWorth.isLoading;
    final failed =
        incomeSeries.hasError || expenseSeries.hasError || netWorth.hasError;
    if (failed) {
      return CentliSoftCard(
        padding: const EdgeInsets.all(CentliSpacing.cardPad),
        child: CentliErrorState(
          error: incomeSeries.error ?? expenseSeries.error ?? netWorth.error,
          compact: true,
        ),
      );
    }
    if (loading &&
        incomeSeries.valueOrNull == null &&
        expenseSeries.valueOrNull == null) {
      return CentliSoftCard(
        padding: const EdgeInsets.all(CentliSpacing.cardPad),
        child: const SizedBox(
          height: 160,
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    final income = incomeSeries.valueOrNull ?? const [];
    final expense = expenseSeries.valueOrNull ?? const [];
    final n = income.length > expense.length ? income.length : expense.length;
    final endNetMajor = fromMinor(base, netWorth.valueOrNull?.totalMinor ?? 0);

    // Reconstruct daily net-worth path ending at current NW:
    // dayNet = income - expense; periodNet = sum(dayNet);
    // startNW = endNW - periodNet; then accumulate forward.
    var periodNet = 0.0;
    final dayNets = <double>[];
    final dayLabels = <DateTime>[];
    for (var i = 0; i < n; i++) {
      final inV = i < income.length ? income[i].totalMinor : 0;
      final outV = i < expense.length ? expense[i].totalMinor : 0;
      final dayNet = fromMinor(base, inV - outV);
      dayNets.add(dayNet);
      periodNet += dayNet;
      final day = i < income.length
          ? income[i].dayLocal
          : (i < expense.length
                ? expense[i].dayLocal
                : DateTime.fromMillisecondsSinceEpoch(0));
      dayLabels.add(day);
    }
    // 区间起点先落一个点，这样只有一天有账时也能看出台阶，而不是整条线贴平。
    var running = endNetMajor - periodNet;
    final spots = <FlSpot>[FlSpot(0, running)];
    if (dayLabels.isNotEmpty) {
      dayLabels.insert(0, dayLabels.first.subtract(const Duration(days: 1)));
    }
    for (var i = 0; i < n; i++) {
      running += dayNets[i];
      spots.add(FlSpot((i + 1).toDouble(), running));
    }

    /// 跳到底部导航的某个 tab（`/stats` 等），并替换掉当前推入的页面，
    /// 这样返回不会回到半截状态，底栏也会同步高亮对应 tab。
    void openTab(String location) {
      GoRouter.of(context).go(location);
    }

    return CentliTrendChart(
      title: '\u51c0\u8d44\u4ea7\u53d8\u5316',
      spots: spots,
      dayLabels: dayLabels,
      base: base,
      hide: hide,
      sparseMessage: '\u533a\u95f4\u53d8\u52a8\u8f83\u5c11',
      height: 112,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ChartActionButton(
            key: const Key('net_change_pie'),
            tooltip: '分类占比',
            icon: Icons.pie_chart_outline,
            // 直接切到「统计」tab，而不是在当前 tab 上叠一层统计页。
            onPressed: () => openTab('/stats'),
          ),
        ],
      ),
    );
  }
}

/// Small icon button used in the chart card header.
class _ChartActionButton extends StatelessWidget {
  const _ChartActionButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      icon: Icon(icon, size: 20),
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
    );
  }
}

class _CalendarCard extends StatelessWidget {
  const _CalendarCard({
    required this.month,
    required this.hide,
    required this.base,
    required this.selectedDay,
    required this.incomeSeries,
    required this.expenseSeries,
    required this.onMonthChanged,
    required this.onSelectDay,
  });

  final DateTime month;
  final bool hide;
  final String base;
  final DateTime? selectedDay;
  final AsyncValue<List<({DateTime dayLocal, int totalMinor})>> incomeSeries;
  final AsyncValue<List<({DateTime dayLocal, int totalMinor})>> expenseSeries;
  final ValueChanged<DateTime> onMonthChanged;
  final ValueChanged<DateTime> onSelectDay;

  Map<int, int> _dayMap(
    List<({DateTime dayLocal, int totalMinor})> series,
    DateTime monthStart,
  ) {
    final m = <int, int>{};
    for (final e in series) {
      if (e.dayLocal.year == monthStart.year &&
          e.dayLocal.month == monthStart.month) {
        m[e.dayLocal.day] = e.totalMinor;
      }
    }
    return m;
  }

  String _compact(int minor) {
    if (hide) return '**';
    final major = fromMinor(base, minor);
    if (major.abs() >= 10000) {
      return '${(major / 10000).toStringAsFixed(1)}\u4e07';
    }
    if (major.abs() >= 1000) {
      return '${(major / 1000).toStringAsFixed(1)}k';
    }
    if (major == major.roundToDouble()) {
      return major.toStringAsFixed(0);
    }
    return major.toStringAsFixed(0);
  }

  Widget _amtLine(BuildContext context, int minor, Color color) {
    if (minor == 0) return const SizedBox.shrink();
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.1,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          _compact(minor),
          maxLines: 1,
          style: TextStyle(
            fontSize: 9,
            height: 1.05,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loading = incomeSeries.isLoading || expenseSeries.isLoading;
    final failed = incomeSeries.hasError || expenseSeries.hasError;
    if (failed) {
      return CentliSoftCard(
        padding: const EdgeInsets.all(CentliSpacing.cardPad),
        child: Text(
          '数据加载失败，点「重试」或下拉刷新',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    }
    if (loading &&
        incomeSeries.valueOrNull == null &&
        expenseSeries.valueOrNull == null) {
      return CentliSoftCard(
        padding: const EdgeInsets.all(CentliSpacing.cardPad),
        child: const SizedBox(
          height: 220,
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    final monthStart = DateTime(month.year, month.month, 1);
    final daysInMonth = DateTime(monthStart.year, monthStart.month + 1, 0).day;
    final firstWeekday = monthStart.weekday % 7; // Sun=0
    final today = DateTime.now();
    final thisMonth = DateTime(today.year, today.month, 1);
    final isCurrentMonth =
        monthStart.year == thisMonth.year &&
        monthStart.month == thisMonth.month;
    final labels = [
      '\u5468\u65e5',
      '\u5468\u4e00',
      '\u5468\u4e8c',
      '\u5468\u4e09',
      '\u5468\u56db',
      '\u5468\u4e94',
      '\u5468\u516d',
    ];
    final incomeByDay = _dayMap(
      incomeSeries.valueOrNull ?? const [],
      monthStart,
    );
    final expenseByDay = _dayMap(
      expenseSeries.valueOrNull ?? const [],
      monthStart,
    );

    return CentliSoftCard(
      padding: const EdgeInsets.all(CentliSpacing.cardPad),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: '\u4e0a\u4e00\u6708',
                onPressed: () {
                  final p = DateTime(monthStart.year, monthStart.month - 1, 1);
                  onMonthChanged(p);
                },
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  '${monthStart.year}\u5e74${monthStart.month}\u6708',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: '\u4e0b\u4e00\u6708',
                onPressed: isCurrentMonth
                    ? null
                    : () {
                        final n = DateTime(
                          monthStart.year,
                          monthStart.month + 1,
                          1,
                        );
                        onMonthChanged(n);
                      },
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Row(
            children: [
              for (final l in labels)
                Expanded(
                  child: Text(
                    l,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF9AA0A6),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: CentliSpacing.item),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: firstWeekday + daysInMonth,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 2,
              crossAxisSpacing: 2,
              childAspectRatio: 0.82,
            ),
            itemBuilder: (context, index) {
              if (index < firstWeekday) return const SizedBox.shrink();
              final day = index - firstWeekday + 1;
              final date = DateTime(monthStart.year, monthStart.month, day);
              final selected =
                  selectedDay != null &&
                  selectedDay!.year == date.year &&
                  selectedDay!.month == date.month &&
                  selectedDay!.day == date.day;
              final isToday =
                  today.year == date.year &&
                  today.month == date.month &&
                  today.day == date.day;
              final inMinor = incomeByDay[day] ?? 0;
              final outMinor = expenseByDay[day] ?? 0;
              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => onSelectDay(date),
                child: Container(
                  decoration: BoxDecoration(
                    color: selected
                        ? CentliTheme.softBlue.withValues(alpha: 0.18)
                        : (isToday
                              ? CentliTheme.softBlue.withValues(alpha: 0.08)
                              : null),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.only(top: 2, left: 1, right: 1),
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.15,
                    child: Column(
                      children: [
                        Text(
                          '$day',
                          style: TextStyle(
                            fontWeight: selected || isToday
                                ? FontWeight.w800
                                : FontWeight.w500,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 1),
                        _amtLine(context, inMinor, CentliTheme.incomeGreen),
                        _amtLine(context, outMinor, CentliTheme.expenseRed),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// First day (local) of [d]'s month.
DateTime _firstOfMonth(DateTime d) => DateTime(d.year, d.month);

/// 1-based day-of-month of [d] inside the month starting at [monthStart];
/// days outside that month clamp into [1, daysInMonth] so a mis-bucketed row
/// never shifts the whole series.
int _dayOfMonth(DateTime d, DateTime monthStart) {
  if (d.year == monthStart.year && d.month == monthStart.month) return d.day;
  final lastDay = DateTime(monthStart.year, monthStart.month + 1, 0).day;
  return d.isBefore(monthStart) ? 1 : lastDay;
}

/// Per-day net (income − expense) for every day of [monthStart]'s month.
///
/// Index i is day i+1. Days without bills are 0 — they are "no bill that day",
/// not "carry the previous total". The calendar chart plots these values
/// directly: 13 号 −1、14 号 −71、16 号 63 就是这三个点，其余天为 0。
@visibleForTesting
List<double> monthlyDailyNetMajor({
  required String base,
  required DateTime monthStart,
  required List<({DateTime dayLocal, int totalMinor})> income,
  required List<({DateTime dayLocal, int totalMinor})> expense,
}) {
  final daysInMonth = DateTime(monthStart.year, monthStart.month + 1, 0).day;
  final inByDay = <int, int>{};
  final outByDay = <int, int>{};
  for (final e in income) {
    final d = _dayOfMonth(e.dayLocal, monthStart);
    if (d <= daysInMonth) inByDay[d] = e.totalMinor;
  }
  for (final e in expense) {
    final d = _dayOfMonth(e.dayLocal, monthStart);
    if (d <= daysInMonth) outByDay[d] = e.totalMinor;
  }
  return [
    for (var d = 1; d <= daysInMonth; d++)
      dailyNetMajor(base, inByDay[d] ?? 0, outByDay[d] ?? 0),
  ];
}

class _DailyTrendCard extends StatelessWidget {
  const _DailyTrendCard({
    required this.month,
    required this.base,
    required this.hide,
    required this.expenseSeries,
    required this.incomeSeries,
  });

  final DateTime month;
  final String base;
  final bool hide;
  final AsyncValue<List<({DateTime dayLocal, int totalMinor})>> expenseSeries;
  final AsyncValue<List<({DateTime dayLocal, int totalMinor})>> incomeSeries;

  @override
  Widget build(BuildContext context) {
    final loading = expenseSeries.isLoading || incomeSeries.isLoading;
    final failed = expenseSeries.hasError || incomeSeries.hasError;
    if (failed) {
      return CentliSoftCard(
        padding: const EdgeInsets.all(CentliSpacing.cardPad),
        child: Text(
          '数据加载失败，点「重试」或下拉刷新',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    }
    if (loading &&
        expenseSeries.valueOrNull == null &&
        incomeSeries.valueOrNull == null) {
      return CentliSoftCard(
        padding: const EdgeInsets.all(CentliSpacing.cardPad),
        child: const SizedBox(
          height: 120,
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    final monthStart = _firstOfMonth(month);
    final dailyNet = monthlyDailyNetMajor(
      base: base,
      monthStart: monthStart,
      income: incomeSeries.valueOrNull ?? const [],
      expense: expenseSeries.valueOrNull ?? const [],
    );
    // 每日净额：有账天 = 收入 − 支出，无账天 = 0（不是累计）。
    final spots = <FlSpot>[
      for (var i = 0; i < dailyNet.length; i++)
        FlSpot(i.toDouble(), dailyNet[i]),
    ];
    final dayLabels = <DateTime>[
      for (var i = 0; i < dailyNet.length; i++)
        DateTime(monthStart.year, monthStart.month, i + 1),
    ];

    return CentliTrendChart(
      title: '\u6bcf\u65e5\u6536\u652f',
      spots: spots,
      dayLabels: dayLabels,
      base: base,
      hide: hide,
      height: 120,
      // 单线：当日净额（收入 − 支出），可为负；不按正负拆成红绿两段。
      signColored: false,
      lineColor: CentliTheme.softBlue,
      sparseMessage: '\u672c\u6708\u6682\u65e0\u6536\u652f',
    );
  }
}

/// 首页待处理区：可确认轮播 + 解析失败入口（二者不混在同一滑动里）。
class _HomePendingSection extends ConsumerStatefulWidget {
  const _HomePendingSection({
    required this.okItems,
    required this.parseFailedCount,
    required this.hide,
  });

  final List<PendingCapture> okItems;
  final int parseFailedCount;
  final bool hide;

  @override
  ConsumerState<_HomePendingSection> createState() =>
      _HomePendingSectionState();
}

class _HomePendingSectionState extends ConsumerState<_HomePendingSection> {
  late final PageController _pageController;
  int _index = 0;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(viewportFraction: 0.92);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _HomePendingSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_index >= widget.okItems.length) {
      _index = widget.okItems.isEmpty ? 0 : widget.okItems.length - 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final okItems = widget.okItems;
    final failCount = widget.parseFailedCount;
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final onlyFailed = okItems.isEmpty && failCount > 0;

    return CentliSoftCard(
      padding: const EdgeInsets.fromLTRB(
        CentliSpacing.cardPad,
        CentliSpacing.cardPad,
        CentliSpacing.cardPad,
        CentliSpacing.dense,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (okItems.isNotEmpty) ...[
            InkWell(
              onTap: () => context.push('/home/pending?tab=pending'),
              borderRadius: BorderRadius.circular(8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '待确认 (${okItems.length})',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: CentliSpacing.dense),
                        Text(
                          '左右滑动切换 · 点卡片填写并入账',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (okItems.length > 1)
                    FilledButton.tonal(
                      key: const Key('home_pending_confirm_all'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      onPressed: _busyId == null ? _confirmAll : null,
                      child: const Text('全部入账'),
                    )
                  else
                    Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
            const SizedBox(height: CentliSpacing.item),
            SizedBox(
              height: 152,
              child: PageView.builder(
                key: const Key('home_pending_carousel'),
                controller: _pageController,
                itemCount: okItems.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) {
                  final c = okItems[i];
                  return AnimatedPadding(
                    duration: const Duration(milliseconds: 160),
                    padding: EdgeInsets.only(
                      left: 2,
                      right: i == okItems.length - 1 ? 0 : 8,
                      bottom: 6,
                    ),
                    child: _HomePendingSlide(
                      key: ValueKey('pending_slide_${c.id}'),
                      capture: c,
                      hide: widget.hide,
                      busy: _busyId == c.id,
                      onConfirm: () => _confirm(c),
                      onIgnore: () => _ignore(c),
                      onOpen: () => context.push('/home/pending?tab=pending'),
                    ),
                  );
                },
              ),
            ),
            if (okItems.length > 1)
              Padding(
                padding: const EdgeInsets.only(bottom: CentliSpacing.item),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < okItems.length; i++)
                      Container(
                        width: i == _index ? 14 : 6,
                        height: 6,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(3),
                          color: i == _index
                              ? scheme.primary
                              : scheme.outlineVariant,
                        ),
                      ),
                  ],
                ),
              ),
          ],
          if (failCount > 0) ...[
            if (okItems.isNotEmpty) ...[
              const Divider(height: 1),
              const SizedBox(height: CentliSpacing.dense),
            ],
            Material(
              key: const Key('home_parse_failed_banner'),
              color: scheme.errorContainer.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => context.push('/home/pending?tab=parse_failed'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 20,
                        color: scheme.onErrorContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              onlyFailed
                                  ? '解析失败 ($failCount)'
                                  : '$failCount 条解析失败',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: scheme.onErrorContainer,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              onlyFailed ? '通知里没认出金额，点此补全或忽略' : '未认出金额，点此补全或忽略',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onErrorContainer.withValues(
                                  alpha: 0.85,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right, color: scheme.onErrorContainer),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: CentliSpacing.dense),
          ],
        ],
      ),
    );
  }

  Future<void> _confirmAll() async {
    if (_busyId != null) return;
    final items = List<PendingCapture>.from(widget.okItems);
    final ok = await showGlassConfirmDialog(
      context: context,
      title: '全部入账',
      content: '按每条的预填分类和账户入账 ${items.length} 笔？入账后可在流水里修改。',
      confirmLabel: '入账',
    );
    if (ok != true || !mounted) return;
    setState(() => _busyId = '*');
    try {
      final n = await confirmPendingCapturesAsSuggested(
        ref.read(databaseProvider),
        items,
      );
      if (!mounted) return;
      final skipped = items.length - n;
      showGlassSnackBar(
        context,
        skipped > 0 ? '已入账 $n 笔，$skipped 笔需逐条确认' : '已入账 $n 笔',
      );
    } catch (e) {
      if (mounted) showGlassSnackBar(context, '入账失败: $e');
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _confirm(PendingCapture c) async {
    if (_busyId != null) return;
    final ok = await showPendingConfirmDialog(context, ref, capture: c);
    if (!ok || !mounted) return;
    showGlassSnackBar(context, '已入账');
    final remaining = widget.okItems.length - 1;
    if (remaining > 0) {
      final next = _index.clamp(0, remaining - 1);
      if (_pageController.hasClients) {
        _pageController.animateToPage(
          next,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    }
  }

  Future<void> _ignore(PendingCapture c) async {
    if (_busyId != null) return;
    setState(() => _busyId = c.id);
    try {
      await ref.read(databaseProvider).ignorePendingCapture(c.id);
      await NotificationCaptureStub.cancelPendingConfirm(c.id);
      if (!mounted) return;
      offerQuickExcludeFilterAfterIgnore(
        context,
        pkg: c.sourcePkg,
        title: c.rawTitle,
        body: c.rawText,
      );
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }
}

/// 一张待确认卡片：渠道 · 金额 · 备注，右下角「忽略 / 入账」。
class _HomePendingSlide extends StatelessWidget {
  const _HomePendingSlide({
    super.key,
    required this.capture,
    required this.hide,
    required this.busy,
    required this.onConfirm,
    required this.onIgnore,
    required this.onOpen,
  });

  final PendingCapture capture;
  final bool hide;
  final bool busy;
  final VoidCallback onConfirm;
  final VoidCallback onIgnore;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = capture;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ccy = c.currency ?? 'CNY';
    final amount = c.amountMinor != null
        ? formatMinor(ccy, c.amountMinor!, hide: hide)
        : notificationAmountCandidates(
                c.rawTitle ?? '',
                c.rawText,
                defaultCcy: ccy,
              ).length >=
              2
        ? '多个金额 · 点入账选择'
        : '金额未知';
    final direction = pendingDirectionLabel(_captureDirection(c));
    final when = c.happenAt == null
        ? null
        : DateFormat('MM-dd HH:mm')
              .format(DateTime.fromMillisecondsSinceEpoch(c.happenAt!));
    final amountColor = _captureDirection(c) == 'in'
        ? CentliTheme.incomeGreen
        : CentliTheme.expenseRed;

    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [pendingSourceLabel(c.sourcePkg), ?when].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Text(
                    direction,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: CentliSpacing.dense),
              Text(
                amount,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: amountColor,
                ),
              ),
              const SizedBox(height: CentliSpacing.dense),
              Text(
                (c.note ?? '').trim().isEmpty ? '无备注' : c.note!.trim(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
              const Spacer(),
              Row(
                children: [
                  _CategoryHint(capture: c),
                  const Spacer(),
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: busy ? null : onIgnore,
                    child: const Text('忽略'),
                  ),
                  const SizedBox(width: 4),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    onPressed: busy ? null : onConfirm,
                    child: const Text('入账'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 方向：优先用落库的 direction，没有就按标题重新解析。
String _captureDirection(PendingCapture c) {
  final stored = c.direction?.trim();
  if (stored != null && stored.isNotEmpty) {
    return NotiTemplate.normalizeDirection(stored);
  }
  final templates = NotiTemplateStore.peek();
  return NotiTemplate.normalizeDirection(
    parseNotification(
      RawNotification(
        pkg: c.sourcePkg,
        title: c.rawTitle ?? '',
        text: c.rawText,
        whenMs: c.happenAt ?? c.createdAt,
      ),
      templates.isEmpty ? null : templates,
    ).direction,
  );
}

class _CategoryHint extends ConsumerWidget {
  const _CategoryHint({required this.capture});
  final PendingCapture capture;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = capture.suggestedCategoryId;
    final scheme = Theme.of(context).colorScheme;
    if (id == null || id.isEmpty) {
      return Text(
        '待选分类',
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: scheme.onSurfaceVariant),
      );
    }
    return FutureBuilder<Category?>(
      future: ref.read(databaseProvider).getCategory(id),
      builder: (context, snap) {
        final name = snap.data?.name;
        final label = (name == null || name.isEmpty) ? '待选分类' : '猜「$name」';
        return Text(
          label,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: scheme.onSurfaceVariant),
        );
      },
    );
  }
}
