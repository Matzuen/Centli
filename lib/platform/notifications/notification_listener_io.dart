import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/services.dart';

import 'dropped_notification.dart';
import 'preview_overlay_outcome.dart';
import 'notification_parse.dart';
import 'ai_noti_trace.dart';

export 'dropped_notification.dart';
export 'preview_overlay_outcome.dart';

/// IO platforms: real MethodChannel on Android; graceful no-op elsewhere
/// (Windows / macOS / Linux / iOS).
abstract final class NotificationCaptureStub {
  static const String channelName = 'centli/notification_capture';
  static const int templateVersion = 3;

  static const MethodChannel _channel = MethodChannel(channelName);

  static Future<void> Function(Map<String, dynamic> raw)? _onCapture;
  static bool _bound = false;

  /// Deep-link from local-push tap (`open_route`).
  static void Function(String route, String? pendingId, {bool review})?
  onOpenRoute;

  /// Share / deep-link payload (`pending_intake`).
  static void Function(Map<String, dynamic> payload)? onPendingIntake;

  /// Native SQLite mutated pending_captures outside Drift.
  static void Function()? onPendingDbChanged;

  /// NLS 连接状态变化（native `listener_status` 推送）。
  static void Function(ListenerConnectionStatus status)? onListenerStatus;

  static bool get supported => !kIsWeb && Platform.isAndroid;

