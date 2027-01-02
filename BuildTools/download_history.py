"""Collect public DMG counters only when the maintainer requests a chart preview."""
from datetime import datetime, timezone
import json
from pathlib import Path
import re
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parents[1]
REPO = "yyh-steve/CodexStayAwake"


def count_downloads(releases):
    totals = {}
    for release in releases:
        if release["draft"] or not release["published_at"]:
            continue
        for asset in release["assets"]:
            if asset["state"] != "uploaded" or not asset["name"].lower().endswith(".dmg"):
                continue
            count = asset["download_count"]
            if type(count) is not int or count < 0:
                raise ValueError("Invalid download count")
            totals[asset["id"]] = count
    if not totals:
        raise ValueError("No published DMG assets found")
    return sum(totals.values())


def releases():
    # Construct every page URL locally. No account, token or traffic data needed.
    for page in range(1, 101):
        request = Request(
            f"https://api.github.com/repos/{REPO}/releases?per_page=100&page={page}",
            headers={"Accept": "application/vnd.github+json", "User-Agent": "CodexStayAwake-docs"})
        with urlopen(request, timeout=20) as response:
            items = json.load(response)
        if not isinstance(items, list):
            raise ValueError("Unexpected GitHub response")
        yield from items
        if len(items) < 100:
            return
    raise ValueError("Too many pages to verify a complete count")


def refresh(history, timestamp, count):
    """Keep the last observation on each sampled UTC date. Do not fill gaps."""
    rows = history.splitlines()
    if not rows or not all(re.fullmatch(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}Z \d+", row) for row in rows):
        raise ValueError("Check the download history format")
    previous, total = rows[-1].split()
    if timestamp < previous or count < int(total):
        raise ValueError("Review the clock and release assets before replacing a higher count")
    if timestamp[:10] == previous[:10]:
        rows.pop()
    return "\n".join(rows + [f"{timestamp} {count}"]) + "\n"


if __name__ == "__main__":
    current = count_downloads(releases())
    stamp = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%MZ")
    source = ROOT / "BuildTools/dmg-downloads.txt"
    target = ROOT / ".build/dmg-downloads.txt"
    target.parent.mkdir(exist_ok=True)
    staged = refresh(source.read_text(encoding="ascii"), stamp, current)
    target.write_text(staged, encoding="ascii")
    print(f"{stamp}  DMG downloads = {current}")
