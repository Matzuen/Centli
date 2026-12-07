import 'package:centli/app/theme.dart';
import 'package:centli/core/widgets/centli_icon.dart';
import 'package:centli/core/widgets/icon_picker_sheet.dart';
import 'package:centli/data/db/centli_database.dart';
import 'package:centli/data/db/database_provider.dart';
import 'package:centli/features/settings/categories_page.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('category editor icon tap opens gallery and applies selection', (
    tester,
  ) async {
    final db = CentliDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await db.seedDefaults();

    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: CentliTheme.light(),
          home: const CategoriesPage(),
        ),
      ),
    );
    // Let the ledger future and category streams settle without waiting on
    // the long-lived Drift subscriptions.
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }

    await tester.tap(find.byTooltip('添加分类'));
    await tester.pumpAndSettle();
    expect(find.text('新建分类'), findsOneWidget);

    final iconEntry = find.ancestor(
      of: find.text('点按选择图标'),
      matching: find.byType(InkWell),
    );
    await tester.tap(iconEntry);
    await tester.pumpAndSettle();
    expect(find.byType(IconLibraryPage), findsOneWidget);

    final search = find.byKey(const Key('centli_icon_picker_search'));
    await tester.enterText(search, '餐具');
    await tester.pumpAndSettle();
    expect(find.text('全部分组 · 1 个结果'), findsOneWidget);

    await tester.tap(
      find.byKey(const Key('centli_icon_choice:cat_dining_tableware')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(IconLibraryPage), findsNothing);
    final editorIcon = tester.widget<CentliIconChip>(
      find.byWidgetPredicate(
        (widget) => widget is CentliIconChip && widget.size == 56,
      ),
    );
    expect(editorIcon.iconKey, 'cat_dining_tableware');
  });
}
