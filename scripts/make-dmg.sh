#!/bin/bash
# D8: packs the signed app into a disk image whose window shows the app, a link to Applications and the
# first-launch page over the logo. Finder lays the window out, so it opens for a moment and macOS may ask
# once to let the terminal control Finder. The finished image is mounted again and checked.
# Usage: scripts/make-dmg.sh <app> <first-launch page> <background svg> <image.dmg>
set -euo pipefail

app="${1:?app}" page="${2:?first-launch page}" background_svg="${3:?background svg}" image="${4:?image.dmg}"
name="$(basename "$app" .app)"
volume="/Volumes/$name"
# The window's content in points, the size of the background's viewBox, and the title bar above it.
readonly WIDTH=640 HEIGHT=400 TITLE_BAR=28
# The window's place on screen and the icons' centres in it: they flank the background's arrow.
readonly LEFT=200 TOP=160 ICON=112 APP_X=160 LINK_X=480 ICONS_Y=170 PAGE_X=320 PAGE_Y=320
# The app, the link and the page.
readonly ICONS=3

# 32 MiB of 512-byte sectors, ten times the app.
readonly RAM_SECTORS=65536

[ ! -e "$volume" ] || { echo "$volume is already mounted: eject it first" >&2; exit 1; }
work="$(mktemp -d)"
mounted=""
cleanup() { [ -z "$mounted" ] || hdiutil detach -quiet "$mounted" || true; rm -rf "$work"; }
trap cleanup EXIT

stage="$work/stage"
mkdir -p "$stage/.background"
ditto --norsrc --noextattr "$app" "$stage/$name.app"
ln -s /Applications "$stage/Applications"
cp -X "$page" "$stage/"
# One image for both kinds of screen: 1x and 2x.
sips -s format png "$background_svg" --out "$work/2x.png" > /dev/null
sips -z "$HEIGHT" "$WIDTH" "$work/2x.png" --out "$work/1x.png" > /dev/null
sips -s dpiWidth 72 -s dpiHeight 72 "$work/1x.png" > /dev/null
sips -s dpiWidth 144 -s dpiHeight 144 "$work/2x.png" > /dev/null
tiffutil -cathidpicheck "$work/1x.png" "$work/2x.png" -out "$stage/.background/background.tiff" 2> /dev/null

# The window is laid out on a disk in memory, not on a writable image: Finder's link to the background names
# the image file a volume comes from, with this Mac's folders and the number of its disk.
device="$(hdiutil attach -nomount "ram://$RAM_SECTORS" 2> /dev/null | awk '{ print $1 }')"
mounted="$device"
diskutil quiet eraseVolume HFS+ "$name" "$device"
ditto "$stage" "$volume"
osascript - "$name" "$(basename "$page")" <<EOF
on run {volumeName, pageName}
    tell application "Finder" to tell disk volumeName
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set bounds of container window to {$LEFT, $TOP, $((LEFT + WIDTH)), $((TOP + HEIGHT + TITLE_BAR))}
        set options to icon view options of container window
        set arrangement of options to not arranged
        set icon size of options to $ICON
        set text size of options to 13
        set background picture of options to file ".background:background.tiff"
        set position of item (volumeName & ".app") of container window to {$APP_X, $ICONS_Y}
        set position of item "Applications" of container window to {$LINK_X, $ICONS_Y}
        set position of item pageName of container window to {$PAGE_X, $PAGE_Y}
        close
        open
        delay 1
        close
    end tell
end run
EOF
# Finder writes the layout down when the volume leaves: unmounted, then mounted again where Finder does not
# look. It holds the link to the background (pBBk) and each icon's place (Iloc), or it is not the layout.
laid_out() {
    LC_ALL=C grep -qa pBBk "$1" && [ "$(LC_ALL=C grep -ao Iloc "$1" | wc -l)" -ge "$ICONS" ]
}
diskutil quiet unmount "$device"
mkdir "$work/laid"
diskutil quiet mount nobrowse -mountPoint "$work/laid" "$device"
laid_out "$work/laid/.DS_Store" || { echo "Finder saved no window layout" >&2; exit 1; }
cp -X "$work/laid/.DS_Store" "$stage/"
# The link names this Mac's data volume too; Finder finds the background by the image's name and the path in it.
disk_uuid="$(diskutil info -plist /System/Volumes/Data | plutil -extract VolumeUUID raw -)"
UUID="$disk_uuid" perl -0777 -pi -e 's/$ENV{UUID}/$ENV{UUID} =~ tr{0-9A-F}{0}r/ge' "$stage/.DS_Store"
hdiutil detach -quiet "$device"
mounted=""
hdiutil create -quiet -srcfolder "$stage" -volname "$name" -fs HFS+ -format UDZO -imagekey zlib-level=9 "$work/finished.dmg"

# What a friend gets: the image is read back, not trusted.
check="$work/check"
mkdir "$check"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$check" "$work/finished.dmg"
mounted="$check"
codesign --verify --strict "$check/$name.app"
[ "$(readlink "$check/Applications")" = /Applications ]
laid_out "$check/.DS_Store"
[ -s "$check/.background/background.tiff" ] && [ -s "$check/$(basename "$page")" ]
# No folder of the Mac it was built on, and no one's glossary: only the shipped one.
user_folder="$(basename "$(dirname "$(getconf DARWIN_USER_TEMP_DIR)")")"
if LC_ALL=C grep -rlaE "$HOME|$user_folder|$disk_uuid" "$check"; then
    echo "the files above name this Mac's folders or disk" >&2
    exit 1
fi
hdiutil detach -quiet "$check"
mounted=""
mv -f "$work/finished.dmg" "$image"
shasum -a 256 "$image"