  /// MethodChannel available for share / deeplink on Android + iOS.
  static bool get channelSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static Future<bool> isPermissionGranted() async {
    if (!supported) return false;
    try {
      final v = await _channel.invokeMethod<bool>('isPermissionGranted');
      return v ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Android 13+：是否已允许 App 弹出通知（POST_NOTIFICATIONS）。
  static Future<bool> isPostNotificationsGranted() async {
    if (!supported) return true;
    try {
      final v = await _channel.invokeMethod<bool>('isPostNotificationsGranted');
      return v ?? true;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return true;
    }
  }

  /// 弹出系统「允许发送通知」对话框。已授权或低版本直接返回 true。
  static Future<bool> requestPostNotificationsPermission() async {
    if (!supported) return true;
    try {
      final v = await _channel.invokeMethod<bool>(
        'requestPostNotificationsPermission',
      );
      return v ?? false;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return false;
    }
  }

  /// Whether NotificationListenerService.onListenerConnected has fired.
  /// Permission can be ON while this is false (OEM dropped the binding).
  static Future<bool> isListenerConnected() async {
    if (!supported) return false;
    try {
      final v = await _channel.invokeMethod<bool>('isListenerConnected');
      return v ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// 结构化监听状态（权限 / 开关 / 是否已连接 / 中文说明）。
  static Future<ListenerConnectionStatus> getListenerStatus() async {
    if (!supported) return ListenerConnectionStatus.unsupported;
    try {
      final raw = await _channel.invokeMethod<dynamic>('getListenerStatus');
      if (raw is Map) {
        return ListenerConnectionStatus.fromMap(Map<String, dynamic>.from(raw));
      }
    } on MissingPluginException {
      // older builds
    } on PlatformException {
      // ignore
    }
    final connected = await isListenerConnected();
    final enabled = await isAutoCaptureEnabled();
    final permission = await isPermissionGranted();
    return ListenerConnectionStatus(
      permission: permission,
      enabled: enabled,
      connected: connected,
      recovering: permission && enabled && !connected,
      phase: !permission
          ? 'no_permission'
          : (!enabled
                ? 'disabled'
                : (connected ? 'connected' : 'disconnected')),
      reason: '',
      message: !permission
          ? '未授予通知使用权'
          : (!enabled ? '已关闭自动记账' : (connected ? '已连接' : '已断开')),
      changedAtMs: 0,
    );
  }

  /// Soft rebind: no-op when already connected. Safe for page reload / resume.
  static Future<void> ensureListenerRebind() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('ensureListenerRebind');
    } on MissingPluginException {
      // no-op
    } on PlatformException {
      // no-op
    }
  }

  /// After [ensureListenerRebind], wait until the system fires
  /// `onListenerConnected` (cold start often needs 0.5–3s).
  static Future<bool> awaitListenerConnected({
    Duration timeout = const Duration(seconds: 5),
    Duration step = const Duration(milliseconds: 250),
  }) async {
    if (!supported) return false;
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (await isListenerConnected()) return true;
      await Future<void>.delayed(step);
    }
    return isListenerConnected();
  }

  /// Hard disable/enable of the NLS component. Only for explicit「重新连接」—
  /// calling this on every reload drops live notifications.
  static Future<void> forceListenerRebind() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('forceListenerRebind');
    } on MissingPluginException {
      // Older builds: fall back to soft.
      await ensureListenerRebind();
    } on PlatformException {
      // no-op
    }
  }

  /// 让 native 自己处理这条通知（Dart 侧失败时的兜底）。
  static Future<void> _fallbackToNativeIngest(Map<String, dynamic> raw) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<String>('nativeIngestCapture', raw);
    } on MissingPluginException {
      // 旧版本没有这个通道，只能记录。
    } on PlatformException {
      // ignore
    }
  }

  static Future<void> openPermissionSettings() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('openPermissionSettings');
    } on MissingPluginException {
      // Graceful: plugin not registered (e.g. hot-restart edge).
    } on PlatformException {
      // Ignore; user can open settings manually.
    }
  }

  static Future<void> setAutoCaptureEnabled(bool enabled) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('setAutoCaptureEnabled', enabled);
    } on MissingPluginException {
      // no-op
    } on PlatformException {
      // no-op
    }
  }

  /// Sync package watch list to native SharedPreferences (Android).
  /// Native unions this with its builtin WeChat/Alipay set.
  static Future<void> setWatchedPackages(List<String> packages) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('setWatchedPackages', packages);
    } on MissingPluginException {
      // no-op
    } on PlatformException {
      // no-op
    }
  }

  /// Push merged recognition rules JSON for native kill-path matching (T2-2).
  static Future<void> setRulesJson(String rulesJson) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('setRulesJson', rulesJson);
    } on MissingPluginException {
      // no-op
    } on PlatformException {
      // no-op
    }
  }

  static Future<bool> isAutoCaptureEnabled() async {
    if (!supported) return false;
    try {
      final v = await _channel.invokeMethod<bool>('isAutoCaptureEnabled');
      return v ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Listen for native to Dart `notification_capture` / `open_route` /
  /// `pending_intake` invokes.
  static Future<void> bind({
    required Future<void> Function(Map<String, dynamic> raw) onCapture,
  }) async {
    final captureJoinedBoundChannel = _bound && _onCapture == null;
    _onCapture = onCapture;
    await _ensureChannelHandler();
    if (captureJoinedBoundChannel && supported) {
      // Share intake may have bound the channel before the DB was ready.
      // Signal again now that a queued capture has a consumer.
      await _notifyNativeBridgeReady();
    }
  }

  /// Register handler for native share / deep-link (`pending_intake`).
  /// Binds on Android and iOS (not gated by [supported] notification listener).
  static Future<void> bindPendingIntake(
    void Function(Map<String, dynamic> payload) onIntake,
  ) async {
    onPendingIntake = onIntake;
    await _ensureChannelHandler();
  }

  static Future<void> _ensureChannelHandler() async {
    if (!channelSupported) return;
    if (_bound) return;
    _bound = true;
    _channel.setMethodCallHandler(_onMethodCall);
    await _notifyNativeBridgeReady();
  }

  static Future<void> _notifyNativeBridgeReady() async {
    try {
      await _channel.invokeMethod<void>('bridgeReady', _onCapture != null);
    } on MissingPluginException {
      // iOS / older builds may not implement yet.
    } on PlatformException {
      // ignore
    }
  }

  static Future<dynamic> _onMethodCall(MethodCall call) async {
    if (call.method == 'notification_capture') {
      final args = call.arguments;
      if (args is Map) {
        final raw = Map<String, dynamic>.from(args);
        final handler = _onCapture;
        if (handler != null) {
          // Do not await AI/network here — blocking the MethodChannel makes
          // subsequent captures stall and feels like「开了 AI 就没反应」.
          unawaited(
            handler(raw).catchError((Object e) {
              debugPrint(
                'notification_capture handler failed: ${e.runtimeType}',
              );
              // 处理失败时把 payload 交回 native：它会自己写库并推送待确认，
              // 否则这条通知会在「已交给 Dart」之后静默丢失。
              return _fallbackToNativeIngest(raw);
            }),
          );
        }
      }
      return null;
    }
    // Native bridgeReady flush：逐条 await，返回仍失败、需保留在队列的项。
    if (call.method == 'notification_capture_flush') {
      final args = call.arguments;
      if (args is! List) return <Map<String, dynamic>>[];
      final handler = _onCapture;
      final keep = <Map<String, dynamic>>[];
      for (final item in args) {
        if (item is! Map) continue;
        final raw = Map<String, dynamic>.from(item);
        if (handler == null) {
          keep.add(raw);
          continue;
        }
        try {
          await handler(raw).timeout(const Duration(seconds: 20));
        } catch (e) {
          debugPrint(
            'notification_capture_flush item failed: ${e.runtimeType}',
          );
          // A failed flush item is still in the durable native queue. Return
          // its original queue ID rather than recursively enqueueing it via
          // nativeIngestCapture or acknowledging a failure as success.
          keep.add(raw);
        }
      }
      return keep;
    }
    if (call.method == 'open_route') {
      final args = call.arguments;
      if (args is Map) {
        final map = Map<String, dynamic>.from(args);
        final route = map['route'] as String?;
        final pendingId = map['pendingId'] as String?;
        final review = map['review'] == true;
        if (route != null && route.isNotEmpty) {
          onOpenRoute?.call(route, pendingId, review: review);
        }
      }
      return null;
    }
    if (call.method == 'pending_db_changed') {
      onPendingDbChanged?.call();
      return null;
    }
    if (call.method == 'listener_status') {
      final args = call.arguments;
      if (args is Map) {
        final status = ListenerConnectionStatus.fromMap(
          Map<String, dynamic>.from(args),
        );
        onListenerStatus?.call(status);
      }
      return null;
    }
    if (call.method == 'overlay_action') {
      final args = call.arguments;
      if (args is Map) {
        final raw = Map<String, dynamic>.from(args);
        unawaited(_recordOverlayAction(raw));
      }
      return null;
    }
    if (call.method == 'pending_intake') {
      final args = call.arguments;
      if (args is Map) {
        onPendingIntake?.call(Map<String, dynamic>.from(args));
      }
      return null;
    }
    throw MissingPluginException(
      'No handler for method ${call.method} on $channelName',
    );
  }

  /// Native 悬浮窗 / 通知栏 入账或忽略 → 「最近处理」.
  static Future<void> _recordOverlayAction(Map<String, dynamic> raw) async {
    try {
      final action = raw['action']?.toString() ?? '';
      final pkg = raw['pkg']?.toString() ?? '';
      final title = raw['title']?.toString() ?? '';
      final text = raw['text']?.toString();
      final currency = raw['currency']?.toString() ?? 'CNY';
      final amountMinor = (raw['amountMinor'] as num?)?.toInt();
      final categoryName = raw['categoryName']?.toString();
      final accountName = raw['accountName']?.toString();
      final note = raw['note']?.toString();
      final source = raw['source']?.toString() ?? 'overlay';
      final kind = switch (action) {
        'confirm' => AiNotiTraceKinds.overlayConfirm,
        'ignore' => AiNotiTraceKinds.overlayIgnore,
        _ => null,
      };
      if (kind == null) {
        debugPrint('overlay_action unknown action=$action');
        return;
      }
      final buf = StringBuffer(source == 'shade' ? '来源: 通知栏操作' : '来源: 悬浮窗');
      if (amountMinor != null && amountMinor > 0) {
        final major = (amountMinor / 100).toStringAsFixed(2);
        buf.write('\n金额: $major $currency');
      }
      if (categoryName != null && categoryName.trim().isNotEmpty) {
        buf.write('\n分类: ${categoryName.trim()}');
      }
      if (accountName != null && accountName.trim().isNotEmpty) {
        buf.write('\n账户: ${accountName.trim()}');
      }
      if (note != null && note.trim().isNotEmpty) {
        buf.write('\n备注: ${note.trim()}');
      }
      await AiNotiTrace.record(
        pkg: pkg,
        title: title.isEmpty
            ? (action == 'confirm' ? '悬浮窗入账' : '悬浮窗忽略')
            : title,
        body: text,
        kind: kind,
        detail: raw['pendingId']?.toString(),
        recognition: buf.toString(),
      );
      await AiNotiTrace.flush();
    } catch (e, st) {
      debugPrint('overlay_action record failed: $e\n$st');
    }
  }

  static void unbind() {
    _onCapture = null;
    onPendingIntake = null;
    onListenerStatus = null;
    if (_bound && channelSupported) {
      _channel.setMethodCallHandler(null);
      _bound = false;
    }
  }

  static ParseResult parseRaw(Map<String, dynamic> raw) {
    return parseNotification(RawNotification.fromMap(raw));
  }

  /// 后台复活（周期任务）是否已排上；详情见 native `CentliResurrect`。
  static Future<bool> isResurrectScheduled() async {
    if (!supported) return false;
    try {
      final v = await _channel.invokeMethod<bool>('isResurrectScheduled');
      return v ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<bool> isBatteryOptimizationIgnored() async {
    if (!supported) return true;
    try {
      final v = await _channel.invokeMethod<bool>(
        'isBatteryOptimizationIgnored',
      );
      return v ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> openBatteryOptimizationSettings() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('openBatteryOptimizationSettings');
    } on MissingPluginException {
      // no-op
    } on PlatformException {
      // no-op
    }
  }

  /// LiteNote 式悬浮窗：是否已授予「显示在其他应用上层」。
  static Future<bool> isOverlayPermissionGranted() async {
    if (!supported) return false;
    try {
      final v = await _channel.invokeMethod<bool>('isOverlayPermissionGranted');
      return v ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<bool> isOverlayEnabled() async {
    if (!supported) return false;
    try {
      final v = await _channel.invokeMethod<bool>('isOverlayEnabled');
      return v ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> setOverlayEnabled(bool enabled) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('setOverlayEnabled', enabled);
    } on MissingPluginException {
      // no-op
    } on PlatformException {
      // no-op
    }
  }

  static Future<void> openOverlayPermissionSettings() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('openOverlayPermissionSettings');
    } on MissingPluginException {
      // no-op
    } on PlatformException {
      // no-op
    }
  }

  /// Debug-only: force-show the payment overlay with a fake pending (Android).
  /// Returns the inserted pending id, or null if unavailable / release build.
  static Future<String?> previewPaymentOverlay() async {
    final o = await previewPaymentOverlayDetailed();
    return o.pendingId;
  }

  /// Same as [previewPaymentOverlay] but distinguishes failure reasons.
  static Future<PreviewOverlayOutcome> previewPaymentOverlayDetailed() async {
    if (!supported) {
      return PreviewOverlayOutcome.unsupported();
    }
    try {
      final v = await _channel.invokeMethod<String>('previewPaymentOverlay');
      if (v == null || v.isEmpty) {
        return PreviewOverlayOutcome.failed('无法预览悬浮窗');
      }
      return PreviewOverlayOutcome.shown(v);
    } on MissingPluginException {
      return PreviewOverlayOutcome.channelFailed();
    } on PlatformException catch (e) {
      final code = e.code;
      if (code == 'denied' || code == 'not_debug') {
        return PreviewOverlayOutcome.notDebug();
      }
      if (code == 'no_ledger') {
        return PreviewOverlayOutcome.noLedger();
      }
      if (code == 'no_overlay_permission') {
        return PreviewOverlayOutcome.noOverlayPermission();
      }
      return PreviewOverlayOutcome.failed(
        e.message?.isNotEmpty == true ? e.message! : '预览失败（$code）',
      );
    }
  }

  /// System local notification: pending confirm title + optional merchant body.
  static Future<void> showPendingConfirm({
    required String pendingId,
    required String title,
    String? body,
  }) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('showPendingConfirm', {
        'pendingId': pendingId,
        'title': title,
        'body': body,
      });
    } on MissingPluginException {
      // no-op
    } on PlatformException {
      // no-op (e.g. permission denied)
    }
  }

  /// 预算约 80% 本地预警（设置可关；去重由 Dart 侧 sent-key 负责）。
  static Future<void> showBudgetWarn({
    required int notifId,
    required String title,
    required String body,
  }) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('showBudgetWarn', {
        'notifId': notifId,
        'title': title,
        'body': body,
      });
    } on MissingPluginException {
      // no-op
    } on PlatformException {
      // no-op
    }
  }

  static Future<void> cancelPendingConfirm(String pendingId) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('cancelPendingConfirm', {
        'pendingId': pendingId,
      });
    } on MissingPluginException {
      // no-op
    } on PlatformException {
      // no-op
    }
  }

  static Future<void> cancelAllPendingConfirm() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('cancelAllPendingConfirm');
    } on MissingPluginException {
      // no-op
    } on PlatformException {
      // no-op
    }
  }

  static Future<List<DroppedNotification>> getDroppedNotifications() async {
    if (!supported) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>(
        'getDroppedNotifications',
      );
      if (raw == null) return const [];
      return raw
          .whereType<Map>()
          .map(
            (e) => DroppedNotification.fromMap(Map<Object?, Object?>.from(e)),
          )
          .toList();
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  static Future<Map<String, dynamic>> getCaptureDiagnostics() async {
    if (!supported) return const {};
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getCaptureDiagnostics',
      );
      return raw ?? const {};
    } on MissingPluginException {
      return const {};
    } on PlatformException {
      return const {};
    }
  }

  static Future<void> clearDroppedNotifications() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('clearDroppedNotifications');
    } on MissingPluginException {
      // no-op
    } on PlatformException {
      // no-op
    }
  }

  static Future<void> recordDroppedNotification({
    required String pkg,
    required String title,
    String reason = 'weak',
  }) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('recordDroppedNotification', {
        'pkg': pkg,
        'title': title,
        'reason': reason,
      });
    } on MissingPluginException {
      // no-op
    } on PlatformException {
      // no-op
    }
  }

  /// Installed launchable apps: `{packageName, label}`.
  static Future<List<LaunchableAppInfo>> listLaunchableApps() async {
    if (!supported) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>(
        'listLaunchableApps',
      );
      if (raw == null) return const [];
      return raw
          .whereType<Map>()
          .map((e) {
            final m = Map<Object?, Object?>.from(e);
            final pkg = '${m['packageName'] ?? ''}'.trim();
            final label = '${m['label'] ?? ''}'.trim();
            if (pkg.isEmpty) return null;
            return LaunchableAppInfo(
              packageName: pkg,
              label: label.isEmpty ? pkg : label,
            );
          })
          .whereType<LaunchableAppInfo>()
          .toList();
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }
}

