#!/usr/bin/env bash
#
# Publish the version in AppIdentity.version as a GitHub release: a notarized, stapled DMG and its checksum, with the release notes taken from
# CHANGELOG.md. Run it from main, after the gate and after the version was raised (docs/development/RELEASING.md, steps 1 to 3).
#
#   NOTARY_PROFILE=<keychain profile> ./script/publish_release.sh     build, notarize, tag, publish, and update the cask and the formula
#   ./script/publish_release.sh --dry-run                             every check, and the release notes it would publish; nothing is built or sent
#
# Environment:
#   NOTARY_PROFILE   the notarytool keychain profile (xcrun notarytool store-credentials ...). Required for a real run.
#   RELEASE_TITLE    the release's title. Default: "Right Here <version>" (the tag is shown beside it).
#   SUPERSEDES       an older tag whose release notes get a "superseded" banner pointing here (for example v0.2.0).
#   SUPERSEDES_NOTE  one more sentence for that banner: what is wrong with the older build.
#   TAP              the Homebrew tap that gets the cask and the formula. Default: <owner of this repository>/homebrew-tap.
#
# It refuses to run unless the working tree is clean, HEAD is main and is what origin/main has, `verify_version.py` agrees, the top numbered
# section of CHANGELOG.md is this version and is not empty, neither the tag nor a release of that name exists, `gh` is signed in and the notarytool profile works.
# The tag is annotated and pushed before the release is created. It writes the version and the checksums into the cask and the formula of
# packaging/homebrew, copies both to the tap and pushes the tap; the change to packaging/homebrew is left for you to commit and push.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

