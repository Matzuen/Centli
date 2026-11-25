import '../../core/utils/money.dart';

final _notiRegexCache = <String, RegExp>{};

/// Compiled once per pattern. A bad pattern throws and is not cached.
RegExp notiRegex(String source) =>
    _notiRegexCache.putIfAbsent(source, () => RegExp(source));

class NotiTemplate {
  const NotiTemplate({
    required this.id,
    this.name,
    required this.packages,
    this.defaultCurrency = 'CNY',
    this.titleRegex,
    this.mustContainRegex,
    this.excludeTextRegex,
    required this.amountRegex,
    this.merchantRegex,
    this.merchantFromTitle = false,
    this.defaultAccountHint,
    this.direction = 'out',
    this.matchOn = 'body',
  });

  /// Accounting directions only: `in` | `out`.
  /// Legacy `refund` / `repay` normalize to in / out (use tags/notes instead).
  static const Set<String> kDirections = {'in', 'out'};

  /// Illegal / missing → `'out'`. Legacy `refund`→`in`, `repay`→`out`.
  static String normalizeDirection(String? raw) {
    final v = raw?.trim();
    if (v == 'in' || v == 'out') return v!;
    if (v == 'refund') return 'in';
    if (v == 'repay') return 'out';
    return 'out';
  }

  final String id;

  /// Optional display name (user rules / UI). Falls back to [id].
  final String? name;
  final List<String> packages;
  final String defaultCurrency;
  final String? titleRegex;
  final String? mustContainRegex;
  final String? excludeTextRegex;
  final String amountRegex;
  final String? merchantRegex;
  final bool merchantFromTitle;
  final String? defaultAccountHint;

  /// Flow direction: `in` (income) or `out` (expense).
  final String direction;

  /// Which text the keyword rules run against: `body` (标题+正文, legacy) or
  /// `title` (只匹配通知标题 —— 正文不参与过滤). `title` is the current
  /// default for the built-in Alipay / WeChat rules.
  final String matchOn;

  bool get matchesTitleOnly => matchOn == 'title';

  /// Text the must/exclude regexes run against.
  String keywordText(RawNotification raw) =>
      matchesTitleOnly ? raw.title : raw.fullText;

  String get displayName {
    final n = name?.trim();
    if (n != null && n.isNotEmpty) return n;
    return kBuiltinTemplateNames[id] ?? id;
  }

  factory NotiTemplate.fromJson(Map<String, dynamic> j) {
    return NotiTemplate(
      id: j['id'] as String,
      name: j['name'] as String?,
      packages: (j['packages'] as List).cast<String>(),
      defaultCurrency: (j['defaultCurrency'] as String?) ?? 'CNY',
      titleRegex: j['titleRegex'] as String?,
      mustContainRegex: j['mustContainRegex'] as String?,
      excludeTextRegex: j['excludeTextRegex'] as String?,
      amountRegex: j['amountRegex'] as String,
      merchantRegex: j['merchantRegex'] as String?,
      merchantFromTitle: (j['merchantFromTitle'] as bool?) ?? false,
      defaultAccountHint: j['defaultAccountHint'] as String?,
      direction: normalizeDirection(j['direction'] as String?),
      matchOn: (j['matchOn'] as String?) ?? 'body',
    );
  }

  /// Parse + validate regex fields. Returns null on schema/regex errors.
  static NotiTemplate? tryParse(Map<String, dynamic> j) {
    try {
      final t = NotiTemplate.fromJson(j);
      t.validateRegexes();
      return t;
    } catch (_) {
      return null;
    }
  }

  /// Throws [FormatException] if any regex field is invalid.
  void validateRegexes() {
    for (final entry in [
      ('amountRegex', amountRegex),
      ('titleRegex', titleRegex),
      ('mustContainRegex', mustContainRegex),
      ('excludeTextRegex', excludeTextRegex),
      ('merchantRegex', merchantRegex),
    ]) {
      final raw = entry.$2?.trim();
      if (raw == null || raw.isEmpty) continue;
      try {
        RegExp(raw);
      } catch (e) {
        throw FormatException('${entry.$1} 正则无效: $e');
      }
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    if (name != null) 'name': name,
    'packages': packages,
    'defaultCurrency': defaultCurrency,
    'titleRegex': titleRegex,
    'mustContainRegex': mustContainRegex,
    'excludeTextRegex': excludeTextRegex,
    'amountRegex': amountRegex,
    'merchantRegex': merchantRegex,
    'merchantFromTitle': merchantFromTitle,
    'defaultAccountHint': defaultAccountHint,
    'direction': direction,
    'matchOn': matchOn,
  };

  NotiTemplate copyWith({
    String? id,
    String? name,
    List<String>? packages,
    String? defaultCurrency,
    String? titleRegex,
    String? mustContainRegex,
    String? excludeTextRegex,
    String? amountRegex,
    String? merchantRegex,
    bool? merchantFromTitle,
    String? defaultAccountHint,
    String? direction,
    String? matchOn,
    bool clearTitleRegex = false,
    bool clearMustContain = false,
    bool clearExclude = false,
    bool clearMerchantRegex = false,
    bool clearAccountHint = false,
    bool clearName = false,
  }) {
    return NotiTemplate(
      id: id ?? this.id,
      name: clearName ? null : (name ?? this.name),
      packages: packages ?? this.packages,
      defaultCurrency: defaultCurrency ?? this.defaultCurrency,
      titleRegex: clearTitleRegex ? null : (titleRegex ?? this.titleRegex),
      mustContainRegex: clearMustContain
          ? null
          : (mustContainRegex ?? this.mustContainRegex),
      excludeTextRegex: clearExclude
          ? null
          : (excludeTextRegex ?? this.excludeTextRegex),
      amountRegex: amountRegex ?? this.amountRegex,
      merchantRegex: clearMerchantRegex
          ? null
          : (merchantRegex ?? this.merchantRegex),
      merchantFromTitle: merchantFromTitle ?? this.merchantFromTitle,
      defaultAccountHint: clearAccountHint
          ? null
          : (defaultAccountHint ?? this.defaultAccountHint),
      direction: normalizeDirection(direction ?? this.direction),
      matchOn: matchOn ?? this.matchOn,
    );
  }
}

/// Friendly names for builtin template ids.
const Map<String, String> kBuiltinTemplateNames = {
  'alipay_zh': '支付宝',
  'wechat_zh': '微信',
  'boc_zh': '中国银行',
};

class RawNotification {
  const RawNotification({
    required this.pkg,
    required this.title,
    required this.text,
    required this.whenMs,
    this.key,
  });

