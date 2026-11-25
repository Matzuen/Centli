import 'package:centli/app/theme.dart';
import 'package:centli/core/widgets/ledger_switcher.dart';
import 'package:centli/data/db/centli_database.dart';
import 'package:centli/data/db/database_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('pill lists ledgers and switches the current one', (
    tester,
  ) async {
    final db = CentliDatabase.forTesting(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    late Ledger travel;
    await tester.runAsync(() async {
      await db.seedDefaults();
      travel = await db.createLedgerWithDefaults(
        name: '旅行',
        switchTo: false,
      );
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: CentliTheme.light(),
          home: const Scaffold(
            body: Center(child: CentliLedgerSwitcher.pill()),
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    await tester.tap(find.byKey(const Key('ledger_switcher')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('旅行'), findsOneWidget);
    expect(find.text('管理记账本'), findsOneWidget);

    await tester.tap(find.text('旅行'));
    await tester.pump(const Duration(milliseconds: 300));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    final currentId = await tester.runAsync(
      () => db.getSetting('current_ledger_id'),
    );
    expect(currentId, travel.id);
    expect(
      find.descendant(
        of: find.byKey(const Key('ledger_switcher')),
        matching: find.text('旅行'),
      ),
      findsOneWidget,
    );
  });
}
