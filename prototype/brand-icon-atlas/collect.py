"""Collect publisher-supplied App Store artwork, preserving the original bytes."""
import hashlib
import io
import json
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.parse import urlencode, urlparse
from urllib.request import Request, urlopen

from PIL import Image

ROOT = Path(__file__).resolve().parent


def fetch(url):
    request = Request(url, headers={"User-Agent": "Centli prototype research/1.0"})
    with urlopen(request, timeout=25) as response:
        return response.read(4 * 1024 * 1024 + 1)


def selections():
    sections = []
    for line in (ROOT / "selection.txt").read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue
        first, second, third = line.split("|")
        if first.isdigit() and len(first) == 2:
            sections.append(dict(number=first, title=second, english=third, items=[]))
        else:
            sections[-1]["items"].append(dict(name=first, slug=second, appId=int(third)))
    return sections


def collect():
    sections = selections()
    items = [item for group in sections for item in group["items"]]
    ids = [item["appId"] for item in items]
    assert len(ids) == len(set(ids)) == len({item['slug'] for item in items})
    apps = {}
    for country in sorted({item.get('country', 'cn') for item in items}):
        country_ids = [item['appId'] for item in items if item.get('country', 'cn') == country]
        lookup = "https://itunes.apple.com/lookup?" + urlencode(
            dict(id=",".join(map(str, country_ids)), country=country, entity="software"))
        results = json.loads(fetch(lookup))["results"]
        apps.update({app["trackId"]: app for app in results if app.get("kind") == "software"})
    assert set(ids) <= apps.keys(), set(ids) - apps.keys()
    (ROOT / "icons").mkdir(exist_ok=True)

    def save(item):
        app = apps[item["appId"]]
        url = app["artworkUrl512"]
        assert urlparse(url).scheme == "https" and urlparse(url).hostname.endswith(".mzstatic.com")
        image = fetch(url)
        assert len(image) <= 4 * 1024 * 1024
        with Image.open(io.BytesIO(image)) as picture:
            picture.load()
            width, height = picture.size
            extension = {"PNG": "png", "JPEG": "jpg", "WEBP": "webp"}[picture.format]
        assert width == height and width >= 256, (item["slug"], width, height)
        name = f"icons/{item['slug']}.{extension}"
        (ROOT / name).write_bytes(image)
        item.update(
            file=name, artworkUrl=url, sourcePage=f"https://apps.apple.com/cn/app/id{item['appId']}",
            appName=app["trackName"], publisher=app["sellerName"], width=width, height=height,
            sha256=hashlib.sha256(image).hexdigest(),
        )

    with ThreadPoolExecutor(max_workers=8) as pool:
        list(pool.map(save, items))

    assert len({item["sha256"] for item in items}) == len(items), "Duplicated artwork"
    (ROOT / "sources.json").write_text(json.dumps(sections, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Collected {len(items)} distinct publisher images")


if __name__ == "__main__":
    collect()
