import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/utils/id_gen.dart';
import '../../data/db/centli_database.dart';
import 'notification_listener_stub.dart';
import 'notification_parse.dart';
import 'watched_package_resolve.dart';

/// Hot-reloadable notification templates.
///
/// Official (builtin / assets / documents) 可在 UI 编辑，写入 documents 覆盖；
/// 「恢复内置规则」仍可一键回落到 App 打包模板。
/// User rules live in a separate documents file and are merged at load:
/// `user ∪ (official − disabled)`.
///
/// The native listener receives the merged rules and watched package names so
/// custom filters also apply when the Flutter process is not running.
abstract final class NotiTemplateStore {
  static List<NotiTemplate>? _merged;
  static List<NotiTemplate> _official = const [];
  static List<NotiTemplate> _user = const [];
  static Set<String> _disabledOfficialIds = {};
  /// Side table in user JSON: distill rule createdAt / lastHitAt.
  static Map<String, DistillRuleMeta> _distillMeta = {};
  static int _version = kNotiTemplateFallbackVersion;
  static String _source = 'builtin';
  static String? _updatedAt;
  static bool _loaded = false;
  static int _lastSkippedCount = 0;
  static String? _lastLoadError;

  static const String extraWatchedPackagesKey = 'extra_watched_packages';
  static CentliDatabase? _settingsDb;

  /// Bind DB so [syncWatchedPackagesToNative] can union extras (G28).
  static void bindDatabase(CentliDatabase db) => _settingsDb = db;

  static int get version => _version;
  static String get source => _source;
  static String? get updatedAt => _updatedAt;
  static bool get isLoaded => _loaded;

  /// Skipped user-template entries from the most recent [_loadUserFile] call.
  /// Reset each load (not cumulative). First-install / missing file → 0.
  static int get lastSkippedCount => _lastSkippedCount;

  /// Structural / I/O error from the most recent [_loadUserFile], if any.
  /// Null when the file is missing (first install) or parse succeeded.
  static String? get lastLoadError => _lastLoadError;

  /// Official templates currently loaded (assets/documents/builtin), including
  /// ones the user disabled locally.
  static List<NotiTemplate> peekOfficial() =>
      List<NotiTemplate>.unmodifiable(_official);

  static List<NotiTemplate> peekUser() =>
      List<NotiTemplate>.unmodifiable(_user);

  static Set<String> peekDisabledOfficialIds() =>
      Set<String>.unmodifiable(_disabledOfficialIds);

  static Map<String, DistillRuleMeta> peekDistillMeta() =>
      Map<String, DistillRuleMeta>.unmodifiable(_distillMeta);

  static DistillRuleMeta? peekDistillMetaFor(String id) => _distillMeta[id];

  /// Active templates for the parser (user first, then enabled official).
  static List<NotiTemplate> peek() =>
      _merged ?? _merge(_user, _official, _disabledOfficialIds);

  static Future<List<NotiTemplate>> load({bool force = false}) async {
    if (_loaded && !force && _merged != null) {
      return _merged!;
    }

    // force reload 会整文件覆盖内存；先把未落盘的命中时间写出去。
    if (_distillHitsDirty) {
      await flushDistillHits();
    }

    await _loadOfficial();
    await _loadUserFile();
    _rebuildMerged();
    _loaded = true;
    // Best-effort: widen native package watch list for custom user packages.
    await syncWatchedPackagesToNative();
    return _merged!;
  }

  static Future<void> _loadOfficial() async {
    _ParsedTemplates? fromAssets;
    try {
      final raw = await rootBundle.loadString('assets/noti_templates.json');
      fromAssets = _parseOfficialJson(raw);
    } catch (_) {
      fromAssets = null;
    }

    // 1) Documents override — but only if not older than bundled assets.
    //    否则 v13 新增的中行等官方规则会被旧 documents 永久挡住。
    try {
      final doc = await _officialDocumentsFile();
      if (await doc.exists()) {
        final raw = await doc.readAsString();
        final parsed = _parseOfficialJson(raw);
        if (parsed != null) {
          final assetNewer =
              fromAssets != null && fromAssets.version > parsed.version;
          if (!assetNewer) {
            _official = parsed.templates;
            _version = parsed.version;
            _updatedAt = parsed.updatedAt;
            _source = 'documents';
            return;
          }
          // 资产更新：用 assets 覆盖内存，并回写 documents 以免下次仍读旧版。
          _official = fromAssets.templates;
          _version = fromAssets.version;
          _updatedAt = fromAssets.updatedAt;
          _source = 'assets';
          try {
            await doc.writeAsString(
              jsonEncode({
                'version': fromAssets.version,
                'updated_at': fromAssets.updatedAt,
                'templates': [
                  for (final t in fromAssets.templates) t.toJson(),
                ],
              }),
            );
          } catch (_) {
            // 回写失败仍使用 assets 内存态。
          }
          return;
        }
      }
    } catch (_) {
      // Fall through.
    }

    // 2) Bundled assets
    if (fromAssets != null) {
      _official = fromAssets.templates;
      _version = fromAssets.version;
      _updatedAt = fromAssets.updatedAt;
      _source = 'assets';
      return;
    }

    // 3) Builtin
    _official = builtinNotiTemplates();
    _version = kNotiTemplateFallbackVersion;
    _source = 'builtin';
    _updatedAt = null;
  }

