"""Build Centli's expanded icon packs, Flutter catalog supplement, and atlas."""
import json
import re
import runpy
import shutil
from collections import OrderedDict
from html import escape as html
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PROJECT = Path(__file__).resolve().parent
ASSETS = ROOT / 'assets' / 'icons'
OUTPUT = PROJECT / 'icons'
DART = ROOT / 'lib' / 'core' / 'icons' / 'centli_icon_catalog.dart'

GROUP_INFO = OrderedDict([
    ('money', ('金钱', 'MONEY')),
    ('payment', ('支付', 'PAYMENT')),
    ('bank', ('银行', 'BANK')),
    ('food', ('食物', 'FOOD')),
    ('life', ('生活', 'LIFE')),
    ('transport', ('交通', 'TRANSPORT')),
    ('home', ('居家', 'HOME')),
    ('electronics', ('电子', 'ELECTRONICS')),
    ('office', ('办公', 'OFFICE')),
])

CATEGORY_MAP = [
    ('out', '餐饮', 'food'),
    ('out', '交通', 'transport'),
    ('out', '日用', 'life'),
    ('out', '居住', 'home'),
    ('out', '娱乐', 'life'),
    ('out', '医疗', 'health'),
    ('out', '教育', 'office'),
    ('out', '其他', 'other'),
    ('in', '工资', 'money'),
    ('in', '红包', 'money'),
    ('in', '理财', 'money'),
    ('in', '其他', 'other'),
    ('transfer', '转账', 'money'),
]

DEFAULT_PREVIEW = {
    '餐饮': [
        'illu_food_dining', 'illu_food_breakfast', 'illu_food_takeout',
        'illu_food_coffee', 'illu_food_tea', 'illu_food_dessert',
        'illu_food_fruit', 'illu_food_groceries',
    ],
    '交通': [
        'illu_travel_transport', 'illu_travel_subway', 'illu_travel_bus',
        'illu_travel_taxi', 'illu_travel_bike', 'illu_travel_fuel',
        'illu_travel_flight', 'illu_travel_luggage',
        'illu_transport_parking', 'illu_transport_traffic_light',
        'illu_transport_transit_pass', 'illu_transport_toll_gate',
    ],
    '日用': [
        'illu_home_shopping', 'illu_home_clothes', 'illu_home_parcel',
        'illu_home_furniture', 'illu_home_repair', 'illu_care_personal_care',
        'illu_life_pet', 'illu_food_groceries',
    ],
    '居住': [
        'illu_home_housing', 'illu_home_rent', 'illu_home_utilities',
        'illu_home_furniture', 'illu_home_repair', 'illu_home_parcel',
    ],
    '娱乐': [
        'illu_life_entertainment', 'illu_life_film', 'illu_life_music',
        'illu_life_sports', 'illu_life_outdoors', 'illu_life_pet',
        'illu_life_subscription', 'illu_life_camera',
    ],
    '医疗': [
        'illu_care_medical', 'illu_care_medicine', 'illu_care_dental',
        'illu_care_stethoscope', 'illu_care_thermometer',
        'illu_care_first_aid_kit', 'illu_care_doctor', 'illu_care_eye_care',
        'illu_care_oral_care', 'illu_care_vaccine', 'illu_care_health_card',
        'illu_care_toothbrush', 'illu_care_rehabilitation',
        'illu_care_nursing', 'illu_care_checkup', 'illu_care_ambulance',
        'illu_care_heart_monitor', 'illu_care_prescription',
        'illu_care_blood_pressure', 'illu_care_medical_record',
    ],
    '教育': [
        'illu_care_education', 'illu_care_tuition', 'illu_care_stationery',
        'illu_office_document', 'illu_office_stapler', 'illu_office_file_tray',
        'illu_office_business_card',
    ],
    'out:其他': [
        'illu_money_other_expense', 'illu_money_refund', 'illu_money_bonus',
    ],
    'in:其他': [
        'illu_money_other_income', 'illu_money_bonus', 'illu_money_refund',
    ],
    '工资': [
        'illu_money_salary', 'illu_money_bonus', 'payments', 'cash', 'wallet',
        'account_balance_wallet', 'cash_register', 'monetization_on',
        'hand_coins', 'receipt_long', 'invoice', 'yuebao', 'salary',
    ],
    '红包': [
        'illu_money_red_packet', 'illu_money_bonus', 'red_packet',
        'card_giftcard', 'gift', 'redeem', 'trophy', 'medal', 'certificate',
        'heart', 'star', 'sparkle',
    ],
    '理财': [
        'illu_money_investment', 'trending_up', 'show_chart', 'chart_bar',
        'chart_line', 'chart_line_up', 'chart_pie', 'chart_donut',
        'currency_bitcoin', 'currency_eth', 'currency_exchange',
        'currency_dollar', 'currency_cny', 'savings', 'vault',
    ],
    '转账': [
        'illu_money_transfer', 'transfer', 'swap_horiz', 'south_west',
        'qr_code_2', 'checks', 'list_checks', 'cards', 'cards_three',
        'bank_card', 'credit_card', 'jd_pay', 'alipay', 'wechat',
    ],
}

