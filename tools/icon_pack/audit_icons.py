#!/usr/bin/env python3
"""Audit approved artwork, Flutter asset registration, and stored-key compatibility.

Keep the previous catalog/asset/label checks and coverage report separate from
the active library. Use build.mjs --export-app --check to check generated
content against the approved drawings, not just paths and keys.

Usage:  python tools/icon_pack/audit_icons.py
Writes: tools/icon_pack/last_audit.txt   (and a short summary to stdout)
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path
from typing import NamedTuple

REPO = Path(__file__).resolve().parents[2]
PACKS = REPO / "assets" / "_icon_packs"
ICONS = REPO / "assets" / "icons"
HERE = Path(__file__).resolve().parent
REPORT = HERE / "last_audit.txt"

CATALOG = REPO / "lib" / "core" / "icons" / "centli_icon_catalog.dart"
SUPPLEMENT = REPO / "lib" / "core" / "icons" / "centli_icon_supplement.part.dart"
ARTWORK = REPO / "lib" / "core" / "icons" / "centli_category_artwork.part.dart"
ALIASES = REPO / "lib" / "core" / "icons" / "centli_category_legacy_keys.dart"
DEFAULTS = REPO / "lib" / "core" / "icons" / "centli_icon_defaults.dart"

EXTRA_ARTWORK_GROUPS = {"payment", "bank", "electronics", "office"}
BRAND_FAMILIES = {"bank", "payment", "brand"}
MONEY_PAYMENT_MARKS = {"ecny", "yuebao"}
ARTWORK_PER_GROUP = 30
DEFAULT_CATEGORY_COUNT = 13

# Reference counts retained only for the historical coverage report.
REFERENCE = {"bank": 168, "payment": 122, "money": 101, "food": 60, "life": 57,
             "other": 48, "brand": 40, "home": 39, "office": 37,
             "transport": 34, "electronics": 30}
TARGET_RATIO = 0.70
TOLERANCE = 0.65  # "~70%, exact parity not required": >=65% counts as reached

GROUP_RE = re.compile(r"CentliIconGroup\(\s*id:\s*'([^']+)'")
ENTRY_RE = re.compile(
    r"CentliIconEntry\(\s*key:\s*'([a-z0-9_]+)',"
    r"\s*label:\s*'((?:\\.|[^'\\])*)',\s*asset:\s*'([^']+)'"
)
ENTRY_LIST_RE = re.compile(
    r"^[ \t]*'([a-z0-9_-]+)':\s*\[(.*?)^[ \t]*\],", re.S | re.M
)
DEFAULT_RECORD_RE = re.compile(
    r"'([^']+)':\s*\(\s*'([a-z0-9_-]+)',\s*'([a-z0-9_]+)'\s*,?\s*\)"
)
KEY_PAIR_RE = re.compile(r"'([a-z0-9_]+)':\s*'([a-z0-9_]+)'")


class Entry(NamedTuple):
    key: str
    label: str
    asset: str


def read_optional(path: Path) -> str:
    return path.read_text(encoding="utf-8") if path.is_file() else ""


def map_body(source: str, name: str) -> str:
    match = re.search(
        rf"\b{re.escape(name)}\s*=\s*(?:<[^{{}}]*?>\s*)?\{{(.*?)^[ \t]*\}};",
        source,
        re.S | re.M,
    )
    return match[1] if match else ""


def parse_entries(source: str) -> list[Entry]:
    return [Entry(*fields) for fields in ENTRY_RE.findall(source)]


def parse_entry_lists(source: str, name: str) -> list[tuple[str, list[Entry]]]:
    return [
        (group, parse_entries(body))
        for group, body in ENTRY_LIST_RE.findall(map_body(source, name))
    ]


def main() -> int:
    catalog_src = CATALOG.read_text(encoding="utf-8")
    defaults_src = DEFAULTS.read_text(encoding="utf-8")
    supplement_src = read_optional(SUPPLEMENT)
    artwork_src = read_optional(ARTWORK)
    alias_src = read_optional(ALIASES)
    pubspec_src = (REPO / "pubspec.yaml").read_text(encoding="utf-8")

    # Source groups contain historical art as well as today's brand marks.
    # Keep these entries in the disk audit so retiring an icon does not orphan it.
    groups: dict[str, list[Entry]] = {}
    source_blocks = GROUP_RE.split(catalog_src)
    for group, body in zip(source_blocks[1::2], source_blocks[2::2]):
        groups.setdefault(group, []).extend(parse_entries(body))
    for group, entries in parse_entry_lists(supplement_src, "_centliSupplementalIconEntries"):
        groups.setdefault(group, []).extend(entries)
    source_entries = {e.key: e for entries in groups.values() for e in entries}

    artwork_sections = parse_entry_lists(artwork_src, "_centliCategoryArtwork")
    artwork_groups = dict(artwork_sections)
    artwork_entries = [e for _, entries in artwork_sections for e in entries]
    artwork_by_key = {e.key: e for e in artwork_entries}
    artwork_paths = {e.asset for e in artwork_entries}
    legacy_aliases = dict(KEY_PAIR_RE.findall(map_body(alias_src, "kLegacyCategoryIconKeys")))
    previous_aliases = dict(KEY_PAIR_RE.findall(map_body(catalog_src, "kCentliIconKeyAliases")))

    brands = {
        e.key: e
        for family, entries in groups.items()
        for e in entries
        if e.key not in legacy_aliases
        and (family in BRAND_FAMILIES or e.key in MONEY_PAYMENT_MARKS)
    }
    active_entries = {**brands, **artwork_by_key}
    retired_entries = {k: e for k, e in source_entries.items() if k not in brands}
    active_paths = {e.asset for e in active_entries.values()}
    retired_paths = {e.asset for e in retired_entries.values()} - active_paths

    def resolve_key(key: str) -> str:
        previous = previous_aliases.get(key, key)
        return legacy_aliases.get(key, legacy_aliases.get(previous, previous))

    approval_issues = []
    if not re.search(rf"\bpart\s+'{re.escape(ARTWORK.name)}';", catalog_src):
        approval_issues.append(f"主目录未注册生成文件：{ARTWORK.name}")
    expected_groups = DEFAULT_CATEGORY_COUNT + len(EXTRA_ARTWORK_GROUPS)
    if len(artwork_sections) != expected_groups or len(artwork_groups) != expected_groups:
        approval_issues.append(f"应有 {expected_groups} 个不同的原创图标组")
    if len(artwork_entries) != expected_groups * ARTWORK_PER_GROUP:
        approval_issues.append(f"应有 {expected_groups * ARTWORK_PER_GROUP} 条原创条目")
    if len(artwork_entries) != len(artwork_by_key) or len(artwork_entries) != len(artwork_paths):
        approval_issues.append("原创条目存在重复键或资源路径")
    for key in sorted(artwork_by_key.keys() & source_entries.keys()):
        approval_issues.append(f"新旧目录使用了相同的键：{key}")
    for group, entries in artwork_sections:
        if len(entries) != ARTWORK_PER_GROUP:
            approval_issues.append(f"{group} 应有 {ARTWORK_PER_GROUP} 枚原创图标")
        for entry in entries:
            prefix = f"cat_{group.replace('-', '_')}_"
            asset_id = Path(entry.asset).stem
            if (
                not entry.key.startswith(prefix)
                or entry.key != f"cat_{asset_id.replace('-', '_')}"
                or entry.asset != f"assets/icons/category/{asset_id}.svg"
            ):
                approval_issues.append(f"组、键和资源路径不符：{group} / {entry.key} / {entry.asset}")

    records = DEFAULT_RECORD_RE.findall(map_body(defaults_src, "_defaultCategoryArtwork"))
    default_issues = []
    record_names = {name for name, _, _ in records}
    if len(records) != DEFAULT_CATEGORY_COUNT or len(record_names) != DEFAULT_CATEGORY_COUNT:
        default_issues.append(f"应有 {DEFAULT_CATEGORY_COUNT} 个不同的默认分类")
    record_groups = {group for _, group, _ in records}
    if (
        len(record_groups) != DEFAULT_CATEGORY_COUNT
        or (record_groups | EXTRA_ARTWORK_GROUPS) != artwork_groups.keys()
    ):
        default_issues.append("默认分类应各用一组不同的原创图标，不含四组额外图库")
    for name, group, key in records:
        choices = artwork_groups.get(group, [])
        if not choices or choices[0].key != key:
            default_issues.append(f"{name} 的默认键不是所属组 {group} 的首选：{key}")

    account_keys = set(re.findall(r"(?:return|\?|:)\s*'([a-z0-9_]+)'", defaults_src))
    for key in sorted(account_keys):
        if resolve_key(key) not in active_entries:
            default_issues.append(f"账户默认键无法解析：{key}")

    alias_issues = [
        f"旧通用图标键未登记别名：{key}"
        for key in sorted(retired_entries.keys() - legacy_aliases.keys())
    ]
    for key, target in sorted(legacy_aliases.items()):
        if target not in artwork_by_key:
            alias_issues.append(f"旧键未指向原创图标：{key} -> {target}")
    for key in sorted(previous_aliases.keys() - legacy_aliases.keys()):
        if resolve_key(key) not in active_entries:
            alias_issues.append(f"历史别名无法解析：{key}")

    labels = {}
    lp = PACKS / "labels.json"
    if lp.exists():
        labels = json.loads(lp.read_text(encoding="utf-8"))

    pack_icons = {}
    for name in ("simple-icons", "arcticons", "phosphor", "remix"):
        p = PACKS / f"{name}.icons.json"
        if p.exists():
            pack_icons[name] = set(json.loads(p.read_text(encoding="utf-8")).get("icons", {}))

    disk = {
        p.relative_to(REPO).as_posix()
        for p in ICONS.rglob("*")
        if p.is_file()
        and p.suffix.lower() in {".svg", ".jpg", ".jpeg", ".png", ".webp"}
        and p.relative_to(ICONS).parts[0] != "chrome"
    }
    missing_active = [e for e in active_entries.values() if not (REPO / e.asset).is_file()]
    missing_retired = [e for e in retired_entries.values() if not (REPO / e.asset).is_file()]
    orphan_assets = sorted(disk - active_paths - retired_paths)
    bundled = set(re.findall(r"^[ \t]*-[ \t]+(assets/icons/[^#\s]+)", pubspec_src, re.M))
    unregistered = sorted(
        path for path in active_paths
        if path not in bundled and path.rpartition("/")[0] + "/" not in bundled
    )
    labels_missing = sorted(k for k in labels if k not in source_entries)
    sourced = {k: [n for n, s in pack_icons.items() if k in s] for k in labels_missing}

    L = []
    L.append("=== 1. 当前运行库：原创图标与保留标识 ===")
    L.append(
        f"原创图标: {len(artwork_by_key)} / {len(artwork_groups)} 组   品牌标识: {len(brands)}"
    )
    L.append(f"生成目录问题: {len(approval_issues)}")
    L.extend(f"   {issue}" for issue in approval_issues[:20])
    L.append(f"运行库缺失资产: {len(missing_active)}")
    for e in missing_active[:20]:
        L.append(f"   MISSING ASSET  {e.key:<22} {e.asset}")
    L.append(f"运行库未注册资产: {len(unregistered)}")
    L.extend(f"   UNREGISTERED  {path}" for path in unregistered[:20])

    L.append("")
    L.append("=== 2. 默认图标与历史键映射 ===")
    L.append(f"默认分类: {len(records)}   账户默认键: {len(account_keys)}")
    L.append(f"默认图标问题: {len(default_issues)}")
    L.extend(f"   {issue}" for issue in default_issues[:20])
    L.append(f"通用旧键映射: {len(legacy_aliases)}   映射问题: {len(alias_issues)}")
    L.extend(f"   {issue}" for issue in alias_issues[:20])

    L.append("")
    L.append("=== 3. 原始目录与磁盘（旧资源不计入运行库） ===")
    L.append(f"原始目录条目: {len(source_entries)}   旧资源: {len(retired_paths)}   磁盘图像: {len(disk)}")
    L.append(f"原始目录旧资源缺失: {len(missing_retired)}")
    for e in missing_retired[:20]:
        L.append(f"   MISSING LEGACY ASSET  {e.key:<22} {e.asset}")
    L.append(f"磁盘上未被任何目录引用的图像: {len(orphan_assets)}")
    for p in orphan_assets[:20]:
        L.append(f"   ORPHAN  {p}")

    L.append("")
    L.append("=== 4. labels.json 有标签但未入原始目录 ===")
    L.append(f"历史标签键数: {len(labels)}   未入原始目录: {len(labels_missing)}")
    for k in labels_missing[:20]:
        src = sourced.get(k) or []
        L.append(f"   {k:<24} {labels[k]:<10} 可用来源: {', '.join(src) if src else '（本地包无同名）'}")

    L.append("")
    L.append("=== 5. 历史图库覆盖（仅档案参考，不代表当前运行库） ===")
    L.append(f"{'family':<14}{'legacy':>7}{'ref':>6}{'ratio':>8}{'target70':>10}{'status':>12}")
    under = []
    for group, entries in groups.items():
        n = len(entries)
        ref = REFERENCE.get(group, 0)
        ratio = n / ref if ref else 0
        target = int(ref * TARGET_RATIO + 0.5) if ref else 0
        if group in BRAND_FAMILIES:
            status = "n/a(brand)"
        elif ref and ratio >= TOLERANCE:
            status = "OK"
        else:
            status = "SHORT"
            under.append((group, n, target))
        L.append(f"{group:<14}{n:>7}{ref:>6}{ratio:>7.0%}{target:>10}{status:>12}")

    L.append("")
    L.append("=== 6. 结论 ===")
    problems = sum(map(len, (
        approval_issues, default_issues, alias_issues, unregistered,
        missing_active, missing_retired, orphan_assets,
    )))
    L.append(f"  一致性问题: {problems} 处")
    L.append(f"  历史图库中未达 70% 的通用家族: {len(under)}")
    for fam, n, t in under:
        L.append(f"    {fam}: {n} < {t}")

    REPORT.write_text("\n".join(L) + "\n", encoding="utf-8")

    # ASCII-only stdout summary (console codepage may not be UTF-8)
    print(
        f"approved={len(artwork_by_key)} brands={len(brands)} "
        f"default_categories={len(records)} legacy_aliases={len(legacy_aliases)} "
        f"missing_assets={len(missing_active) + len(missing_retired)} "
        f"orphans={len(orphan_assets)} problems={problems}"
    )
    print(f"report: {REPORT}")
    return 0 if problems == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
