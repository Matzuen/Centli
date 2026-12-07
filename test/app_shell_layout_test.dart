import 'package:centli/app/shell.dart';
import 'package:centli/app/theme.dart';
import 'package:centli/data/db/database_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  Future<void> pumpShell(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, _, shell) => AppShell(navigationShell: shell),
          branches: [
            for (final name in ['home', 'stats', 'entry', 'assets', 'me'])
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/$name',
                    builder: (_, _) => SizedBox.expand(key: ValueKey(name)),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [currentLedgerProvider.overrideWith((_) => Stream.value(null))],
        child: MaterialApp.router(
          routerConfig: router,
          theme: CentliTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('large-text narrow navigation has an unobstructed page', (
    tester,
  ) async {
    await pumpShell(tester, const Size(320, 640));
    final bar = tester.getRect(find.byKey(const Key('centli_main_bar')));
    final page = tester.getRect(find.byKey(const ValueKey('home')));
    final action = tester.getRect(
      find.byKey(const Key('centli_bookkeeping_entry')),
    );
    expect(tester.takeException(), isNull);
    expect(page.bottom, lessThanOrEqualTo(bar.top));
    expect(action.height, greaterThanOrEqualTo(48));
    expect(action.width, greaterThanOrEqualTo(48));
    await tester.tap(find.text('统计'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stats')), findsOneWidget);

    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('centli_main_bar')), findsNothing);
    expect(find.byKey(const ValueKey('stats')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide layout centres the page and quick entry opens once', (
    tester,
  ) async {
    await pumpShell(tester, const Size(1100, 780));
    final home = find.byKey(const ValueKey('home'));
    expect(tester.getSize(home).width, CentliSpacing.tabMaxWidth);
    expect(tester.getCenter(home).dx, 550);

    final context = tester.element(home);
    final first = AppShell.openQuickBookkeeping(context);
    await AppShell.openQuickBookkeeping(context);
    await tester.pumpAndSettle();
    expect(find.text('快速记账'), findsOneWidget);
    Navigator.of(context, rootNavigator: true).pop();
    await tester.pumpAndSettle();
    await first;
  });
}
