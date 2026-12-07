# 图标库（Icon Library）

## 当前运行库

- **510 枚 Centli 原创分类图标**，共 17 组，每组 30 枚。13 个默认分类各有独立的 30 枚推荐（8 组支出、4 组收入、1 组转账，共 390 枚）。通用支付、通用银行、电子、办公各有 30 枚额外绘图。金钱、食物、生活、交通、居家等主题入口索引同一批原创图标，不重复计数。
- **148 枚既有品牌标识**保留原键和素材，与原创通用图标分开，分别可在「支付标识」「银行标识」「品牌标识」中选择。旧金钱组的数字人民币和余额宝标识改从「支付标识」进入，仍使用原文件。已收集的发布方应用图标有来源页与 SHA-256 记录，见 `prototype/centli-icon-library/official-assets.json`；应用图标不等同于企业 VI 标志，商标权归各品牌所有者。
- 新 SVG 在 `assets/icons/category/`，采用 32 × 32 透明画布和 1.85 px 圆角描边；`lib/core/icons/centli_category_artwork.part.dart` 提供图标键、名称、资源路径和深浅色配色。不改 SVG 轮廓即可切换配色，底块由界面绘制。

`lib/core/icons/centli_icon_catalog.dart` 负责运行时索引（`centliIconByKey`、`assetPathForIconKey`）；`centli_icon_defaults.dart` 中的记录元组把默认分类名、推荐组和首选键关联起来。选择器在 `lib/core/widgets/icon_picker_sheet.dart`。

## 兼容旧账本

旧通用图标不再作为图形展示或供用户选择。`lib/core/icons/centli_category_legacy_keys.dart` 在显示时将旧键解析为新图标，不改写账本、账户、备份或导入数据，不需要数据库迁移。旧版「其他」支出和收入的同名键根据分类方向分别显示。品牌键和 `hanzi:` 自定义汉字保持原有行为。

旧通用素材与目录条目仍保存在仓库，供查阅及审计；旧通用图库目录不再整目录注册进 Flutter。`payment/` 仍整目录打包现有标识，其中历史 `bank_card.svg`、`credit_card.svg` 虽随目录打包，但不用于显示。`money/ecny.svg` 和 `money/yuebao.svg` 是继续单独打包的两个品牌标识。

## 修改和校验

修改 `prototype/category-icon-review/artwork/` 的绘图源数据或对应的审阅样式；保留已发布的 ID，不要直接修改导出的 SVG 或 Dart part。预览和 Flutter 导出共用绘图源数据。

```bash
node prototype/category-icon-review/build.mjs
node prototype/category-icon-review/build.mjs --export-app
node prototype/category-icon-review/build.mjs --export-app --check
python tools/icon_pack/audit_icons.py
flutter test test/icon_library_coverage_test.dart
```

`--export-app --check` 验证预览及导出内容与源稿一致，`audit_icons.py` 另行检查 Dart 条目、资源路径与打包声明、默认图标和旧键映射。历史图标包工具 `tools/icon_pack/sync_icons.py` 和旧图鉴 `prototype/centli-icon-library/build-library.py` 仅用于维护旧源数据与追溯素材，不能用于更新当前原创图标库。审计报告里的历史覆盖率也不代表当前运行库。

不要仿绘品牌标志；使用发布方提供的素材并保留来源记录，不从第三方应用安装包提取图标或字体。
