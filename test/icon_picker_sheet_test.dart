import 'dart:ui' show Tristate;

import 'package:centli/app/theme.dart';
import 'package:centli/core/icons/centli_icon_catalog.dart';
import 'package:centli/core/widgets/centli_icon.dart';
import 'package:centli/core/widgets/icon_picker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _open = find.byKey(const Key('open_icon_picker'));
final _preview = find.byKey(const Key('centli_icon_picker_preview'));
final _search = find.byKey(const Key('centli_icon_picker_search'));
final _verticalRail = find.byKey(const Key('centli_icon_group_rail_vertical'));
final _horizontalRail = find.byKey(
  const Key('centli_icon_group_rail_horizontal'),
);

Finder _choice(String key) => find.byKey(Key('centli_icon_choice:$key'));
Finder _groupChoice(int index) => find.byKey(Key('centli_icon_group:$index'));
Finder _groupSemantics(int index) => find
    .ancestor(of: _groupChoice(index), matching: find.byType(Semantics))
    .first;
Finder _groupMaterial(int index) => find
    .ancestor(of: _groupChoice(index), matching: find.byType(Material))
    .first;

Finder _railScrollable(Finder rail) =>
    find.descendant(of: rail, matching: find.byType(Scrollable)).first;

Finder _pageScrollable() => find
    .descendant(
      of: find.byType(CustomScrollView).first,
      matching: find.byType(Scrollable),
    )
    .first;