DEFAULT_SOURCE_GROUPS = {
    '日用': ['life', 'home'],
    '娱乐': ['life', 'other'],
    '医疗': ['life'],
    '工资': ['money'],
    '红包': ['other', 'life', 'money'],
    '理财': ['money'],
    '转账': ['payment', 'money'],
}

DEFAULT_SOURCE_OFFSETS = {'理财': 23, '工资': 7}

CSS = '''
*{box-sizing:border-box} :root{color-scheme:light;--paper:#edf2ed;--ink:#202a25;--muted:#59665e;--line:#d4ddd4;--accent:#225a4d;--tile:#fffefa}
html{background:var(--paper);scroll-behavior:smooth} body{margin:0;color:var(--ink);font-family:"Microsoft YaHei","PingFang SC","Noto Sans CJK SC",sans-serif}
main{max-width:1680px;margin:auto;padding:36px 42px 60px}
.top{display:flex;align-items:end;justify-content:space-between;gap:20px;padding:4px 0 23px;border-bottom:1px solid var(--line)}
.eyebrow{color:var(--accent);font:700 12px/1.2 Consolas,monospace;letter-spacing:.13em}
h1{margin:9px 0 5px;font-size:42px;line-height:1.2;font-weight:780}
.sub{margin:0;color:var(--muted);font-size:15px}
.counter{font:700 38px/1 Consolas,monospace;color:var(--accent);white-space:nowrap}
.counter small{display:block;margin-top:6px;color:var(--muted);font:700 10px/1.2 Consolas,monospace;letter-spacing:.12em;text-align:right}
.toolbar{position:sticky;top:0;z-index:2;padding:13px 0 11px;background:rgb(237 242 237 / 95%);backdrop-filter:blur(10px)}
.row{display:flex;align-items:center;gap:7px;overflow-x:auto;padding:2px 0 6px;scrollbar-width:thin}
.row + .row{border-top:1px solid var(--line);padding-top:9px}
.row-label{position:sticky;left:0;z-index:1;flex:0 0 auto;padding-right:6px;background:var(--paper);font-size:11px;font-weight:800;color:var(--muted)}
button{flex:none;border:1px solid var(--line);border-radius:8px;padding:7px 10px;background:var(--tile);color:var(--ink);font:600 12px/1.15 "Microsoft YaHei",sans-serif;cursor:pointer}
button[aria-pressed=true]{background:var(--accent);border-color:var(--accent);color:white}
button .count{opacity:.72;margin-left:5px;font:700 10px Consolas,monospace}
.countBadge{display:inline-flex;border:1px solid var(--line);border-radius:99px;padding:3px 7px;margin-left:6px;font:700 10px Consolas,monospace;color:var(--accent)}
.info{display:flex;justify-content:space-between;align-items:center;gap:12px;margin:12px 0;color:var(--muted);font-size:12px}
.grid{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:9px}
.item{display:grid;grid-template-columns:54px minmax(0,1fr);align-items:center;gap:10px;min-width:0;padding:8px;border:1px solid var(--line);border-radius:9px;background:var(--tile);text-decoration:none;color:inherit}
.item:hover,.item:focus-visible{border-color:var(--accent);outline:none}
.art{display:grid;place-items:center;width:54px;height:54px;border-radius:12px;background:#f0f3ee;overflow:hidden}
.art img{display:block;width:45px;height:45px;object-fit:contain}
.art.raster img{width:49px;height:49px;border-radius:11px;object-fit:cover}
.name{font-size:12px;line-height:1.32;font-weight:750;overflow-wrap:anywhere}
.detail{margin-top:3px;color:var(--muted);font:10px/1.3 Consolas,monospace;overflow-wrap:anywhere}
.empty{display:none;padding:80px 20px;text-align:center;color:var(--muted)}
footer{margin-top:34px;padding-top:13px;border-top:1px solid var(--line);color:var(--muted);font-size:12px;line-height:1.7}
@media(max-width:950px){main{padding:24px 18px 40px}.grid{grid-template-columns:repeat(4,minmax(0,1fr))}.counter{font-size:31px}}
@media(max-width:580px){main{padding:19px 12px 32px}h1{font-size:31px}.sub{font-size:13px}.grid{grid-template-columns:repeat(2,minmax(0,1fr));gap:7px}.item{grid-template-columns:44px minmax(0,1fr);gap:8px;padding:6px}.art{width:44px;height:44px}.art img{width:38px;height:38px}.art.raster img{width:40px;height:40px}.name{font-size:11px}.detail{font-size:9px}.counter{font-size:26px}}
@media print{.toolbar{position:static}.item{break-inside:avoid}body{background:white} main{max-width:none}}
'''

