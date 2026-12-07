import 'dart:convert';

import 'package:centli/core/icons/centli_icon_catalog.dart';
import 'package:centli/core/icons/centli_icon_defaults.dart';
import 'package:centli/core/widgets/centli_icon.dart';
import 'package:centli/data/db/centli_database.dart';
import 'package:centli/data/export/export_service.dart';
import 'package:centli/data/export/import_service.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('category chip uses the approved light and dark palette', (
    tester,
  ) async {
    final tone = centliIconByKey['cat_dining_tableware']!.tone!;
    const chip = CentliIconChip(
      name: '餐饮',
      kind: 'out',
      iconKey: 'illu_food_dining',
    );
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const Center(child: chip),
        ),
      );
      await tester.pumpAndSettle();
      final svg = tester.widget<SvgPicture>(find.byType(SvgPicture));
      final loader = svg.bytesLoader as SvgAssetLoader;
      expect(loader.assetName, 'assets/icons/category/dining-tableware.svg');
      expect(svg.colorFilter, isNull);
      final plate = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(CentliIconChip),
              matching: find.byType(Container),
            )
            .first,
      );
      final dark = brightness == Brightness.dark;
      expect(
        (plate.decoration! as BoxDecoration).color,
        dark ? tone.darkTile : tone.lightTile,
      );
      if (dark) {
        expect(
          loader.colorMapper!.substitute(null, 'g', 'fill', tone.lightWash),
          tone.darkWash,
        );
        expect(
          loader.colorMapper!.substitute(null, 'g', 'stroke', tone.lightInk),
          tone.darkInk,
        );
      } else {
        expect(loader.colorMapper, isNull);
      }
      expect(tester.takeException(), isNull);
    }
  });

  test('auto, text, bank and payment icons use appropriate artwork', () {
    expect(
      resolveCentliVisual(name: '其他', kind: 'in').asset,
      'assets/icons/category/other-in-other-in.svg',
    );
    expect(
      resolveCentliVisual(name: '其他', kind: 'out').asset,
      'assets/icons/category/other-out-misc.svg',
    );
    expect(
      resolveCentliVisual(name: '午餐', kind: 'out').asset,
      'assets/icons/category/dining-tableware.svg',
    );
    expect(
      resolveCentliVisual(name: '日用', kind: 'out', iconKey: 'hanzi:日').hanzi,
      '日',
    );
    for (final (key, path) in const [
      ('wechat', 'assets/icons/payment/wechat.svg'),
      ('bank_icbc', 'assets/icons/bank/bank_icbc.svg'),
      ('official_bank_bank_webank', 'assets/icons/bank/bank_webank.jpg'),
      ('brand_luckin', 'assets/icons/brand/brand_luckin.jpg'),
      ('ecny', 'assets/icons/money/ecny.svg'),
      ('yuebao', 'assets/icons/money/yuebao.svg'),
    ]) {
      final visual = resolveCentliVisual(
        name: '自定义',
        iconKey: key,
        brightness: Brightness.dark,
      );
      expect(visual.asset, path);
      expect(visual.colorMapper, isNull);
      expect(resolveCentliIconKey(key), key);
    }
  });

  test(
    'new seeds use the new set and old JSON backups keep their keys',
    () async {
      final db = CentliDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await db.seedDefaults();
      final ledger = await (db.select(db.ledgers)..limit(1)).getSingle();
      await db.ensureDefaultTransferCategory(ledger.id);
      final seeded = await db.loadAllCategories(ledger.id);
      expect(seeded, hasLength(13));
      for (final category in seeded) {
        expect(
          category.icon,
          defaultIconKeyForCategoryName(category.name, kind: category.kind),
        );
        expect(category.icon, startsWith('cat_'));
      }

      final meal = seeded.firstWhere((category) => category.name == '餐饮');
      final incomeOther = seeded.firstWhere(
        (category) => category.name == '其他' && category.kind == 'in',
      );
      final daily = seeded.firstWhere((category) => category.name == '日用');
      final preserved = {
        meal.id: 'illu_food_dining',
        incomeOther.id: 'more_horiz',
        daily.id: 'hanzi:日用',
      };
      for (final item in preserved.entries) {
        await db.updateCategoryIcon(id: item.key, icon: item.value);
      }
      final account = (await db.loadActiveAccounts(ledger.id)).first;
      final txn = await db.insertManualTransaction(
        ledgerId: ledger.id,
        type: 'out',
        amountMinor: 2590,
        currency: 'CNY',
        accountId: account.id,
        categoryId: meal.id,
      );

      final payload = await ExportService(db)
          .buildBundle(ledgerId: ledger.id, options: const ExportOptions());
      final restored = CentliDatabase.forTesting(NativeDatabase.memory());
      addTearDown(restored.close);
      final importer = ImportService(restored);
      await importer.restore(importer.parseJsonString(jsonEncode(payload)));
      final byId = {
        for (final c in await restored.loadAllCategories(ledger.id)) c.id: c,
      };
      for (final item in preserved.entries) {
        expect(byId[item.key]?.icon, item.value);
      }
      final transaction = (await restored.getTransaction(txn))!;
      expect(transaction.amountMinor, 2590);
      expect(transaction.categoryId, meal.id);
      final restoredMeal = byId[transaction.categoryId]!;
      expect(
        resolveCentliVisual(
          name: restoredMeal.name,
          kind: restoredMeal.kind,
          iconKey: restoredMeal.icon,
        ).asset,
        'assets/icons/category/dining-tableware.svg',
      );
    },
  );
}
