/// Ring buffer of recent AI notification decisions — for settings UI debug.
///
/// Persisted in SharedPreferences via [NotificationCaptureStub] prefs is awkward
/// from Dart; we keep a documents-side JSON next to user rules instead.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/utils/money.dart';
import 'notification_parse.dart';

const int kAiNotiTraceMax = 50;

/// One decision/event while processing a captured notification.
class AiNotiTraceEvent {
  const AiNotiTraceEvent({
    required this.atMs,
    required this.pkg,
    required this.title,
    required this.kind,
    this.detail,
    this.ruleName,
    this.body,
    this.recognition,
    this.matchedKeywords,
  });

  final int atMs;
  final String pkg;
  final String title;

  /// Stable machine kind — see [AiNotiTraceKinds].
  final String kind;
  final String? detail;
  final String? ruleName;

  /// Original notification body (正文).
  final String? body;

  /// How local / AI recognized this notice (金额、方向、模型原文等).
  final String? recognition;

  /// Matched keyword / regex snippet from local or AI rules.
  final String? matchedKeywords;

  String get titleShort {
    final t = title.trim();
    if (t.isEmpty) return '（无标题）';
    return t.length > 40 ? '${t.substring(0, 40)}…' : t;
  }

  /// Title + body for detail dialog.
  String get originalNotification {
    final t = title.trim();
    final b = (body ?? '').trim();
    if (t.isEmpty && b.isEmpty) return '（空通知）';
    if (b.isEmpty) return t;
    if (t.isEmpty) return b;
    return '$t\n$b';
  }

  Map<String, dynamic> toJson() => {
        'atMs': atMs,
        'pkg': pkg,
        'title': title,
        'kind': kind,
        if (detail != null) 'detail': detail,
        if (ruleName != null) 'ruleName': ruleName,
        if (body != null) 'body': body,
        if (recognition != null) 'recognition': recognition,
        if (matchedKeywords != null) 'matchedKeywords': matchedKeywords,
      };

  factory AiNotiTraceEvent.fromJson(Map<String, dynamic> j) {
    return AiNotiTraceEvent(
      atMs: (j['atMs'] as num?)?.toInt() ?? 0,
      pkg: j['pkg']?.toString() ?? '',
      title: j['title']?.toString() ?? '',
      kind: j['kind']?.toString() ?? '',
      detail: j['detail']?.toString(),
      ruleName: j['ruleName']?.toString(),
      body: j['body']?.toString(),
      recognition: j['recognition']?.toString(),
      matchedKeywords: j['matchedKeywords']?.toString(),
    );
  }

  /// Short Chinese label for list UI.
  String get kindLabel {
    switch (kind) {
      case AiNotiTraceKinds.localFastPath:
        return '本地模板已识别（入账，后台再问 AI）';
      case AiNotiTraceKinds.aiOff:
        return '未开「AI 识别通知」· 仅本地';
      case AiNotiTraceKinds.aiCalledPayment:
        return 'AI 判为收付款';
      case AiNotiTraceKinds.aiCalledExclude:
        return 'AI 判为非收付款';
      case AiNotiTraceKinds.aiFailed:
        return 'AI 调用失败/超时 · 回落本地';
      case AiNotiTraceKinds.aiRateLimited:
        return 'AI 限频 · 回落本地';
      case AiNotiTraceKinds.distillCapture:
        return '已反写捕获规则';
      case AiNotiTraceKinds.distillExclude:
        return '已反写排除规则';
      case AiNotiTraceKinds.distillSkipped:
        return '未反写规则';
      case AiNotiTraceKinds.reuseCapture:
        return '命中已有 AI 捕获规则 · 已入待确认';
      case AiNotiTraceKinds.ingestDeduped:
        return '命中规则但去重 · 未新建待确认';
      case AiNotiTraceKinds.reuseExclude:
        return '命中已有 AI 排除规则';
      case AiNotiTraceKinds.localOverrideAi:
        return 'AI 判排除但本地支付模板兜底';
      case AiNotiTraceKinds.localDrop:
        return '本地弱信号 / 未识别 · 已忽略';
      case AiNotiTraceKinds.nativeDrop:
        return '原生规则丢弃 · 已忽略';
      case AiNotiTraceKinds.overlayConfirm:
        return '悬浮窗已入账';
      case AiNotiTraceKinds.overlayIgnore:
        return '悬浮窗已忽略';
      default:
        return kind;
    }
  }

