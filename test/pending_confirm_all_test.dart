import 'package:centli/data/db/centli_database.dart';
import 'package:centli/features/pending/pending_confirm_sheet.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('confirms prefilled captures and skips undecided amounts', () async {
    final db = CentliDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await db.seedDefaults();
    final ledger = await (db.select(db.ledgers)..limit(1)).getSingle();
    final ts = DateTime.now().millisecondsSinceEpoch;

    Future<void> add(String id, int? amount, {int parseOk = 1}) =>
        db.into(db.pendingCaptures).insert(
              PendingCapturesCompanion.insert(
                id: id,
                ledgerId: ledger.id,
                sourcePkg: 'com.tencent.mm',
                rawTitle: const Value('微信支付'),
                rawText: '消费 ¥12.00，另 ¥30.50',
                amountMinor: Value(amount),
                note: const Value('咖啡'),
                happenAt: Value(ts),
                status: 'pending',
                dedupeKey: 'k_$id',
                parseOk: Value(parseOk),
                direction: const Value('out'),
                createdAt: ts,
                updatedAt: ts,
              ),
            );
    await add('p1', 1200);
    await add('p2', null, parseOk: 0);

    final items = await (db.select(db.pendingCaptures)).get();
    final n = await confirmPendingCapturesAsSuggested(db, items);
    expect(n, 1);

    final rows = await (db.select(db.pendingCaptures)).get();
    expect(rows.firstWhere((r) => r.id == 'p1').status, 'confirmed');
    expect(rows.firstWhere((r) => r.id == 'p2').status, 'pending');
    final txns = await (db.select(db.transactions)
          ..where((t) => t.amountMinor.equals(1200)))
        .get();
    expect(txns, hasLength(1));
    expect(txns.single.type, 'out');
    expect(txns.single.categoryId, isNotNull);
  });
}
