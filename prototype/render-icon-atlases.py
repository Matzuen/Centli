"""Build standalone HTML contact sheets and SVG category art. No model calls."""
import json
import re
import runpy
from html import escape as h
from pathlib import Path

BASE = Path(__file__).resolve().parent
BRAND = BASE / 'brand-icon-atlas'
CATEGORY = BASE / 'category-illustration-atlas'

CSS = '''
*{box-sizing:border-box}
:root{--paper:#f3f0e9;--ink:#20281f;--muted:#5d655a;--rule:#cfd2c5;--accent:#275844;--tile:#fffdf8}
html{background:var(--paper)}
body{margin:0;min-height:100vh;color:var(--ink);font-family:"Microsoft YaHei","PingFang SC","Noto Sans CJK SC",sans-serif}
main{max-width:1920px;margin:auto;padding:60px 70px 36px}
.category{--paper:#ebf1ea;--rule:#c9d3c7;--tile:#fafff9;--accent:#21584f;background:var(--paper)}
header{position:relative;display:grid;grid-template-columns:1fr auto;align-items:end;padding:11px 0 30px;border-bottom:2px solid var(--ink);gap:24px}
.kicker,.stat small,.en,.meta,.footer-num{font-family:Consolas,"SFMono-Regular",monospace;letter-spacing:.13em;font-weight:700}
.kicker{font-size:17px;color:var(--accent)}
h1{margin:12px 0 8px;font-size:74px;line-height:1.18;letter-spacing:-.065em;font-weight:800}
.lead{font-size:20px;margin:0;color:var(--muted);letter-spacing:.035em}
.metrics{display:flex;gap:36px;margin-bottom:3px}
.stat{min-width:112px;border-left:1px solid var(--rule);padding-left:27px}
.stat strong{display:block;font:700 56px/.94 Consolas,monospace;letter-spacing:-.08em;color:var(--accent)}
.stat small{display:block;font-size:14px;color:var(--muted);margin-top:12px;white-space:nowrap}
.groups{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:30px 32px;margin-top:28px}
section{border:1px solid var(--rule);border-radius:20px;padding:19px 20px 20px;background:var(--tile)}
h2{display:flex;align-items:baseline;gap:12px;margin:0 0 15px;font-size:25px;line-height:1.3;white-space:nowrap}
.num{font:700 14px/1 Consolas,monospace;color:var(--accent);border:1px solid var(--rule);border-radius:99px;padding:6px 8px;align-self:center}
.en{margin-left:auto;color:var(--muted);font-size:11px;letter-spacing:.095em}
.grid{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:10px}
.cell{display:flex;flex-direction:column;align-items:center;justify-content:flex-start;position:relative;gap:7px;min-height:128px;padding:10px 1px 7px;text-decoration:none;color:inherit;border:1px solid transparent;border-radius:12px;background:#f5f4ee}
.category .cell{background:#eff3ee}
.cell:hover,.cell:focus-visible{border-color:var(--accent);outline:none}
.cell img{display:block;width:74px;height:74px;object-fit:contain}
.brand .cell img{border-radius:17px}
.category .cell img{width:77px;height:77px}
.name{font-size:16px;font-weight:700;text-align:center;line-height:1.24}
.baseline{position:absolute;top:6px;right:8px;color:#317660;font-size:9px;letter-spacing:.025em}
footer{display:flex;justify-content:space-between;gap:22px;align-items:center;border-top:1px solid var(--rule);margin-top:28px;padding-top:17px;color:var(--muted);font-size:16px;line-height:1.5}
.footer-num{color:var(--accent);font-size:15px;white-space:nowrap}
@media(max-width:1430px){main{padding:42px 32px 30px}.groups{gap:20px}.en{display:none}section{padding:14px 12px}.cell{min-height:113px}.cell img,.category .cell img{width:64px;height:64px}.name{font-size:14px}}
@media(max-width:990px){.groups{grid-template-columns:repeat(2,minmax(0,1fr))}h1{font-size:52px}.kicker{font-size:14px}.metrics{gap:12px}.stat{min-width:70px;padding-left:10px}.stat strong{font-size:43px}.stat small{font-size:10px}}
@media(max-width:605px){main{padding:24px 14px}.groups{grid-template-columns:1fr;gap:14px}header{grid-template-columns:1fr;gap:18px}h1{font-size:45px}.lead{font-size:16px}footer{font-size:13px;flex-wrap:wrap}.en{display:block}.cell img,.category .cell img{width:62px;height:62px}}
'''


