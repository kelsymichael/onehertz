#!/usr/bin/env bash
# Assembles OneHertz.app from the SwiftPM build and signs it.
#
#   script/build_app.sh          build dist/OneHertz-<time>/OneHertz.app (a dev build)
#   script/build_app.sh --run    build it, then open it
#
# Dev builds are "OneHertz Dev" (design.kelsy.onehertz.dev), signed with a local
# development certificate, and remember their checkout so Check for Updates can rebuild it.
# script/release.sh sets ONEHERTZ_RELEASE=1 for a public build instead: OneHertz
# (design.kelsy.onehertz), Developer ID with the hardened runtime and a secure timestamp,
# and no local paths inside the bundle. The two bundle ids keep their Screen Recording
# grants apart on a Mac that has both.
#
# Every build carries Sparkle.framework, the updater. Only a public build is told where its
# updates come from: release.sh passes ONEHERTZ_UPDATE_FEED_URL and
# ONEHERTZ_UPDATE_PUBLIC_KEY, which land in Info.plist. Without them Sparkle stays off.
#
# Every run writes a NEW folder under dist/. This script never deletes or overwrites an
# earlier build, and neither should anything added to it.
set -euo pipefail
set -o noclobber

MODE="${1:-}"
case "$MODE" in
  ""|--run) ;;
  *) echo "usage: $0 [--run]" >&2; exit 2 ;;
esac

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIGURATION="${ONEHERTZ_BUILD_CONFIGURATION:-release}"
RELEASE="${ONEHERTZ_RELEASE:-0}"
VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' "$ROOT_DIR/Sources/OneHertzCore/OneHertz.swift")"
STAMP="$(date +%Y%m%d-%H%M%S)"
FEED_URL=""
PUBLIC_KEY=""