  static Future<void> _loadUserFile() async {
    // Do not clear in-memory rules up front — a parse failure must not wipe
    // good state (audit §3.2). Only replace after a successful parse.
    // Reset per-load diagnostics (not cumulative across loads).
    _lastSkippedCount = 0;
    _lastLoadError = null;
    try {
      final doc = await _userDocumentsFile();
      if (!await doc.exists()) {
        // First run / no file yet: empty is correct; no warning / no error.
        if (!_loaded) {
          _user = [];
          _disabledOfficialIds = {};
          _distillMeta = {};
        }
        return;
      }
      final raw = await doc.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        // Keep previous in-memory; do not wipe.
        _lastLoadError = '规则文件格式有误（根节点不是对象）';
        return;
      }
      final map = Map<String, dynamic>.from(decoded);
      final nextDisabled = <String>{};
      final disabled = map['disabled_official_ids'];
      if (disabled is List) {
        for (final e in disabled) {
          if (e is String && e.isNotEmpty) nextDisabled.add(e);
        }
      }
      // disabled_official_ids parse failure is not counted as skipped rules.
      final list = map['templates'];
      if (list is! List) {
        _lastLoadError = '规则文件格式有误（templates 不是数组）';
        return;
      }
      final templates = <NotiTemplate>[];
      var skipped = 0;
      for (final item in list) {
        if (item is! Map) {
          skipped++;
          continue;
        }
        final parsed = NotiTemplate.tryParse(Map<String, dynamic>.from(item));
        if (parsed != null) {
          templates.add(parsed);
        } else {
          skipped++;
        }
      }
      _lastSkippedCount = skipped;
      _user = templates;
      _disabledOfficialIds = nextDisabled;
      _distillMeta = _parseDistillMeta(map['distill_meta']);
      _backfillDistillMetaLocked();
      _pruneDistillMetaLocked();
    } catch (e) {
      // Keep previous _user / _disabledOfficialIds — never silently clear.
      _lastLoadError = '读取规则文件失败: $e';
    }
  }

  static void _rebuildMerged() {
    _merged = _merge(_user, _official, _disabledOfficialIds);
  }

  static List<NotiTemplate> _merge(
    List<NotiTemplate> user,
    List<NotiTemplate> official,
    Set<String> disabled,
  ) {
    final officialById = {for (final t in official) t.id: t};
    final out = <NotiTemplate>[];
    final usedOfficial = <String>{};
    for (final u in user) {
      final o = officialById[u.id];
      if (o != null) {
        out.add(_fieldMergeUserOverOfficial(o, u));
        usedOfficial.add(u.id);
      } else {
        out.add(u);
      }
    }
    for (final t in official) {
      if (disabled.contains(t.id)) continue;
      if (usedOfficial.contains(t.id)) continue;
      out.add(t);
    }
    return out;
  }

  /// Same id: user-provided fields win; nullish user optionals fall back to official.
  static NotiTemplate _fieldMergeUserOverOfficial(
    NotiTemplate official,
    NotiTemplate user,
  ) {
    return NotiTemplate(
      id: user.id,
      name: (user.name != null && user.name!.trim().isNotEmpty)
          ? user.name
          : official.name,
      packages: user.packages.isNotEmpty ? user.packages : official.packages,
      defaultCurrency: user.defaultCurrency,
      titleRegex: user.titleRegex ?? official.titleRegex,
      mustContainRegex: user.mustContainRegex ?? official.mustContainRegex,
      excludeTextRegex: user.excludeTextRegex ?? official.excludeTextRegex,
      amountRegex: user.amountRegex,
      merchantRegex: user.merchantRegex ?? official.merchantRegex,
      merchantFromTitle: user.merchantFromTitle,
      defaultAccountHint:
          user.defaultAccountHint ?? official.defaultAccountHint,
      direction: NotiTemplate.normalizeDirection(user.direction),
      matchOn: user.matchOn,
    );
  }

  /// Test-only wrapper around [_merge].
  @visibleForTesting
  static List<NotiTemplate> mergeForTesting(
    List<NotiTemplate> user,
    List<NotiTemplate> official,
    Set<String> disabled,
  ) =>
      _merge(user, official, disabled);

  /// Compare bundled assets version with active official (documents/assets).
  /// If assets is newer (or documents missing), copy assets → documents.
  /// Does **not** touch user rules.
  static Future<TemplateUpdateResult> checkAndApplyUpdate() async {
    Map<String, dynamic>? assetsJson;
    try {
      final raw = await rootBundle.loadString('assets/noti_templates.json');
      assetsJson = jsonDecode(raw) as Map<String, dynamic>?;
    } catch (_) {
      assetsJson = null;
    }

    final assetsVersion = _readVersion(assetsJson);
    await load(force: true);
    final activeVersion = _version;
    final hadDocuments = await (await _officialDocumentsFile()).exists();

    if (assetsJson == null) {
      return TemplateUpdateResult(
        updated: false,
        activeVersion: activeVersion,
        assetsVersion: assetsVersion,
        message: '无法读取内置模板',
        source: _source,
      );
    }

    final shouldInstall = !hadDocuments || assetsVersion > activeVersion;
    if (!shouldInstall) {
      return TemplateUpdateResult(
        updated: false,
        activeVersion: activeVersion,
        assetsVersion: assetsVersion,
        message: '已是最新（v$activeVersion）',
        source: _source,
      );
    }

    final doc = await _officialDocumentsFile();
    await doc.parent.create(recursive: true);
    const encoder = JsonEncoder.withIndent('  ');
    await doc.writeAsString(encoder.convert(assetsJson));
    await load(force: true);

    return TemplateUpdateResult(
      updated: true,
      activeVersion: _version,
      assetsVersion: assetsVersion,
      message: hadDocuments
          ? '已更新到 v$_version'
          : '已写入本地覆盖 v$_version',
      source: _source,
    );
  }

  /// Force-install bundled assets into documents (user-triggered refresh).
  static Future<TemplateUpdateResult> installBundledOverride() async {
    try {
      final raw = await rootBundle.loadString('assets/noti_templates.json');
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final doc = await _officialDocumentsFile();
      await doc.parent.create(recursive: true);
      const encoder = JsonEncoder.withIndent('  ');
      await doc.writeAsString(encoder.convert(json));
      await load(force: true);
      return TemplateUpdateResult(
        updated: true,
        activeVersion: _version,
        assetsVersion: _version,
        message: '已覆盖为内置 v$_version',
        source: _source,
      );
    } catch (e) {
      return TemplateUpdateResult(
        updated: false,
        activeVersion: _version,
        assetsVersion: _version,
        message: '写入失败: $e',
        source: _source,
      );
    }
  }

  /// Empty by design — user pastes their own HTTPS URL (no invented official host).
  static const String kDefaultOfficialRulesUrl = '';

  /// Import official rules from a local JSON string (file picker / paste).
  /// Validates via [_parseOfficialJson]; version must be higher than active
  /// (same/lower → reject). Atomic write to documents. Syncs native after.
  static Future<TemplateUpdateResult> importOfficialRulesJson(String raw) async {
    await load();
    final activeVersion = _version;
    final parsed = _parseOfficialJson(raw);
    if (parsed == null || parsed.templates.isEmpty) {
      return TemplateUpdateResult(
        updated: false,
        activeVersion: activeVersion,
        assetsVersion: activeVersion,
        message: '内置规则无效或为空，已保留原规则',
        source: _source,
      );
    }
    if (parsed.version < activeVersion) {
      return TemplateUpdateResult(
        updated: false,
        activeVersion: activeVersion,
        assetsVersion: parsed.version,
        message: '版本过低（v${parsed.version} < 当前 v$activeVersion），已拒绝',
        source: _source,
      );
    }
    if (parsed.version == activeVersion && _source == 'documents') {
      return TemplateUpdateResult(
        updated: false,
        activeVersion: activeVersion,
        assetsVersion: parsed.version,
        message: '版本相同（v$activeVersion），无需写入',
        source: _source,
      );
    }
    try {
      await _persistOfficialAtomic(raw, parsed);
      await load(force: true);
      return TemplateUpdateResult(
        updated: true,
        activeVersion: _version,
        assetsVersion: parsed.version,
        message: '已导入内置规则 v$_version（${parsed.templates.length} 条）',
        source: _source,
      );
    } catch (e) {
      return TemplateUpdateResult(
        updated: false,
        activeVersion: activeVersion,
        assetsVersion: parsed.version,
        message: '写入失败，原规则未改动: $e',
        source: _source,
      );
    }
  }

  /// Download official rules from HTTPS URL → validate → write.
  static Future<TemplateUpdateResult> importOfficialRulesFromUrl(
    String url, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      return TemplateUpdateResult(
        updated: false,
        activeVersion: _version,
        assetsVersion: _version,
        message: '请填写 HTTPS 地址',
        source: _source,
      );
    }
    if (!trimmed.startsWith('https://')) {
      return TemplateUpdateResult(
        updated: false,
        activeVersion: _version,
        assetsVersion: _version,
        message: '仅支持 HTTPS 地址',
        source: _source,
      );
    }
    try {
      final client = HttpClient();
      try {
        final req = await client.getUrl(Uri.parse(trimmed)).timeout(timeout);
        final res = await req.close().timeout(timeout);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          return TemplateUpdateResult(
            updated: false,
            activeVersion: _version,
            assetsVersion: _version,
            message: '下载失败（HTTP ${res.statusCode}），原规则未改动',
            source: _source,
          );
        }
        final body = await res.transform(utf8.decoder).join().timeout(timeout);
        return await importOfficialRulesJson(body);
      } finally {
        client.close(force: true);
      }
    } catch (e) {
      return TemplateUpdateResult(
        updated: false,
        activeVersion: _version,
        assetsVersion: _version,
        message: '网络不可达或超时，原规则未改动: $e',
        source: _source,
      );
    }
  }

  /// Restore official rules from bundled assets (rollback).
  static Future<TemplateUpdateResult> rollbackOfficialToAsset() async {
    return installBundledOverride();
  }

  static Future<void> _persistOfficialAtomic(
    String raw,
    _ParsedTemplates parsed,
  ) async {
    final doc = await _officialDocumentsFile();
    await doc.parent.create(recursive: true);
    final tmp = File('${doc.path}.tmp');
    final bak = File('${doc.path}.bak');
    // Normalize JSON for stable on-disk form.
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('根节点不是对象');
    }
    final map = Map<String, dynamic>.from(decoded);
    map['version'] = parsed.version;
    if (parsed.updatedAt != null) map['updated_at'] = parsed.updatedAt;
    const encoder = JsonEncoder.withIndent('  ');
    await tmp.writeAsString(encoder.convert(map), flush: true);
    if (await doc.exists()) {
      try {
        if (await bak.exists()) await bak.delete();
        await doc.copy(bak.path);
      } catch (_) {}
    }
    if (await doc.exists()) await doc.delete();
    await tmp.rename(doc.path);
  }


  // ---------------------------------------------------------------------------
  // User rules CRUD + disable official
  // ---------------------------------------------------------------------------

  static Future<void> setOfficialDisabled(String id, bool disabled) async {
    await load();
    if (disabled) {
      _disabledOfficialIds = {..._disabledOfficialIds, id};
    } else {
      _disabledOfficialIds = {..._disabledOfficialIds}..remove(id);
    }
    await _persistUserFile();
    _rebuildMerged();
    await syncWatchedPackagesToNative();
  }

  static Future<void> upsertUserTemplate(NotiTemplate template) async {
    await load();
    final id = template.id;
    final next = <NotiTemplate>[
      for (final t in _user)
        if (t.id != id) t,
      template,
    ];
    _user = next;
    _ensureDistillMetaLocked(id);
    await _persistUserFile();
    _rebuildMerged();
    await syncWatchedPackagesToNative();
  }

  /// 是否为当前已加载的内置规则 id（含 documents 覆盖包）。
  static bool isOfficialTemplateId(String id) {
    if (id.isEmpty) return false;
    return _official.any((t) => t.id == id);
  }

  /// 编辑一条内置规则并写入 documents 覆盖包（不影响「我的规则」）。
  ///
  /// 仅允许改已有 id；新增内置规则请走导入规则包。可用
  /// [rollbackOfficialToAsset] 恢复 App 打包模板。
  static Future<void> upsertOfficialTemplate(NotiTemplate template) async {
    await load();
    final id = template.id.trim();
    if (id.isEmpty) {
      throw ArgumentError('内置规则 id 不能为空');
    }
    final idx = _official.indexWhere((t) => t.id == id);
    if (idx < 0) {
      throw StateError('找不到内置规则 $id（不能用此接口新建内置规则）');
    }
    final next = List<NotiTemplate>.from(_official);
    next[idx] = template;
    _official = next;
    final map = <String, dynamic>{
      'version': _version,
      'updated_at': DateTime.now().toIso8601String().split('T').first,
      'templates': [for (final t in _official) t.toJson()],
    };
    const encoder = JsonEncoder.withIndent('  ');
    final raw = encoder.convert(map);
    final parsed = _parseOfficialJson(raw);
    if (parsed == null || parsed.templates.isEmpty) {
      throw const FormatException('内置规则校验失败，未写入');
    }
    await _persistOfficialAtomic(raw, parsed);
    await load(force: true);
    await syncWatchedPackagesToNative();
  }

  static Future<void> deleteUserTemplate(String id) async {
    await load();
    _user = [for (final t in _user) if (t.id != id) t];
    _distillMeta = {..._distillMeta}..remove(id);
    await _persistUserFile();
    _rebuildMerged();
    await syncWatchedPackagesToNative();
  }

  /// Replace all user templates (import). Keeps current disabled-official set
  /// unless [disabledOfficialIds] is provided.
  static Future<void> replaceUserTemplates(
    List<NotiTemplate> templates, {
    Set<String>? disabledOfficialIds,
    Map<String, DistillRuleMeta>? distillMeta,
  }) async {
    await load();
    _user = List<NotiTemplate>.from(templates);
    if (disabledOfficialIds != null) {
      _disabledOfficialIds = Set<String>.from(disabledOfficialIds);
    }
    if (distillMeta != null) {
      _distillMeta = Map<String, DistillRuleMeta>.from(distillMeta);
    }
    _pruneDistillMetaLocked();
    await _persistUserFile();
    _rebuildMerged();
    await syncWatchedPackagesToNative();
  }

  /// 命中计数的落盘节流：内存实时更新，磁盘最多每 [kDistillHitPersistMs] 一次。
  ///
  /// `lastHitAt` 只用于「90 天未命中」判断，精度到分钟足够；而通知密集时
  /// 每条都写一次规则 JSON 是纯粹的 IO 浪费。
  static const int kDistillHitPersistMs = 60 * 1000;
  static int _lastHitPersistMs = 0;
  static bool _distillHitsDirty = false;

  /// Record a local match for a distill rule (capture or exclude).
  static Future<void> touchDistillHit(String id, {DateTime? now}) async {
    if (id.isEmpty) return;
    await load();
    final ts = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final prev = _distillMeta[id];
    _distillMeta = {
      ..._distillMeta,
      id: DistillRuleMeta(
        createdAtMs: prev?.createdAtMs ?? ts,
        lastHitAtMs: ts,
      ),
    };
    _distillHitsDirty = true;
    if (ts - _lastHitPersistMs < kDistillHitPersistMs) return;
    _lastHitPersistMs = ts;
    _distillHitsDirty = false;
    await _persistUserFile();
  }

  /// 把节流中的命中时间刷盘（规则页刷新 / 强制 reload 前必须调用，
  /// 否则 force load 会从磁盘盖掉内存里刚写的 lastHitAt）。
  static Future<void> flushDistillHits() async {
    if (!_distillHitsDirty) {
      _lastHitPersistMs = 0;
      return;
    }
    await _persistUserFile();
    _distillHitsDirty = false;
    _lastHitPersistMs = 0;
  }

  /// Ensure [id] has a createdAt entry (idempotent).
  static Future<void> ensureDistillMeta(String id) async {
    if (id.isEmpty) return;
    await load();
    if (_ensureDistillMetaLocked(id)) {
      await _persistUserFile();
    }
  }

  /// Apply in-memory template + meta changes from distill auto-merge.
  static Future<void> applyDistillMerge({
    required NotiTemplate survivor,
    required List<String> deleteIds,
  }) async {
    await load();
    final del = deleteIds.toSet();
    final next = <NotiTemplate>[
      for (final t in _user)
        if (!del.contains(t.id) && t.id != survivor.id) t,
      survivor,
    ];
    _user = next;
    final now = DateTime.now().millisecondsSinceEpoch;
    var created = _distillMeta[survivor.id]?.createdAtMs ?? now;
    var lastHit = _distillMeta[survivor.id]?.lastHitAtMs;
    for (final id in deleteIds) {
      final m = _distillMeta[id];
      if (m == null) continue;
      if (m.createdAtMs < created) created = m.createdAtMs;
      final h = m.lastHitAtMs;
      if (h != null && (lastHit == null || h > lastHit)) lastHit = h;
    }
    final meta = {..._distillMeta}..removeWhere((k, _) => del.contains(k));
    meta[survivor.id] = DistillRuleMeta(
      createdAtMs: created,
      lastHitAtMs: lastHit,
    );
    _distillMeta = meta;
    await _persistUserFile();
    _rebuildMerged();
    await syncWatchedPackagesToNative();
  }

  static bool _ensureDistillMetaLocked(String id) {
    if (_distillMeta.containsKey(id)) return false;
    // Only track AI-distilled ids.
    if (!(id.startsWith('distill_'))) return false;
    _distillMeta = {
      ..._distillMeta,
      id: DistillRuleMeta(
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    };
    return true;
  }

  static void _pruneDistillMetaLocked() {
    final live = {for (final t in _user) t.id};
    _distillMeta = {
      for (final e in _distillMeta.entries)
        if (live.contains(e.key)) e.key: e.value,
    };
  }

  /// Existing distill rules without meta get createdAt=now (grace period).
  static void _backfillDistillMetaLocked() {
    for (final t in _user) {
      final id = t.id;
      if (!id.startsWith('distill_')) continue;
      _ensureDistillMetaLocked(id);
    }
  }

  static Map<String, DistillRuleMeta> _parseDistillMeta(Object? raw) {
    if (raw is! Map) return {};
    final out = <String, DistillRuleMeta>{};
    for (final e in raw.entries) {
      final id = '${e.key}';
      if (id.isEmpty || e.value is! Map) continue;
      final m = Map<String, dynamic>.from(e.value as Map);
      final created = _readEpochMs(m['createdAt'] ?? m['createdAtMs']);
      if (created == null) continue;
      out[id] = DistillRuleMeta(
        createdAtMs: created,
        lastHitAtMs: _readEpochMs(m['lastHitAt'] ?? m['lastHitAtMs']),
      );
    }
    return out;
  }

  static int? _readEpochMs(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) {
      final asInt = int.tryParse(v);
      if (asInt != null) return asInt;
      return DateTime.tryParse(v)?.millisecondsSinceEpoch;
    }
    return null;
  }

  static Future<String> exportUserRulesJson() async {
    await load();
    return _encodeUserFile();
  }

  /// Import user rules JSON. Returns count of templates imported.
  static Future<int> importUserRulesJson(String raw, {bool merge = true}) async {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('根节点必须是 JSON 对象');
    }
    final map = Map<String, dynamic>.from(decoded);
    final list = map['templates'];
    if (list is! List) {
      throw const FormatException('缺少 templates 数组');
    }
    final imported = <NotiTemplate>[];
    for (final item in list) {
      if (item is! Map) {
        continue;
      }
      final parsed = NotiTemplate.tryParse(Map<String, dynamic>.from(item));
      if (parsed == null) {
        continue;
      }
      imported.add(parsed);
    }
    if (imported.isEmpty && list.isNotEmpty) {
      throw FormatException(
        '导入失败：全部 ${list.length} 条规则校验未通过（schema/正则）',
      );
    }
    Set<String>? disabled;
    final d = map['disabled_official_ids'];
    if (d is List) {
      disabled = {
        for (final e in d)
          if (e is String && e.isNotEmpty) e,
      };
    }

    final importedMeta = _parseDistillMeta(map['distill_meta']);

    await load();
    if (merge) {
      final byId = <String, NotiTemplate>{
        for (final t in _user) t.id: t,
        for (final t in imported) t.id: t,
      };
      final meta = {..._distillMeta, ...importedMeta};
      await replaceUserTemplates(
        byId.values.toList(),
        disabledOfficialIds: disabled ?? _disabledOfficialIds,
        distillMeta: meta,
      );
    } else {
      await replaceUserTemplates(
        imported,
        disabledOfficialIds: disabled ?? _disabledOfficialIds,
        distillMeta: importedMeta,
      );
    }
    return imported.length;
  }

  /// Fetch user-rules JSON from an HTTPS URL, then [importUserRulesJson].
  /// Does **not** run on startup — only when the user triggers it.
  /// Throws [FormatException] / [TimeoutException] / [HttpException]-style
  /// messages with Chinese-friendly text for the UI.
  static Future<int> importUserRulesFromUrl(
    String url, {
    bool merge = true,
    http.Client? client,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('请填写规则 JSON 的 HTTPS 地址');
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const FormatException('URL 无效');
    }
    if (uri.scheme.toLowerCase() != 'https') {
      throw const FormatException('仅支持 HTTPS 地址');
    }

    final ownsClient = client == null;
    final httpClient = client ?? http.Client();
    try {
      final res = await httpClient.get(uri).timeout(timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw FormatException('下载失败（HTTP ${res.statusCode}）');
      }
      final body = res.body;
      if (body.trim().isEmpty) {
        throw const FormatException('响应内容为空');
      }
      return await importUserRulesJson(body, merge: merge);
    } on TimeoutException {
      throw const FormatException('下载超时，请检查网络后重试');
    } on FormatException {
      rethrow;
    } on http.ClientException catch (e) {
      throw FormatException('网络错误: ${e.message}');
    } on SocketException catch (e) {
      throw FormatException('无法连接: ${e.message}');
    } catch (e) {
      if (e is FormatException) rethrow;
      // jsonDecode / schema errors propagate as FormatException from import
      if (e.toString().contains('FormatException')) rethrow;
      throw FormatException('导入失败: $e');
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  static Future<void> _persistUserFile() async {
    final doc = await _userDocumentsFile();
    await doc.parent.create(recursive: true);
    // Backup previous file before overwrite (audit §3.2).
    if (await doc.exists()) {
      try {
        final bakFile = File('${doc.path}.bak');
        await doc.copy(bakFile.path);
      } catch (_) {
        // Best-effort backup; still proceed to write.
      }
    }
    await doc.writeAsString(_encodeUserFile());
  }

  static String _encodeUserFile() {
    final metaJson = <String, dynamic>{};
    final keys = _distillMeta.keys.toList()..sort();
    for (final id in keys) {
      final m = _distillMeta[id]!;
      metaJson[id] = {
        'createdAt': DateTime.fromMillisecondsSinceEpoch(m.createdAtMs)
            .toUtc()
            .toIso8601String(),
        if (m.lastHitAtMs != null)
          'lastHitAt': DateTime.fromMillisecondsSinceEpoch(m.lastHitAtMs!)
              .toUtc()
              .toIso8601String(),
      };
    }
    final map = <String, dynamic>{
      'version': 1,
      'updated_at': DateTime.now().toIso8601String().split('T').first,
      'disabled_official_ids': _disabledOfficialIds.toList()..sort(),
      'templates': [for (final t in _user) t.toJson()],
      if (metaJson.isNotEmpty) 'distill_meta': metaJson,
    };
    return const JsonEncoder.withIndent('  ').convert(map);
  }

  /// Push union of official + user package names + rules_json to native.
  /// Safe no-op on non-Android / missing plugin.
  ///
  /// Scheme A (T2-2): native matches from this single Dart-merged source;
  /// hardcode remains fallback only when JSON empty/corrupt.
  static Future<void> syncWatchedPackagesToNative() async {
    final pkgs = <String>{};
    final rules = <Map<String, dynamic>>[];
    for (final t in peek()) {
      pkgs.addAll(t.packages);
      for (final pkg in t.packages) {
        final drop = t.id.startsWith('distill_excl_');
        rules.add({
          'pkg': pkg,
          'direction': NotiTemplate.normalizeDirection(t.direction),
          'titleRegex': t.titleRegex,
          'must': t.mustContainRegex,
          'exclude': drop ? null : t.excludeTextRegex,
          'amount': t.amountRegex,
          'merchant': t.merchantRegex,
          'merchantFromTitle': t.merchantFromTitle,
          'matchOn': t.matchOn,
          'defaultCurrency': t.defaultCurrency,
          'accountHint': t.defaultAccountHint,
          'id': t.id,
          if (drop) 'drop': true,
        });
      }
    }
    if (pkgs.isEmpty) {
      pkgs.addAll(const [
        'com.eg.android.AlipayGphone',
        'com.tencent.mm',
      ]);
    }
    // G28: persist manual joins across restart (union after template pkgs).
    pkgs.addAll(await _loadExtraWatchedPackages());
    await NotificationCaptureStub.setWatchedPackages(pkgs.toList()..sort());
    await NotificationCaptureStub.setRulesJson(jsonEncode(rules));
  }

  /// Pure helper for tests: template pkgs ∪ extras (deduped).
  @visibleForTesting
  static Set<String> unionWatchedPackages(
    Iterable<String> templatePkgs,
    Iterable<String> extras,
  ) {
    return {...templatePkgs, ...extras.where((e) => e.trim().isNotEmpty)};
  }

  static Future<List<String>> _loadExtraWatchedPackages() async {
    final db = _settingsDb;
    if (db == null) return const [];
    final raw = await db.getSetting(extraWatchedPackagesKey);
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<void> addExtraWatchedPackage(String pkg) async {
    final db = _settingsDb;
    if (db == null) return;
    final p = pkg.trim();
    if (p.isEmpty) return;
    final cur = await _loadExtraWatchedPackages();
    if (cur.contains(p)) {
      await syncWatchedPackagesToNative();
      return;
    }
    // Skip if already covered by templates.
    final templatePkgs = <String>{for (final t in peek()) ...t.packages};
    if (templatePkgs.contains(p)) {
      await syncWatchedPackagesToNative();
      return;
    }
    cur.add(p);
    await db.setSetting(extraWatchedPackagesKey, jsonEncode(cur));
    await syncWatchedPackagesToNative();
  }

  /// 「加入监听」：写入 watched + 若尚无规则则建一条宽门控用户规则。
  ///
  /// 仅加包名会走 native softAllow，前台却曾误标 `nativeIngested`，表现为无反应。
  static Future<JoinWatchResult> joinWatchPackage(
    String pkg, {
    String? displayTitle,
  }) async {
    await load();
    final resolved = resolvePackageInput(pkg);
    final packages = resolved.isNotEmpty
        ? resolved
        : (pkg.trim().isEmpty ? const <String>[] : [pkg.trim()]);
    if (packages.isEmpty) {
      return const JoinWatchResult(
        ok: false,
        message: '包名为空',
        packages: [],
        createdRule: false,
      );
    }

    final covered = peek().any(
      (t) => t.packages.any(packages.contains),
    );
    var createdRule = false;
    if (!covered) {
      final primary = packages.first;
      final label = (displayTitle?.trim().isNotEmpty == true)
          ? displayTitle!.trim()
          : _displayLabelForPkg(primary);
      final template = NotiTemplate(
        id: 'user_${newId()}',
        name: '$label · 自动监听',
        packages: packages,
        defaultCurrency: 'CNY',
        mustContainRegex:
            r'支付成功|付款成功|交易成功|消费成功|已支付|扣款|支出|转出|转入|收款|到账|入账|退款|动账|借记卡动账|交易提醒',
        excludeTextRegex: r'验证码|登录|还款提醒|账单提醒|动态码|营销|活动',
        amountRegex: kAmountRegex,
        direction: 'out',
        matchOn: 'body',
      );
      await upsertUserTemplate(template);
      createdRule = true;
    }

    for (final p in packages) {
      await addExtraWatchedPackage(p);
    }
    // upsert 已 sync；仅 covered 时也确保 native 刷新。
    if (covered) {
      await syncWatchedPackagesToNative();
    }

    final shown = packages.length == 1
        ? packages.first
        : '${packages.first} 等 ${packages.length} 个包名';
    return JoinWatchResult(
      ok: true,
      message: createdRule ? '已加入监听并创建规则：$shown' : '已加入监听：$shown',
      packages: packages,
      createdRule: createdRule,
    );
  }

  static String _displayLabelForPkg(String pkg) {
    for (final e in kKnownAppPackageAliases.entries) {
      if (e.value.contains(pkg)) return e.key;
    }
    if (pkg.contains('Alipay') || pkg.contains('alipay')) return '支付宝';
    if (pkg.contains('tencent.mm')) return '微信';
    return pkg;
  }

  static Future<File> _officialDocumentsFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, 'noti_templates.json'));
  }

  static Future<File> _userDocumentsFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, 'user_noti_templates.json'));
  }

  static _ParsedTemplates? _parseOfficialJson(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final map = Map<String, dynamic>.from(decoded);
    final list = map['templates'];
    if (list is! List) return null;
    final templates = <NotiTemplate>[];
    for (final item in list) {
      if (item is! Map) continue;
      final parsed = NotiTemplate.tryParse(Map<String, dynamic>.from(item));
      if (parsed != null) templates.add(parsed);
    }
    if (templates.isEmpty) return null;
    return _ParsedTemplates(
      version: _readVersion(map),
      updatedAt: map['updated_at'] as String?,
      templates: templates,
    );
  }

  static int _readVersion(Map<String, dynamic>? map) {
    if (map == null) return kNotiTemplateFallbackVersion;
    final v = map['version'];
    if (v is int) return v;
    if (v is num) return v.toInt();
    return kNotiTemplateFallbackVersion;
  }
}

