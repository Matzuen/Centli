import 'package:centli/core/icons/centli_category_legacy_keys.dart';
import 'package:centli/core/icons/centli_icon_catalog.dart';
import 'package:centli/core/icons/centli_icon_defaults.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('all 13 default categories have 30 unique curated choices', () {
    const categories = [
      ('out', '餐饮'),
      ('out', '交通'),
      ('out', '日用'),
      ('out', '居住'),
      ('out', '娱乐'),
      ('out', '医疗'),
      ('out', '教育'),
      ('out', '其他'),
      ('in', '工资'),
      ('in', '红包'),
      ('in', '理财'),
      ('in', '其他'),
      ('transfer', '转账'),
    ];
    expect(categories, hasLength(13));

    final curated = <String>{};
    for (final (kind, name) in categories) {
      final entries = centliIconEntriesForDefaultCategory(
        name: name,
        kind: kind,
      );
      expect(entries, hasLength(30), reason: '$kind:$name');
      expect(
        entries.map((entry) => entry.key).toSet(),
        hasLength(entries.length),
        reason: '$kind:$name',
      );
      expect(
        entries.first.key,
        defaultIconKeyForCategoryName(name, kind: kind),
        reason: '$kind:$name should use the first reviewed drawing',
      );
      curated.addAll(entries.map((entry) => entry.key));
    }
    expect(curated, hasLength(390));
  });

  test('required icon catalog groups each have at least 30 unique choices', () {
    const requiredGroups = [
      'money',
      'payment',
      'bank',
      'food',
      'life',
      'transport',
      'home',
      'electronics',
      'office',
    ];
    final groups = {for (final group in centliIconGroups) group.id: group};

    for (final id in requiredGroups) {
      final entries = groups[id]!.entries;
      expect(entries.length, greaterThanOrEqualTo(30), reason: id);
      expect(entries.every((entry) => entry.tone != null), isTrue);
      expect(
        entries.map((entry) => entry.key).toSet(),
        hasLength(entries.length),
      );
    }
  });

  test('all old generic keys resolve to an approved drawing', () {
    expect(kLegacyCategoryIconKeys, hasLength(377));
    for (final old in kLegacyCategoryIconKeys.entries) {
      final canonical = resolveCentliIconKey(' ${old.key} ');
      expect(canonical, old.value, reason: old.key);
      expect(centliIconByKey[canonical]?.tone, isNotNull, reason: old.key);
      expect(centliIconByKey[old.key], isNull, reason: old.key);
    }

    expect(
      resolveCentliIconKey(
        'more_horiz',
        categoryName: '其他',
        categoryKind: 'in',
      ),
      'cat_other_in_other_in',
    );
    expect(
      resolveCentliIconKey(
        'more_horiz',
        categoryName: '兼职补贴',
        categoryKind: 'in',
      ),
      'cat_other_in_other_in',
    );
    expect(
      resolveCentliIconKey(
        'more_horiz',
        categoryName: '其他',
        categoryKind: 'out',
      ),
      'cat_other_out_misc',
    );
  });

  test('all 510 approved drawings are selectable, bundled and decodable', () async {
    final drawings = centliIconByKey.values
        .where((entry) => entry.tone != null)
        .toList();
    expect(drawings, hasLength(510));

    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final bundled = manifest.listAssets();
    expect(
      bundled.where((asset) => asset.startsWith('assets/icons/category/')),
      unorderedEquals(drawings.map((entry) => entry.asset)),
    );
    expect(bundled, isNot(contains('assets/icons/food/restaurant.svg')));
    final marks = centliIconByKey.values.where((entry) => entry.tone == null);
    expect(marks, hasLength(148));
    expect(bundled, containsAll(marks.map((entry) => entry.asset)));

    // Load with Flutter's real SVG decoder, not just an XML or filename check.
    const batch = 12;
    for (var start = 0; start < drawings.length; start += batch) {
      await Future.wait(
        drawings.skip(start).take(batch).map((drawing) async {
          final bytes = await SvgAssetLoader(drawing.asset).loadBytes(null);
          expect(bytes.lengthInBytes, greaterThan(0), reason: drawing.key);
        }),
      );
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
