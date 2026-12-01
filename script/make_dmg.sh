#!/usr/bin/env bash
# Makes the OneHertz disk image: the app, a link to Applications, and a designed window
# to drag one onto the other.
#
#   script/make_dmg.sh <OneHertz.app> <new folder>
#
# Writes <new folder>/OneHertz.dmg, unsigned, and the window's background beside it.
# script/release.sh signs and notarizes the image. To see the window after a design change,
# run this on any build and open the image it makes.
#
# Needs uv (https://docs.astral.sh/uv/), which runs a pinned dmgbuild. dmgbuild writes
# the window's layout into the image itself, without Finder or AppleScript, so every build
# looks the same. Like everything here it never deletes or overwrites a file: the folder
# must be new, and dmgbuild's own working image lives and ends inside it.
set -euo pipefail
set -o noclobber

fail() { echo "make_dmg: $*" >&2; exit 1; }
[[ $# -eq 2 ]] || { echo "usage: $0 <OneHertz.app> <new folder>" >&2; exit 2; }
APP="${1%/}"
OUT="$2"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[[ -x "$APP/Contents/MacOS/OneHertz" && -f "$APP/Contents/Resources/AppIcon.icns" ]] \
  || fail "$APP is not a OneHertz.app built by script/build_app.sh"
[[ ! -e "$OUT" ]] || fail "$OUT already exists; give a new folder"
command -v uvx >/dev/null || fail "needs uv: https://docs.astral.sh/uv/"

# The window, in points. The background is drawn for this layout and Finder places the
# icons by it, so change it here and nowhere else.
WIDTH=640
HEIGHT=400
APP_X=170
APPLICATIONS_X=470
ICON_Y=185

mkdir "$OUT"
swift "$ROOT_DIR/script/dmg_background.swift" "$OUT/background" "$WIDTH" "$HEIGHT" "$APP_X" "$APPLICATIONS_X" "$ICON_Y"

DMG="$OUT/OneHertz.dmg"
uvx --from dmgbuild==2.0.0 --with ds_store==1.3.4 --with mac_alias==2.2.4 dmgbuild \
  -s "$ROOT_DIR/script/dmg_settings.py" \
  -D "app=$APP" \
  -D "background=$OUT/background/background.png" \
  -D "volume_icon=$APP/Contents/Resources/AppIcon.icns" \
  -D "width=$WIDTH" -D "height=$HEIGHT" \
  -D "app_x=$APP_X" -D "applications_x=$APPLICATIONS_X" -D "icon_y=$ICON_Y" \
  OneHertz "$DMG"

# Check the image the way Finder will read it: both icons, the window's layout and
# background, the volume icon, and nothing from this Mac in the layout file.
MOUNT="$OUT/mounted"
mkdir "$MOUNT"
/usr/bin/hdiutil attach "$DMG" -readonly -nobrowse -quiet -mountpoint "$MOUNT"
PROBLEMS=()
[[ -x "$MOUNT/OneHertz.app/Contents/MacOS/OneHertz" ]] || PROBLEMS+=("no OneHertz.app")
[[ "$(readlink "$MOUNT/Applications")" == "/Applications" ]] || PROBLEMS+=("no link to /Applications")
[[ -f "$MOUNT/.VolumeIcon.icns" ]] || PROBLEMS+=("no volume icon")
compgen -G "$MOUNT/.background*" >/dev/null || PROBLEMS+=("no background picture")
if [[ ! -f "$MOUNT/.DS_Store" ]]; then
  PROBLEMS+=("no window layout (.DS_Store)")
else
  # A pBBk bookmark hides the background on macOS 26.2 and later (dmgbuild issue 273).
  if grep -a -q -F pBBk "$MOUNT/.DS_Store"; then PROBLEMS+=("the layout has a pBBk bookmark"); fi
  if grep -a -q -F -e "$HOME" -e "$ROOT_DIR" "$MOUNT/.DS_Store"; then PROBLEMS+=("the layout names a path on this Mac"); fi
fi
/usr/bin/hdiutil detach "$MOUNT" -quiet
[[ ${#PROBLEMS[@]} -eq 0 ]] || fail "$DMG: ${PROBLEMS[*]}"
echo "Made $DMG"
