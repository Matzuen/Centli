import 'package:centli/app/theme.dart';
import 'package:centli/core/icons/centli_chrome_icon.dart';
import 'package:centli/core/widgets/ledger_switcher.dart';
import 'package:centli/data/db/centli_database.dart';
import 'package:centli/data/db/database_provider.dart';
import 'package:centli/features/home/home_page.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pumpUntilVisible(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 16 && finder.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 30));
  }
  expect(finder, findsOneWidget);
}

void main() {
  const longName = '窄屏上也不会遮挡右侧按钮的家庭日常支出超长记账本名称';
  const nextName = '旅行';
  late CentliDatabase db;
  late Ledger nextLedger;

  setUp(() async {
    // Close query subscriptions before the widget test's fake clock is gone.
    db = CentliDatabase.forTesting(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    addTearDown(db.close);
    await db.seedDefaults();
    await db.createLedgerWithDefaults(name: longName);
    nextLedger = await db.createLedgerWithDefaults(
      name: nextName,
      switchTo: false,
    );
  });

  testWidgets(
    'home uses a ledger pill that fits and switches on a narrow phone',
    (tester) async {
      const screenWidth = 320.0;
      tester.view.physicalSize = const Size(screenWidth, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [databaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              theme: CentliTheme.light(),
              home: const HomePage(),
            ),
          ),
        );
        await _pumpUntilVisible(tester, find.text(longName));

        final pending = find.byKey(const Key('home_pending_entry'));
        final header = find
            .ancestor(of: pending, matching: find.byType(Row))
            .first;
        Finder inHeader(Finder finder) =>
            find.descendant(of: header, matching: finder);
        final switcher = inHeader(find.byType(CentliLedgerSwitcher));
        Finder inSwitcher(Finder finder) =>
            find.descendant(of: switcher, matching: finder);
        Finder chrome(CentliChromeIconData icon) => inSwitcher(
          find.byWidgetPredicate(
            (w) => w is CentliChromeIcon && w.icon == icon,
          ),
        );
        final pill = inSwitcher(
          find.byWidgetPredicate(
            (w) => w is Material && w.shape is StadiumBorder,
          ),
        );
        final label = inSwitcher(find.text(longName));
        final book = chrome(CentliChromeIconData.book);
        final chevron = chrome(CentliChromeIconData.chevDown);

        expect(tester.takeException(), isNull);
        expect(inHeader(find.text('首页')), findsNothing);
        expect(
          tester.widget<Material>(pill).color,
          CentliTheme.brandPrimary.withValues(alpha: 0.10),
        );
        expect(tester.widget<Text>(label).overflow, TextOverflow.ellipsis);
        expect(tester.widget<Text>(label).maxLines, 1);
        expect(tester.getCenter(book).dx, lessThan(tester.getCenter(label).dx));
        expect(
          tester.getCenter(label).dx,
          lessThan(tester.getCenter(chevron).dx),
        );

        for (final action in [
          pending,
          inHeader(find.byTooltip('搜索账单')),
          inHeader(find.byTooltip('更多记账方式')),
        ]) {
          expect(action.hitTestable(), findsOneWidget);
          final bounds = tester.getRect(action);
          expect(bounds.left, greaterThanOrEqualTo(tester.getRect(pill).right));
          expect(bounds.right, lessThanOrEqualTo(screenWidth));
        }

        await tester.tap(inSwitcher(find.byKey(const Key('ledger_switcher'))));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.text(nextName), findsOneWidget);
        await tester.tap(find.text(nextName));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        await _pumpUntilVisible(tester, inSwitcher(find.text(nextName)));

        expect(tester.getRect(pill).left, CentliSpacing.pageH);
        expect(await db.currentLedgerId(), nextLedger.id);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 1));
      }
    },
  );
}
