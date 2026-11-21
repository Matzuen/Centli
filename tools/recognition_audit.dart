import 'dart:convert';
import 'dart:io';

import 'package:centli/platform/notifications/notification_parse.dart';

/// Read-only audit of the current Dart parser. These are synthetic edge cases,
/// not a measurement of production accuracy or of the Android ingest pipeline.
void main() {
  final cases = <Map<String, Object>>[
    {
      'id': 'ordinary_payment',
      'title': '支付成功',
      'text': '向全家便利店付款成功 ¥32.80',
      'expectedMinor': 3280,
      'expectedDirection': 'out',
      'expectedOk': true,
    },
    {
      'id': 'discount_before_paid',
      'title': '支付成功',
      'text': '原价 ¥30.00，优惠 ¥2.00，实付 ¥28.00',
      'expectedMinor': 2800,
      'expectedDirection': 'out',
      'expectedOk': true,
    },
    {
      'id': 'balance_before_paid',
      'title': '支付成功',
      'text': '账户余额 ¥1,256.00，本次支付 ¥28.00',
      'expectedMinor': 2800,
      'expectedDirection': 'out',
      'expectedOk': true,
    },
    {
      'id': 'outgoing_transfer',
      'title': '转账成功',
      'text': '你已向张三转账 ¥200.00',
      'expectedMinor': 20000,
      'expectedDirection': 'out',
      'expectedOk': true,
    },
    {
      'id': 'outgoing_transfer_paid',
      'title': '转账成功',
      'text': '你已转账给张三 ¥200.00',
      'expectedMinor': 20000,
      'expectedDirection': 'out',
      'expectedOk': true,
    },
    {
      'id': 'incoming_transfer',
      'title': '转账到账',
      'text': '张三向你转账 ¥200.00',
      'expectedMinor': 20000,
      'expectedDirection': 'in',
      'expectedOk': true,
    },
    {
      'id': 'failed_payment',
      'title': '微信支付',
      'text': '支付失败，金额 ¥28.00',
      'expectedOk': false,
    },
    {
      'id': 'refund_pending',
      'title': '退款处理中',
      'text': '退款 ¥99.00 尚未到账，请等待处理',
      'expectedOk': false,
    },
    {
      'id': 'unknown_direction',
      'title': '交易提醒',
      'text': '交易金额 ¥15.80',
      'expectedOk': false,
    },
  ];
  final results = cases.map((c) {
    final result = parseNotification(
      RawNotification(
        pkg: 'com.tencent.mm',
        title: c['title']! as String,
        text: c['text']! as String,
        whenMs: 1794988800000,
      ),
    );
    final pass =
        result.ok == c['expectedOk'] &&
        (c['expectedOk'] == false ||
            (result.amountMinor == c['expectedMinor'] &&
                result.direction == c['expectedDirection']));
    return {
      ...c,
      'actual': {
        'ok': result.ok,
        'amountMinor': result.amountMinor,
        'direction': result.direction,
      },
      'matchesProposedPolicy': pass,
    };
  }).toList();
  stdout.writeln(
    const JsonEncoder.withIndent('  ').convert({
      'scope': 'Dart parser only; synthetic samples; proposed precision-first policy',
      'results': results,
    }),
  );
}
