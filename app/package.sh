#!/bin/sh
# Builds the SD Manager that anyone can download and open: the app with its own Python and
# ExifTool inside, for Apple Silicon and Intel, signed with the Developer ID of this Mac,
# notarized by Apple, in a disk image to drag to Applications.
#
#   app/package.sh
#
# Makes build/dist/SD Manager.app and build/dist/SD-Manager-<version>.dmg (with its SHA-256
# beside it). Nothing is published: app/publish.sh does that, when asked.
#
# Signing: the "Developer ID Application" certificate of this Mac's keychain, or the identity
# named in MUNINN_SIGN_IDENTITY. With none, the app is signed for this Mac only and the disk
# image is named ...-not-notarized.dmg, which app/publish.sh refuses. In Spanish, step by
# step, with what each Mac shows: docs/ENTREGA.md.
#
# Notarizing: the notarytool profile named in MUNINN_NOTARY_PROFILE (muninn-notary if not
# given). It is made once, with an app-specific password of the Apple ID:
#   xcrun notarytool store-credentials muninn-notary --apple-id <apple id> --team-id <team id>
# MUNINN_SKIP_NOTARIZE=1 signs without sending anything to Apple (a trial build).
set -eu
cd "$(dirname "$0")"
. packaging/deps.env
. packaging/update.env
# A trial can give its own feed and key (the key of a trial, never the one of the releases).
FEED_URL="${MUNINN_FEED_URL:-$UPDATE_FEED_URL}"
UPDATE_KEY="${MUNINN_UPDATE_KEY:-$UPDATE_PUBLIC_KEY}"

VERSION=$(sed -n 's/^__version__ = "\(.*\)"/\1/p' ../engine/muninn/__init__.py)
CACHE=build/cache
STAGE=build/stage
DIST=build/dist
BASE="build/base/SD Manager.app"       # the window alone, made by build.sh
APP="$DIST/SD Manager.app"
C="$APP/Contents"
LIB="lib/python$PYTHON_MINOR"
VOLUME="SD Manager"
NOTARY="${MUNINN_NOTARY_PROFILE:-muninn-notary}"

say() { printf '\n== %s\n' "$*"; }
fail() { printf '\n!! %s\n' "$*" >&2; exit 1; }

if pgrep -f "$C/MacOS/PTLMuninn" >/dev/null 2>&1; then
    fail "The SD Manager of build/dist is open. Quit it, then run this again."
fi
if [ -e "/Volumes/$VOLUME" ]; then
    fail "A disk named \"$VOLUME\" is mounted. Eject it, then run this again."
fi

# ---- Who signs ------------------------------------------------------------------------
IDENTITY="${MUNINN_SIGN_IDENTITY:-$(security find-identity -v -p codesigning \
    | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -n 1)}"
case "$IDENTITY" in
    "Developer ID Application:"*) NOTARIZE=1 ;;
    *) NOTARIZE=0 ;;
esac
[ "${MUNINN_SKIP_NOTARIZE:-0}" = 1 ] && NOTARIZE=0
if [ -z "$IDENTITY" ]; then
    echo "No Developer ID Application certificate on this Mac: the app is signed for this Mac only."
fi
# What people download is made from what is committed, nothing else.
if [ "$NOTARIZE" = 1 ] && [ "${MUNINN_ALLOW_DIRTY:-0}" != 1 ] \
        && [ -n "$(git status --porcelain -- . ../engine/muninn ../profiles)" ]; then
    git status --short -- . ../engine/muninn ../profiles >&2
    fail "These files are not committed. Commit them (or set MUNINN_ALLOW_DIRTY=1 for a trial)."
fi

# ---- 1. The window, for Apple Silicon and Intel -------------------------------------
say "Building the window"
mkdir -p "$(dirname "$BASE")"
# The app people download looks for updates and offers to move itself into Applications.
MUNINN_UNIVERSAL=1 MUNINN_BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)" MUNINN_APP="$BASE" \
    MUNINN_FEED_URL="$FEED_URL" MUNINN_UPDATE_KEY="$UPDATE_KEY" MUNINN_OFFER_MOVE=1 ./build.sh

