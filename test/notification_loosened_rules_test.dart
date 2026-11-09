import 'dart:convert';
import 'dart:io';

import 'package:centli/platform/notifications/notification_parse.dart';
import 'package:flutter_test/flutter_test.dart';

/// v10 规则：微信 / 支付宝通知**只看标题**——标题含支付 / 交易 / 收款 / 退款 /
/// 转账 / 到账 / 还款等词就解析，正文不参与过滤（正文只用来取金额）。
/// 因此这里所有用例都把关键词放在 `title`，并额外验证「关键词只在正文」
/// 时不会再被抓。
void main() {
  const alipay = 'com.eg.android.AlipayGphone';
  const wechat = 'com.tencent.mm';

  RawNotification raw(String pkg, String text, {String title = ''}) =>
      RawNotification(pkg: pkg, title: title, text: text, whenMs: 1);

  group('标题含关键词就抓 (v10)', () {
    final cases = <String, (String, String, String, int)>{
      // text -> (pkg, expected template, expected direction, minor)
      '花呗付款（无“成功”）': ('你已于 10-17 12:03 通过花呗付款 25.00 元', alipay, 'out', 2500),
      '扣款（无“成功”）': ('你有一笔 ¥12.50 的扣款，来自 星巴克', alipay, 'out', 1250),
      '纯支出': ('您有一笔 30.00 元的支出，余额 88.00 元', alipay, 'out', 3000),
      '缴费': ('电费缴费成功 ¥120.30', alipay, 'out', 12030),
      '充值': ('话费充值成功，实际支付 ¥50.00', alipay, 'out', 5000),
      '无金额符号、只有元': ('交易提醒：你消费了 18.80 元', alipay, 'out', 1880),
      '收款（无“到账”）': ('收到一笔转账 ¥200.00', alipay, 'in', 20000),
      '已退款': ('商家已退款，¥9.90 将退回余额', alipay, 'in', 990),
      '还款代扣': ('借呗还款 ¥500.00', alipay, 'out', 50000),
      '只含“微信支付”': ('微信支付凭证：商户 全家便利店 金额 15.80 元', wechat, 'out', 1580),
      '对方已收款回执': ('微信支付转账成功，对方已收款 ¥50.00', wechat, 'in', 5000),
      '领取了自己的红包回执': ('你领取了你的红包 ¥8.88', wechat, 'in', 888),
    };

    cases.forEach((label, c) {
      test(label, () {
        // 标题 = 关键词短语（真实通知的标题就是这个），正文是完整句子。
        final r = parseNotification(raw(c.$2, c.$1, title: c.$1));
        expect(r.templateId, isNotNull, reason: 'should be captured');
        expect(r.ok, isTrue, reason: 'amount should parse');
        expect(r.direction, c.$3);
        expect(r.amountMinor, c.$4);
      });
    });
  });

  group('标题即噪音时仍排除 (v10)', () {
    final excluded = <String, String>{
      '验证码': '验证码 123456，5 分钟内有效',
      '设备登录': '您在 Android 设备登录了支付宝',
      '待还提醒': '待还金额 ¥520.00，请于 10 月 20 日前还款',
      '应还提醒': '本月应还 99.00 元',
      '账单日说明': '你的账单日为每月 5 日，还款日为 20 日',
      '普通聊天': '我在忙，晚点回你',
      '拍一拍': '张三 拍了拍我',
    };
    // Alipay marketing / PSA noise from「最近处理」已忽略样例（仅测支付宝标题门控）。
    final alipayNoise = <String, String>{
      '会员积分': '49个支付宝会员积分待领取',
      '出行卡推销': '【支付宝出行】4.9元开通出行进阶卡',
      '花呗退款规则': '花呗退款规则详解',
      '医保缴费广告': '湖南省城乡居民医保缴费开始',
      '退款路径说明': '花呗还款后退款路径官方说明',
    };

    excluded.forEach((label, text) {
      test(label, () {
        // Noise words must be in the TITLE to be excluded (title-only rules).
        final alipayR = parseNotification(raw(alipay, text, title: text));
        final wechatR = parseNotification(raw(wechat, text, title: text));
        expect(alipayR.templateId, isNull, reason: 'alipay: $text');
        expect(wechatR.templateId, isNull, reason: 'wechat: $text');
      });
    });

    alipayNoise.forEach((label, title) {
      test('支付宝噪声 · $label', () {
        final r = parseNotification(
          raw(alipay, '正文可含金额 ¥4.90 或说明', title: title),
        );
        expect(r.templateId, isNull, reason: title);
      });
    });
  });

  test('assets/noti_templates.json mirrors the builtin rules (v12)', () async {
    final rawJson = await File('assets/noti_templates.json').readAsString();
    final map = jsonDecode(rawJson) as Map<String, dynamic>;
    expect(map['version'], 13);
    final list = (map['templates'] as List).cast<Map<String, dynamic>>();
    final assets = {
      for (final item in list) item['id'] as String: NotiTemplate.fromJson(item),
    };
    final builtins = {for (final t in builtinNotiTemplates()) t.id: t};

    expect(assets.keys.toSet(), builtins.keys.toSet());
    for (final entry in builtins.entries) {
      final a = assets[entry.key]!;
      final b = entry.value;
      expect(a.mustContainRegex, b.mustContainRegex, reason: entry.key);
      expect(a.excludeTextRegex, b.excludeTextRegex, reason: entry.key);
      expect(a.amountRegex, b.amountRegex, reason: entry.key);
      expect(a.direction, b.direction, reason: entry.key);
      expect(a.matchOn, b.matchOn, reason: entry.key);
      if (entry.key == 'boc_zh') {
        expect(b.matchOn, 'body', reason: 'boc uses body gate');
      } else {
        expect(b.matchOn, 'title', reason: '${entry.key} must be title-only');
      }
      expect(a.defaultAccountHint, b.defaultAccountHint, reason: entry.key);
      expect(a.packages, b.packages, reason: entry.key);
      // 主金额正则须带币种/符号；裸数字靠 yuan 回退，避免把 10-17 吃成 ¥10。
      final re = RegExp(a.amountRegex);
      expect(re.firstMatch('付款成功 ¥15.80')?.group(1), '15.80', reason: entry.key);
      expect(re.firstMatch('金额 15.80 元')?.group(1), isNull, reason: entry.key);
    }
    final ids = [for (final item in list) item['id'] as String];
    expect(ids, ['alipay_zh', 'wechat_zh', 'boc_zh']);
  });

  test('标题门控后由正文判收支', () {
    final out = parseNotification(
      raw(alipay, '向 星巴克 付款成功 ¥28.50', title: '支付成功'),
    );
    expect(out.templateId, 'alipay_zh');
    expect(out.direction, 'out');

    final income = parseNotification(
      raw(alipay, '收到一笔转账 ¥200.00', title: '交易提醒'),
    );
    expect(income.templateId, 'alipay_zh');
    expect(income.direction, 'in');

    // 正文无方向词时回退标题。
    final fromTitle = parseNotification(
      raw(wechat, '¥8.88', title: '你领取了一个红包'),
    );
    expect(fromTitle.direction, 'in');
  });

  test('assets 模板：日期不抢金额；账单退款仍进收入', () async {
    final rawJson = await File('assets/noti_templates.json').readAsString();
    final map = jsonDecode(rawJson) as Map<String, dynamic>;
    final templates = (map['templates'] as List)
        .cast<Map<String, dynamic>>()
        .map(NotiTemplate.fromJson)
        .toList();

    final pay = parseNotification(
      raw(
        alipay,
        '你已于 10-17 12:03 通过花呗付款 25.00 元',
        title: '你已于 10-17 12:03 通过花呗付款 25.00 元',
      ),
      templates,
    );
    expect(pay.ok, isTrue);
    expect(pay.amountMinor, 2500);
    expect(pay.direction, 'out');

    final refund = parseNotification(
      raw(alipay, '商家已退 ¥28.50', title: '账单退款成功'),
      templates,
    );
    expect(refund.templateId, 'alipay_zh');
    expect(refund.direction, 'in');
    expect(
      isRefundSignal(templateId: refund.templateId, title: '账单退款成功'),
      isTrue,
    );
    expect(refund.amountMinor, 2850);
  });

  test('荣耀壳标题 + 正文交易提醒支出仍抓', () {
    final r = parseNotification(
      raw(alipay, '交易提醒\n你有一笔61.72元的支出', title: '支付宝'),
    );
    expect(r.templateId, 'alipay_zh');
    expect(r.ok, isTrue);
    expect(r.amountMinor, 6172);
    expect(r.direction, 'out');
  });

  test('中行动账提醒看正文', () {
    final r = parseNotification(
      raw(
        'com.chinamworld.bocmbci',
        '借记卡动账提醒：支出 61.72 元',
        title: '您有1条消息',
      ),
    );
    expect(r.templateId, 'boc_zh');
    expect(r.ok, isTrue);
    expect(r.amountMinor, 6172);
    expect(r.direction, 'out');
  });
}