OVERVIEW_CSS = '''
*{box-sizing:border-box} :root{--paper:#f3f0e8;--ink:#202a25;--muted:#59665e;--line:#d4d8cc;--accent:#225a4d;--tile:#fffefa}
body{margin:0;background:var(--paper);color:var(--ink);font-family:"Microsoft YaHei","PingFang SC",sans-serif}
main{width:1840px;margin:auto;padding:34px 44px}
header{display:flex;justify-content:space-between;align-items:end;border-bottom:2px solid var(--ink);padding:4px 0 21px;margin-bottom:19px}
.eyebrow{color:var(--accent);font:700 12px Consolas,monospace;letter-spacing:.12em}
h1{margin:8px 0 3px;font-size:39px}
.lead{margin:0;color:var(--muted);font-size:14px}
.metric{font:700 34px Consolas,monospace;color:var(--accent)}
.metric small{display:block;margin-top:5px;font:700 9px Consolas,monospace;text-align:right;letter-spacing:.1em}
.sheet{display:grid;grid-template-columns:repeat(3,1fr);align-items:start;gap:11px}
section{padding:10px 11px 11px;border:1px solid var(--line);border-radius:10px;background:var(--tile);break-inside:avoid}
h2{display:flex;align-items:center;gap:8px;margin:0 0 8px;font-size:17px}
.num{font:700 10px Consolas,monospace;color:var(--accent);border:1px solid var(--line);border-radius:99px;padding:3px 6px}
.count{margin-left:auto;font:700 12px Consolas,monospace;color:var(--accent)}
.grid{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:4px}
.cell{min-width:0;display:flex;align-items:center;gap:4px;padding:3px 2px;border-radius:5px;background:#f2f3ee}
.cell img{flex:none;width:31px;height:31px;object-fit:contain}
.cell.raster img{border-radius:6px;object-fit:cover}
.name{font-size:9px;line-height:1.16;font-weight:700;overflow-wrap:anywhere}
.foot{padding-top:11px;margin-top:13px;border-top:1px solid var(--line);font-size:10px;color:var(--muted)}
'''