# ---- 2. Python and ExifTool, downloaded once and checked ----------------------------
fetch() {   # file address sha256
    mkdir -p "$CACHE"
    if [ ! -f "$CACHE/$1" ] || [ "$(shasum -a 256 "$CACHE/$1" | cut -d' ' -f1)" != "$3" ]; then
        say "Downloading $1"
        curl -fL --retry 3 -o "$CACHE/$1.part" "$2"
        mv "$CACHE/$1.part" "$CACHE/$1"
    fi
    got=$(shasum -a 256 "$CACHE/$1" | cut -d' ' -f1)
    if [ "$got" != "$3" ]; then
        rm -f "$CACHE/$1"
        fail "$1 is not the file that was checked (SHA-256 $got). Nothing was built."
    fi
}
pbs_url() { echo "$PYTHON_URL_BASE/$(echo "$1" | sed 's/+/%2B/g')"; }
fetch "$PYTHON_ARM64_FILE" "$(pbs_url "$PYTHON_ARM64_FILE")" "$PYTHON_ARM64_SHA256"
fetch "$PYTHON_X86_64_FILE" "$(pbs_url "$PYTHON_X86_64_FILE")" "$PYTHON_X86_64_SHA256"
fetch "$EXIFTOOL_FILE" "$EXIFTOOL_URL" "$EXIFTOOL_SHA256"

