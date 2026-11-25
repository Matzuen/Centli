"""Export UI chrome icons from redesign HTML (skips category/account glyphs)."""

from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HTML = ROOT / "redesign" / "厘记-全应用重设计.html"
OUT = ROOT / "assets" / "icons" / "chrome"

KEEP = {
    "home",
    "stats",
    "wallet",
    "me",
    "plus",
    "search",
    "scan",
    "inbox",
    "bell",
    "lock",
    "bolt",
    "book",
    "grid",
    "pie",
    "repeat",
    "spark",
    "widget",
    "fx",
    "cloud",
    "export",
    "import",
    "trash",
    "history",
    "info",
    "eye",
    "eyeoff",
    "cal",
    "chev-r",
    "chev-l",
    "chev-d",
    "close",
    "check",
    "clip",
    "camera",
    "swap",
    "undo",
    "moon",
    "sun",
    "arr-out",
    "arr-in",
    "tag",
    "filter",
    "edit",
    "receipt",
    "palette",
    "shield",
    "bksp",
    "split",
}


def main() -> None:
    text = HTML.read_text(encoding="utf-8")
    match = re.search(r"const ICONS = \{(.*?)\n\};", text, re.S)
    if not match:
        raise SystemExit("ICONS block not found")
    body = match.group(1)
    entries = re.findall(r"\s*'?([\w-]+)'?:\s*'((?:\\'|[^'])*)'", body)
    OUT.mkdir(parents=True, exist_ok=True)
    written: list[str] = []
    for key, raw in entries:
        if key not in KEEP:
            continue
        svg = raw.replace(r"\'", "'")
        svg = re.sub(
            r"<(\w+)\s+N\s+",
            r'<\1 fill="currentColor" fill-opacity="0.16" stroke="none" ',
            svg,
        )
        svg = re.sub(
            r"<(\w+)\s+F\s+",
            r'<\1 fill="currentColor" fill-opacity="0.16" ',
            svg,
        )
        svg = re.sub(
            r"<(\w+)\s+S\s+",
            r'<\1 fill="currentColor" stroke="none" ',
            svg,
        )
        doc = (
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
            'fill="none" stroke="currentColor" stroke-width="1.7" '
            f'stroke-linecap="round" stroke-linejoin="round">{svg}</svg>\n'
        )
        (OUT / f"{key}.svg").write_text(doc, encoding="utf-8")
        written.append(key)
    print(f"wrote {len(written)}: {', '.join(written)}")


if __name__ == "__main__":
    main()
