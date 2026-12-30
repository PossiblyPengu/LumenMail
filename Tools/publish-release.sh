#!/usr/bin/env bash
# Publishes a green build on main as a release of its own: every green build is one. It is tagged with the version
# ios-build.yml gave it (v1.0.123: the project's major.minor and the build number), carries LumenMail.ipa, update.json
# and altstore.json, and becomes GitHub's "Latest" release. Then the rolling `ios-latest` release takes the same three
# files, and the same source is written to the `flarestore` branch — the raw JSON URL that FlareStore adds (a
# github.com/releases/... URL is read by FlareStore as a GitHub releases feed, which lists every release as an app).
set -euo pipefail

OUT=${1:?Pass the directory containing LumenMail.ipa}
SHA=${2:?Pass the build commit}
RUN=${3:?Pass the build run id}
: "${REPO:?Set REPO to owner/repo}"
[[ "$RUN" =~ ^[0-9]+$ ]] || { echo "Invalid build run id" >&2; exit 1; }

APP="Lumen Mail"
ASSET="LumenMail.ipa"
ROLLING="ios-latest"
IPA="$OUT/$ASSET"
[ -f "$IPA" ] || { echo "IPA not found: $IPA" >&2; exit 1; }
TOOLS=$(cd "$(dirname "$0")" && pwd)

# the release is named by the version the build carries, read off the IPA itself (a damaged one stops here, before
# anything is published)
VERSION=$(python3 -I - "$IPA" <<'PY'
import plistlib, sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    damaged = z.testzip()
    if damaged:
        raise SystemExit(f"Damaged IPA entry: {damaged}")
    name = next(n for n in z.namelist() if n.startswith("Payload/") and n.endswith(".app/Info.plist") and n.count("/") == 2)
    print(plistlib.loads(z.read(name))["CFBundleShortVersionString"])
PY
)
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "Invalid version in the IPA: $VERSION" >&2; exit 1; }

BASE="https://github.com/$REPO"
TAG="v$VERSION"
URL="$BASE/releases/download/$TAG/$ASSET"
ALIAS_URL="$BASE/releases/download/$ROLLING/$ASSET"
FEED="$BASE/releases/download/$ROLLING/update.json"
ALT_FEED="$BASE/releases/download/$ROLLING/altstore.json"
# FlareStore adds this raw JSON URL: raw.githubusercontent.com is read as the AltStore source itself, while a
# github.com/releases/... URL is recognised as a GitHub releases feed (and lists each release as a separate app).
SOURCE_URL="https://raw.githubusercontent.com/$REPO/flarestore/apps.json"

# the published feeds carry their history forward; a missing one just means this is the first
PREV="$OUT/update-prev.json"
curl -sfL "$FEED" -o "$PREV" 2>/dev/null || rm -f "$PREV"
ALT_PREV="$OUT/altstore-prev.json"
curl -sfL "$ALT_FEED" -o "$ALT_PREV" 2>/dev/null || rm -f "$ALT_PREV"

NOTES="$OUT/release-notes.md"
{
  echo "$APP $VERSION · ${SHA:0:7}"
  git log --no-merges --pretty='- %s' -3 "$SHA" 2>/dev/null || true
} > "$NOTES"
cat > "$NOTES.release" <<NOTES
$APP $VERSION from [run $RUN](https://github.com/$REPO/actions/runs/$RUN), commit [${SHA:0:7}](https://github.com/$REPO/commit/$SHA). Unsigned: install it with FlareStore (the source $SOURCE_URL), or with Sideloadly from a computer.

**This release's IPA:** $URL
NOTES

UPDATE_ARGS=( "$IPA" "$URL" "$OUT/update.json" --notes "$NOTES" )
if [ -f "$PREV" ]; then UPDATE_ARGS+=( --previous "$PREV" ); fi
python3 "$TOOLS/make-update-feed.py" "${UPDATE_ARGS[@]}"

# The store source FlareStore adds: one source, one address, every release newest first — the rows already published
# are carried forward, and the update feed's fill in any build the source missed (this build's feed was just written).
ALT_ARGS=( "$IPA" "$REPO" "$URL" "$OUT/altstore.json"
  --alias-url "$ALIAS_URL" --source-url "$SOURCE_URL" --notes "$NOTES" --previous "$OUT/update.json" )
if [ -f "$ALT_PREV" ]; then ALT_ARGS+=( --previous "$ALT_PREV" ); fi
python3 "$TOOLS/make-altstore-source.py" "${ALT_ARGS[@]}"

# Publish the complete release before touching the rolling one. The feeds' rows point at each release's own IPA, so a
# failed replacement there cannot break them. The tag is made at the build's commit while that is the branch's tip:
# the workflow's token cannot tag a commit a later push has moved past (it answers 403), and then the tag is made
# where the branch is now.
TIP=$(gh api "repos/$REPO/commits/main" --jq .sha 2>/dev/null || true)
TARGET=""
if [ "$TIP" = "$SHA" ]; then TARGET=$SHA; fi
if DRAFT=$(gh release view "$TAG" --repo "$REPO" --json isDraft --jq .isDraft 2>/dev/null); then
  if [ "$DRAFT" = true ]; then
    gh release upload "$TAG" "$IPA" "$OUT/update.json" "$OUT/altstore.json" --repo "$REPO" --clobber
    gh release edit "$TAG" --repo "$REPO" --title "$APP $VERSION" --notes-file "$NOTES.release" --draft=false --latest
  else
    # A re-run of a build already published: refresh its files and keep it as Latest.
    gh release upload "$TAG" "$IPA" "$OUT/update.json" "$OUT/altstore.json" --repo "$REPO" --clobber
    gh release edit "$TAG" --repo "$REPO" --title "$APP $VERSION" --notes-file "$NOTES.release" --latest
  fi
else
  CREATE_ARGS=( "$TAG" "$IPA" "$OUT/update.json" "$OUT/altstore.json" --repo "$REPO"
    --title "$APP $VERSION" --notes-file "$NOTES.release" --draft )
  if [ -n "$TARGET" ]; then CREATE_ARGS+=( --target "$TARGET" ); fi
  gh release create "${CREATE_ARGS[@]}"
  gh release edit "$TAG" --repo "$REPO" --draft=false --latest
fi

if gh release view "$ROLLING" --repo "$REPO" >/dev/null 2>&1; then
  gh release upload "$ROLLING" "$IPA" "$OUT/update.json" "$OUT/altstore.json" --repo "$REPO" --clobber
  gh release edit "$ROLLING" --repo "$REPO" --title "$APP — latest release ($VERSION)" --notes-file "$NOTES.release" --prerelease
else
  gh release create "$ROLLING" "$IPA" "$OUT/update.json" "$OUT/altstore.json" --repo "$REPO" \
    --title "$APP — latest release ($VERSION)" --notes-file "$NOTES.release" --prerelease --target "$SHA"
fi


# FlareStore's source is this one generated file on its own branch, replaced each release. The branch is fetched as
# raw JSON (SOURCE_URL above), so FlareStore reads one app with every release in its versions list.
BLOB=$(git hash-object -w "$OUT/altstore.json")
TREE=$(printf '100644 blob %s\tapps.json\n' "$BLOB" | git mktree)
COMMIT=$(git -c user.name=github-actions -c user.email=github-actions@users.noreply.github.com \
  commit-tree "$TREE" -m "$APP $VERSION")
git push --force origin "$COMMIT:refs/heads/flarestore"