def paint_svg(art, palette, label):
    bg, main, accent, ink = palette
    art = re.sub(r'((?:stroke|fill)=")([abiw])"', lambda m: m[1] + {
        'a': main, 'b': accent, 'i': ink, 'w': '#FFFCF3',
    }[m[2]] + '"', art)
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 96 96" role="img">'
        f'<title>{html(label)}</title><rect x="2" y="2" width="92" height="92" rx="25" fill="{bg}"/>'
        f'<ellipse cx="48" cy="78" rx="28" ry="5" fill="{ink}" opacity=".10"/>'
        f'<g stroke-width="2.7" stroke-linecap="round" stroke-linejoin="round">{art}</g></svg>\n'
    )


def parse_existing_catalog():
    text = DART.read_text(encoding='utf-8')
    groups = {}
    pattern = re.compile(
        r"CentliIconGroup\(\s*id: '([^']+)',\s*title: '([^']+)',\s*entries: \[(.*?)\n    \],\s*\),",
        re.S,
    )
    entry_pattern = re.compile(
        r"CentliIconEntry\(\s*key: '([^']+)',\s*label: '([^']+)',\s*asset: '([^']+)'"
    )
    for match in pattern.finditer(text):
        group_id, title, body = match.groups()
        entries = []
        for key, label, asset in entry_pattern.findall(body):
            if (ROOT / asset).is_file():
                entries.append(dict(key=key, name=label, asset='../../' + asset, localAsset=asset, source='Centli SVG'))
        groups[group_id] = dict(id=group_id, name=title, entries=entries)
    return groups


def add_svg(group, slug, label, art, palette):
    stem = re.sub(r'[^a-z0-9]+', '_', slug.lower()).strip('_')
    filename = f'centli_{stem}.svg'
    asset = ASSETS / group / filename
    asset.write_text(paint_svg(art, palette, label), encoding='utf-8')
    (OUTPUT / f'illustrated_{stem}.svg').write_bytes(asset.read_bytes())
    return dict(key=stem, name=label, asset=f'../../assets/icons/{group}/{filename}',
                localAsset=f'assets/icons/{group}/{filename}', source='Centli 原创插画', raster=False)