  /// Where this notice went: pending / excluded / etc.
  String get destinationLabel {
    switch (kind) {
      case AiNotiTraceKinds.localFastPath:
      case AiNotiTraceKinds.reuseCapture:
      case AiNotiTraceKinds.localOverrideAi:
      case AiNotiTraceKinds.aiCalledPayment:
        return '进入待确认';
      case AiNotiTraceKinds.reuseExclude:
      case AiNotiTraceKinds.aiCalledExclude:
        return '被排除';
      case AiNotiTraceKinds.ingestDeduped:
        return '去重未新建（待确认已有或刚处理过）';
      case AiNotiTraceKinds.distillCapture:
      case AiNotiTraceKinds.distillExclude:
      case AiNotiTraceKinds.distillSkipped:
        return '规则反写';
      case AiNotiTraceKinds.aiOff:
        return '仅本地（未开 AI）';
      case AiNotiTraceKinds.aiFailed:
      case AiNotiTraceKinds.aiRateLimited:
        return 'AI 未成功 · 回落本地';
      case AiNotiTraceKinds.localDrop:
      case AiNotiTraceKinds.nativeDrop:
      case AiNotiTraceKinds.overlayIgnore:
        return '已忽略';
      case AiNotiTraceKinds.overlayConfirm:
        return '已入账';
      default:
        return '已处理';
    }
  }
}

abstract final class AiNotiTraceKinds {
  static const localFastPath = 'local_fast_path';
  static const aiOff = 'ai_off';
  static const aiCalledPayment = 'ai_payment';
  static const aiCalledExclude = 'ai_exclude';
  static const aiFailed = 'ai_failed';
  static const aiRateLimited = 'ai_rate_limited';
  static const distillCapture = 'distill_capture';
  static const distillExclude = 'distill_exclude';
  static const distillSkipped = 'distill_skipped';
  static const reuseCapture = 'reuse_capture';
  static const ingestDeduped = 'ingest_deduped';
  static const reuseExclude = 'reuse_exclude';
  static const localOverrideAi = 'local_override_ai';
  static const localDrop = 'local_drop';
  static const nativeDrop = 'native_drop';
  static const overlayConfirm = 'overlay_confirm';
  static const overlayIgnore = 'overlay_ignore';
}

/// Human-readable local template recognition for AI 处理.
String formatLocalRecognition(ParseResult parsed, {String? note}) {
  final buf = StringBuffer('来源: 本地模板');
  final tid = parsed.templateId;
  if (tid != null && tid.isNotEmpty) buf.write('\n模板: $tid');
  buf.write('\n方向: ${parsed.direction}');
  if (parsed.amountMinor != null) {
    final ccy = parsed.currency ?? 'CNY';
    buf.write('\n金额: ${fromMinor(ccy, parsed.amountMinor!)} $ccy');
  } else {
    buf.write('\n金额: （未识别）');
  }
  final m = parsed.merchant?.trim();
  if (m != null && m.isNotEmpty) buf.write('\n商户: $m');
  if (note != null && note.trim().isNotEmpty) buf.write('\n$note');
  return buf.toString();
}

abstract final class AiNotiTrace {
  static List<AiNotiTraceEvent> _events = [];
  static bool _loaded = false;
  static Future<void>? _loadFuture;

  static List<AiNotiTraceEvent> peek() =>
      List<AiNotiTraceEvent>.unmodifiable(_events);

  static Future<List<AiNotiTraceEvent>> load({bool force = false}) async {
    // 页面打开 / force 时先把内存脏数据落盘，避免「刚记了轨迹却读到旧盘」。
    if (_dirty) await flush();
    if (_loaded && !force) return peek();
    _loadFuture ??= _loadFromDisk();
    await _loadFuture;
    _loadFuture = null;
    return peek();
  }