class LaunchableAppInfo {
  const LaunchableAppInfo({required this.packageName, required this.label});

  final String packageName;
  final String label;
}

/// 通知监听（NotificationListenerService）连接状态。
class ListenerConnectionStatus {
  const ListenerConnectionStatus({
    required this.permission,
    required this.enabled,
    required this.connected,
    required this.recovering,
    required this.phase,
    required this.reason,
    required this.message,
    required this.changedAtMs,
  });

  static const unsupported = ListenerConnectionStatus(
    permission: false,
    enabled: false,
    connected: false,
    recovering: false,
    phase: 'unsupported',
    reason: '',
    message: '当前平台不支持通知监听',
    changedAtMs: 0,
  );

  final bool permission;
  final bool enabled;
  final bool connected;
  final bool recovering;

  /// connected | disconnected | connecting | disabled | no_permission | unsupported
  final String phase;
  final String reason;

  /// 中文说明，可直接展示。
  final String message;
  final int changedAtMs;

  factory ListenerConnectionStatus.fromMap(Map<String, dynamic> map) {
    bool asBool(Object? v) => v == true || v == 1 || v == 'true';
    int asInt(Object? v) {
      if (v is int) return v;
      if (v is num) return v.toInt();
      return int.tryParse('$v') ?? 0;
    }

    return ListenerConnectionStatus(
      permission: asBool(map['permission']),
      enabled: asBool(map['enabled']),
      connected: asBool(map['connected']),
      recovering: asBool(map['recovering']),
      phase: '${map['phase'] ?? ''}',
      reason: '${map['reason'] ?? ''}',
      message: '${map['message'] ?? ''}',
      changedAtMs: asInt(map['changedAt']),
    );
  }
}
