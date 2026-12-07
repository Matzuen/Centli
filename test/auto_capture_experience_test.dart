import 'package:centli/app/theme.dart';
import 'package:centli/data/db/centli_database.dart';
import 'package:centli/data/db/database_provider.dart';
import 'package:centli/features/settings/auto_capture_page.dart';
import 'package:centli/features/settings/auto_capture_status_card.dart';
import 'package:centli/features/settings/permission_explain_page.dart';
import 'package:centli/platform/notifications/notification_listener_stub.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

ListenerConnectionStatus _status({
  bool permission = true,
  bool enabled = true,
  bool connected = false,
  String phase = 'disconnected',
}) => ListenerConnectionStatus(
  permission: permission,
  enabled: enabled,
  connected: connected,
  recovering: phase == 'connecting',
  phase: phase,
  message: '',
  reason: '',
  changedAtMs: 0,
);

void _narrowScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(300, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _largeText(BuildContext context, Widget? child) => MediaQuery(
  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(2)),
  child: child!,
);

void main() {
  test('a connection never overrides authorization or user intent', () {
    AutoCapturePhase phase(ListenerConnectionStatus status) =>
        autoCapturePhase(supported: true, status: status);
    expect(
      phase(_status(permission: false, connected: true)),
      AutoCapturePhase.needsPermission,
    );
    expect(
      phase(_status(enabled: false, connected: true)),
      AutoCapturePhase.disabled,
    );
    expect(phase(_status(connected: true)), AutoCapturePhase.listening);
    expect(phase(_status(phase: 'connecting')), AutoCapturePhase.connecting);
    expect(phase(_status()), AutoCapturePhase.disconnected);
    expect(
      autoCapturePhase(supported: true, status: null),
      AutoCapturePhase.checking,
    );
    expect(
      autoCapturePhase(
        supported: true,
        status: _status(connected: true),
        readFailed: true,
      ),
      AutoCapturePhase.unavailable,
    );
  });

  testWidgets('permission and reconnect are distinct actions at 2x text', (
    tester,
  ) async {
    _narrowScreen(tester);
    var permissions = 0;
    var reconnects = 0;
    var retries = 0;
    final toggles = <bool>[];
    Future<void> pumpCard(
      ListenerConnectionStatus status, {
      bool busy = false,
      bool readFailed = false,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: CentliTheme.light(),
          builder: _largeText,
          home: Scaffold(
            body: ListView(
              padding: CentliSpacing.pagePadding,
              children: [
                AutoCaptureStatusCard(
                  supported: true,
                  status: status,
                  busy: busy,
                  readFailed: readFailed,
                  onToggle: toggles.add,
                  onPermission: () => permissions++,
                  onReconnect: () => reconnects++,
                  onRetry: () => retries++,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpCard(_status(permission: false));
    final switchFinder = find.byKey(const Key('auto_capture_switch'));
    expect(tester.widget<SwitchListTile>(switchFinder).value, isTrue);
    expect(find.text('重新连接'), findsNothing);
    await tester.tap(find.text('授予通知使用权'));
    await tester.tap(switchFinder);
    expect(toggles, [false]);
    expect(permissions, 1);
    expect(reconnects, 0);

    await pumpCard(_status());
    await tester.tap(find.text('重新连接'));
    expect(permissions, 1);
    expect(reconnects, 1);

    await pumpCard(_status(), busy: true);
    expect(tester.widget<SwitchListTile>(switchFinder).onChanged, isNull);
    expect(
      tester
          .widget<FilledButton>(
            find.byKey(const Key('auto_capture_status_action')),
          )
          .onPressed,
      isNull,
    );

    await pumpCard(_status(connected: true), readFailed: true);
    expect(find.text('正在监听支付通知'), findsNothing);
    await tester.tap(find.text('重新检查'));
    expect(retries, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'desktop shows the live pending queue before secondary settings',
    (tester) async {
      _narrowScreen(tester);
      final db = CentliDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final ledgerId = (await db.currentLedgerId())!;
      final router = GoRouter(
        initialLocation: '/me/auto',
        routes: [
          GoRoute(path: '/me/auto', builder: (_, _) => const AutoCapturePage()),
          GoRoute(
            path: '/home/pending',
            builder: (_, _) => const Scaffold(body: Text('待确认入口已打开')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp.router(
            theme: CentliTheme.light(),
            builder: _largeText,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('仅 Android 支持通知监听'), findsOneWidget);
      expect(find.byKey(const Key('auto_capture_switch')), findsNothing);
      expect(find.text('当前账本暂无待确认账单'), findsOneWidget);
      expect(find.text('从截图识别'), findsNothing);
      expect(
        tester.getTopLeft(find.text('待确认账单')).dy,
        lessThan(tester.getTopLeft(find.text('没有收到支付通知？')).dy),
      );

      await db.ingestParsedNotification(
        ledgerId: ledgerId,
        sourcePkg: 'com.eg.android.AlipayGphone',
        rawTitle: '支付成功',
        rawText: '付款 ¥20.00',
        dedupeKey: 'auto-settings-count',
        amountMinor: 2000,
        parseOk: true,
        direction: 'out',
      );
      await tester.pumpAndSettle();
      expect(find.text('当前账本有 1 条待确认账单'), findsOneWidget);
      await tester.tap(find.byKey(const Key('auto_capture_pending')));
      await tester.pumpAndSettle();
      expect(find.text('待确认入口已打开'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Flush Drift stream disposal timers while fake time can be advanced.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 1));
    },
  );

  testWidgets('non-Android permissions do not offer a system settings action', (
    tester,
  ) async {
    _narrowScreen(tester);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: CentliTheme.light(),
          builder: _largeText,
          home: const PermissionExplainPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('仅 Android 支持通知监听'), findsOneWidget);
    expect(find.text('打开系统设置'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
