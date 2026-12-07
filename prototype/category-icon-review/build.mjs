import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { exportAppArtwork } from './export-app.mjs';

const here = (name) => new URL(name, import.meta.url);
const read = (name) => readFileSync(here(name), 'utf8');

const palettes = {
  ember: ['#9b410f', '#ffecdc', '#f7c68e', '#f8aa70', '#42271c', '#73432a'],
  sky: ['#245299', '#e7efff', '#bdd4ff', '#9bbffb', '#222f4d', '#3b5487'],
  jade: ['#1e644e', '#e1f3eb', '#a8dbc5', '#84d8b8', '#1d362c', '#345e50'],
  honey: ['#815409', '#fff1d2', '#f6d78e', '#f4cd75', '#3d3120', '#6e542c'],
  iris: ['#6543aa', '#f0e9fa', '#d2bff1', '#c4a8f4', '#322643', '#55416f'],
  rose: ['#a23954', '#fae7ec', '#f1b6c6', '#f59cb5', '#412630', '#764454'],
  pine: ['#396020', '#ebf1df', '#c9daa8', '#b9d88d', '#2c3523', '#4b5e38'],
  stone: ['#505c73', '#edf0f5', '#c8d1e4', '#b6c6e2', '#2b313f', '#4e5971'],
  teal: ['#176472', '#e1f3f5', '#a6d9e2', '#89d4df', '#20373c', '#375d65'],
};

// Each default has its own 30 drawings. Shelf aliases only index this new art.
const groups = [
  ['dining', '餐饮', 'out', 'ember', '从一餐饭到一杯茶'],
  ['traffic', '交通', 'out', 'sky', '在路上的每笔开销'],
  ['daily', '日用', 'out', 'jade', '穿用、洗护与随身物件'],
  ['housing', '居住', 'out', 'honey', '房租、账单与家的用品'],
  ['leisure', '娱乐', 'out', 'iris', '休闲、爱好与运动'],
  ['health', '医疗', 'out', 'rose', '诊疗、药品与健康管理'],
  ['education', '教育', 'out', 'pine', '学习、课程与校园'],
  ['other-out', '其他支出', 'out', 'stone', '杂项、服务与临时开销'],
  ['salary', '工资', 'in', 'jade', '薪酬、奖金与劳动所得'],
  ['gifts', '红包', 'in', 'rose', '心意、礼金与节日祝福'],
  ['invest', '理财', 'in', 'teal', '储蓄、投资与收益'],
  ['other-in', '其他收入', 'in', 'stone', '退款、补贴、闲置处置与报销'],
  ['transfer', '转账', 'move', 'sky', '账户、账本与币种之间'],
  ['payment', '支付', 'shelf', 'teal', '通用支付场景 · 不含品牌商标'],
  ['bank', '银行', 'shelf', 'iris', '通用银行服务 · 不含品牌商标'],
  ['electronics', '电子', 'shelf', 'sky', '设备、配件与数字生活'],
  ['office', '办公', 'shelf', 'pine', '文具、文档与工作台'],
  ['money', '金钱', 'shelf', '', '新图标中的金融与资金主题'],
  ['food', '食物', 'shelf', '', '新图标中的食材与餐食主题'],
  ['life', '生活', 'shelf', '', '新图标中的日常用品主题'],
  ['transport', '交通', 'shelf', '', '新图标中的交通工具与出行主题'],
  ['home', '居家', 'shelf', '', '新图标中的住房与家用物品主题'],
].map(([id, name, section, color, caption]) => ({
  id, name, section, color, caption, keys: [],
}));

const escape = (text) => String(text).replace(/[&<>"']/g, (char) => ({
  '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
})[char]);

// Shape shorthand: R x y width height radius, C cx cy r, E cx cy rx ry;
// otherwise an SVG path. Separate multiple shapes with semicolons.
function geometry(source = '') {
  return source.split(';').map((raw) => {
    const shape = raw.trim();
    if (!shape) return '';
    const [type, ...nums] = shape.split(/\s+/);
    const props = { R: ['x', 'y', 'width', 'height', 'rx'], C: ['cx', 'cy', 'r'], E: ['cx', 'cy', 'rx', 'ry'] };
    const tags = { R: 'rect', C: 'circle', E: 'ellipse' };
    if (Object.hasOwn(props, type)) {
      if (nums.length !== props[type].length || nums.some((n) => !/^\d+(\.\d+)?$/.test(n))) {
        throw new Error(`Invalid shape: ${shape}`);
      }
      return `<${tags[type]} ${props[type].map((p, i) => `${p}="${nums[i]}"`).join(' ')}/>`;
    }
    if (!/^M[0-9., \tMLHVCSQTAZmlhvcsqtaz+-]+$/.test(shape)) {
      throw new Error(`Invalid path: ${shape}`);
    }
    return `<path d="${shape}"/>`;
  }).join('');
}

function artwork({ line, fill, detail }) {
  return `<g fill="var(--wash, #dccdf4)">${fill}</g><g fill="none" stroke="var(--ink, #292338)" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round">${line}</g><g fill="none" stroke="var(--accent, #6543aa)" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round">${detail}</g>`;
}