Future<void> _openPicker(
  WidgetTester tester, {
  String? currentKey,
  String entityName = '',
  String? categoryKind,
  Size screen = const Size(390, 844),
  bool largeText = false,
  required ValueChanged<IconPickerResult?> onClose,
}) async {
  tester.view.physicalSize = screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: CentliTheme.light(),
      builder: largeText
          ? (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            )
          : null,
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: FilledButton(
              key: const Key('open_icon_picker'),
              onPressed: () async {
                onClose(
                  await showCentliIconPicker(
                    context,
                    currentIconKey: currentKey,
                    entityName: entityName,
                    categoryKind: categoryKind,
                  ),
                );
              },
              child: const Text('打开图标库'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(_open);
  await tester.pumpAndSettle();

  expect(find.byType(IconLibraryPage), findsOneWidget);
  // The source sheet has been removed; opening the category icon goes straight
  // to the catalog page, with no modal bottom sheet or backdrop blur.
  expect(find.text('选择图标来源'), findsNothing);
  expect(find.byType(BottomSheet), findsNothing);
  expect(find.byType(BackdropFilter), findsNothing);
}

void main() {
  for (final (kind, key) in const [
    ('in', 'cat_other_in_other_in'),
    ('out', 'cat_other_out_misc'),
  ]) {
    testWidgets('old 其他 key resolves and stays selected for $kind', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        IconPickerResult? result;
        await _openPicker(
          tester,
          currentKey: 'more_horiz',
          entityName: '其他',
          categoryKind: kind,
          onClose: (picked) => result = picked,
        );

        expect(tester.widget<CentliIconChip>(_preview).iconKey, key);
        expect(find.text('当前分类推荐'), findsOneWidget);
        expect(
          tester.getSemantics(_choice(key)).flagsCollection.isSelected,
          Tristate.isTrue,
        );
        expect(find.textContaining('more_horiz'), findsNothing);
        await tester.tap(find.text('选用'));
        await tester.pumpAndSettle();

        expect(find.byType(IconLibraryPage), findsNothing);
        expect(result?.iconKey, key);
      } finally {
        semantics.dispose();
      }
    });
  }

  testWidgets('search deduplicates curated artwork and picks it in one tap', (
    tester,
  ) async {
    IconPickerResult? result;
    await _openPicker(
      tester,
      entityName: '餐饮',
      categoryKind: 'out',
      onClose: (picked) => result = picked,
    );
    expect(_verticalRail, findsNothing);
    expect(_horizontalRail, findsOneWidget);

    await tester.enterText(_search, '  餐具  ');
    await tester.pumpAndSettle();

    expect(find.text('全部分组 · 1 个结果'), findsOneWidget);
    final tableware = _choice('cat_dining_tableware');
    expect(tableware, findsOneWidget);
    await tester.tap(tableware);
    await tester.pumpAndSettle();

    expect(find.byType(IconLibraryPage), findsNothing);
    expect(result?.iconKey, 'cat_dining_tableware');
  });

  testWidgets('account search finds the unchanged payment brand by name', (
    tester,
  ) async {
    IconPickerResult? result;
    await _openPicker(
      tester,
      entityName: '日常账户',
      onClose: (picked) => result = picked,
    );

    await tester.enterText(_search, '  pAyPaL  ');
    await tester.pumpAndSettle();
    expect(find.text('全部分组 · 1 个结果'), findsOneWidget);
    expect(_choice('paypal'), findsOneWidget);

    await tester.tap(find.byTooltip('清空搜索'));
    await tester.pumpAndSettle();
    expect(_horizontalRail, findsOneWidget);
    await tester.enterText(_search, '微信');
    await tester.pumpAndSettle();
    await tester.tap(_choice('wechat'));
    await tester.pumpAndSettle();

    expect(find.byType(IconLibraryPage), findsNothing);
    expect(result?.iconKey, 'wechat');
  });

  testWidgets('tablet rail selects the recommended group and a brand icon', (
    tester,
  ) async {
    IconPickerResult? result;

    await _openPicker(
      tester,
      currentKey: 'cat_dining_tableware',
      entityName: '餐饮',
      categoryKind: 'out',
      screen: const Size(800, 720),
      onClose: (picked) => result = picked,
    );

    expect(_verticalRail, findsOneWidget);
    expect(_horizontalRail, findsNothing);
    expect(find.byKey(const Key('centli_icon_picker_group')), findsNothing);
    expect(_groupChoice(0), findsOneWidget);
    final selectedSemantics = _groupSemantics(0);
    expect(
      tester.getSemantics(selectedSemantics).flagsCollection.isSelected,
      Tristate.isTrue,
    );
    final selectedTile = tester.widget<Material>(_groupMaterial(0));
    expect(
      selectedTile.color,
      Theme.of(tester.element(_groupChoice(0))).colorScheme.surface
          .withValues(alpha: 0.92),
    );
    expect(_choice('cat_dining_tableware'), findsOneWidget);
    final semantics = tester.ensureSemantics();
    try {
      expect(
        tester
            .getSemantics(_choice('cat_dining_tableware'))
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
    } finally {
      semantics.dispose();
    }

    final brandIndex =
        centliIconGroups.indexWhere((group) => group.id == 'brand') + 1;
    expect(brandIndex, greaterThan(0));
    final brandGroup = _groupChoice(brandIndex);
    await tester.scrollUntilVisible(
      brandGroup,
      120,
      scrollable: _railScrollable(_verticalRail),
      maxScrolls: 12,
    );
    await tester.pumpAndSettle();
    await tester.tap(brandGroup);
    await tester.pumpAndSettle();
    expect(
      tester
          .getSemantics(_groupSemantics(brandIndex))
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    expect(_choice('brand_apple'), findsOneWidget);

    await tester.tap(_choice('brand_apple'));
    await tester.pumpAndSettle();
    expect(find.byType(IconLibraryPage), findsNothing);
    expect(result?.iconKey, 'brand_apple');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'narrow horizontal rail and icon grid scroll while search uses keyboard',
    (tester) async {
      addTearDown(tester.view.resetViewInsets);
      IconPickerResult? result;

      await _openPicker(
        tester,
        entityName: '餐饮',
        categoryKind: 'out',
        screen: const Size(300, 650),
        largeText: true,
        onClose: (picked) => result = picked,
      );

      expect(_verticalRail, findsNothing);
      expect(_horizontalRail, findsOneWidget);
      expect(
        tester.getSemantics(_groupSemantics(0)).flagsCollection.isSelected,
        Tristate.isTrue,
      );
      expect(tester.takeException(), isNull);

      final brandIndex =
          centliIconGroups.indexWhere((group) => group.id == 'brand') + 1;
      final brandGroup = _groupChoice(brandIndex);
      await tester.scrollUntilVisible(
        brandGroup,
        120,
        scrollable: _railScrollable(_horizontalRail),
        maxScrolls: 20,
      );
      await tester.pumpAndSettle();
      expect(brandGroup.hitTestable(), findsOneWidget);
      await tester.tap(brandGroup);
      await tester.pumpAndSettle();
      expect(
        tester
            .getSemantics(_groupSemantics(brandIndex))
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );

      final lastBrandEntry = centliIconGroups
          .firstWhere((group) => group.id == 'brand')
          .entries
          .last;
      final lastBrandChoice = _choice(lastBrandEntry.key);
      await tester.scrollUntilVisible(
        lastBrandChoice,
        200,
        scrollable: _pageScrollable(),
        maxScrolls: 30,
      );
      await tester.pumpAndSettle();
      expect(lastBrandChoice.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        _search,
        -200,
        scrollable: _pageScrollable(),
        maxScrolls: 30,
      );
      await tester.pumpAndSettle();
      await tester.showKeyboard(_search);
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await tester.pumpAndSettle();
      await tester.enterText(_search, '披萨');
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      expect(find.text('全部分组 · 1 个结果'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final pizza = _choice('cat_dining_pizza');
      await tester.scrollUntilVisible(pizza, 80, scrollable: _pageScrollable());
      await tester.pumpAndSettle();
      expect(pizza.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(pizza);
      await tester.pumpAndSettle();

      expect(result?.iconKey, 'cat_dining_pizza');
    },
  );

  testWidgets('a saved text icon still opens the gallery first', (
    tester,
  ) async {
    IconPickerResult? result;
    await _openPicker(
      tester,
      currentKey: 'hanzi:餐',
      entityName: '餐饮',
      categoryKind: 'out',
      onClose: (picked) => result = picked,
    );

    expect(_search, findsOneWidget);
    expect(_choice('cat_dining_tableware'), findsOneWidget);
    expect(tester.widget<CentliIconChip>(_preview).iconKey, 'hanzi:餐');

    await tester.tap(find.text('文字图标'));
    await tester.pumpAndSettle();
    final input = find.byType(TextField);
    expect(tester.widget<TextField>(input).controller?.text, '餐');
    await tester.enterText(input, '餐费');
    await tester.tap(find.text('使用'));
    await tester.pumpAndSettle();

    expect(find.byType(IconLibraryPage), findsNothing);
    expect(result?.iconKey, 'hanzi:餐费');
  });

  testWidgets('auto clears the key while closing leaves it unchanged', (
    tester,
  ) async {
    final results = <IconPickerResult?>[];
    await _openPicker(tester, currentKey: 'wechat', onClose: results.add);

    await tester.tap(find.text('自动'));
    await tester.pumpAndSettle();
    expect(results, hasLength(1));
    expect(results.single, isA<IconPickerResult>());
    expect(results.single!.iconKey, isNull);

    await tester.tap(_open);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(results, hasLength(2));
    expect(results.last, isNull);
  });
}
