"""Collect unchanged official App Store artwork, using the first atlas' collector."""
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('collector', ROOT.parent / 'brand-icon-atlas' / 'collect.py')
collector = importlib.util.module_from_spec(spec)
spec.loader.exec_module(collector)


def selections():
    groups = []
    for row in (ROOT / 'official-selection.txt').read_text(encoding='utf-8').splitlines():
        if not row or row.startswith('#'):
            continue
        if row.startswith('['):
            group = row[1:-1]
            groups.append(dict(id=group, items=[]))
            continue
        parts = row.split('|')
        app, key, label = parts[:3]
        country = parts[3] if len(parts) > 3 else 'cn'
        groups[-1]['items'].append(
            dict(appId=int(app), name=label, slug=f'{group}-{key}', country=country))
    return groups


if __name__ == '__main__':
    collector.ROOT = ROOT
    collector.selections = selections
    collector.collect()
