/// Default icon keys for seeded categories / accounts.
/// Kept separate from [centli_icon_catalog] so Drift open does not force-load
/// the full SVG catalog map on cold start.
library;

// First choices from the approved artwork, kept lightweight for DB seeding.
const _defaultCategoryArtwork = <String, (String, String)>{
  '餐饮': ('dining', 'cat_dining_tableware'),
  '交通': ('traffic', 'cat_traffic_commute'),
  '日用': ('daily', 'cat_daily_shopping_basket'),
  '居住': ('housing', 'cat_housing_house'),
  '娱乐': ('leisure', 'cat_leisure_gamepad'),
  '医疗': ('health', 'cat_health_first_aid_kit'),
  '教育': ('education', 'cat_education_graduation_cap'),
  '其他支出': ('other-out', 'cat_other_out_misc'),
  '工资': ('salary', 'cat_salary_salary'),
  '红包': ('gifts', 'cat_gifts_red_envelope'),
  '理财': ('invest', 'cat_invest_invest'),
  '其他收入': ('other-in', 'cat_other_in_other_in'),
  '转账': ('transfer', 'cat_transfer_transfer'),
};

(String, String)? _categoryArtwork(String name, String? kind) {
  final normalized = name.trim();
  return _defaultCategoryArtwork[normalized == '其他'
      ? (kind?.trim() == 'in' ? '其他收入' : '其他支出')
      : normalized];
}

String? defaultArtworkGroupForCategoryName(String name, {String? kind}) =>
    _categoryArtwork(name, kind)?.$1;

String? defaultIconKeyForCategoryName(String name, {String? kind}) =>
    _categoryArtwork(name, kind)?.$2;

String? defaultIconKeyForAccount({
  required String name,
  required String type,
  String? typeName,
  String? typeIcon,
}) {
  final custom = (typeIcon ?? '').trim();
  if (custom.isNotEmpty) return custom;
  final n = name.trim();
  final lower = n.toLowerCase();
  final tn = (typeName ?? '').trim();
  if (n.contains('微信') ||
      lower.contains('wechat') ||
      lower.contains('weixin')) {
    return 'wechat';
  }
  if (n.contains('支付宝') || lower.contains('alipay')) return 'alipay';
  if (n.contains('银联') || lower.contains('unionpay')) return 'unionpay';
  if (n.contains('花呗')) return 'huabei';
  if (n.contains('白条')) return 'jd_baitiao';
  if (n.contains('京东')) return 'jd_pay';
  if (n.contains('美团')) return 'meituan';
  if (n.contains('现金') || type == 'cash' || tn.contains('现金')) return 'cash';
  if (type == 'credit' || n.contains('信用') || tn.contains('信用')) {
    return 'credit_card';
  }
  if (n.contains('工商') || n.contains('工行')) return 'bank_icbc';
  if (n.contains('建设') || n.contains('建行')) return 'bank_ccb';
  if (n.contains('农业') || n.contains('农行')) return 'bank_abc';
  if (n.contains('中国银行') || n.contains('中行')) return 'bank_boc';
  if (n.contains('招商') || n.contains('招行')) return 'bank_cmb';
  if (n.contains('交通')) return 'bank_bcm';
  if (n.contains('邮储')) return 'bank_psbc';
  if (n.contains('浦发')) return 'bank_spdb';
  if (n.contains('民生')) return 'bank_cmbc';
  if (n.contains('网商')) return 'bank_mybank';
  if (n.contains('中信')) return 'bank_citic';
  if (n.contains('北京银行')) return 'bank_bob';
  if (n.contains('上海银行')) return 'bank_bosh';
  if (n.contains('光大')) return 'bank_ceb';
  if (n.contains('平安')) return 'bank_pab';
  if (n.contains('兴业')) return 'bank_cib';
  if (n.contains('广发')) return 'bank_cgb';
  if (n.contains('华夏')) return 'bank_hxb';
  if (type == 'bank' ||
      tn.contains('银行') ||
      n.contains('银行') ||
      n.contains('卡')) {
    return 'bank_card';
  }
  if (tn.contains('电子钱包') || type == 'ewallet') return 'wallet';
  return 'wallet';
}