# ---- 3. One Python for both kinds of Mac --------------------------------------------
say "Preparing Python $PYTHON_VERSION"
rm -rf "$STAGE"
mkdir -p "$STAGE/arm64" "$STAGE/x86_64" "$STAGE/python/lib" "$STAGE/dynload"
tar -xzf "$CACHE/$PYTHON_ARM64_FILE" -C "$STAGE/arm64"
tar -xzf "$CACHE/$PYTHON_X86_64_FILE" -C "$STAGE/x86_64"
cp -R "$STAGE/arm64/python/$LIB" "$STAGE/python/lib/"
# What the engine never uses: the Tk windows, IDLE, pip, the demos, the files that build
# extensions, and the modules for a terminal.
(
    cd "$STAGE/python/$LIB"
    rm -rf idlelib tkinter turtledemo turtle.py ensurepip pydoc_data __phello__ \
        "config-$PYTHON_MINOR-darwin" site-packages/*
    rm -f lib-dynload/_tkinter.* lib-dynload/_xxtestfuzz.* lib-dynload/xxsubtype.* \
        lib-dynload/_curses*.* lib-dynload/readline.*
)
# The code of Python goes where macOS expects code (Contents/MacOS and Contents/Frameworks),
# each file made of its Apple Silicon and its Intel version. The rest stays a library.
for so in "$STAGE/python/$LIB/lib-dynload/"*.so; do
    name=$(basename "$so")
    lipo -create "$STAGE/arm64/python/$LIB/lib-dynload/$name" \
        "$STAGE/x86_64/python/$LIB/lib-dynload/$name" -output "$STAGE/dynload/$name"
done
rm -rf "$STAGE/python/$LIB/lib-dynload"
lipo -create "$STAGE/arm64/python/bin/python$PYTHON_MINOR" \
    "$STAGE/x86_64/python/bin/python$PYTHON_MINOR" -output "$STAGE/muninn-engine"
code=$(find "$STAGE/python" -type f -exec file {} + | grep "Mach-O" || true)
[ -z "$code" ] || fail "Code was left among the library of Python: $code"

say "Preparing ExifTool $EXIFTOOL_VERSION"
mkdir -p "$STAGE/exiftool-src" "$STAGE/exiftool"
tar -xzf "$CACHE/$EXIFTOOL_FILE" -C "$STAGE/exiftool-src"
ET="$STAGE/exiftool-src/Image-ExifTool-$EXIFTOOL_VERSION"
cp -p "$ET/exiftool" "$ET/README" "$STAGE/exiftool/"
cp -R "$ET/lib" "$STAGE/exiftool/"

# ---- 4. The app ---------------------------------------------------------------------
say "Putting the app together"
rm -rf "$DIST"
mkdir -p "$DIST"
ditto "$BASE" "$APP"
mkdir -p "$C/Frameworks/python-lib-dynload"
cp "$STAGE/muninn-engine" "$C/MacOS/muninn-engine"
cp "$STAGE/dynload/"*.so "$C/Frameworks/python-lib-dynload/"
ditto "$STAGE/python" "$C/Resources/python"
ln -s "../../../../Frameworks/python-lib-dynload" "$C/Resources/python/$LIB/lib-dynload"
ditto "$STAGE/exiftool" "$C/Resources/exiftool"
cp packaging/THIRD-PARTY-NOTICES.txt "$C/Resources/"
cp build/cache/sparkle/LICENSE "$C/Resources/Sparkle-LICENSE.txt"
# GPL-3.0: whoever gets the app gets the source it was made from, in every copy of it. The
# files as they are now, committed or not. Left out: the pictures of PTL Muninn's screens
# and its icon, which build nothing.
SOURCE="$PWD/$STAGE/SD-Manager-$VERSION-source.zip"
(
    cd ..
    if git rev-parse --git-dir >/dev/null 2>&1; then git ls-files -co --exclude-standard
    else find . -type f -not -path './app/build/*' -not -path './app/.build/*' | sed 's|^\./||'; fi \
        | grep -v -e '^docs/screens/' -e '^branding/muninn-icon/' -e '__pycache__' \
        | while IFS= read -r f; do if [ -f "$f" ]; then printf '%s\n' "$f"; fi; done \
        | zip -q -X "$SOURCE" -@
)
cp "$SOURCE" "$C/Resources/"

# The engine as the app starts it (EngineLocation.environment in EngineClient.swift).
engine() {
    env -i HOME="$HOME" PATH="$C/Resources/exiftool:/usr/bin:/bin:/usr/sbin:/sbin" \
        PYTHONHOME="$C/Resources/python" PYTHONPATH="$C/Resources/engine" \
        PYTHONNOUSERSITE=1 PYTHONSAFEPATH=1 PYTHONDONTWRITEBYTECODE=1 \
        EXPECT="$C/Resources/exiftool/exiftool" "$@"
}
# Compiled once here, so the engine starts fast and never writes inside the signed app.
engine "$C/MacOS/muninn-engine" -m compileall -q -j0 --invalidation-mode unchecked-hash \
    "$C/Resources/python/$LIB" "$C/Resources/engine"

CHECK='import os, sqlite3, ctypes, hashlib, json, csv, plistlib, platform
import muninn
from muninn.platform import get_adapter
tool = get_adapter().find_tool("exiftool")
assert tool == os.environ["EXPECT"], tool
print("  engine", muninn.__version__, "on", platform.machine(), "with the ExifTool of the app")'
engine "$C/MacOS/muninn-engine" -c "$CHECK"
# Every piece of code holds its Apple Silicon and its Intel version: an Apple Silicon Mac
# never needs Rosetta, which macOS 28 no longer has. Every file of the app is looked at, not
# a list of names, so a piece added later is checked too.
check_archs() {   # app
    find "$1" -type f -exec file --no-pad -F '|' {} + | grep 'Mach-O' | grep -v '(for architecture' \
        | sed 's/| .*//' > "$STAGE/code.txt"
    [ -s "$STAGE/code.txt" ] || fail "No code was found in $1."
    while IFS= read -r f; do
        archs=" $(lipo -archs "$f") "
        for arch in arm64 x86_64; do
            case "$archs" in *" $arch "*) ;; *) fail "${f#"$1"/} has no $arch version, only:$archs" ;; esac
        done
    done < "$STAGE/code.txt"
    echo "  $(wc -l < "$STAGE/code.txt" | tr -d ' ') pieces of code, all made for Apple Silicon and Intel"
}
check_archs "$APP"
# MUNINN_TEST_INTEL=1 also runs the Intel half through Rosetta. macOS then warns that "PTL
# Muninn" includes a component that will not open in macOS 28: that is the trial, not the app.
# Better tried on an Intel Mac.
if [ "${MUNINN_TEST_INTEL:-0}" = 1 ]; then
    engine arch -x86_64 "$C/MacOS/muninn-engine" -c "$CHECK"
