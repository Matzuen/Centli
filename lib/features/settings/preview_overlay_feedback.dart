import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';

import '../../core/widgets/glass.dart';
import '../../platform/notifications/notification_listener_stub.dart';
import 'payment_overlay_desktop_preview.dart';

/// Shared snack / desktop-fallback handling after [previewPaymentOverlayDetailed].
///
/// Debug-only desktop preview stays behind [kReleaseMode] so release builds
/// never surface the developer entry.
Future<void> presentPreviewOverlayOutcome(
  BuildContext context,
  PreviewOverlayOutcome outcome, {
  Future<void> Function()? onShown,
}) async {
  switch (outcome.kind) {
    case PreviewOverlayKind.shown:
      showGlassSnackBar(context, '已弹出调试悬浮窗');
      if (onShown != null) await onShown();
    case PreviewOverlayKind.notDebug:
      showGlassSnackBar(context, '预览失败：仅 debug 包可用');
    case PreviewOverlayKind.noLedger:
      showGlassSnackBar(context, '预览失败：缺少账本，请先创建账本');
    case PreviewOverlayKind.noOverlayPermission:
      showGlassSnackBar(context, '预览失败：缺少悬浮窗权限');
    case PreviewOverlayKind.channelFailed:
    case PreviewOverlayKind.unsupported:
      if (!kReleaseMode) {
        await showPaymentOverlayDesktopPreview(context);
      } else {
        showGlassSnackBar(
          context,
          outcome.message ?? '预览失败：系统悬浮窗不可用',
        );
      }
    case PreviewOverlayKind.failed:
      showGlassSnackBar(context, outcome.message ?? '预览失败');
  }
}

/// PC / non-Android path: Flutter mock overlay in debug, snack in release.
Future<void> presentUnsupportedPlatformPreview(BuildContext context) async {
  if (kReleaseMode) {
    showGlassSnackBar(context, '预览失败：仅 debug 包可用');
    return;
  }
  await showPaymentOverlayDesktopPreview(context);
}
