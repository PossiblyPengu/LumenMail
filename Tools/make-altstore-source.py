#!/usr/bin/env python3
"""Write the store source (altstore.json) for a built LumenMail.ipa — the feed FlareStore adds.

Every green build on main is a release, and this is their one list: newest first, each row the build's own version, so
one source added once is every build. The app's Settings → Updates reads `update.json` instead
(`make-update-feed.py`); this is the source a signing store browses.

usage: make-altstore-source.py <LumenMail.ipa> <owner/repo> <download-url> <out.json>
                               [--alias-url URL] [--notes FILE] [--previous FILE]... [--news-url URL]
                               [--source-url URL]

`download-url` is the immutable URL of *this* build's IPA (its release tag) — it is what the new `versions` row keeps.
`--alias-url` is the rolling alias (ios-latest) the app-level fields point at, so the store's own button always fetches
the newest build. `--previous` names a published source or update feed to carry rows forward from — newest first,
fifteen at most. A row left on a rolling alias is dropped, since under an old build's name it would install today's
IPA. `--notes` is the "what's new" text for this build and its news item. `--news-url` is where a tap on the news item
goes. `--source-url` is the feed's own canonical address.

The version, build number, minimum iOS and bundle id are read from the IPA itself, so the source can never disagree
with the file it points at — and the `privacy` map is every NS*UsageDescription key in its Info.plist. Readers that
take only the app-level fields get the newest build; the rest read the `versions` list.
"""
import json
import plistlib
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path

APP_NAME = "Lumen Mail"
ASSET = "LumenMail.ipa"
ICON_PATH = "LumenMail/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
TINT_COLOR = "0E4A38"
CATEGORY = "productivity"
SUBTITLE = "Calm, AI-powered email"
DESCRIPTION = (
    "Lumen Mail is a calm, AI-powered email client for iPhone and iPad. Lumen triages your inbox, summarizes "
    "threads, suggests ready-to-send replies, and answers questions about your mail — on-device and offline by "
    "default, with an optional free Cloudflare backend."
)
# how many builds the list keeps
KEEP = 15

args, flags, previous = [], {}, []
i = 1
while i < len(sys.argv):
    if sys.argv[i] == "--previous" and i + 1 < len(sys.argv):
        previous.append(sys.argv[i + 1])
        i += 2
    elif sys.argv[i].startswith("--"):
        if i + 1 < len(sys.argv):
            flags[sys.argv[i]] = sys.argv[i + 1]
        i += 2
    else:
        args.append(sys.argv[i])
        i += 1

if len(args) < 4:
    sys.exit(__doc__)
ipa, repo, download_url, out = args[0:4]
alias_url = flags.get("--alias-url", download_url)
news_url = flags.get("--news-url", f"https://github.com/{repo}/releases")
source_url = flags.get("--source-url")
notes_file = flags.get("--notes")

with zipfile.ZipFile(ipa) as z:
    damaged = z.testzip()
    if damaged:
        raise ValueError(f"Damaged IPA entry: {damaged}")
    name = next(n for n in z.namelist() if n.startswith("Payload/") and n.endswith(".app/Info.plist") and n.count("/") == 2)
    info = plistlib.loads(z.read(name))
version = info["CFBundleShortVersionString"]
build = str(info["CFBundleVersion"])
bundle = info["CFBundleIdentifier"]
minos = info.get("MinimumOSVersion", "26.0")
# AltStore checks this map against the installed IPA and refuses a mismatch — take the real keys.
privacy = {k: v for k, v in info.items() if k.startswith("NS") and k.endswith("UsageDescription")}

size = Path(ipa).stat().st_size
date = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
raw = f"https://raw.githubusercontent.com/{repo}/main"
icon_url = f"{raw}/{ICON_PATH}"

notes = f"{APP_NAME} {version}. See the repository for what changed."
if notes_file:
    text = Path(notes_file).read_text().strip()
    if text:
        notes = text[:1200]
first_line = next((line for line in notes.splitlines() if line.strip() and not line.startswith("#")), "")
caption = (first_line or f"{APP_NAME} {version}")[:140]