def html_sheet(folder, mode, sections, title, lead, summary, footer):
    count = sum(len(group['items']) for group in sections)
    groups = []
    for group in sections:
        cards = []
        for item in group['items']:
            label, file = h(item['name']), h(item['file'], quote=True)
            link = h(item.get('sourcePage', item['file']), quote=True)
            tooltip = h(item.get('appName', item['name']) + (
                ' · ' + item['publisher'] if 'publisher' in item else ''), quote=True)
            status = '<span class="baseline" aria-label="默认分类">默认</span>' if item.get('isDefault') else ''
            cards.append(f'<a class="cell" href="{link}" target="_blank" rel="noopener" title="{tooltip}">'
                         f'{status}<img src="{file}" alt="" width="74" height="74"><span class="name">{label}</span></a>')
        groups.append(f'<section><h2><span class="num">{group["number"]}</span>{h(group["title"])}'
                      f'<span class="en">{h(group["english"])}</span></h2><div class="grid">{"".join(cards)}</div></section>')
    mark = '01 / BRAND' if mode == 'brand' else '02 / CATEGORY'
    output = f'''<!doctype html>
<html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>{h(title)} · Centli</title><style>{CSS}</style>
<body class="{mode}"><main>
<header><div><div class="kicker">CENTLI / ICON ATLAS</div><h1>{h(title)}</h1><p class="lead">{h(lead)}</p></div>
<div class="metrics"><div class="stat"><strong>{count:02}</strong><small>{summary}</small></div>
<div class="stat"><strong>{len(sections):02}</strong><small>GROUPS</small></div></div></header>
<div class="groups">{''.join(groups)}</div>
<footer><span>{h(footer)}</span><span class="footer-num">CENTLI · {mark}</span></footer>
</main></body></html>'''
    (folder / 'index.html').write_text(output, encoding='utf-8')


def svg_sheet():
    design = runpy.run_path(str(CATEGORY / 'designs.py'))
    (CATEGORY / 'icons').mkdir(exist_ok=True)
    sections = []
    for n, (theme, title, english, specs) in enumerate(design['SECTIONS'], 1):
        background, main, contrast, ink = design['PALETTES'][theme]
        paints = {'a': main, 'b': contrast, 'i': ink, 'w': '#FFFCF3'}
        entries = []
        for slug, name, default, art in specs:
            art = re.sub(r'((?:stroke|fill)=")([abiw])"', lambda m: m[1] + paints[m[2]] + '"', art)
            file = f'icons/{slug}.svg'
            svg = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 96 96" role="img">'
                   f'<title>{h(name)}</title><rect x="2" y="2" width="92" height="92" rx="25" fill="{background}"/>'
                   f'<ellipse cx="48" cy="78" rx="28" ry="5" fill="{ink}" opacity=".10"/>'
                   f'<g stroke-width="2.7" stroke-linecap="round" stroke-linejoin="round">{art}</g></svg>')
            (CATEGORY / file).write_text(svg + '\n', encoding='utf-8')
            entries.append(dict(name=name, slug=slug, isDefault=bool(default), file=file))
        sections.append(dict(number=f'{n:02}', title=title, english=english, items=entries))
    items = [item for group in sections for item in group['items']]
    assert len(items) == len({i['slug'] for i in items}) and len(items) >= 39
    assert sum(i['isDefault'] for i in items) == 13
    (CATEGORY / 'manifest.json').write_text(json.dumps(sections, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    return sections


if __name__ == '__main__':
    html_sheet(BRAND, 'brand', json.loads((BRAND / 'sources.json').read_text(encoding='utf-8')),
               '品牌图标图鉴', 'Centli 未收录的消费品牌与服务 · 一图浏览', 'NEW BRANDS',
               '图标来自各品牌在中国区 App Store 发布的应用素材；保留原始文件与色彩。商标归各权利人所有。')
    html_sheet(CATEGORY, 'category', svg_sheet(),
               '分类插画图鉴', '软色底 · 深色轮廓 · 适用记账列表与分类选择器', 'ILLUSTRATIONS',
               '含 13 个默认分类与 35 个扩展场景。每张为原创 96 × 96 SVG，可独立选用；未替换现有图标。')