const icons = {};
const fingerprints = new Set();
for (const group of groups.filter((group) => group.color)) {
  for (const raw of read(`artwork/${group.id}.txt`).split(/\r?\n/)) {
    const row = raw.trim();
    if (!row || row.startsWith('#')) continue;
    const [id, label, outline, shade, accent, ...extra] = row.split('|');
    const key = `${group.id}-${id}`;
    if (!/^[a-z][a-z0-9-]*$/.test(id) || !label || !outline || icons[key] || extra.length) {
      throw new Error(`Invalid or duplicate artwork row: ${row}`);
    }
    const icon = {
      id: key, label, group: group.id, color: group.color,
      line: geometry(outline), fill: geometry(shade), detail: geometry(accent),
    };
    const fingerprint = createHash('sha256')
      .update([icon.line, icon.detail].join('/').replaceAll(/\s+/g, ''))
      .digest('hex');
    if (fingerprints.has(fingerprint)) throw new Error(`Duplicate drawing: ${key}`);
    fingerprints.add(fingerprint);
    group.keys.push(key);
    icons[key] = icon;
  }
}

const shelves = {
  money: ['invest', 'salary', 'other-in', 'transfer'],
  food: ['dining'],
  life: ['daily', 'leisure'],
  transport: ['traffic'],
  home: ['housing'],
};
for (const group of groups) {
  if (shelves[group.id]) {
    group.keys = shelves[group.id].flatMap((id) => groups.find((candidate) => candidate.id === id).keys);
  }
  if (group.keys.length < 30 || new Set(group.keys).size !== group.keys.length) {
    throw new Error(`Need at least 30 different drawings in ${group.id}; got ${group.keys.length}`);
  }
}
const defaults = groups.filter((group) => group.section !== 'shelf');
if (defaults.length !== 13) throw new Error('Exactly 13 default categories required');

const colors = Object.entries(palettes).map(([name, [accent, tile, wash, nightAccent, nightTile, nightWash]]) =>
  `.tone-${name}{--accent:${accent};--tile:${tile};--wash:${wash};--night-accent:${nightAccent};--night-tile:${nightTile};--night-wash:${nightWash}}`
).join('\n');
const symbols = Object.values(icons).map((icon) =>
  `<symbol id="glyph-${icon.id}" viewBox="0 0 32 32">${artwork(icon)}</symbol>`
).join('\n');
const glyph = (icon) =>
  `<span class="glyph tone-${icon.color}"><svg width="32" height="32" aria-hidden="true"><use href="#glyph-${icon.id}"/></svg></span>`;
const counts = {
  defaults: defaults.length,
  shelves: groups.length - defaults.length,
  icons: Object.keys(icons).length,
};
const cards = groups[0].keys.map((id) => {
  const icon = icons[id];
  return `<button type="button" class="tile" data-icon="${icon.id}">${glyph(icon)}<span>${escape(icon.label)}</span></button>`;
}).join('\n');
const sectionNames = { out: '支出', in: '收入', move: '转账', shelf: '主题图标库' };
const nav = Object.entries(sectionNames).map(([section, title]) =>
  `<section><h2>${title}</h2>${groups.filter((group) => group.section === section).map((group) =>
    `<button type="button" class="group" data-group="${group.id}" aria-pressed="${group.id === 'dining'}"><span>${group.name}</span><small>${group.keys.length}</small></button>`
  ).join('')}</section>`
).join('\n');
const heroes = defaults.map((group) => {
  const icon = icons[group.keys[0]];
  return `<button type="button" class="hero-icon" data-group="${group.id}" title="${group.name}">${glyph(icon)}<span>${group.name}</span></button>`;
}).join('\n');
const manifest = {
  counts, groups, icons: Object.fromEntries(Object.values(icons).map(({ id, label, group, color }) =>
    [id, { id, label, group, color }]
  )),
};

const css = read('review.css');
let page = read('review.template.html');
for (const [part, value] of Object.entries({
  STYLE: css + '\n' + colors,
  SYMBOLS: symbols,
  NAV: nav,
  HEROES: heroes,
  TILES: cards,
  TOTAL: counts.icons,
  MANIFEST: JSON.stringify(manifest).replaceAll('<', '\\u003c'),
  BEHAVIOR: read('review.js'),
})) {
  page = page.replaceAll(`<!-- ${part} -->`, () => String(value));
}
const check = process.argv.includes('--check');
const exportApp = process.argv.includes('--export-app');
if (check || exportApp) {
  if (read('index.html').replaceAll('\r\n', '\n') !== page.replaceAll('\r\n', '\n')) {
    throw new Error('Stale preview: run node prototype/category-icon-review/build.mjs');
  }
} else {
  writeFileSync(here('index.html'), page.replaceAll('\r\n', '\n'));
}
console.log(`Validated ${counts.icons} unique drawings, ${counts.defaults} default categories and ${counts.shelves} shelves`);
for (const group of groups) console.log(`${group.name} (${group.id}): ${group.keys.length}`);
if (exportApp) exportAppArtwork({ groups, icons, palettes, css, artwork, escape, check });