  /// 落盘节流：调试轨迹不需要逐条落盘。
  ///
  /// 每条通知都会记 1~3 个事件，若每次都写 documents JSON，通知密集时就是
  /// 纯 IO 浪费（与 `touchDistillHit` 同一类问题）。这里内存实时更新、磁盘
  /// 最多每 [kTracePersistMs] 一次；[flush] 用于测试和页面打开前兜底。
  static const int kTracePersistMs = 2000;
  static bool _dirty = false;
  static int _lastPersistMs = 0;

  static const int _kTitleMax = 80;
  static const int _kBodyMax = 500;
  static const int _kRecognitionMax = 800;

  static Future<void> record({
    required String pkg,
    required String title,
    required String kind,
    String? detail,
    String? ruleName,
    String? body,
    String? recognition,
    String? matchedKeywords,
  }) async {
    await load();
    final ev = AiNotiTraceEvent(
      atMs: DateTime.now().millisecondsSinceEpoch,
      pkg: pkg,
      title: _clip(title, _kTitleMax),
      kind: kind,
      detail: detail,
      ruleName: ruleName,
      body: body == null ? null : _clip(body, _kBodyMax),
      recognition:
          recognition == null ? null : _clip(recognition, _kRecognitionMax),
      matchedKeywords: matchedKeywords == null || matchedKeywords.trim().isEmpty
          ? null
          : _clip(matchedKeywords.trim(), 200),
    );
    _events = [ev, ..._events];
    if (_events.length > kAiNotiTraceMax) {
      _events = _events.sublist(0, kAiNotiTraceMax);
    }
    _dirty = true;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastPersistMs < kTracePersistMs) return;
    await flush();
  }

  /// Convenience: attach [RawNotification] title/body.
  static Future<void> recordForRaw({
    required RawNotification raw,
    required String kind,
    String? detail,
    String? ruleName,
    String? recognition,
    String? matchedKeywords,
  }) {
    return record(
      pkg: raw.pkg,
      title: raw.title,
      body: raw.text,
      kind: kind,
      detail: detail,
      ruleName: ruleName,
      recognition: recognition,
      matchedKeywords: matchedKeywords,
    );
  }

  static String _clip(String s, int max) {
    final t = s.trim();
    if (t.length <= max) return t;
    return '${t.substring(0, max)}…';
  }

  /// 把节流中的事件立即写盘（测试 / 页面打开前调用）。
  static Future<void> flush() async {
    if (!_dirty) return;
    _dirty = false;
    _lastPersistMs = DateTime.now().millisecondsSinceEpoch;
    await _persist();
  }

  static Future<void> clear() async {
    _events = [];
    _loaded = true;
    _dirty = false;
    _lastPersistMs = DateTime.now().millisecondsSinceEpoch;
    await _persist();
  }

  static Future<void> _loadFromDisk() async {
    try {
      final f = await _file();
      if (!await f.exists()) {
        _events = [];
        _loaded = true;
        return;
      }
      final decoded = jsonDecode(await f.readAsString());
      if (decoded is! List) {
        _events = [];
        _loaded = true;
        return;
      }
      final list = <AiNotiTraceEvent>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        list.add(AiNotiTraceEvent.fromJson(Map<String, dynamic>.from(item)));
      }
      _events = list;
    } catch (_) {
      _events = [];
    }
    _loaded = true;
  }

  static Future<void> _persist() async {
    try {
      final f = await _file();
      await f.parent.create(recursive: true);
      await f.writeAsString(
        const JsonEncoder.withIndent('  ').convert(
          [for (final e in _events) e.toJson()],
        ),
      );
    } catch (_) {
      // Best-effort; UI can still show in-memory.
    }
  }

  static Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, 'ai_noti_trace.json'));
  }

  @visibleForTesting
  static void resetForTest() {
    _events = [];
    _loaded = true;
    _loadFuture = null;
    _dirty = false;
    _lastPersistMs = 0;
  }
}
