#!/bin/sh
# Puts the disk image made by app/package.sh on GitHub, as a release of the repository,
# so a website can link to it. Run it only when the release is wanted: it publishes.
#
#   app/publish.sh            a draft release, seen only by the owners until published on GitHub
#   app/publish.sh --public   a public release, downloadable by anyone at once
#
# The disk image is sent under a name that never changes, PTL-Muninn.dmg, so this link always
# gives the newest public version (for the Download button of a website):
#   https://github.com/<owner>/<repository>/releases/latest/download/PTL-Muninn.dmg
#
# With it goes appcast.xml, the feed the apps already installed read to find this version
# (decision 47): the disk image is signed with the update key of this Mac's keychain
# (Sparkle's sign_update; macOS may ask to let it use the key: choose Always Allow), and the
# words of the update window are the section of CHANGELOG.md named after the version.
#
# It refuses a disk image that is not notarized, an app whose update key or feed is not the
# one of packaging/update.env, files that are not committed, a commit that is not on GitHub,
# a version that already has a release or no section in CHANGELOG.md, and, for --public, a
# private repository. MUNINN_RELEASE_REPO=owner/name sends it to another repository than
# origin's; MUNINN_NOTES=file gives the text of the release instead of the short one written
# here; MUNINN_ED_KEY_FILE=file signs with a key kept in a file instead of the keychain.
set -eu
cd "$(dirname "$0")"

PUBLIC=0
case "${1:-}" in
    --public) PUBLIC=1 ;;
    "") ;;
    *) echo "Usage: app/publish.sh [--public]" >&2; exit 2 ;;
esac

echo "SD Manager has no public release: this script belongs to PTL Muninn." >&2
exit 1

fail() { printf '!! %s\n' "$*" >&2; exit 1; }

VERSION=$(sed -n 's/^__version__ = "\(.*\)"/\1/p' ../engine/muninn/__init__.py)
TAG="v$VERSION"
DMG="build/dist/PTL-Muninn-$VERSION.dmg"
APP="build/dist/PTL Muninn.app"

# ---- What is sent must be what people can open ----------------------------------------
[ -f "$DMG" ] || fail "No $DMG. Run app/package.sh first (with the Developer ID certificate)."
xcrun stapler validate -q "$DMG" || fail "$DMG has no notarization ticket."
spctl --assess --type open --context context:primary-signature "$DMG" 2>/dev/null \
    || fail "Gatekeeper would refuse $DMG."
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$APP/Contents/Info.plist" 2>/dev/null || true; }
BUILT=$(plist CFBundleShortVersionString)
[ "$BUILT" = "$VERSION" ] || fail "The app in build/dist is version $BUILT, the engine says $VERSION."
BUILD=$(plist CFBundleVersion)
. packaging/update.env
[ "$(plist SUPublicEDKey)" = "$UPDATE_PUBLIC_KEY" ] \
    || fail "The app in build/dist does not carry the update key of packaging/update.env. Run app/package.sh again."
SPARKLE_BIN=build/cache/sparkle/bin
[ -x "$SPARKLE_BIN/sign_update" ] || fail "No $SPARKLE_BIN/sign_update. Run app/build.sh once."
if [ -z "${MUNINN_ED_KEY_FILE:-}" ]; then
    [ "$("$SPARKLE_BIN/generate_keys" -p 2>/dev/null)" = "$UPDATE_PUBLIC_KEY" ] \
        || fail "The keychain of this Mac does not hold the update key of packaging/update.env."
fi

# ---- And what is on GitHub -------------------------------------------------------------
gh auth status >/dev/null 2>&1 || fail "gh is not signed in to GitHub (gh auth login)."
REPO="${MUNINN_RELEASE_REPO:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}"
[ -z "$(git status --porcelain -- . ../engine/muninn ../profiles)" ] \
    || fail "Some files of the app or the engine are not committed: the release would not match the code."
git fetch --quiet origin
COMMIT=$(git rev-parse HEAD)
git branch -r --contains "$COMMIT" | grep -q . \
    || fail "Commit $(git rev-parse --short HEAD) is not on GitHub yet. Push it first."