class _ParsedTemplates {
  const _ParsedTemplates({
    required this.version,
    required this.updatedAt,
    required this.templates,
  });
  final int version;
  final String? updatedAt;
  final List<NotiTemplate> templates;
}

class TemplateUpdateResult {
  const TemplateUpdateResult({
    required this.updated,
    required this.activeVersion,
    required this.assetsVersion,
    required this.message,
    required this.source,
  });
  final bool updated;
  final int activeVersion;
  final int assetsVersion;
  final String message;
  final String source;
}

/// Keep in sync with assets/noti_templates.json `version`.
const int kNotiTemplateFallbackVersion = 13;

class JoinWatchResult {
  const JoinWatchResult({
    required this.ok,
    required this.message,
    required this.packages,
    required this.createdRule,
  });

  final bool ok;
  final String message;
  final List<String> packages;
  final bool createdRule;
}

/// Per-rule lifecycle for AI-distilled templates (side table in user JSON).
class DistillRuleMeta {
  const DistillRuleMeta({
    required this.createdAtMs,
    this.lastHitAtMs,
  });

  final int createdAtMs;
  final int? lastHitAtMs;

  /// Effective "freshness" for merge/stale: last hit, else created.
  int get activityAtMs => lastHitAtMs ?? createdAtMs;
}
