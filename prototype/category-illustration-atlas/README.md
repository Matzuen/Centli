# Centli 分类插画图鉴

- `category-illustration-atlas.png`：高清大图。
- `index.html`：离线图鉴；点击查看单张 SVG。
- `icons/`：48 张独立 96 × 96 SVG，采用六组柔和底色、统一圆润轮廓、简化剪影与短投影。方形底板外保持透明。
- `manifest.json`：稳定短键、分类中文名、默认类别标记与文件路径。
- `designs.py`：Codex 直接绘制的 SVG 形状源码，不调用外部模型。修改后运行上一级 `render-icon-atlases.py` 生成 SVG 与 HTML。

以新账本的 13 个默认分类（8 支出、4 收入、1 转账）为基数：13 张默认类别图 + 35 张可选细分类图，共 48 张。这里仅产出供挑选的独立原型素材，没有替换 Centli Flutter 应用的现行默认图标，也没有改动已有账本数据。