  final String pkg;
  final String title;
  final String text;
  final int whenMs;
  final String? key;

  String get fullText => '$title\n$text';

  factory RawNotification.fromMap(Map<String, dynamic> m) {
    return RawNotification(
      pkg: m['pkg'] as String? ?? '',
      title: m['title'] as String? ?? '',
      text: m['text'] as String? ?? '',
      whenMs:
          (m['when'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
      key: m['key'] as String?,
    );
  }
}

class ParseResult {
  const ParseResult({
    this.amountMinor,
    this.currency,
    this.merchant,
    this.happenAt,
    required this.ok,
    this.templateId,
    this.accountHint,
    this.direction = 'out',
    this.directionCertain = true,
  });

  final int? amountMinor;
  final String? currency;
  final String? merchant;
  final DateTime? happenAt;
  final bool ok;
  final String? templateId;
  final String? accountHint;

  /// From matched [NotiTemplate.direction]; defaults to `'out'`.
  final String direction;

  /// False when the notification does not say whether money is in or out.
  final bool directionCertain;
}

/// Shared amount pattern: ¥/￥/$/€ + optional currency code, capture group 1 = number.
/// Must stay identical to `assets/noti_templates.json` `amountRegex` (no optional symbol —
/// otherwise dates like `10-17` become ¥10 before the real `25.00 元`).
const kAmountRegex =
    r'(?:(?:USD|EUR|CNY|HKD|TWD|JPY)\s*|(?:¥|￥|\$|€))\s*([0-9]+(?:,[0-9]{3})*(?:\.[0-9]{1,2})?)';

/// Fallback when no currency symbol: number + 元 (e.g. 还款12.54元).
const kAmountRegexYuan = r'([0-9]+(?:,[0-9]{3})*(?:\.[0-9]{1,2})?)\s*元';

/// 标题关键词（只看标题，正文不参与过滤）。
///
/// 用户规则：微信 / 支付宝的通知，只要**标题**含支付 / 交易 / 收款 / 退款 /
/// 转账 / 到账 / 还款等词就解析，不再对正文做任何过滤。
const kTitlePayWords = r'支付|付款|消费|扣款|支出|转出|汇款|缴费|充值|买单|付款码|交易';
const kTitleReceiveWords = r'收款|到账|入账|收到|转入|转入零钱|零钱转入';
const kTitleRefundWords = r'退款|退回|已退';
const kTitleRepayWords = r'还款|还清|代扣';
const kTitleTransferWords = r'转账';

/// 退款不再作为独立账单类型：记收入，并用标签/备注标记。
bool isRefundSignal({
  String? direction,
  String? templateId,
  String? title,
  String? text,
}) {
  if (direction == 'refund') return true;
  final tid = templateId?.toLowerCase() ?? '';
  if (tid.contains('refund')) return true;
  final body = '${title ?? ''}\n${text ?? ''}';
  return RegExp(kTitleRefundWords).hasMatch(body);
}

/// 还款记支出，标签「还款」（不再使用独立 direction）。
///
/// 「代扣」 alone 会出现在普通支付通知里，只在标题含还款语义时认作还款。
bool isRepaySignal({
  String? direction,
  String? templateId,
  String? title,
  String? text,
}) {
  if (direction == 'repay') return true;
  final tid = templateId?.toLowerCase() ?? '';
  if (tid.contains('repay')) return true;
  final t = title ?? '';
  final body = '$t\n${text ?? ''}';
  if (RegExp(r'待还|应还|请于|即将到期|还款提醒|账单提醒').hasMatch(body)) {
    return false;
  }
  if (RegExp(r'还款|还清').hasMatch(t)) return true;
  return RegExp(r'代扣').hasMatch(t) && RegExp(r'还款|花呗|借呗|信用购').hasMatch(body);
}

/// 标题门控：出现任一交易词即进入解析（正文不参与是否抓取）。
const kTitleCaptureWords =
    '$kTitlePayWords|$kTitleReceiveWords|$kTitleRefundWords|'
    '$kTitleRepayWords|$kTitleTransferWords|你领取了.+红包|转账成功|已转账';

/// 命中标题门控后，用正文（不足再回退标题）判断 in / out。
///
/// 优先级：退款/收款类 → 收入；还款/支付/发起转账 → 支出；默认支出。
String? inferCaptureDirectionHint({
  required String title,
  required String text,
}) => _directionHint(text) ?? _directionHint(title);

String inferCaptureDirection({required String title, required String text}) =>
    inferCaptureDirectionHint(title: title, text: text) ?? 'out';

String? _directionHint(String s) {
  final t = s.trim();
  if (t.isEmpty) return null;
  if (RegExp(r'待还|应还|请于|即将到期|还款提醒|账单提醒').hasMatch(t)) {
    // 提醒类不应单独定方向（标题门控通常已排除）。
  }
  final income = RegExp(
    '$kTitleRefundWords|$kTitleReceiveWords|'
    r'你领取了.+红包|对方已转账|对方已收款|向你转账|转账给你|收到.+转账',
  ).hasMatch(t);
  final repay =
      RegExp(r'还款|还清').hasMatch(t) ||
      (RegExp(r'代扣').hasMatch(t) && RegExp(r'还款|花呗|借呗|信用购').hasMatch(t));
  final outgoingTransfer = RegExp(
    r'你(?:已)?(?:向.{0,12})?转账(?:给|至|到)|已向.{0,12}转账|你发起了.{0,12}转账|发起.{0,4}转账|转出',
  ).hasMatch(t);
  final genericPayment = RegExp(r'支付成功|付款成功|已付款|已支付|已扣款|消费成功|扣款成功').hasMatch(t);
  final expense =
      outgoingTransfer ||
      repay ||
      genericPayment ||
      RegExp(r'付款|支付|消费|扣款|缴费|充值|买单|提现|汇款|支出').hasMatch(t);
  if (income && outgoingTransfer) return null;
  if (income) return 'in';
  if (expense) return 'out';
  return null;
}

bool isUnsettledNotificationStatus(String title, String text) => RegExp(
  r'待支付|未支付|还未支付|支付失败|付款失败|扣款失败|交易失败|转账失败|退款失败|交易关闭|自动取消|'
  r'(?:退款|转账|付款|交易).{0,4}(?:处理中|申请中|等待处理|尚未到账|未到账)',
).hasMatch('$title $text');

/// 内置规则（同时镜像到 assets/noti_templates.json）。
///
/// v11：每 App **一条**门控规则——标题含交易词才抓；**收支由正文判定**
///（正文无方向词时回退标题；再没有则默认支出）。退款/还款仍靠词打标签。
List<NotiTemplate> builtinNotiTemplates() => const [
  NotiTemplate(
    id: 'alipay_zh',
    name: '支付宝',
    packages: ['com.eg.android.AlipayGphone'],
    mustContainRegex: kTitleCaptureWords,
    excludeTextRegex: r'验证码|登录|服务通知|生活号|待还|应还|请于|即将到期|还款提醒|账单提醒|账单日|还款日|会员积分|积分待领取|兑换权益|出行进阶卡|出行券|开通出行|退款规则|退款路径|城乡居民医保|医保缴费开始',
    amountRegex: kAmountRegex,
    merchantRegex: r'(?:向|给|商户|来自|从)\s*(.+?)(?:\s|$)',
    defaultAccountHint: 'alipay',
    // 仅作兜底；实际方向见 [inferCaptureDirection]。
    direction: 'out',
    matchOn: 'title',
  ),
  NotiTemplate(
    id: 'wechat_zh',
    name: '微信',
    packages: ['com.tencent.mm'],
    mustContainRegex: kTitleCaptureWords,
    excludeTextRegex:
        r'验证码|登录|朋友圈|会话|拍了拍|互动消息|新的朋友|'
        r'待还|应还|请于|即将到期|还款提醒|账单提醒|账单日|还款日',
    amountRegex: kAmountRegex,
    merchantRegex: r'(.+?)(?:-微信支付|付款)',
    merchantFromTitle: true,
    defaultAccountHint: 'wechat',
    direction: 'out',
    matchOn: 'title',
  ),
  // 中行锁屏常见「您有1条消息 / 借记卡动账提醒」：看正文，勿只靠标题。
  NotiTemplate(
    id: 'boc_zh',
    name: '中国银行',
    packages: ['com.chinamworld.bocmbci'],
    mustContainRegex: r'动账|借记卡动账|入账|到账|支出|转账|消费|扣款|交易|收入',
    excludeTextRegex: r'验证码|登录|营销|还款提醒|账单提醒|动态码|活动',
    amountRegex: kAmountRegex,
    direction: 'out',
    matchOn: 'body',
    defaultAccountHint: 'bank_boc',
  ),
];

/// 通用壳标题（折叠摘要 / 锁屏「您有1条消息」），支付词往往只在正文。
bool isGenericNotificationTitle(String title) {
  final t = title.trim();
  if (t.isEmpty) return true;
  if (t == '支付宝' || t == '微信' || t == '微信支付' || t == '中国银行' || t == '中行') {
    return true;
  }
  if (t == '消息' || t == '通知' || t == '服务通知') return true;
  if (t.contains('条消息') || t.contains('条新通知') || t.contains('条通知')) {
    return true;
  }
  return false;
}

ParseResult parseNotification(
  RawNotification raw, [
  List<NotiTemplate>? templates,
]) {
  final list = templates ?? builtinNotiTemplates();
  // Capture templates only — distill_excl_* are handled by
  // [matchDistillExcludeRule] / native `drop` before this runs.
  final matched = list
      .where(
        (t) =>
            t.packages.contains(raw.pkg) && !(t.id.startsWith('distill_excl_')),
      )
      .toList();
  final when = DateTime.fromMillisecondsSinceEpoch(raw.whenMs, isUtc: false);

  if (isUnsettledNotificationStatus(raw.title, raw.text)) {
    return ParseResult(ok: false, happenAt: when, currency: 'CNY');
  }

  for (final t in matched) {
    try {
      if (t.titleRegex != null &&
          !notiRegex(t.titleRegex!).hasMatch(raw.title)) {
        continue;
      }
      // 门控：matchOn=title 默认只看标题；荣耀等 OEM 标题常为壳文案时，
      // 若正文命中 must 且能解析金额、且未命中 exclude，则放行。
      final keywordText = t.keywordText(raw);
      final body = raw.fullText;
      if (t.excludeTextRegex != null &&
          notiRegex(t.excludeTextRegex!).hasMatch(keywordText)) {
        continue;
      }
      var gated =
          t.mustContainRegex == null ||
          notiRegex(t.mustContainRegex!).hasMatch(keywordText);
      if (!gated &&
          t.matchesTitleOnly &&
          isGenericNotificationTitle(raw.title) &&
          t.mustContainRegex != null &&
          notiRegex(t.mustContainRegex!).hasMatch(body) &&
          (t.excludeTextRegex == null ||
              !notiRegex(t.excludeTextRegex!).hasMatch(body))) {
        final probe = _extractAmount(body, t.amountRegex, t.defaultCurrency);
        gated = probe != null;
      }
      if (!gated) continue;

      final extracted = _extractAmount(body, t.amountRegex, t.defaultCurrency);
      String? merchant;
      if (t.merchantFromTitle && raw.title.trim().isNotEmpty) {
        merchant = raw.title.trim();
        if (t.merchantRegex != null) {
          final m = notiRegex(t.merchantRegex!).firstMatch(raw.title);
          if (m != null) merchant = (m.group(1) ?? merchant).trim();
        }
      } else if (t.merchantRegex != null) {
        final m = notiRegex(t.merchantRegex!).firstMatch(body);
        if (m != null) merchant = (m.group(1) ?? '').trim();
      }

      // 标题门控 / 银行正文规则：优先用正文判收支；其余用模板方向。
      final inferDirection = t.matchesTitleOnly || t.id == 'boc_zh';
      final directionHint = inferDirection
          ? inferCaptureDirectionHint(title: raw.title, text: raw.text)
          : NotiTemplate.normalizeDirection(t.direction);
      final direction = directionHint ?? 'out';

      return ParseResult(
        amountMinor: extracted?.minor,
        currency: extracted?.currency ?? t.defaultCurrency,
        merchant: merchant?.isEmpty == true ? null : merchant,
        happenAt: when,
        ok: extracted != null && extracted.certain && directionHint != null,
        templateId: t.id,
        accountHint: t.defaultAccountHint,
        direction: direction,
        directionCertain: directionHint != null,
      );
    } catch (_) {
      // Bad regex / rule - skip and try next template (R1-3 resilience).
      continue;
    }
  }

  return ParseResult(ok: false, happenAt: when, currency: 'CNY');
}

/// Diagnostic result for the 「试一试」 UI.
class ParseExplainResult {
  const ParseExplainResult({
    required this.result,
    required this.reason,
    required this.steps,
  });

  final ParseResult result;

  /// Short Chinese summary: matched / ignored reason.
  final String reason;
  final List<String> steps;
}

/// Walk templates like [parseNotification], recording skip reasons.
ParseExplainResult explainNotificationParse(
  RawNotification raw, [
  List<NotiTemplate>? templates,
]) {
  final list = templates ?? builtinNotiTemplates();
  final when = DateTime.fromMillisecondsSinceEpoch(raw.whenMs, isUtc: false);
  final steps = <String>[];

  if (raw.title.trim().isEmpty && raw.text.trim().isEmpty) {
    return ParseExplainResult(
      result: ParseResult(ok: false, happenAt: when, currency: 'CNY'),
      reason: '标题与正文均为空',
      steps: const ['输入为空'],
    );
  }

  if (isUnsettledNotificationStatus(raw.title, raw.text)) {
    return ParseExplainResult(
      result: ParseResult(ok: false, happenAt: when, currency: 'CNY'),
      reason: '交易尚未完成或已失败，已忽略',
      steps: const ['命中未完成 / 失败状态词'],
    );
  }

  final matchedPkgs = list.where((t) => t.packages.contains(raw.pkg)).toList();
  if (matchedPkgs.isEmpty) {
    steps.add('无模板监听包名 ${raw.pkg}');
    return ParseExplainResult(
      result: ParseResult(ok: false, happenAt: when, currency: 'CNY'),
      reason: '没有匹配该包名的规则',
      steps: steps,
    );
  }

  for (final t in matchedPkgs) {
    final label = t.displayName;
    if (t.id.startsWith('distill_excl_')) {
      final keywordText = t.keywordText(raw);
      final where = t.matchesTitleOnly ? '标题' : '标题+正文';
      final must = t.mustContainRegex?.trim() ?? '';
      if (must.isNotEmpty && notiRegex(must).hasMatch(keywordText)) {
        steps.add('「$label」$where命中排除规则 mustContainRegex → 丢弃');
        return ParseExplainResult(
          result: ParseResult(
            ok: false,
            happenAt: when,
            currency: 'CNY',
            templateId: t.id,
          ),
          reason: '命中排除规则「$label」',
          steps: steps,
        );
      }
      steps.add('「$label」$where未命中排除关键词（继续）');
      continue;
    }
    if (t.titleRegex != null && !notiRegex(t.titleRegex!).hasMatch(raw.title)) {
      steps.add('「$label」标题未匹配 titleRegex');
      continue;
    }
    final keywordText = t.keywordText(raw);
    final where = t.matchesTitleOnly ? '标题' : '标题+正文';
    final body = raw.fullText;
    if (t.excludeTextRegex != null &&
        notiRegex(t.excludeTextRegex!).hasMatch(keywordText)) {
      steps.add('「$label」$where命中排除词 excludeTextRegex');
      continue;
    }
    var gated =
        t.mustContainRegex == null ||
        notiRegex(t.mustContainRegex!).hasMatch(keywordText);
    if (!gated &&
        t.matchesTitleOnly &&
        isGenericNotificationTitle(raw.title) &&
        t.mustContainRegex != null &&
        notiRegex(t.mustContainRegex!).hasMatch(body) &&
        (t.excludeTextRegex == null ||
            !notiRegex(t.excludeTextRegex!).hasMatch(body)) &&
        _extractAmount(body, t.amountRegex, t.defaultCurrency) != null) {
      gated = true;
      steps.add('「$label」标题为壳文案，改用正文门控（含金额）');
    }
    if (!gated) {
      steps.add(
        t.matchesTitleOnly
            ? '「$label」$where未含必须关键词 mustContainRegex（只看标题）'
            : '「$label」$where未含必须关键词 mustContainRegex',
      );
      continue;
    }

    final extracted = _extractAmount(body, t.amountRegex, t.defaultCurrency);
    String? merchant;
    if (t.merchantFromTitle && raw.title.trim().isNotEmpty) {
      merchant = raw.title.trim();
      if (t.merchantRegex != null) {
        final m = notiRegex(t.merchantRegex!).firstMatch(raw.title);
        if (m != null) merchant = (m.group(1) ?? merchant).trim();
      }
    } else if (t.merchantRegex != null) {
      final m = notiRegex(t.merchantRegex!).firstMatch(body);
      if (m != null) merchant = (m.group(1) ?? '').trim();
    }

    final inferDirection = t.matchesTitleOnly || t.id == 'boc_zh';
    final directionHint = inferDirection
        ? inferCaptureDirectionHint(title: raw.title, text: raw.text)
        : NotiTemplate.normalizeDirection(t.direction);
    final direction = directionHint ?? 'out';
    final result = ParseResult(
      amountMinor: extracted?.minor,
      currency: extracted?.currency ?? t.defaultCurrency,
      merchant: merchant?.isEmpty == true ? null : merchant,
      happenAt: when,
      ok: extracted != null && extracted.certain && directionHint != null,
      templateId: t.id,
      accountHint: t.defaultAccountHint,
      direction: direction,
      directionCertain: directionHint != null,
    );
    steps.add('命中「$label」(${t.id})');
    if (t.matchesTitleOnly) {
      steps.add(
        directionHint == null ? '收支方向不明确 → 需要核对' : '收支由通知内容判定 → $direction',
      );
    }
    final reason = extracted == null
        ? '已匹配规则，但未解析出唯一金额'
        : !extracted.certain
        ? '通知中有多个金额，无法确认实际交易金额'
        : directionHint == null
        ? '无法确认收支方向，需要核对'
        : '解析成功';
    return ParseExplainResult(result: result, reason: reason, steps: steps);
  }

  steps.add('所有候选规则均未通过');
  return ParseExplainResult(
    result: ParseResult(ok: false, happenAt: when, currency: 'CNY'),
    reason: '未匹配任何规则（见步骤）',
    steps: steps,
  );
}

class _ExtractedAmount {
  const _ExtractedAmount({
    required this.minor,
    required this.currency,
    this.certain = true,
  });
  final int minor;
  final String currency;
  final bool certain;
}

/// Detect currency from symbol / code near the matched amount (P1: $/€).
String detectCurrencyNearMatch(String body, RegExpMatch m, String fallback) {
  final start = m.start;
  final end = m.end;
  final windowStart = start > 12 ? start - 12 : 0;
  final window = body.substring(windowStart, end);
  final matched = m.group(0) ?? '';

  if (window.contains('€') ||
      matched.contains('€') ||
      RegExp(r'\bEUR\b', caseSensitive: false).hasMatch(window)) {
    return 'EUR';
  }
  // Prefer explicit codes over bare $.
  if (RegExp(r'\bUSD\b', caseSensitive: false).hasMatch(window) ||
      matched.toUpperCase().contains('USD')) {
    return 'USD';
  }
  if (RegExp(r'\bHKD\b', caseSensitive: false).hasMatch(window) ||
      window.contains('HK\$') ||
      matched.contains('HK\$')) {
    return 'HKD';
  }
  if (RegExp(r'\bTWD\b', caseSensitive: false).hasMatch(window) ||
      window.contains('NT\$') ||
      matched.contains('NT\$')) {
    return 'TWD';
  }
  if (RegExp(r'\bJPY\b', caseSensitive: false).hasMatch(window)) {
    return 'JPY';
  }
  if (window.contains('\$') || matched.contains('\$')) {
    return 'USD';
  }
  if (window.contains('¥') ||
      window.contains('￥') ||
      RegExp(r'\bCNY\b', caseSensitive: false).hasMatch(window)) {
    return fallback.isNotEmpty ? fallback : 'CNY';
  }
  return fallback;
}

typedef _RankedAmount = ({
  int start,
  int end,
  int minor,
  String currency,
  int score,
  bool nearExcluded,
});

_ExtractedAmount? _extractAmount(
  String body,
  String amountRegex,
  String defaultCcy,
) {
  final ranked = _rankAmounts(body, amountRegex, defaultCcy);
  if (ranked.isEmpty) return null;
  final best = ranked.first;
  final equallyRanked = ranked.where(
    (candidate) => candidate.score == best.score,
  );
  final ambiguous =
      equallyRanked.map((candidate) => candidate.minor).toSet().length > 1;
  if (best.score < 0) return null;
  return _ExtractedAmount(
    minor: best.minor,
    currency: best.currency,
    certain: !ambiguous,
  );
}

/// 通知里可能是交易金额的数字（去重，按可信度、出现顺序排列）。
///
/// 用于「识别到多个金额」时让用户点选；被「余额 / 优惠」等排除的数字不返回。
List<({int minor, String currency})> notificationAmountCandidates(
  String title,
  String text, {
  String defaultCcy = 'CNY',
  int max = 5,
}) {
  final body = '$title\n$text';
  final out = <({int minor, String currency})>[];
  for (final r in _rankAmounts(body, kAmountRegex, defaultCcy)) {
    if (r.score < 0 || r.nearExcluded || r.minor <= 0) continue;
    if (out.any((x) => x.minor == r.minor && x.currency == r.currency)) {
      continue;
    }
    out.add((minor: r.minor, currency: r.currency));
    if (out.length >= max) break;
  }
  return out;
}

List<_RankedAmount> _rankAmounts(
  String body,
  String amountRegex,
  String defaultCcy,
) {
  final candidates =
      <_RankedAmount>[];

  void collect(String pattern) {
    final re = RegExp(pattern);
    for (final m in re.allMatches(body)) {
      // Skip date fragments like 10月 / 15日 even if somehow matched.
      final end = m.end;
      final after = end < body.length ? body.substring(end, end + 1) : '';
      if (after.isNotEmpty && RegExp(r'[月日号时分秒]').hasMatch(after)) {
        continue;
      }
      final raw = (m.group(1) ?? '').replaceAll(',', '');
      final major = double.tryParse(raw);
      if (major == null) continue;
      final ccy = detectCurrencyNearMatch(body, m, defaultCcy);
      candidates.add((
        start: m.start,
        end: m.end,
        minor: toMinor(ccy, major),
        currency: ccy,
        score: 0,
        nearExcluded: false,
      ));
    }
  }

  collect(amountRegex);
  collect(kAmountRegexYuan);
  if (candidates.isEmpty) return const [];

  candidates.sort((a, b) => a.start.compareTo(b.start));
  final unique =
      <_RankedAmount>[];
  for (final candidate in candidates) {
    if (unique.any((item) => item.start == candidate.start)) continue;
    unique.add(candidate);
  }

  // Interpret each amount against the text since the previous amount. A broad
  // sliding window lets a later "实付" label incorrectly bless an earlier
  // discount or balance value.
  final ranked =
      <_RankedAmount>[];
  var previousEnd = 0;
  for (final candidate in unique) {
    final context = body.substring(previousEnd, candidate.start);
    final labels = RegExp(
      r'本次支付|本次付款|实际支付|实际付款|实际扣款|实付金额|实付款|实付|支付金额|付款金额|扣款金额|消费金额|转账金额|收款金额|退款金额|到账金额|收入金额|支出金额|已付款|已支付|已扣款|付款成功|支付成功',
    ).allMatches(context).toList(growable: false);
    final label = labels.isEmpty ? null : labels.last.group(0);
    final excludeRe = RegExp(r'余额|原价|优惠|立减|省下|应付|商品总价|商品金额|积分|返现');
    final excluded = excludeRe.hasMatch(context);
    final nearExcluded = excludeRe.hasMatch(
      labels.isEmpty ? context : context.substring(labels.last.end),
    );
    final score = excluded && label == null
        ? -4
        : switch (label) {
            '本次支付' ||
            '本次付款' ||
            '实际支付' ||
            '实际付款' ||
            '实际扣款' ||
            '实付金额' ||
            '实付款' ||
            '实付' ||
            '支付金额' ||
            '付款金额' ||
            '扣款金额' ||
            '消费金额' ||
            '转账金额' ||
            '收款金额' ||
            '退款金额' ||
            '到账金额' ||
            '收入金额' ||
            '支出金额' => 8,
            '已付款' || '已支付' || '已扣款' || '付款成功' || '支付成功' => 4,
            _ => excluded ? -4 : 0,
          };
    ranked.add((
      start: candidate.start,
      end: candidate.end,
      minor: candidate.minor,
      currency: candidate.currency,
      score: score,
      nearExcluded: nearExcluded,
    ));
    previousEnd = candidate.end;
  }

  ranked.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    return byScore != 0 ? byScore : a.start.compareTo(b.start);
  });
  return ranked;
}

String dedupeKey(RawNotification raw, ParseResult r) {
  // Content fingerprint so consecutive payments that reuse the same
  // StatusBarNotification key (WeChat/Alipay) still create separate rows.
  // tipKey uses Java String.hashCode (align NativeCaptureIngest).
  final tip = '${raw.title}\n${raw.text}'.trim().replaceAll(RegExp(r'\s+'), '');
  final tipKey = tip.isEmpty ? 'empty' : _javaStringHashHex(tip);
  final amt = r.amountMinor?.toString() ?? 'na';
  final bucket = raw.whenMs ~/ 120000; // 2-minute window
  final nk = raw.key?.trim();
  if (nk != null && nk.isNotEmpty) {
    return '${raw.pkg}|nk|$nk|$amt|$tipKey';
  }
  // Failed parses must not collapse all same-pkg notices in the window
  // into one key (that caused "first capture works, later ones vanish").
  if (!r.ok || r.amountMinor == null) {
    return '${raw.pkg}|raw|$tipKey|$bucket';
  }
  // Include body hash so same amount within 2 minutes (two coffees) are distinct.
  return '${raw.pkg}|$amt|$bucket|$tipKey';
}

/// Java `String.hashCode` → lowercase hex (matches `Integer.toHexString`).
String _javaStringHashHex(String s) {
  var h = 0;
  for (final c in s.codeUnits) {
    h = (31 * h + c) & 0xFFFFFFFF;
  }
  // Java int is signed; toHexString uses the bit pattern.
  return h.toUnsigned(32).toRadixString(16);
}

String normalizeMerchantKey(String merchant) =>
    merchant.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Map package / hint → seeded account name.
String? defaultAccountNameForPkg(String pkg, {String? hint}) {
  final h = hint ?? '';
  if (h == 'alipay' || pkg.contains('Alipay') || pkg.contains('alipay')) {
    return '支付宝';
  }
  if (h == 'wechat' || pkg.contains('tencent.mm')) {
    return '微信';
  }
  return null;
}

/// Known capture apps for mapping UI (hint → display + packages).
const List<({String hint, String label, List<String> packages})>
kCaptureAppDefs = [
  (hint: 'alipay', label: '支付宝', packages: ['com.eg.android.AlipayGphone']),
  (hint: 'wechat', label: '微信', packages: ['com.tencent.mm']),
];

String captureHintForPkg(String pkg) {
  for (final def in kCaptureAppDefs) {
    if (def.packages.contains(pkg)) return def.hint;
  }
  if (pkg.contains('Alipay') || pkg.contains('alipay')) return 'alipay';
  if (pkg.contains('tencent.mm')) return 'wechat';
  return pkg;
}

typedef PendingIngest = Future<String?> Function({
  required String ledgerId,
  required String sourcePkg,
  String? rawTitle,
  required String rawText,
  required String dedupeKey,
  int? amountMinor,
  String? currency,
  String? merchant,
  int? happenAt,
  bool parseOk,
  String? accountHint,
});

/// Debug: parse + ingest a few Alipay/WeChat samples. Returns inserted count.
Future<int> seedSamplePendingCaptures({
  required String ledgerId,
  required PendingIngest ingest,
  int Function()? nowMs,
  List<NotiTemplate>? templates,
}) async {
  final now = nowMs?.call() ?? DateTime.now().millisecondsSinceEpoch;
  final samples = <RawNotification>[
    RawNotification(
      pkg: 'com.eg.android.AlipayGphone',
      title: '支付成功',
      text: '向 星巴克咖啡 付款成功 ¥28.50',
      whenMs: now - 3600000,
    ),
    RawNotification(
      pkg: 'com.eg.android.AlipayGphone',
      title: '交易提醒',
      text: '向 全家便利店 付款 ¥15.80',
      whenMs: now - 5400000,
    ),
    RawNotification(
      pkg: 'com.tencent.mm',
      title: '星巴克咖啡-微信支付',
      text: '你已支付 ¥12.00',
      whenMs: now - 7200000,
    ),
    RawNotification(
      pkg: 'com.eg.android.AlipayGphone',
      title: '支付成功',
      text: '付款成功（无金额示例，便于测试解析失败）',
      whenMs: now - 1800000,
    ),
    RawNotification(
      pkg: 'com.eg.android.AlipayGphone',
      title: '支付成功',
      text: '付款成功 \$15.99',
      whenMs: now - 900000,
    ),
    RawNotification(
      pkg: 'com.eg.android.AlipayGphone',
      title: '支付成功',
      text: '付款成功 €9.50',
      whenMs: now - 600000,
    ),
  ];

  var added = 0;
  for (final raw in samples) {
    final parsed = parseNotification(raw, templates);
    final key = dedupeKey(raw, parsed);
    final id = await ingest(
      ledgerId: ledgerId,
      sourcePkg: raw.pkg,
      rawTitle: raw.title,
      rawText: raw.text,
      dedupeKey: key,
      amountMinor: parsed.amountMinor,
      currency: parsed.currency ?? 'CNY',
      merchant: parsed.merchant,
      happenAt: parsed.happenAt?.millisecondsSinceEpoch ?? raw.whenMs,
      parseOk: parsed.ok,
      accountHint: parsed.accountHint,
    );
    if (id != null) added++;
  }
  return added;
}

// ---------------------------------------------------------------------------
// Manual intake (share / OCR / clipboard / URL scheme)
// Slightly looser than NotificationListener: user explicitly chose the content.
// Still requires an amount OR clear payment/transfer keywords.
// ---------------------------------------------------------------------------

/// Keywords that indicate a payment / transfer / red-packet bill (send-out OK).
const kManualPayKeywords =
    r'转账成功|已转账|转账|红包|微信红包|付款给|支付成功|付款成功|已支付|微信支付|支付宝|向.+转账|收款方|交易成功|支出';

/// Chat / OTP noise to reject even on manual paths.
const kManualExcludeKeywords =
    r'验证码|登录验证|朋友圈|发来一条|拍了拍|互动消息|新的朋友|语音通话|视频通话|收到一条|发来一个红包|会话消息';

/// Guess source package from bill text (微信 / 支付宝).
String guessPkgFromText(String text) {
  final t = text;
  if (t.contains('支付宝') || t.contains('Alipay') || t.contains('alipay')) {
    return 'com.eg.android.AlipayGphone';
  }
  if (t.contains('微信') ||
      t.contains('WeChat') ||
      t.contains('微信支付') ||
      t.contains('微信红包')) {
    return 'com.tencent.mm';
  }
  return 'manual';
}

String? guessAccountHintFromText(String text) {
  final pkg = guessPkgFromText(text);
  if (pkg.contains('Alipay')) return 'alipay';
  if (pkg.contains('tencent.mm')) return 'wechat';
  return null;
}

String? _extractMerchantLoose(String body) {
  final patterns = <String>[
    r'向\s*(.+?)转账',
    r'付款给\s*(.+?)(?:\s|$|¥|￥|\d)',
    r'给\s*(.+?)\s*(?:转账|发红包|红包)',
    r'(?:商户|收款方|对方|收款人)[:：\s]*(.+?)(?:\s|$|¥|￥)',
    r'转账给\s*(.+?)(?:\s|$|¥|￥|\d)',
  ];
  for (final p in patterns) {
    final m = RegExp(p).firstMatch(body);
    if (m != null) {
      final name = (m.group(1) ?? '').trim();
      if (name.isNotEmpty && name.length < 40) return name;
    }
  }
  return null;
}

/// Parse user-chosen bill text (share / OCR / clipboard / deep link).
///
/// Returns [ParseResult] with [ParseResult.templateId] set to a synthetic id
/// like `manual_transfer_zh` when accepted, or null when rejected.
ParseResult parseManualCaptureText(
  String text, {
  String? title,
  String? pkgHint,
  DateTime? happenAt,
}) {
  final body = [
    if (title != null && title.trim().isNotEmpty) title.trim(),
    text.trim(),
  ].where((s) => s.isNotEmpty).join('\n');
  final when = happenAt ?? DateTime.now();

  if (body.trim().isEmpty) {
    return ParseResult(ok: false, happenAt: when, currency: 'CNY');
  }

  if (RegExp(kManualExcludeKeywords).hasMatch(body)) {
    return ParseResult(ok: false, happenAt: when, currency: 'CNY');
  }

  final hasKeyword = RegExp(kManualPayKeywords).hasMatch(body);
  final extracted = _extractAmount(body, kAmountRegex, 'CNY');
  final hasAmount = extracted != null;

  if (!hasAmount && !hasKeyword) {
    return ParseResult(ok: false, happenAt: when, currency: 'CNY');
  }
  if (!hasKeyword && hasAmount) {
    final hasMoneyMark = RegExp(r'¥|￥|\$|€|USD|CNY|金额|元').hasMatch(body);
    if (!hasMoneyMark) {
      return ParseResult(ok: false, happenAt: when, currency: 'CNY');
    }
  }

  final pkg = (pkgHint != null && pkgHint.isNotEmpty)
      ? pkgHint
      : guessPkgFromText(body);
  if (pkg != 'manual') {
    final raw = RawNotification(
      pkg: pkg,
      title: title ?? '',
      text: text,
      whenMs: when.millisecondsSinceEpoch,
    );
    final strict = parseNotification(raw);
    if (strict.templateId != null) {
      return strict;
    }
  }

  final merchant = _extractMerchantLoose(body);
  final hint = guessAccountHintFromText(body);
  final isTransfer = RegExp(r'转账|红包').hasMatch(body);

  return ParseResult(
    amountMinor: extracted?.minor,
    currency: extracted?.currency ?? 'CNY',
    merchant: merchant,
    happenAt: when,
    ok: extracted != null,
    templateId: isTransfer ? 'manual_transfer_zh' : 'manual_pay_zh',
    accountHint: hint,
    direction: 'out',
  );
}

/// Build a dedupe key for manual intake (share / OCR / clipboard / URL).
String manualDedupeKey({
  required String sourceKind,
  required String body,
  required ParseResult parsed,
  int? whenMs,
}) {
  final ms = whenMs ?? DateTime.now().millisecondsSinceEpoch;
  final bucket = ms ~/ 120000;
  final tip = body.trim();
  final tipKey = tip.isEmpty ? 'empty' : tip.hashCode.toRadixString(16);
  final amt = parsed.amountMinor?.toString() ?? 'na';
  final merchant = (parsed.merchant ?? '').trim().toLowerCase();
  return 'manual|$sourceKind|$merchant|$amt|$tipKey|$bucket';
}
