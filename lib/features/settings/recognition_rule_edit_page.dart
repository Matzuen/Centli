import 'package:flutter/material.dart';
import '../../core/icons/centli_chrome_icon.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils/id_gen.dart';
import '../../platform/notifications/notification_listener_stub.dart';
import '../../platform/notifications/notification_parse.dart';
import '../../platform/notifications/noti_template_store.dart';
import '../../platform/notifications/watched_package_resolve.dart';
import '../../app/theme.dart';
import '../../core/widgets/glass.dart';

/// 添加 / 编辑「我的规则」；也可编辑内置规则（写入本地覆盖，可一键恢复）。
class RecognitionRuleEditPage extends StatefulWidget {
  const RecognitionRuleEditPage({super.key, this.ruleId});

  final String? ruleId;

  @override
  State<RecognitionRuleEditPage> createState() =>
      _RecognitionRuleEditPageState();
}

class _RecognitionRuleEditPageState extends State<RecognitionRuleEditPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _pkgOtherCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();
  final _mustCtrl = TextEditingController();
  final _excludeCtrl = TextEditingController();
  final _amountCtrl = TextEditingController(text: kAmountRegex);
  final _merchantCtrl = TextEditingController();

  String _appChoice = 'alipay';
  String? _accountHint = 'alipay';
  String _direction = 'out';
  String _matchOn = 'body';
  String _defaultCurrency = 'CNY';
  /// Extra packages beyond the primary app choice (preserved on edit).
  List<String> _extraPackages = const [];
  bool _merchantFromTitle = false;
  bool _loading = true;
  bool _saving = false;
  String? _editingId;
  /// 正在编辑内置规则（保存走 [NotiTemplateStore.upsertOfficialTemplate]）。
  bool _editingOfficial = false;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _pkgOtherCtrl.dispose();
    _titleCtrl.dispose();
    _mustCtrl.dispose();
    _excludeCtrl.dispose();
    _amountCtrl.dispose();
    _merchantCtrl.dispose();
    super.dispose();
  }

  void _applyTemplate(NotiTemplate found, {required bool official}) {
    _editingId = found.id;
    _editingOfficial = official;
    _nameCtrl.text = found.displayName;
    final pkgs = found.packages;
    final pkg = pkgs.isNotEmpty ? pkgs.first : '';
    if (pkg == 'com.eg.android.AlipayGphone') {
      _appChoice = 'alipay';
    } else if (pkg == 'com.tencent.mm') {
      _appChoice = 'wechat';
    } else {
      _appChoice = 'other';
      _pkgOtherCtrl.text = pkg;
    }
    _extraPackages = pkgs.length > 1 ? pkgs.sublist(1) : const [];
    _titleCtrl.text = found.titleRegex ?? '';
    _mustCtrl.text = found.mustContainRegex ?? '';
    _excludeCtrl.text = found.excludeTextRegex ?? '';
    _amountCtrl.text = found.amountRegex;
    _merchantCtrl.text = found.merchantRegex ?? '';
    _merchantFromTitle = found.merchantFromTitle;
    _accountHint = found.defaultAccountHint;
    _direction = NotiTemplate.normalizeDirection(found.direction);
    _matchOn = found.matchOn == 'title' ? 'title' : 'body';
    _defaultCurrency = found.defaultCurrency.trim().isEmpty
        ? 'CNY'
        : found.defaultCurrency.trim().toUpperCase();
  }

  Future<void> _bootstrap() async {
    await NotiTemplateStore.load();
    final id = widget.ruleId;
    if (id != null && id.isNotEmpty) {
      NotiTemplate? found;
      var official = false;
      for (final t in NotiTemplateStore.peekUser()) {
        if (t.id == id) {
          found = t;
          break;
        }
      }
      if (found == null) {
        for (final t in NotiTemplateStore.peekOfficial()) {
          if (t.id == id) {
            found = t;
            official = true;
            break;
          }
        }
      }
      if (found != null) {
        _applyTemplate(found, official: official);
      }
    }
    if (!mounted) return;
    setState(() => _loading = false);
  }

  List<String> _packagesForChoice() {
    late final List<String> primary;
    switch (_appChoice) {
      case 'wechat':
        primary = const ['com.tencent.mm'];
      case 'other':
        primary = resolvePackageInput(_pkgOtherCtrl.text);
      case 'alipay':
      default:
        primary = const ['com.eg.android.AlipayGphone'];
    }
    if (primary.isEmpty) return primary;
    final seen = <String>{primary.first};
    final extras = <String>[];
    for (final p in _extraPackages) {
      final t = p.trim();
      if (t.isEmpty || !seen.add(t)) continue;
      extras.add(t);
    }
    // Alias 展开时 primary 可能已有多个包名。
    for (final p in primary.skip(1)) {
      if (seen.add(p)) extras.add(p);
    }
    return [primary.first, ...extras];
  }

  Future<void> _pickInstalledApp() async {
    final apps = await NotificationCaptureStub.listLaunchableApps();
    if (!mounted) return;
    if (apps.isEmpty) {
      showGlassSnackBar(context, '未能读取已安装应用，请手动填写包名');
      return;
    }
    final selected = await showGlassSheet<LaunchableAppInfo>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) {
        var filter = '';
        return StatefulBuilder(
          builder: (ctx, setModal) {
            final q = filter.trim().toLowerCase();
            final filtered = q.isEmpty
                ? apps
                : apps
                    .where(
                      (a) =>
                          a.label.toLowerCase().contains(q) ||
                          a.packageName.toLowerCase().contains(q),
                    )
                    .toList();
            return SizedBox(
              height: MediaQuery.sizeOf(ctx).height * 0.72,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: TextField(
                      decoration: const InputDecoration(
                        prefixIcon: CentliChromeIcon(CentliChromeIconData.search),
                        hintText: '搜索应用名或包名',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(14)),
                        ),
                      ),
                      onChanged: (v) => setModal(() => filter = v),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final a = filtered[i];
                        return ListTile(
                          title: Text(a.label),
                          subtitle: Text(
                            a.packageName,
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                          onTap: () => Navigator.pop(ctx, a),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    if (selected == null || !mounted) return;
    setState(() {
      _pkgOtherCtrl.text = selected.packageName;
      if (_nameCtrl.text.trim().isEmpty) {
        _nameCtrl.text = selected.label;
      }
    });
  }

  String? _hintForChoice() {
    if (_accountHint != null) return _accountHint;
    switch (_appChoice) {
      case 'wechat':
        return 'wechat';
      case 'alipay':
        return 'alipay';
      default:
        return null;
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_appChoice == 'other') {
      final err = packageInputError(_pkgOtherCtrl.text);
      if (err != null) {
        showGlassSnackBar(context, err);
        return;
      }
    }
    final packages = _packagesForChoice();
    if (packages.isEmpty) {
      showGlassSnackBar(context, '请填写包名或从已安装应用选择');
      return;
    }

    // Validate regex fields lightly.
    for (final entry in [
      ('标题', _titleCtrl.text),
      ('必须包含', _mustCtrl.text),
      ('排除', _excludeCtrl.text),
      ('金额', _amountCtrl.text),
      ('商户', _merchantCtrl.text),
    ]) {
      final raw = entry.$2.trim();
      if (raw.isEmpty) continue;
      try {
        RegExp(raw);
      } catch (e) {
        showGlassSnackBar(context, '${entry.$1}正则无效: $e');
        return;
      }
    }

    setState(() => _saving = true);
    try {
      final id = _editingId ?? 'user_${newId()}';
      final amount = _amountCtrl.text.trim().isEmpty
          ? kAmountRegex
          : _amountCtrl.text.trim();
      final template = NotiTemplate(
        id: id,
        name: _nameCtrl.text.trim(),
        packages: packages,
        defaultCurrency: _defaultCurrency,
        titleRegex: _nullIfEmpty(_titleCtrl.text),
        mustContainRegex: _nullIfEmpty(_mustCtrl.text),
        excludeTextRegex: _nullIfEmpty(_excludeCtrl.text),
        amountRegex: amount,
        merchantRegex: _nullIfEmpty(_merchantCtrl.text),
        merchantFromTitle: _merchantFromTitle,
        defaultAccountHint: _hintForChoice(),
        direction: _direction,
        matchOn: _matchOn,
      );
      if (_editingOfficial) {
        await NotiTemplateStore.upsertOfficialTemplate(template);
      } else {
        await NotiTemplateStore.upsertUserTemplate(template);
      }
      if (!mounted) return;
      showGlassSnackBar(
        context,
        _editingOfficial
            ? '已保存内置规则（可用「恢复内置规则」还原）'
            : '已保存',
      );
      context.pop(true);
    } catch (e) {
      if (!mounted) return;
      showGlassSnackBar(context, '保存失败: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _nullIfEmpty(String s) {
    final t = s.trim();
    return t.isEmpty ? null : t;
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = _editingId != null;
    return CentliGradientScaffold(
      appBar: AppBar(
        title: Text(
          isEdit
              ? (_editingOfficial ? '编辑内置规则' : '编辑规则')
              : '添加规则',
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('保存'),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  TextFormField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: '名称',
                      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                      hintText: '例如：银行借记通知',
                    ),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? '请填写名称' : null,
                  ),
                  const SizedBox(height: CentliSpacing.section),
                  CentliGlassDropdownField<String>(
                    labelText: '应用',
                    valueText: switch (_appChoice) {
                      'alipay' => '支付宝',
                      'wechat' => '微信',
                      _ => '其它',
                    },
                    items: [
                      CentliMenuItem(
                        value: 'alipay',
                        label: '支付宝',
                        selected: _appChoice == 'alipay',
                      ),
                      CentliMenuItem(
                        value: 'wechat',
                        label: '微信',
                        selected: _appChoice == 'wechat',
                      ),
                      CentliMenuItem(
                        value: 'other',
                        label: '其它',
                        selected: _appChoice == 'other',
                      ),
                    ],
                    onSelected: (v) {
                      setState(() {
                        _appChoice = v;
                        _extraPackages = const [];
                        if (v == 'alipay') {
                          _accountHint ??= 'alipay';
                          if (_accountHint == 'wechat') _accountHint = 'alipay';
                        } else if (v == 'wechat') {
                          if (_accountHint == 'alipay') _accountHint = 'wechat';
                        }
                      });
                    },
                  ),
                  if (_appChoice == 'other') ...[
                    const SizedBox(height: CentliSpacing.section),
                    TextFormField(
                      controller: _pkgOtherCtrl,
                      decoration: const InputDecoration(
                        labelText: '包名或应用名',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(14)),
                        ),
                        hintText: 'com.android.bankabc 或 中国农业银行',
                        helperText: '应用名会自动映射到常见银行包名；不确定请点下方选择',
                      ),
                      validator: (v) {
                        if (_appChoice != 'other') return null;
                        return packageInputError(v ?? '');
                      },
                    ),
                    const SizedBox(height: CentliSpacing.item),
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _pickInstalledApp,
                      icon: const CentliChromeIcon(CentliChromeIconData.grid),
                      label: const Text('从已安装应用选择'),
                    ),
                  ],
                  if (_extraPackages.isNotEmpty) ...[
                    const SizedBox(height: CentliSpacing.dense),
                    Text(
                      '另含包名：${_extraPackages.join('、')}（保存时保留）',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: CentliSpacing.section),
                  CentliGlassDropdownField<String?>(
                    labelText: '建议资产账户提示',
                    helperText: '用于映射到「应用 → 默认资产账户」',
                    valueText: switch (_accountHint) {
                      'alipay' => '支付宝',
                      'wechat' => '微信',
                      _ => '无',
                    },
                    items: [
                      CentliMenuItem<String?>(
                        value: 'alipay',
                        label: '支付宝',
                        selected: _accountHint == 'alipay',
                      ),
                      CentliMenuItem<String?>(
                        value: 'wechat',
                        label: '微信',
                        selected: _accountHint == 'wechat',
                      ),
                      CentliMenuItem<String?>(
                        value: null,
                        label: '无',
                        selected: _accountHint == null,
                      ),
                    ],
                    onSelected: (v) => setState(() => _accountHint = v),
                  ),
                  const SizedBox(height: CentliSpacing.section),
                  CentliGlassDropdownField<String>(
                    labelText: '默认币种',
                    valueText: switch (_defaultCurrency) {
                      'USD' => 'USD 美元',
                      'EUR' => 'EUR 欧元',
                      'HKD' => 'HKD 港币',
                      'JPY' => 'JPY 日元',
                      'TWD' => 'TWD 新台币',
                      _ => 'CNY 人民币',
                    },
                    items: [
                      for (final e in const [
                        ('CNY', 'CNY 人民币'),
                        ('USD', 'USD 美元'),
                        ('EUR', 'EUR 欧元'),
                        ('HKD', 'HKD 港币'),
                        ('JPY', 'JPY 日元'),
                        ('TWD', 'TWD 新台币'),
                      ])
                        CentliMenuItem(
                          value: e.$1,
                          label: e.$2,
                          selected: e.$1 == _defaultCurrency,
                        ),
                    ],
                    onSelected: (v) => setState(() => _defaultCurrency = v),
                  ),
                  const SizedBox(height: CentliSpacing.sectionLoose),
                  Text(
                    '匹配范围与收支',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: CentliSpacing.item),
                  CentliGlassDropdownField<String>(
                    labelText: '关键词匹配位置',
                    helperText: '「仅标题」= 标题门控是否抓取；收支再由正文判定',
                    valueText: _matchOn == 'title' ? '仅标题（门控）' : '标题+正文（传统）',
                    items: [
                      CentliMenuItem(
                        value: 'body',
                        label: '标题+正文（传统）',
                        selected: _matchOn == 'body',
                      ),
                      CentliMenuItem(
                        value: 'title',
                        label: '仅标题（门控）',
                        selected: _matchOn == 'title',
                      ),
                    ],
                    onSelected: (v) => setState(() => _matchOn = v),
                  ),
                  const SizedBox(height: CentliSpacing.section),
                  CentliGlassDropdownField<String>(
                    labelText: '默认收支方向',
                    helperText: _matchOn == 'title'
                        ? '仅标题门控时：正文有收/支词则覆盖此默认'
                        : '匹配成功后的记账方向',
                    valueText: _direction == 'in' ? '收入' : '支出',
                    items: [
                      CentliMenuItem(
                        value: 'out',
                        label: '支出',
                        selected: _direction == 'out',
                      ),
                      CentliMenuItem(
                        value: 'in',
                        label: '收入',
                        selected: _direction == 'in',
                      ),
                    ],
                    onSelected: (v) => setState(() => _direction = v),
                  ),
                  const SizedBox(height: CentliSpacing.sectionLoose),
                  Text(
                    '匹配条件（正则，普通关键词用 | 分隔）',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: CentliSpacing.item),
                  TextFormField(
                    controller: _mustCtrl,
                    decoration: InputDecoration(
                      labelText: _matchOn == 'title' ? '标题必须包含' : '正文必须包含',
                      border: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(14)),
                      ),
                      hintText: '支付成功|付款成功',
                    ),
                  ),
                  const SizedBox(height: CentliSpacing.section),
                  TextFormField(
                    controller: _excludeCtrl,
                    decoration: InputDecoration(
                      labelText: _matchOn == 'title' ? '标题排除词' : '排除词',
                      border: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(14)),
                      ),
                      hintText: '验证码|登录|还款提醒',
                    ),
                  ),
                  const SizedBox(height: CentliSpacing.section),
                  TextFormField(
                    controller: _titleCtrl,
                    decoration: const InputDecoration(
                      labelText: '标题正则（可选，额外约束）',
                      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                    ),
                  ),
                  const SizedBox(height: CentliSpacing.sectionLoose),
                  Text(
                    '提取',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: CentliSpacing.item),
                  TextFormField(
                    controller: _amountCtrl,
                    decoration: const InputDecoration(
                      labelText: '金额正则',
                      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                      helperText: '第 1 捕获组为数字；留空则用内置默认',
                    ),
                    maxLines: 2,
                  ),
                  const SizedBox(height: CentliSpacing.section),
                  TextFormField(
                    controller: _merchantCtrl,
                    decoration: const InputDecoration(
                      labelText: '商户正则（可选）',
                      border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                      hintText: r'(?:向|给|商户)\s*(.+?)(?:\s|$)',
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('商户优先取自标题'),
                    subtitle: const Text('适合微信「商户名-微信支付」类标题'),
                    value: _merchantFromTitle,
                    onChanged: (v) => setState(() => _merchantFromTitle = v),
                  ),
                ],
              ),
            ),
    );
  }
}
