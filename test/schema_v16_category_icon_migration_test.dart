import 'dart:io';

import 'package:centli/core/icons/centli_icon_catalog.dart';
import 'package:centli/core/icons/centli_icon_defaults.dart';
import 'package:centli/data/db/centli_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

// v16 changed stored icon keys only, so the v15 fixture uses the same tables.
class _V15Database extends CentliDatabase {
  _V15Database(File file) : super.forTesting(NativeDatabase(file));

  @override
  int get schemaVersion => 15;
}

void main() {
  test(
    'icon upgrade keeps historical values and renders approved artwork',
    () async {
      const seedKeys = <(String, String), (String, String)>{
        ('out', '餐饮'): ('restaurant', 'illu_food_dining'),
        ('out', '交通'): ('directions_car', 'illu_travel_transport'),
        ('out', '日用'): ('shopping_bag', 'illu_home_shopping'),
        ('out', '居住'): ('home', 'illu_home_housing'),
        ('out', '娱乐'): ('sports_esports', 'illu_life_entertainment'),
        ('out', '医疗'): ('local_hospital', 'illu_care_medical'),
        ('out', '教育'): ('menu_book', 'illu_care_education'),
        ('out', '其他'): ('more_horiz', 'illu_money_other_expense'),
        ('in', '工资'): ('payments', 'illu_money_salary'),
        ('in', '红包'): ('red_packet', 'illu_money_red_packet'),
        ('in', '理财'): ('trending_up', 'illu_money_investment'),
        ('in', '其他'): ('more_horiz', 'illu_money_other_income'),
        ('transfer', '转账'): ('transfer', 'illu_money_transfer'),
      };
      final folder = await Directory.systemTemp.createTemp('centli-icons-v15-');
      final file = File(p.join(folder.path, 'ledger.sqlite'));
      addTearDown(() async {
        if (await file.exists()) await file.delete();
        await folder.delete();
      });

      final v15 = _V15Database(file);
      late final String ledgerId;
      late final String diningId;
      try {
        ledgerId = (await v15.select(v15.ledgers).getSingle()).id;
        final categories = await v15.loadAllCategories(ledgerId);
        expect(
          categories.map((c) => (c.kind, c.name)),
          unorderedEquals(seedKeys.keys),
        );
        diningId = categories.singleWhere((c) => c.name == '餐饮').id;
        for (final c in categories) {
          await v15.updateCategoryIcon(
            id: c.id,
            icon: seedKeys[(c.kind, c.name)]!.$1,
          );
        }
        await v15.createCategory(
          ledgerId: ledgerId,
          name: '餐饮',
          kind: 'out',
          parentId: diningId,
          icon: 'hanzi:午餐',
        );
      } finally {
        await v15.close();
      }

      final upgraded = CentliDatabase.forTesting(NativeDatabase(file));
      try {
        final version = await upgraded
            .customSelect('PRAGMA user_version')
            .getSingle();
        expect(version.read<int>('user_version'), 16);
        final categories = await upgraded.loadAllCategories(ledgerId);
        final roots = categories.where((c) => c.parentId == null);
        expect(roots, hasLength(seedKeys.length));
        for (final c in roots) {
          expect(c.icon, seedKeys[(c.kind, c.name)]!.$2);
          expect(
            resolveCentliIconKey(
              c.icon,
              categoryName: c.name,
              categoryKind: c.kind,
            ),
            defaultIconKeyForCategoryName(c.name, kind: c.kind),
          );
        }
        expect(
          categories.singleWhere((c) => c.parentId == diningId).icon,
          'hanzi:午餐',
        );

        // An existing v16 ledger could contain a restored old selection.
        await upgraded.updateCategoryIcon(id: diningId, icon: 'restaurant');
      } finally {
        await upgraded.close();
      }

      final reopened = CentliDatabase.forTesting(NativeDatabase(file));
      addTearDown(reopened.close);
      expect((await reopened.getCategory(diningId))!.icon, 'restaurant');
    },
  );
}