DRY_RUN=0
[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=1
[[ $# -le 1 && ( $# -eq 0 || "$1" == "--dry-run" ) ]] || { echo "usage: $0 [--dry-run]" >&2; exit 2; }

fail() { echo "error: $*" >&2; exit 1; }
log() { printf '\n==> %s\n' "$1" >&2; }

VERSION="$(sed -nE 's/.*static let version = "([^"]+)".*/\1/p' Sources/RightHereCore/AppIdentity.swift)"
[[ -n "$VERSION" ]] || fail "AppIdentity.version not found"
TAG="v$VERSION"

log "Checking $TAG"
[[ -z "$(git status --porcelain)" ]] || fail "the working tree is not clean"
[[ "$(git rev-parse --abbrev-ref HEAD)" == "main" ]] || fail "HEAD is not main"
git fetch origin main --quiet
SOURCE="$(git rev-parse HEAD)"
[[ "$SOURCE" == "$(git rev-parse origin/main)" ]] || fail "HEAD is not what origin/main has: push (after the gate) or pull first"
./script/verify_version.py >&2
# The tag and the tap's commit carry the noreply identity of the released commit: git's own setting can be a private mailbox, and a published tag stays.
AUTHOR_NAME="$(git log -1 --format=%an "$SOURCE")"
AUTHOR_EMAIL="$(git log -1 --format=%ae "$SOURCE")"
[[ "$AUTHOR_EMAIL" == *@users.noreply.github.com ]] || fail "the author address of the commit to release is not GitHub's noreply one"
command -v gh >/dev/null || fail "gh is not installed"
gh auth status >/dev/null 2>&1 || fail "gh is not signed in"
! git rev-parse -q --verify "refs/tags/$TAG" >/dev/null || fail "the tag $TAG exists"
! git ls-remote --exit-code --tags origin "refs/tags/$TAG" >/dev/null 2>&1 || fail "the tag $TAG exists on origin"
! gh release view "$TAG" >/dev/null 2>&1 || fail "a release $TAG exists"
TAP="${TAP:-$(gh repo view --json owner -q .owner.login)/homebrew-tap}"
REPOSITORY="$(gh repo view --json nameWithOwner -q .nameWithOwner)"
for repo in "$REPOSITORY" "$TAP"; do
  [[ "$(gh api "repos/$repo" --jq '.permissions.push')" == true ]] \
    || fail "the active GitHub account needs push access to $repo"
done

# GitHub shows each line break of release notes as one, where a Markdown file joins wrapped lines: join the lines of a paragraph or a
# list item, keep blank lines, headings, tables, quotes and the start of each item.
join_wrapped_lines() {
  awk '
    /^$/ { if (buf != "") print buf; buf = ""; print ""; next }
    /^(- |\* |#|\||> |[0-9]+\. )/ { if (buf != "") print buf; buf = $0; next }
    { line = $0; sub(/^ +/, "", line); buf = (buf == "" ? line : buf " " line) }
    END { if (buf != "") print buf }
  ' | awk 'NF { last = NR } { line[NR] = $0 } END { for (i = 1; i <= last; i++) print line[i] }'
}

# The notes: the CHANGELOG section of this version, without its heading.
RELEASE_WORK="$(mktemp -d)"
NOTES="$RELEASE_WORK/notes.md"
TAP_DIR=""
trap 'rm -rf "$RELEASE_WORK"; [[ -z "$TAP_DIR" ]] || rm -rf "$TAP_DIR"' EXIT
awk -v heading="## $VERSION" 'index($0, heading) == 1 { found = 1; next } found && /^## / { exit } found { print }' CHANGELOG.md \
  | sed -e '/./,$!d' | join_wrapped_lines > "$NOTES"
# A link to a file of the repository (docs/decisions/…) is relative to the release page there, where it leads nowhere: point it at the tag.
REPO_URL="$(gh repo view --json url -q .url)"
sed -i '' -E "s#\]\(([^):\#][^):]*)\)#](${REPO_URL}/blob/${TAG}/\1)#g" "$NOTES"
[[ -s "$NOTES" ]] || fail "the CHANGELOG section of $VERSION is empty or missing"
TITLE="${RELEASE_TITLE:-Right Here $VERSION}"
# What installed copies show of an update. Their card has the button under these lines, and long notes push it out of the window (1.6.0 did, for people with
# 1.5): of long notes the card gets the names of the first eight changes. A ninth line makes it show the link to the page of the release.
CARD="$RELEASE_WORK/card.md"
if [[ "$(wc -m < "$NOTES")" -le 900 ]]; then
  cp "$NOTES" "$CARD"
else
  awk '/^- / { n++; if (n <= 8) { if (match($0, /^- \*\*[^*]+\*\*/)) print substr($0, 1, RLENGTH); else print } }
    END { if (n > 8) printf "- And %d more change%s.\n", n - 8, (n == 9 ? "" : "s") }' "$NOTES" > "$CARD"
fi
[[ -s "$CARD" ]] || fail "the CHANGELOG section of $VERSION is long and has no list"
# What every release says beside its own changes: who can run it and how to update. Right Here 1.5 reads the notes through GitHub's API: the comment, which GitHub
# does not show, ends the part that it shows and says which macOS the release needs. Later versions read release.json.
MINIMUM_SYSTEM="$(sed -nE 's/^ *macOS: *"([0-9.]+)".*/\1/p' project.yml | head -n 1)"
[[ "$MINIMUM_SYSTEM" =~ ^[0-9]+\.[0-9]+$ ]] || fail "no macOS deployment target in project.yml"
BODY="$RELEASE_WORK/body.md"
{
  cat "$CARD"
  printf '\n%s\n\n' "<!-- right-here macos=$MINIMUM_SYSTEM -->"
  if ! cmp -s "$NOTES" "$CARD"; then printf '## All changes\n\n'; cat "$NOTES"; echo; fi
  echo "Needs a Mac with Apple silicon and macOS $MINIMUM_SYSTEM or later. From 1.5.0 on, Right Here updates itself: choose Right Here → Check for Updates…, or run \`rh update\`. From an older version, quit Right Here, replace the app with the one in the DMG and open it again."
} > "$BODY"

if [[ "$DRY_RUN" == 1 ]]; then
  echo "title: $TITLE"
  echo "supersedes: ${SUPERSEDES:-nothing}"
  echo "would build and notarize dist/Right-Here-$VERSION.dmg, tag $TAG at $(git rev-parse --short HEAD), publish the release, update $TAP, and publish matching website download links. The notes:"
  echo "-----"
  cat "$BODY"
  echo "-----"
  exit 0
fi

[[ -n "${NOTARY_PROFILE:-}" ]] || fail "NOTARY_PROFILE is not set: a release is notarized"
# Before the build, which takes minutes: a profile that is gone (it was once, between two releases) is found at once.
xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1 \
  || fail "the notarytool profile $NOTARY_PROFILE does not work (xcrun notarytool history --keychain-profile $NOTARY_PROFILE says why): store it again with xcrun notarytool store-credentials, then run this again"

# A release built with a newer Xcode can pass locally while the supported Xcode crashes compiling the app.
# The run of the push: a check on demand of the same commit does only a part of the gate.
log "Waiting for the macOS CI build of $SOURCE"
RUN=""
for ((attempt = 0; attempt < 12; attempt++)); do
  RUN="$(gh run list --repo "$REPOSITORY" --workflow ci.yml --branch main --event push --commit "$SOURCE" --limit 1 --json databaseId --jq '.[0].databaseId // empty')"
  [[ -z "$RUN" ]] || break
  sleep 5
done
[[ -n "$RUN" ]] || fail "no CI run found for $SOURCE on main"
# A connection that breaks ends the watching as a failed run does, so the run itself is asked how it ended.
STATE=""
for ((attempt = 0; attempt < 10; attempt++)); do
  gh run watch "$RUN" --repo "$REPOSITORY" --exit-status --interval 30 || true
  STATE="$(gh run view "$RUN" --repo "$REPOSITORY" --json status,conclusion --jq '.status + " " + .conclusion' || true)"
  [[ "$STATE" != "completed "* ]] || break
  sleep 30
done
[[ "$STATE" == "completed success" ]] || fail "CI did not pass for $SOURCE (run $RUN: ${STATE:-no answer from GitHub})"

check_source() {
  git fetch origin main --quiet
  [[ "$(git rev-parse HEAD)" == "$SOURCE" && "$(git rev-parse origin/main)" == "$SOURCE" && -z "$(git status --porcelain)" ]] \
    || fail "the source changed while publishing $TAG; run the release from the verified commit"
}
check_source

log "Building, notarizing and verifying the DMG"
DMG="$ROOT/dist/Right-Here-$VERSION.dmg"
[[ ! -e "$DMG" ]] || fail "$DMG exists: remove it first"
./script/package_dmg.sh >&2
SYMBOLS="$ROOT/dist/Right-Here-$VERSION-symbols.zip"
[[ -f "$DMG" && -f "$DMG.sha256" && -f "$SYMBOLS" ]] || fail "package_dmg.sh did not leave the DMG, its checksum and the symbols"
# The DMG must be notarized and stapled: a release that Gatekeeper would refuse is not published.
xcrun stapler validate "$DMG" >&2 || fail "the DMG is not stapled"
# Installed copies update only to a build of the team that signed them, so a build of another team would leave every one of them behind.
team_of() { { codesign -dv "$1" 2>&1 || true; } | sed -n 's/^TeamIdentifier=//p'; }
PREVIOUS="$(gh release view --repo "$REPOSITORY" --json tagName -q .tagName)"
gh release download "$PREVIOUS" --repo "$REPOSITORY" --pattern "Right-Here-${PREVIOUS#v}.dmg" --dir "$RELEASE_WORK"
TEAM="$(team_of "$RELEASE_WORK/Right-Here-${PREVIOUS#v}.dmg")"
[[ -n "$TEAM" && "$TEAM" == "$(team_of "$DMG")" ]] || fail "the DMG is not signed by the team that signed $PREVIOUS, so no installed copy would update to it: set SIGN_IDENTITY"

# GitHub resolves /releases/latest/download/ by the exact asset name. The tap uses the versioned file.
cp "$DMG" "$RELEASE_WORK/Right-Here.dmg"
# What installed copies read to learn of this version (AppRelease).
jq -n --arg version "$VERSION" --rawfile notes "$CARD" --arg macos "$MINIMUM_SYSTEM" --argjson size "$(stat -f %z "$DMG")" \
  '{version: $version, notes: $notes, macos: $macos, size: $size}' > "$RELEASE_WORK/release.json"

log "Tagging and publishing $TAG"
check_source
git -c user.name="$AUTHOR_NAME" -c user.email="$AUTHOR_EMAIL" tag -a "$TAG" "$SOURCE" -m "Right Here $VERSION"
git push origin "$TAG"
gh release create "$TAG" "$DMG" "$DMG.sha256" "$RELEASE_WORK/Right-Here.dmg#Download for Mac (Apple silicon)" "$SYMBOLS#Symbols for reading crash reports" \
  "$RELEASE_WORK/release.json#For the update check of Right Here" --verify-tag --title "$TITLE" --notes-file "$BODY" --latest

log "Asking for the newest version as an installed copy does"
OFFERED=""
for ((attempt = 0; attempt < 12; attempt++)); do
  OFFERED="$(curl -fsSL "https://github.com/$REPOSITORY/releases/latest/download/release.json" | jq -r .version || true)"
  [[ "$OFFERED" == "$VERSION" ]] && break
  sleep 5
done
[[ "$OFFERED" == "$VERSION" ]] || echo "error: release.json of the newest release names version \"$OFFERED\"; going on" >&2

if [[ -n "${SUPERSEDES:-}" ]]; then
  log "Marking $SUPERSEDES as superseded"
  OLD="$(mktemp -t right-here-old-notes)"
  gh release view "$SUPERSEDES" --json body -q .body > "$OLD"
  BANNER="> **Superseded by [$TAG]($(gh repo view --json url -q .url)/releases/tag/$TAG).** Download that one: it has everything below, and the fixes listed in its notes.${SUPERSEDES_NOTE:+ $SUPERSEDES_NOTE}"
  if ! grep -qF "Superseded by" "$OLD"; then
    { printf '%s\n\n' "$BANNER"; cat "$OLD"; } > "$OLD.new"
    gh release edit "$SUPERSEDES" --notes-file "$OLD.new" --latest=false
    rm -f "$OLD.new"
  fi
  rm -f "$OLD"
fi

log "Filling the cask and the formula"
SUM="$(cut -d' ' -f1 "$DMG.sha256")"
sed -i '' -E "s/^( *version )\"[^\"]+\"/\\1\"$VERSION\"/; s/^( *sha256 )\"[0-9a-f]{64}\"/\\1\"$SUM\"/" packaging/homebrew/right-here.rb
# The formula builds from the source archive GitHub makes of the tag, which exists only now that the tag is pushed.
SOURCE="$(gh repo view --json url -q .url)/archive/refs/tags/$TAG.tar.gz"
SOURCE_SUM="$(curl -fsSL "$SOURCE" | shasum -a 256 | cut -d' ' -f1)"
[[ "$SOURCE_SUM" =~ ^[0-9a-f]{64}$ ]] || fail "no checksum of $SOURCE"
sed -i '' -E "s#/archive/refs/tags/v[^\"]+\\.tar\\.gz\"#/archive/refs/tags/$TAG.tar.gz\"#; s/^( *sha256 )\"[0-9a-f]{64}\"/\\1\"$SOURCE_SUM\"/" packaging/homebrew/rh.rb
grep -qF "\"$SUM\"" packaging/homebrew/right-here.rb && grep -qF "\"$SOURCE_SUM\"" packaging/homebrew/rh.rb && grep -qF "/$TAG.tar.gz\"" packaging/homebrew/rh.rb \
  || fail "the cask or the formula did not take the new version and checksums"

log "Copying the cask and the formula to $TAP"
TAP_DIR="$(mktemp -d -t right-here-tap)"
gh repo clone "$TAP" "$TAP_DIR" -- --quiet --depth 1
mkdir -p "$TAP_DIR/Casks" "$TAP_DIR/Formula"
cp packaging/homebrew/right-here.rb "$TAP_DIR/Casks/right-here.rb"
cp packaging/homebrew/rh.rb "$TAP_DIR/Formula/rh.rb"
git -C "$TAP_DIR" add Casks/right-here.rb Formula/rh.rb
git -C "$TAP_DIR" -c user.name="$AUTHOR_NAME" -c user.email="$AUTHOR_EMAIL" commit --quiet -m "right-here and rh $VERSION"
git -C "$TAP_DIR" push --quiet origin HEAD

log "Publishing the matching website download and update guide"
./script/publish_site_release.py --expect "$VERSION" --tap "$TAP"

echo "published: $(gh release view "$TAG" --json url -q .url)"
echo "$TAP has right-here and rh $VERSION. packaging/homebrew has them too: look at the change, commit it and push." >&2
[[ "$OFFERED" == "$VERSION" ]] || fail "installed copies are not offered $VERSION: attach a right release.json to $TAG"