fi
echo "  ExifTool $(engine "$C/Resources/exiftool/exiftool" -ver)"

# The compiler leaves the paths of this Mac, with the name of its user, among what a debugger
# reads. They are taken out, and nothing in the app may name the home folder it was made in.
strip -S "$C/MacOS/PTLMuninn" "$C/MacOS/muninn-cards" 2>/dev/null
if grep -rlF "$HOME/" "$APP" >&2; then fail "The files above name the home folder of this Mac."; fi
echo "  nothing names the home folder of this Mac"

# ---- 5. Signing, from the inside out -----------------------------------------------
say "Signing${IDENTITY:+ as $IDENTITY}"
xattr -cr "$APP"
chmod -R u+rwX,go+rX,go-w "$APP"      # readable by every account of the Mac it is copied to
# A Developer ID signature carries Apple's time stamp, which notarizing requires. A trial
# signed with another certificate (MUNINN_SIGN_IDENTITY="Apple Development: ...") does not.
case "$IDENTITY" in "Developer ID Application:"*) STAMP=--timestamp ;; *) STAMP=--timestamp=none ;; esac
sign() {
    if [ -n "$IDENTITY" ]; then
        codesign --force "$STAMP" --options runtime --sign "$IDENTITY" "$@"
    else
        codesign --force --sign - "$@"
    fi
}
sign "$C/Frameworks/python-lib-dynload/"*.so
sign --identifier com.dpm.sdmanager.engine "$C/MacOS/muninn-engine"
sign --identifier com.dpm.sdmanager.cards "$C/MacOS/muninn-cards"
# Sparkle from the inside out, as its documentation says (its XPC services were left out).
SPARKLE="$C/Frameworks/Sparkle.framework"
sign "$SPARKLE/Versions/B/Autoupdate"
sign "$SPARKLE/Versions/B/Updater.app"
sign "$SPARKLE"
sign "$APP"
codesign --verify --deep --strict "$APP"
echo "  signature checked"

notarize() {   # file to send
    say "Notarizing $(basename "$1") (Apple answers in a few minutes)"
    out=$(xcrun notarytool submit "$1" --keychain-profile "$NOTARY" --wait --output-format json) \
        || fail "notarytool could not send the file: $out"
    status=$(printf '%s' "$out" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("status",""))')
    if [ "$status" != "Accepted" ]; then
        id=$(printf '%s' "$out" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("id",""))')
        xcrun notarytool log "$id" --keychain-profile "$NOTARY" >&2 || true
        fail "Apple did not accept $(basename "$1"): $status"
    fi
    echo "  accepted"
}
if [ "$NOTARIZE" = 1 ]; then
    xcrun notarytool history --keychain-profile "$NOTARY" >/dev/null 2>&1 \
        || fail "No notarytool profile \"$NOTARY\" on this Mac. See the top of this script."
    ditto -c -k --keepParent "$APP" "$STAGE/SD Manager.zip"
    notarize "$STAGE/SD Manager.zip"
    xcrun stapler staple "$APP"
fi

# ---- 6. The disk image --------------------------------------------------------------
say "Making the disk image"
if [ "$NOTARIZE" = 1 ]; then DMG="$DIST/SD-Manager-$VERSION.dmg"; else DMG="$DIST/SD-Manager-$VERSION-not-notarized.dmg"; fi
SRC="$STAGE/dmg"
mkdir -p "$SRC/.background" "$STAGE/picture"
ditto "$APP" "$SRC/SD Manager.app"
ln -s /Applications "$SRC/Applications"
"$BASE/Contents/MacOS/PTLMuninn" --dmg-background "$STAGE/picture" >/dev/null
tiffutil -cathidpicheck "$STAGE/picture/dmg-background.png" "$STAGE/picture/dmg-background@2x.png" \
    -out "$SRC/.background/background.tiff" 2>/dev/null

size=$(( $(du -sm "$SRC" | cut -f1) + 40 ))
hdiutil create -quiet -ov -volname "$VOLUME" -srcfolder "$SRC" -fs APFS -format UDRW \
    -size "${size}m" "$STAGE/rw.dmg"
