#!/usr/bin/env python3
"""Write the update feed (update.json) for a built LumenMail.ipa.

usage: make-update-feed.py <LumenMail.ipa> <download-url> <out.json> [--notes FILE] [--previous FILE]

Every green build on main is a release, and this is their one feed. `download-url` is the immutable URL of *this*
build's IPA (its own release tag), so a row always downloads the build it names. `--previous` carries the published
feed's rows forward (newest first, fifteen at most) so the feed keeps a short history; a row that points at a rolling
alias would download today's IPA under an old build's name, so it is dropped. `--notes` is the "what's new" text.

The version, build number, minimum iOS and bundle id are read from the IPA itself, so the feed can never disagree with
the file it points at. A damaged IPA stops the script before anything is written.

{
  "app": "Lumen Mail",
  "bundleIdentifier": "io.github.possiblypengu.lumenmail",
  "builds": [
    {"version": "1.0.12", "build": 12, "date": "2026-12-30", "notes": "…", "ipa": "https://…/LumenMail.ipa",
     "size": 4123456, "minOSVersion": "26.0"}
  ]
}
"""
import json
import plistlib
import re
import sys
import zipfile
from datetime import datetime, timezone
from pathlib import Path

APP_NAME = "Lumen Mail"
ASSET = "LumenMail.ipa"


def carried(b, repo):
    """A row of the published feed as it is carried forward: Lumen Mail's own builds only, links pointed here."""
    ipa = str(b.get("ipa", ""))
    if ipa.rsplit("/", 1)[-1] != ASSET:
        return None
    if repo:
        ipa = re.sub(r"^https://github\.com/[^/]+/[^/]+/", repo, ipa)
    return dict(b, ipa=ipa)


args, flags = [], {}
i = 1
while i < len(sys.argv):
    if sys.argv[i].startswith("--"):
        if i + 1 < len(sys.argv):
            flags[sys.argv[i]] = sys.argv[i + 1]
        i += 2
    else:
        args.append(sys.argv[i])
        i += 1

if len(args) < 3:
    sys.exit(__doc__)
ipa, download_url, out = args[0:3]
previous = flags.get("--previous")
notes_file = flags.get("--notes")

with zipfile.ZipFile(ipa) as z:
    damaged = z.testzip()
    if damaged:
        raise ValueError(f"Damaged IPA entry: {damaged}")
    name = next(n for n in z.namelist() if n.startswith("Payload/") and n.endswith(".app/Info.plist") and n.count("/") == 2)
    info = plistlib.loads(z.read(name))
version = info["CFBundleShortVersionString"]
build = int(str(info["CFBundleVersion"]))
bundle = info["CFBundleIdentifier"]
minos = info.get("MinimumOSVersion", "26.0")

notes = f"Build {build}."
if notes_file:
    text = Path(notes_file).read_text().strip()
    if text:
        notes = text[:1200]

row = {
    "version": version,
    "build": build,
    "date": datetime.now(timezone.utc).strftime("%Y-%m-%d"),
    "notes": notes,
    "ipa": download_url,
    "size": Path(ipa).stat().st_size,
    "minOSVersion": minos,
}
builds = [row]
if previous:
    try:
        old = json.loads(Path(previous).read_text())
        repo = "/".join(download_url.split("/")[:5]) + "/" if download_url.startswith("https://github.com/") else ""
        # a build number is one build's, whatever version it was listed under
        seen = {build}
        for b in old.get("builds", []):
            key = int(str(b.get("build", 0)))
            rolling = "/ios-latest/" in b.get("ipa", "") or "/ios-stable/" in b.get("ipa", "")
            kept = carried(b, repo)
            if kept and key not in seen and not rolling:
                seen.add(key)
                builds.append(kept)
            if len(builds) >= 15:
                break
    except Exception as e:
        print(f"warning: could not carry the previous feed forward ({e}) — starting the history fresh", file=sys.stderr)

feed = {"app": APP_NAME, "bundleIdentifier": bundle, "builds": builds}
Path(out).write_text(json.dumps(feed, indent=2) + "\n")
print(f"{bundle} {version} ({build}), {row['size']} bytes, {len(builds)} build(s) -> {out}")
