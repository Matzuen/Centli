import { existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';

const root = new URL('../../', import.meta.url);
const assetFolder = 'assets/icons/category/';
const partPath = 'lib/core/icons/centli_category_artwork.part.dart';
const reviewCommand = 'node prototype/category-icon-review/build.mjs';
const expectedGroups = 17;
const expectedPerGroup = 30;

const toneName = (name) => `_centliCategory${name[0].toUpperCase()}${name.slice(1)}Tone`;
const assetPath = (id) => `${assetFolder}${id}.svg`;
const dartKey = (id) => `cat_${id.replaceAll('-', '_')}`;
const dartString = (value) => `'${value.replace(/['\\$]/g, '\\$&')}'`;
const color = (hex) => {
  if (!/^#[a-f0-9]{6}$/i.test(hex ?? '')) throw new Error(`Invalid artwork color: ${hex}`);
  return `Color(0xFF${hex.slice(1).toUpperCase()})`;
};

function approvedTones(palettes, css) {
  // Keep the universal outline ink tied to the same CSS the reviewer saw.
  const lightInk = css.match(/^:root\s*\{[^}]*--ink:\s*(#[a-f0-9]{6})\s*;/im)?.[1];
  const darkInk = css.match(/^#review\[data-theme="dark"\]\s*\{[^}]*--ink:\s*(#[a-f0-9]{6})\s*;/im)?.[1];
  return Object.fromEntries(Object.entries(palettes).map(([
    name,
    [lightAccent, lightTile, lightWash, darkAccent, darkTile, darkWash],
  ]) => {
    const tone = { lightTile, lightInk, lightWash, lightAccent, darkTile, darkInk, darkWash, darkAccent };
    for (const value of Object.values(tone)) color(value);
    return [name, tone];
  }));
}

function dartPart(groups, icons, tones) {
  const lines = [
    '// GENERATED CODE - DO NOT MODIFY BY HAND.',
    `// Regenerate: ${reviewCommand} --export-app`,
    '',
    "part of 'centli_icon_catalog.dart';",
    '',
  ];
  for (const [name, tone] of Object.entries(tones)) {
    lines.push(`const ${toneName(name)} = CentliCategoryTone(`);
    for (const [role, hex] of Object.entries(tone)) lines.push(`  ${role}: ${color(hex)},`);
    lines.push(');', '');
  }
  lines.push('const Map<String, List<CentliIconEntry>> _centliCategoryArtwork = {');
  for (const group of groups) {
    lines.push(`  ${dartString(group.id)}: [`);
    for (const id of group.keys) {
      const { label, color: palette } = icons[id];
      lines.push(
        '    CentliIconEntry(',
        `      key: ${dartString(dartKey(id))},`,
        `      label: ${dartString(label)},`,
        `      asset: ${dartString(assetPath(id))},`,
        `      tone: ${toneName(palette)},`,
        '    ),',
      );
    }
    lines.push('  ],');
  }
  lines.push('};', '');
  return lines.join('\n');
}

export function exportAppArtwork({ groups, icons, palettes, css, artwork, escape, check }) {
  // Theme-shelf aliases are index views, not additional files or app catalog groups.
  const originalGroups = groups.filter((group) => group.color);
  const ids = originalGroups.flatMap((group) => group.keys);
  const expectedIcons = expectedGroups * expectedPerGroup;
  if (
    originalGroups.length !== expectedGroups ||
    originalGroups.some((group) => group.keys.length !== expectedPerGroup) ||
    ids.length !== expectedIcons ||
    Object.keys(icons).length !== expectedIcons ||
    new Set(ids.map(dartKey)).size !== expectedIcons
  ) {
    throw new Error(`Expected ${expectedGroups} approved groups with ${expectedIcons} unique icons`);
  }

  const tones = approvedTones(palettes, css);
  const files = new Map(ids.map((id) => {
    const icon = icons[id];
    const { lightInk: ink, lightAccent: accent, lightWash: wash } = tones[icon.color];
    const paints = { ink, accent, wash };
    const drawing = artwork(icon).replace(/var\(--(ink|accent|wash),[^)]+\)/g, (_, role) => paints[role]);
    if (drawing.includes('var(')) throw new Error(`Unresolved artwork paint: ${id}`);
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 32 32"><title>${escape(icon.label)}</title>${drawing}</svg>\n`;
    return [assetPath(id), svg];
  }));
  files.set(partPath, dartPart(originalGroups, icons, tones));

  const directory = new URL(assetFolder, root);
  if (existsSync(directory)) {
    const unexpected = readdirSync(directory).filter((name) => !files.has(`${assetFolder}${name}`));
    if (unexpected.length) {
      throw new Error(`Unexpected files in ${assetFolder} (left untouched): ${unexpected.join(', ')}`);
    }
  } else if (!check) {
    mkdirSync(directory, { recursive: true });
  }

  const stale = [];
  for (const [relative, expected] of files) {
    const file = new URL(relative, root);
    const current = existsSync(file) ? readFileSync(file, 'utf8').replaceAll('\r\n', '\n') : null;
    if (current === expected) continue;
    if (check) stale.push(relative);
    else writeFileSync(file, expected);
  }
  if (stale.length) {
    const examples = stale.slice(0, 5).join(', ');
    throw new Error(`Missing or stale app export (${stale.length}): ${examples}\nRun ${reviewCommand} --export-app`);
  }
  console.log(`${check ? 'Verified' : 'Exported'} ${expectedIcons} approved Flutter SVGs and the generated Dart catalog`);
}