MNT=$(hdiutil attach -readwrite -noverify -noautoopen "$STAGE/rw.dmg" \
    | sed -n 's|^/dev/[^[:space:]]*[[:space:]].*\(/Volumes/.*\)$|\1|p' | head -n 1)
[ "$MNT" = "/Volumes/$VOLUME" ] || fail "The disk image was mounted at \"$MNT\", not /Volumes/$VOLUME."

# Finder writes the look of the window (size, picture, icon places) into the disk image.
# The numbers are those of DiskImagePicture.swift: a window of 660 by 400 points.
if perl -e 'alarm 120; exec @ARGV' osascript >/dev/null <<APPLESCRIPT
tell application "Finder"
    tell disk "$VOLUME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 160, 860, 588}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 128
        set text size of viewOptions to 13
        set label position of viewOptions to bottom
        set shows icon preview of viewOptions to false
        set background picture of viewOptions to file ".background:background.tiff"
        set position of item "SD Manager.app" of container window to {170, 215}
        set position of item "Applications" of container window to {490, 215}
        close
        open
        update without registering applications
        delay 2
        close
    end tell
end tell
APPLESCRIPT
then
    echo "  window laid out by Finder"
else
    echo "  Finder could not lay out the window: the disk image works, with a plain window."
fi
# The disk shows the icon of the app. Copied now: hdiutil leaves it out of -srcfolder.
cp "$C/Resources/AppIcon.icns" "$MNT/.VolumeIcon.icns"
chmod 644 "$MNT/.VolumeIcon.icns"
xcrun SetFile -a C "$MNT"
rm -rf "$MNT/.fseventsd" "$MNT/.Trashes"
sync
hdiutil detach -quiet "$MNT" || { sleep 3; hdiutil detach -force -quiet "$MNT"; }
rm -f "$DMG"
hdiutil convert -quiet "$STAGE/rw.dmg" -format ULMO -o "$DMG"

if [ -n "$IDENTITY" ]; then
    codesign --force "$STAMP" --sign "$IDENTITY" "$DMG"
fi
if [ "$NOTARIZE" = 1 ]; then
    notarize "$DMG"
    xcrun stapler staple "$DMG"
fi

# The disk image file shows the app's icon in Finder. The icon is kept in extended
# attributes only, beside the data that is signed, notarized and summed: a download from
# GitHub keeps only the data, so there it has macOS's plain disk image icon.
sum_before=$(shasum -a 256 < "$DMG")
if perl -e 'alarm 30; exec @ARGV' osascript -l JavaScript - "$C/Resources/AppIcon.icns" "$DMG" \
    >/dev/null 2>&1 <<'JXA'
ObjC.import("AppKit");
function run(argv) {
    const icon = $.NSImage.alloc.initWithContentsOfFile(argv[0]);
    if (icon.isNil() || !$.NSWorkspace.sharedWorkspace.setIconForFileOptions(icon, argv[1], 0))
        throw new Error("no icon");
}
JXA
then
    echo "  the disk image file shows the app's icon"
else
    echo "  the disk image file keeps macOS's plain icon: the app's could not be set"
fi
[ "$(shasum -a 256 < "$DMG")" = "$sum_before" ] || fail "Setting the icon changed the disk image."

# ---- 7. What macOS will say -------------------------------------------------------
say "Checking"
hdiutil verify -quiet "$DMG" && echo "  disk image verified"
if [ -n "$IDENTITY" ]; then
    codesign --verify "$DMG" && echo "  signature of the disk image checked"
fi
if [ "$NOTARIZE" = 1 ]; then
    spctl --assess --type execute "$APP" && echo "  Gatekeeper opens the app"
    spctl --assess --type open --context context:primary-signature "$DMG" \
        && echo "  Gatekeeper opens the disk image"
    xcrun stapler validate -q "$DMG" && echo "  notarization ticket stapled"
else
    echo "  not notarized: another Mac blocks it until it is allowed in Privacy & Security (docs/ENTREGA.md)"
fi
( cd "$DIST" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256" )
echo
echo "Made $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"
