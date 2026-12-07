import 'package:centli/app/theme.dart';
import 'package:centli/data/db/centli_database.dart';
import 'package:centli/data/db/database_provider.dart';
import 'package:centli/features/assets/account_detail_page.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('account history honors saved transfer art and falls back', (
    tester,
  ) async {
    final db = CentliDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await db.seedDefaults();
    final ledger = await (db.select(db.ledgers)..limit(1)).getSingle();
    final accounts = await db.loadActiveAccounts(ledger.id);
    final category = await db.ensureDefaultTransferCategory(ledger.id);
    await db.updateCategoryIcon(
      id: category.id,
      icon: 'cat_transfer_between_cards',
    );
    await db.insertManualTransaction(
      ledgerId: ledger.id,
      type: 'transfer',
      amountMinor: 2300,
      currency: ledger.baseCurrency,
      accountId: accounts.first.id,
      toAccountId: accounts[1].id,
      categoryId: category.id,
      note: '已选图标',
    );
    await db.insertManualTransaction(
      ledgerId: ledger.id,
      type: 'transfer',
      amountMinor: 1200,
      currency: ledger.baseCurrency,
      accountId: accounts.first.id,
      toAccountId: accounts[1].id,
      note: '未选分类',
    );

    tester.view.physicalSize = const Size(420, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: CentliTheme.light(),
          home: AccountDetailPage(accountId: accounts.first.id),
        ),
      ),
    );
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }

    final assets = tester
        .widgetList<SvgPicture>(find.byType(SvgPicture))
        .map((icon) => icon.bytesLoader)
        .whereType<SvgAssetLoader>()
        .map((loader) => loader.assetName);
    expect(
      assets,
      contains('assets/icons/category/transfer-between-cards.svg'),
    );
    expect(assets, contains('assets/icons/category/transfer-transfer.svg'));
    expect(find.text('转账'), findsNWidgets(2));
    expect(find.text('转账 · 已选图标'), findsOneWidget);
    expect(find.text('转账 · 未选分类'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Let Drift finish canceling its streams before fake time is torn down.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  });
}