entry = {
    "version": version,
    "buildVersion": build,
    "date": date,
    "localizedDescription": notes,
    "downloadURL": download_url,
    "size": size,
    "minOSVersion": minos,
}
versions = [entry]
news = [{
    "title": f"{APP_NAME} {version}",
    "identifier": f"release-{build}",
    "caption": caption,
    "date": date,
    # FlareStore says when a source has a new release itself (each reader chooses how, in its settings)
    "notify": False,
    "url": news_url,
    "appID": bundle,
}]


def stamp(when):
    """A full UTC timestamp: a bare date (an update feed row's) is taken as noon UTC, its day wherever it is read."""
    when = str(when or "")
    return f"{when}T12:00:00Z" if len(when) == 10 else when


def from_update_feed(feed):
    """An update feed's rows as source rows, so a build the source missed is listed again."""
    return [{
        "version": b.get("version"),
        "buildVersion": str(b.get("build")),
        "date": stamp(b.get("date", "")),
        "localizedDescription": b.get("notes") or "",
        "downloadURL": b.get("ipa", ""),
        "size": b.get("size", 0),
        "minOSVersion": b.get("minOSVersion", minos),
    } for b in feed.get("builds", [])]


def number(row):
    """A row's build number, as a number to sort by; a row that has none goes last."""
    try:
        return int(str(row.get("buildVersion", 0)))
    except ValueError:
        return 0


# a row is one build: listed once, under the version it is listed as
rows, seen = {}, {(version, build)}
for path in previous:
    try:
        old = json.loads(Path(path).read_text())
        if "builds" in old:
            app = {"versions": from_update_feed(old)}
            old_news = []
        else:
            app = (old.get("apps") or [{}])[0]
            old_news = old.get("news", [])
        for v in app.get("versions", []):
            listed = str(v.get("version") or "")
            key = (listed, str(v.get("buildVersion")))
            url = str(v.get("downloadURL", ""))
            # rows left on a rolling alias would install today's IPA under an old build's name
            rolling = "/ios-latest/" in url or "/ios-stable/" in url
            if not listed or key in seen or rolling or url.rsplit("/", 1)[-1] != ASSET:
                continue
            seen.add(key)
            rows[key] = dict(v, version=listed, date=stamp(v.get("date")), downloadURL=url,
                             localizedDescription=str(v.get("localizedDescription") or ""))
        old_ids = {n.get("identifier") for n in news}
        for n in old_news:
            if n.get("identifier") not in old_ids and n.get("appID") == bundle:
                old_ids.add(n.get("identifier"))
                news.append(dict(n))
    except Exception as e:
        print(f"warning: could not carry {path} forward ({e})", file=sys.stderr)

# newest first — by day, then build number — fifteen at most, so the oldest go first
versions += sorted(rows.values(), key=lambda r: (str(r.get("date", ""))[:10], number(r)), reverse=True)[:KEEP - 1]
news = sorted(news, key=lambda n: n.get("date", ""), reverse=True)[:10]

app = {
    "name": APP_NAME,
    "bundleIdentifier": bundle,
    "developerName": repo.split("/")[0],
    "subtitle": SUBTITLE,
    "localizedDescription": DESCRIPTION,
    "iconURL": icon_url,
    "tintColor": TINT_COLOR,
    "category": CATEGORY,
    # readers that take only the app-level fields get the newest build
    "version": version,
    "versionDate": date,
    "versionDescription": notes,
    "downloadURL": alias_url,
    "size": size,
    # FlareStore's version list: every build, newest first
    "versions": versions,
    "appPermissions": {"entitlements": [], "privacy": privacy},
}
source = {
    "name": APP_NAME,
    "identifier": f"{bundle}.source",
    "subtitle": "Every push to main is a release",
    "description": f"Every push to main builds {APP_NAME} and publishes it here, newest first.",
    "iconURL": icon_url,
    "tintColor": TINT_COLOR,
    "website": f"https://github.com/{repo}",
    "apps": [app],
    "news": news,
}
if source_url:
    source["sourceURL"] = source_url   # re-fetch the feed from its canonical address
Path(out).write_text(json.dumps(source, indent=2) + "\n")
print(f"{bundle} {version} ({build}), {size} bytes, {len(versions)} version(s), privacy {sorted(privacy)} -> {out}")