def build_assets(groups):
    designs = runpy.run_path(str(ROOT / 'prototype/category-illustration-atlas/designs.py'))
    theme_to_group = {'food': 'food', 'travel': 'transport', 'home': 'home',
                      'life': 'life', 'care': 'life', 'money': 'money'}
    for theme, title, english, entries in designs['SECTIONS']:
        palette = designs['PALETTES'][theme]
        for slug, label, _default, art in entries:
            target = theme_to_group[theme]
            icon = add_svg(target, f'illu_{theme}_{slug}', label, art, palette)
            groups[target]['entries'].append(icon)

    for target, theme, label, slug, art in designs['EXTENSIONS']:
        palette = designs['PALETTES']['travel' if theme == 'transport' else theme]
        icon = add_svg(target, f'illu_{theme}_{slug}', label, art, palette)
        groups[target]['entries'].append(icon)

    sources = json.loads((PROJECT / 'sources.json').read_text(encoding='utf-8'))
    official = []
    for section in sources:
        target = section['id']
        for item in section['items']:
            source = PROJECT / item['file']
            suffix = source.suffix.lower()
            filename = re.sub(r'[^a-z0-9]+', '_', item['slug'].lower()).strip('_') + suffix
            destination = ASSETS / target / filename
            shutil.copyfile(source, destination)
            library_name = f'official_{target}_{Path(filename).stem}{suffix}'
            shutil.copyfile(source, OUTPUT / library_name)
            entry = dict(
                key=f'official_{target}_{Path(filename).stem}', name=item['name'],
                asset=f'../../assets/icons/{target}/{filename}',
                localAsset=f'assets/icons/{target}/{filename}', source='品牌官方应用图标',
                publisher=item['publisher'], appName=item['appName'], sourcePage=item['sourcePage'],
                sha256=item['sha256'], raster=True,
            )
            groups[target]['entries'].append(entry)
            official.append(entry)
    (PROJECT / 'official-assets.json').write_text(
        json.dumps(official, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')

    for group_id in ('food', 'transport', 'home', 'life', 'money', 'electronics', 'office'):
        assert len(groups[group_id]['entries']) >= 30, (group_id, len(groups[group_id]['entries']))

    brand_root = ROOT / 'prototype' / 'brand-icon-atlas'
    brand_sources = json.loads((brand_root / 'sources.json').read_text(encoding='utf-8'))
    brand_group = groups.setdefault('brand', dict(id='brand', name='品牌', entries=[]))
    seen_brand = {entry['key'] for entry in brand_group['entries']}
    for section in brand_sources:
        for item in section['items']:
            source = brand_root / item['file']
            slug = re.sub(r'[^a-z0-9]+', '_', item['slug'].lower()).strip('_')
            filename = f'brand_{slug}.jpg'
            destination = ASSETS / 'brand' / filename
            shutil.copyfile(source, destination)
            key = f'brand_{slug}'
            if key in seen_brand:
                continue
            seen_brand.add(key)
            brand_group['entries'].append(dict(
                key=key, name=item['name'],
                asset=f'../../assets/icons/brand/{filename}',
                localAsset=f'assets/icons/brand/{filename}',
                source='品牌官方应用图标',
                publisher=item.get('publisher'), appName=item.get('appName'),
                sourcePage=item.get('sourcePage'), sha256=item.get('sha256'),
                raster=True,
            ))


def choose_default(kind, name, target, groups):
    prioritize = DEFAULT_PREVIEW.get(f'{kind}:{name}') or DEFAULT_PREVIEW.get(name, [])
    if name == '医疗':
        source_ids = DEFAULT_SOURCE_GROUPS[name]
    else:
        source_ids = DEFAULT_SOURCE_GROUPS.get(name, [target])
    pool = []
    seen = set()
    for group_id in source_ids:
        entries = groups.get(group_id, {}).get('entries', [])
        offset = DEFAULT_SOURCE_OFFSETS.get(name, 0) if group_id == target else 0
        if offset:
            entries = entries[offset:] + entries[:offset]
        for entry in entries:
            if entry['key'] not in seen:
                pool.append(entry)
                seen.add(entry['key'])
    by_key = {entry['key']: entry for group in groups.values() for entry in group['entries']}
    selected = [by_key[key] for key in prioritize if key in by_key]
    selected_keys = {entry['key'] for entry in selected}
    selected += [entry for entry in pool if entry['key'] not in selected_keys]
    selected = selected[:30] + [entry for entry in pool if entry['key'] not in selected_keys]
    assert len(selected) >= 30, (name, target, len(selected))
    keys = {item['key'] for item in selected[:30]}
    assert len(keys) == 30
    return selected[:30]


def build_data(groups):
    # The app also has archived/custom category support; these are the 13 seeded defaults.
    defaults = []
    for position, (kind, name, group_id) in enumerate(CATEGORY_MAP, start=1):
        entries = choose_default(kind, name, group_id, groups)
        defaults.append(dict(
            id=f'{kind}-{position:02}',
            kind=kind, name=name, sourceGroup=('life' if group_id == 'health' else group_id),
            count=len(entries), items=entries,
        ))

    generic = parse_existing_catalog()
    counts = []
    for group_id, (name, english) in GROUP_INFO.items():
        items = groups[group_id]['entries']
        counts.append(dict(id=group_id, name=name, english=english, count=len(items), items=items))
    extra = []
    catalog_snapshot = parse_existing_catalog()
    for group_id in list(GROUP_INFO) + ['brand']:
        if group_id not in groups:
            continue
        base = catalog_snapshot.get(group_id)
        before = {item['key'] for item in base['entries']} if base else set()
        added = [entry for entry in groups[group_id]['entries'] if entry['key'] not in before]
        if added:
            extra.append(dict(id=group_id, entries=added))
    assert len(defaults) == 13, len(defaults)
    assert all(pack['count'] >= 30 and len({i['key'] for i in pack['items']}) == pack['count'] for pack in defaults)
    assert all(pack['count'] >= 30 for pack in counts)
    manifest = dict(
        version=1,
        title='Centli 图标库',
        source='本地 SVG 图标与品牌官方应用图标',
        defaultCategoryCount=13,
        requiredLibraryCount=len(counts),
        defaultCategories=defaults,
        libraries=counts,
    )
    (PROJECT / 'manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n',
                                            encoding='utf-8')
    # A single-file Dart part keeps the picker catalog statically available offline.
    dart = ["part of 'centli_icon_catalog.dart';", '',
            'const Map<String, List<CentliIconEntry>> _centliSupplementalIconEntries = {']
    def quote_dart(value):
        return "'" + value.replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$') + "'"

    for section in extra:
        dart += [f"  '{section['id']}': ["]
        for entry in section['entries']:
            dart.append(
                '    CentliIconEntry(key: %s, label: %s, asset: %s),' % (
                    quote_dart(entry['key']), quote_dart(entry['name']),
                    quote_dart(entry['localAsset']))
            )
        dart.append('  ],')
    dart += ['};', '']
    dart += ['const Map<String, List<String>> _centliDefaultCategoryIconKeys = {']
    for pack in defaults:
        category_key = f"{pack['kind']}:{pack['name']}"
        dart.append(f'  {quote_dart(category_key)}: [')
        dart.extend(f'    {quote_dart(item["key"])},' for item in pack['items'])
        dart.append('  ],')
    dart += ['};', '']
    (ROOT / 'lib/core/icons/centli_icon_supplement.part.dart').write_text('\n'.join(dart), encoding='utf-8')


def render_html(groups, manifest):
    kind_names = {'out': '支出', 'in': '收入', 'transfer': '转账'}
    categories = [
        dict(id=pack['id'], label=f'{pack["name"]} · {kind_names[pack["kind"]]}',
             count=pack['count'], items=pack['items'], type='default')
        for pack in manifest['defaultCategories']
    ]
    libraries = [
        dict(id=group['id'], label=group['name'], count=group['count'], items=group['items'], type='library')
        for group in manifest['libraries']
    ]
    data = json.dumps(categories + libraries, ensure_ascii=False).replace('</', '<\\/')
    page = f'''<!doctype html>
<html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Centli 图标库</title>
<style>{CSS}</style><body><main>
<header class="top"><div><div class="eyebrow">CENTLI / ICON LIBRARY</div><h1>图标素材库</h1><p class="sub">13 个默认分类 × 30 枚以上 · 9 个专业图库 × 30 枚以上</p></div>
<div class="counter" id="total">—<small>ICONS IN THIS VIEW</small></div></header>
<nav class="toolbar" aria-label="图标分类"><div class="row" id="category-tabs"><span class="row-label">默认分类</span></div>
<div class="row" id="library-tabs"><span class="row-label">素材图库</span></div></nav>
<div class="info"><span id="heading">请选择图标分类</span><span id="sourceNote"></span></div>
<div class="grid" id="grid"></div><div class="empty" id="empty">此分类暂无图标</div>
<footer>普通图标为 Centli 自绘 SVG 与仓库内现有图标，可独立使用；银行卡与支付服务显示发布方在 App Store 提供的原始应用图标。官方应用图标不是独立的企业矢量标志，品牌与商标权利归其所有者。</footer>
<script>
const data={data};
const categoryTabs=document.getElementById('category-tabs');
const libraryTabs=document.getElementById('library-tabs');
const grid=document.getElementById('grid');
let active='out-01';
const esc=s=>String(s).replace(/[&<>"']/g,c=>({{'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}}[c]));
function buttonFor(pack){{const b=document.createElement('button');b.type='button';b.dataset.id=pack.id;b.textContent=pack.label;const n=document.createElement('span');n.className='count';n.textContent=pack.count;b.appendChild(n);b.setAttribute('aria-pressed',String(pack.id===active));b.onclick=()=>show(pack.id);return b;}}
for(const pack of data.filter(p=>p.type==='default'))categoryTabs.appendChild(buttonFor(pack));
for(const pack of data.filter(p=>p.type==='library'))libraryTabs.appendChild(buttonFor(pack));
function show(id){{
 active=id;const pack=data.find(x=>x.id===id);if(!pack)return;
 document.querySelectorAll('button[data-id]').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.id===id)));
 document.getElementById('total').innerHTML=String(pack.count).padStart(2,'0')+'<small>ICONS IN THIS VIEW</small>';
 document.getElementById('heading').innerHTML=esc(pack.label)+' <span class="countBadge">'+pack.count+' 枚</span>';
 document.getElementById('sourceNote').textContent=pack.type==='library'?'九大主题图标组':'默认分类精选 · 当前包含 30 枚';
 grid.innerHTML=pack.items.map(i=>{{const raster=i.raster;const label=esc(i.name);const path=esc(i.asset);const detail=esc(i.source||i.key);
 const href=esc(i.sourcePage||path);return '<a class="item" href="'+href+'" '+(i.sourcePage?'target="_blank" rel="noopener"':'')+' title="'+label+'"><span class="art '+(raster?'raster':'')+'"><img loading="lazy" width="49" height="49" src="'+path+'" alt=""></span><span><span class="name">'+label+'</span><span class="detail">'+detail+'</span></span></a>';}}).join('');
 document.getElementById('empty').style.display=pack.items.length?'none':'block';
}}
show(active);
</script></main></body></html>'''
    (PROJECT / 'index.html').write_text(page, encoding='utf-8')
    kind_labels = {'out': '支出', 'in': '收入', 'transfer': '转账'}
    blocks = []
    for index, pack in enumerate(manifest['defaultCategories'] + manifest['libraries'], 1):
        title = pack['name']
        if 'kind' in pack:
            title += f' · {kind_labels[pack["kind"]]}'
        cells = []
        for item in pack['items']:
            classes = 'cell raster' if item.get('raster') else 'cell'
            cells.append(
                f'<div class="{classes}"><img loading="eager" src="{html(item["asset"], quote=True)}" alt="">'
                f'<span class="name">{html(item["name"])}</span></div>'
            )
        blocks.append(
            f'<section><h2><span class="num">{index:02}</span>{html(title)}'
            f'<span class="count">{pack["count"]}</span></h2><div class="grid">{"".join(cells)}</div></section>'
        )
    overview = (
        '<!doctype html><html lang="zh-CN"><meta charset="utf-8"><title>Centli 30+ 图标总览</title>'
        f'<style>{OVERVIEW_CSS}</style><body><main><header><div><div class="eyebrow">CENTLI / ICON ATLAS</div>'
        '<h1>13 个默认分类 · 9 个主题图标组</h1>'
        '<p class="lead">每组独立收录 30 枚以上候选图标 · 品牌使用发布方应用原图</p></div>'
        '<div class="metric">22<small>ICON SETS</small></div></header>'
        f'<div class="sheet">{"".join(blocks)}</div>'
        '<div class="foot">品牌应用图标由发布方提供，不是企业 VI 矢量标志；商标权归各权利人。普通图标为 Centli 原创 SVG 或既有本地素材。'
        '为给每个默认分类提供完整的 30 枚候选，部分分类会复用其他图库中的图标。</div>'
        '</main></body></html>'
    )
    (PROJECT / 'overview.html').write_text(overview, encoding='utf-8')


if __name__ == '__main__':
    OUTPUT.mkdir(exist_ok=True)
    base = parse_existing_catalog()
    for group_id, (name, _english) in GROUP_INFO.items():
        assert group_id in base, group_id
        base[group_id]['entries'] = list(base[group_id]['entries'])
    base.setdefault('other', dict(id='other', name='其他', entries=[]))
    build_assets(base)
    build_data(base)
    manifest = json.loads((PROJECT / 'manifest.json').read_text(encoding='utf-8'))
    render_html(base, manifest)
    print('Built icon sets:', ', '.join(
        f'{p["name"]} {p["count"]}' for p in manifest['libraries']))
    print('Default category sets:', ', '.join(
        f'{p["name"]}({p["kind"]}) {p["count"]}' for p in manifest['defaultCategories']))