if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
    fail "$REPO already has a release $TAG. Raise __version__ in engine/muninn/__init__.py."
fi
[ "$(plist SUFeedURL)" = "https://github.com/$REPO/releases/latest/download/appcast.xml" ] \
    || fail "The app looks for updates at $(plist SUFeedURL), not on $REPO."
VISIBILITY=$(gh repo view "$REPO" --json visibility --jq .visibility)
if [ "$PUBLIC" = 1 ] && [ "$VISIBILITY" != "PUBLIC" ]; then
    fail "$REPO is $VISIBILITY: people could not download from it. Make it public first, or publish a draft."
fi

# ---- The release ---------------------------------------------------------------------
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
cp "$DMG" "$WORK/PTL-Muninn.dmg"
( cd "$WORK" && shasum -a 256 PTL-Muninn.dmg > PTL-Muninn.dmg.sha256 )
SUM=$(cut -d' ' -f1 "$WORK/PTL-Muninn.dmg.sha256")

# The feed of updates. The disk image is signed first, then the signature is checked.
if [ -n "${MUNINN_ED_KEY_FILE:-}" ]; then KEY="--ed-key-file $MUNINN_ED_KEY_FILE"; else KEY=""; fi
# shellcheck disable=SC2086
SIGNATURE=$("$SPARKLE_BIN/sign_update" $KEY -p "$WORK/PTL-Muninn.dmg") \
    || fail "sign_update could not sign the disk image."
# shellcheck disable=SC2086
"$SPARKLE_BIN/sign_update" $KEY --verify "$WORK/PTL-Muninn.dmg" "$SIGNATURE" >/dev/null 2>&1 \
    || fail "The signature of the disk image does not check."
python3 packaging/appcast.py --version "$VERSION" --build "$BUILD" \
    --url "https://github.com/$REPO/releases/download/$TAG/PTL-Muninn.dmg" \
    --signature "$SIGNATURE" --length "$(stat -f %z "$WORK/PTL-Muninn.dmg")" \
    --changelog ../CHANGELOG.md --link "https://github.com/$REPO" --out "$WORK/appcast.xml" \
    || fail "The feed of updates could not be written."
if [ -n "${MUNINN_NOTES:-}" ]; then
    cp "$MUNINN_NOTES" "$WORK/notes.md"
else
    cat > "$WORK/notes.md" <<NOTES
PTL Muninn $VERSION for macOS 14 or later, on Apple Silicon and Intel Macs.

Download **PTL-Muninn.dmg**, open it, and drag PTL Muninn to Applications. Nothing else
to install: Python and ExifTool are inside the app. Signed and notarized by Apple.

SHA-256 of PTL-Muninn.dmg: \`$SUM\`
NOTES
fi

if [ "$PUBLIC" = 1 ]; then KIND="public release"; DRAFT=""; else KIND="draft release"; DRAFT="--draft"; fi
echo "About to make a $KIND $TAG of $REPO, on commit $(git rev-parse --short HEAD),"
echo "with PTL-Muninn.dmg ($(du -h "$DMG" | cut -f1 | tr -d ' '), SHA-256 $SUM)"
echo "and appcast.xml, which offers version $VERSION (build $BUILD) to the apps already installed."
printf 'Type yes to go on: '
read -r answer
[ "$answer" = "yes" ] || fail "Nothing was published."

# shellcheck disable=SC2086
gh release create "$TAG" --repo "$REPO" --target "$COMMIT" $DRAFT \
    --title "PTL Muninn $VERSION" --notes-file "$WORK/notes.md" \
    "$WORK/PTL-Muninn.dmg" "$WORK/PTL-Muninn.dmg.sha256" "$WORK/appcast.xml"
echo
if [ "$PUBLIC" = 1 ]; then
    echo "Published. The newest version is always at:"
    echo "  https://github.com/$REPO/releases/latest/download/PTL-Muninn.dmg"
    echo "The apps already installed find it within a day, or at once with Check for Updates."
else
    echo "Draft made. Publish it on GitHub when it looks right:"
    echo "  https://github.com/$REPO/releases"
fi