if [[ "$RELEASE" == "1" ]]; then
  if [[ "$CONFIGURATION" != "release" ]]; then
    echo "A public build is always the release configuration." >&2
    exit 2
  fi
  BUNDLE_ID="design.kelsy.onehertz"
  APP_NAME="OneHertz"
  # Sparkle and Gatekeeper compare CFBundleVersion, so it must only ever grow, whichever
  # repository (and commit count) the build comes from. UTC minutes do that.
  BUILD_NUMBER="$(date -u +%Y%m%d%H%M)"
  OUT_DIR="$ROOT_DIR/dist/OneHertz-$VERSION-$STAMP"
  # Developer ID only: a public build is never ad hoc or development signed.
  IDENTITY="${ONEHERTZ_RELEASE_IDENTITY:-}"
  if [[ -z "$IDENTITY" && -f "$ROOT_DIR/.local/release-identity" ]]; then
    IDENTITY="$(head -n 1 "$ROOT_DIR/.local/release-identity")"
  fi
  if [[ "$IDENTITY" != "Developer ID Application:"* ]]; then
    echo "A public build needs a Developer ID Application identity from your keychain in" >&2
    echo "ONEHERTZ_RELEASE_IDENTITY or .local/release-identity (see docs/RELEASING.md)." >&2
    exit 1
  fi
  # Where Sparkle looks for updates, and the EdDSA public key an update must be signed for.
  # Both or neither: a public build without them never checks for updates.
  FEED_URL="${ONEHERTZ_UPDATE_FEED_URL:-}"
  PUBLIC_KEY="${ONEHERTZ_UPDATE_PUBLIC_KEY:-}"
  if [[ -n "$FEED_URL$PUBLIC_KEY" ]]; then
    if [[ ! "$FEED_URL" =~ ^https://[A-Za-z0-9.-]+(/[A-Za-z0-9._~/-]*)?$ ]]; then
      echo "ONEHERTZ_UPDATE_FEED_URL must be a plain https URL, not \"$FEED_URL\"" >&2
      exit 1
    fi
    if [[ ! "$PUBLIC_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]]; then
      echo "ONEHERTZ_UPDATE_PUBLIC_KEY must be the base64 EdDSA public key from Sparkle's generate_keys -p" >&2
      exit 1
    fi
  fi
else
  BUNDLE_ID="design.kelsy.onehertz.dev"
  APP_NAME="OneHertz Dev"
  BUILD_NUMBER="$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || echo 0)"
  OUT_DIR="$ROOT_DIR/dist/OneHertz-$STAMP"
  # A certificate-backed identity keeps the Screen Recording approval across rebuilds.
  # Ad hoc signing works, but macOS then asks again after every build.
  IDENTITY="${ONEHERTZ_SIGNING_IDENTITY:-}"
  if [[ -z "$IDENTITY" && -f "$ROOT_DIR/.local/signing-identity" ]]; then
    IDENTITY="$(head -n 1 "$ROOT_DIR/.local/signing-identity")"
  fi
  if [[ -z "$IDENTITY" ]]; then
    IDENTITY="-"
    echo "No signing identity configured: signing ad hoc. Screen Recording approval will reset after each build." >&2
    echo "Set ONEHERTZ_SIGNING_IDENTITY or put an identity from your keychain in .local/signing-identity." >&2
  fi
fi
APP="$OUT_DIR/OneHertz.app"

# The app icon (an Icon Composer document) is compiled by actool, which comes with Xcode.
ICON="$ROOT_DIR/Sources/OneHertzApp/AppIcon.icon"
if ! /usr/bin/xcrun --find actool >/dev/null 2>&1; then
  echo "actool not found. It comes with Xcode, not the Command Line Tools: install Xcode, then" >&2
  echo "  sudo xcode-select --switch /Applications/Xcode.app" >&2
  exit 1
fi

# Match SourceVersion's manifest. Hash before compiling, so edits during a build
# cannot cause the resulting bundle to claim it contains newer source.
SOURCE_FINGERPRINT="$(cd "$ROOT_DIR" && {
  printf '%s\n' Package.swift
  if [[ -f Package.resolved ]]; then printf '%s\n' Package.resolved; fi
  /usr/bin/find Sources script -type f
} | LC_ALL=C sort | while IFS= read -r source; do
  /usr/bin/shasum -a 256 "$source"
done | /usr/bin/shasum -a 256 | /usr/bin/cut -d ' ' -f 1)"

swift build --package-path "$ROOT_DIR" -c "$CONFIGURATION" --product OneHertzApp
BUILD_PRODUCTS="$(swift build --package-path "$ROOT_DIR" -c "$CONFIGURATION" --show-bin-path)"
BINARY="$BUILD_PRODUCTS/OneHertzApp"
# SwiftPM leaves the Sparkle binary framework beside the executable.
SPARKLE="$BUILD_PRODUCTS/Sparkle.framework"
if [[ ! -x "$SPARKLE/Versions/B/Sparkle" ]]; then
  echo "Sparkle.framework is missing from $BUILD_PRODUCTS" >&2
  exit 1
fi

mkdir -p "$ROOT_DIR/dist"
mkdir "$OUT_DIR"   # fails rather than reuse a folder
mkdir -p "$APP/Contents/MacOS"
mkdir "$APP/Contents/Resources"
mkdir "$APP/Contents/Frameworks"
# -R keeps the framework's symbolic links as links; -X leaves out extended attributes,
# which codesign refuses inside a bundle.
cp -n -R -p -X "$SPARKLE" "$APP/Contents/Frameworks/"
if [[ "$RELEASE" != "1" ]]; then
  # Only dev builds know their checkout, for Check for Updates. A public build carries no
  # path from the machine that built it.
  printf '%s' "$ROOT_DIR" > "$APP/Contents/Resources/source-root.txt"
  printf '%s' "$SOURCE_FINGERPRINT" > "$APP/Contents/Resources/source-version.txt"
  cp -n "$BINARY" "$APP/Contents/MacOS/OneHertz"
else
  # A new, stripped copy: no debug map, which would name the object files' full paths on
  # the machine that built it.
  /usr/bin/strip -S -x -o "$APP/Contents/MacOS/OneHertz" "$BINARY"
fi

# The app icon is an Icon Composer document. actool renders its default, dark, clear and
# tinted appearances into Assets.car in the new bundle, and names the icon in a partial
# Info.plist that lands beside the app, so nothing earlier is reused or replaced.
ICON_INFO="$OUT_DIR/AppIcon-Info.plist"
/usr/bin/xcrun actool "$ICON" \
  --compile "$APP/Contents/Resources" \
  --output-partial-info-plist "$ICON_INFO" \
  --app-icon AppIcon \
  --platform macosx \
  --target-device mac \
  --minimum-deployment-target 27.0 \
  --output-format human-readable-text --errors --warnings --notices
ICON_NAME="$(/usr/bin/plutil -extract CFBundleIconName raw -o - "$ICON_INFO" 2>/dev/null || true)"
ICON_CATALOG="$(/usr/bin/xcrun assetutil --info "$APP/Contents/Resources/Assets.car" 2>/dev/null || true)"
if [[ "$ICON_NAME" != "AppIcon" || "$ICON_CATALOG" != *AppIcon* ]]; then
  echo "actool did not compile AppIcon.icon into $APP/Contents/Resources/Assets.car" >&2
  exit 1
fi
# actool may also write a flat .icns for places that read CFBundleIconFile.
ICON_FILE_ENTRY=""
if ICON_FILE="$(/usr/bin/plutil -extract CFBundleIconFile raw -o - "$ICON_INFO" 2>/dev/null)"; then
  ICON_FILE_ENTRY="<key>CFBundleIconFile</key><string>$ICON_FILE</string>"
fi
# Sparkle checks an update's EdDSA signature before it unpacks the disk image, and needs the
# feed itself signed, so a changed feed cannot add release notes or links. Automatic checks
# stay unset: Sparkle asks the person on the second launch before it fetches anything.
UPDATE_ENTRIES=""
if [[ "$RELEASE" == "1" && -n "$FEED_URL" ]]; then
  UPDATE_ENTRIES="<key>SUFeedURL</key><string>$FEED_URL</string>
  <key>SUPublicEDKey</key><string>$PUBLIC_KEY</string>
  <key>SUVerifyUpdateBeforeExtraction</key><true/>
  <key>SURequireSignedFeed</key><true/>"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>OneHertz</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>CFBundleIconName</key><string>$ICON_NAME</string>
  $ICON_FILE_ENTRY
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License. See LICENSE in the source.</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
  $UPDATE_ENTRIES
</dict></plist>
PLIST

# --force replaces the ad hoc signatures on the fresh copies made above: the linker's on
# the app, and Sparkle's own on its framework and helpers.
if [[ "$RELEASE" == "1" ]]; then
  # Notarization needs the hardened runtime and a secure timestamp. OneHertz needs no
  # entitlements: Screen Recording is a privacy grant, not a runtime exception.
  SIGN=(--force --sign "$IDENTITY" --options runtime --timestamp)
else
  SIGN=(--force --sign "$IDENTITY" --timestamp=none)
fi
# Inside out: each signature seals the code inside it, so Sparkle's helpers come first,
# then its framework, then the app. Never --deep, which would sign every helper the same
# way; the downloader keeps its own entitlements (Sparkle's code signing guide).
FRAMEWORK="$APP/Contents/Frameworks/Sparkle.framework"
for code in \
  "$FRAMEWORK/Versions/B/XPCServices/Installer.xpc" \
  "$FRAMEWORK/Versions/B/XPCServices/Downloader.xpc" \
  "$FRAMEWORK/Versions/B/Autoupdate" \
  "$FRAMEWORK/Versions/B/Updater.app" \
  "$FRAMEWORK"; do
  /usr/bin/codesign "${SIGN[@]}" --preserve-metadata=entitlements "$code" >/dev/null
done
/usr/bin/codesign "${SIGN[@]}" "$APP" >/dev/null
# Checking every nested signature is fine; only signing with --deep is not.
/usr/bin/codesign --verify --strict --deep "$APP"
# Read the whole description first: grep -q in a pipe can quit before codesign finishes
# writing, and pipefail then counts codesign's broken pipe as a failure.
SIGNATURE_INFO="$(/usr/bin/codesign --display --verbose=2 "$APP" 2>&1)"
if [[ "$RELEASE" == "1" && "$SIGNATURE_INFO" != *"flags="*"(runtime)"* ]]; then
  echo "$APP is not signed with the hardened runtime" >&2
  exit 1
fi

echo "Built $APP ($APP_NAME $VERSION build $BUILD_NUMBER, $CONFIGURATION)"
if [[ -n "${ONEHERTZ_BUILD_RESULT:-}" ]]; then
  printf '%s' "$APP" > "$ONEHERTZ_BUILD_RESULT"
fi
if [[ "$MODE" == "--run" && "$RELEASE" != "1" ]]; then
  # Opening another bundle with the same identifier can leave the old build running.
  # Let the app's normal Quit finish recordings and exports before switching builds.
  if /usr/bin/pgrep -x OneHertz >/dev/null || /usr/bin/pgrep -x OneHertzApp >/dev/null; then
    echo "An existing OneHertz process is still running. The new build is ready above." >&2
    echo "Choose Quit in OneHertz and wait for it to finish saving, then run:" >&2
    printf '  open "%s"\n' "$APP" >&2
    echo "Recordings stay in ~/Movies/onehertz; earlier app builds are kept." >&2
    exit 1
  fi
  open "$APP"
fi
