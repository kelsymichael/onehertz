#!/usr/bin/env bash
# Builds a public OneHertz release: Developer ID signed with the hardened runtime,
# notarized by Apple and stapled, in a disk image people can download.
#
#   script/release.sh
#
# Writes a NEW folder dist/release-<version>-<time>/ holding OneHertz.dmg, its SHA-256,
# Apple's notary log and the build. Publishes nothing: it prints the command that does.
# One-time setup (certificate, notary profile) is in docs/RELEASING.md.
#
# Like everything here it never deletes or overwrites a file. The one write into an
# existing file is `stapler staple`, which adds Apple's ticket to the disk image this run
# has just made.
set -euo pipefail
set -o noclobber

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROFILE="${ONEHERTZ_NOTARY_PROFILE:-onehertz-notary}"
PUBLIC_REPO="${ONEHERTZ_PUBLIC_REPO:-<owner>/onehertz}"
VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' "$ROOT_DIR/Sources/OneHertzCore/OneHertz.swift")"

fail() { echo "release: $*" >&2; exit 1; }

# A release is a commit, not whatever is in the working tree.
[[ -z "$(git -C "$ROOT_DIR" status --porcelain)" ]] || fail "commit or stash your edits first"
COMMIT="$(git -C "$ROOT_DIR" rev-parse --short HEAD)"

IDENTITY="${ONEHERTZ_RELEASE_IDENTITY:-}"
if [[ -z "$IDENTITY" && -f "$ROOT_DIR/.local/release-identity" ]]; then
  IDENTITY="$(head -n 1 "$ROOT_DIR/.local/release-identity")"
fi
[[ "$IDENTITY" == "Developer ID Application:"* ]] \
  || fail "put your Developer ID Application identity in .local/release-identity (docs/RELEASING.md)"
/usr/bin/security find-identity -v -p codesigning | grep -qF "\"$IDENTITY\"" \
  || fail "the identity \"$IDENTITY\" is not in your keychain"
/usr/bin/xcrun --find notarytool >/dev/null && /usr/bin/xcrun --find stapler >/dev/null \
  || fail "notarytool and stapler come with Xcode"
/usr/bin/xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null \
  || fail "no notary credentials named $PROFILE in your keychain (docs/RELEASING.md)"

OUT="$ROOT_DIR/dist/release-$VERSION-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$ROOT_DIR/dist"
mkdir "$OUT"   # fails rather than reuse a folder

# 1. The app, through the same script as every dev build.
ONEHERTZ_RELEASE=1 ONEHERTZ_BUILD_CONFIGURATION=release ONEHERTZ_RELEASE_IDENTITY="$IDENTITY" \
  ONEHERTZ_BUILD_RESULT="$OUT/app-path.txt" "$ROOT_DIR/script/build_app.sh"
APP="$(cat "$OUT/app-path.txt")"

# 2. Nothing from this Mac goes out inside it.
[[ ! -e "$APP/Contents/Resources/source-root.txt" ]] || fail "$APP still records its checkout"
if grep -r -a -l -F -e "$HOME" -e "$ROOT_DIR" "$APP"; then
  fail "the files above contain a path from this Mac"
fi
if /usr/bin/codesign --display --entitlements - --xml "$APP" 2>/dev/null | grep -q get-task-allow; then
  fail "$APP allows debugging (get-task-allow), which notarization rejects"
fi

# 3. The disk image: the app and a link to Applications to drag it to.
STAGE="$OUT/disk-image"
mkdir "$STAGE"
cp -n -R -p "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
DMG="$OUT/OneHertz.dmg"
/usr/bin/hdiutil create -quiet -volname "OneHertz" -srcfolder "$STAGE" -fs APFS -format ULFO "$DMG"
/usr/bin/codesign --sign "$IDENTITY" --timestamp "$DMG"
/usr/bin/codesign --verify --strict "$DMG"

# 4. Notarization. Apple checks the image and the app inside it; this waits for the answer.
/usr/bin/xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait \
  --output-format json > "$OUT/notary-submission.json"
json_field() { sed -n "s/.*\"$1\" *: *\"\([^\"]*\)\".*/\1/p" "$OUT/notary-submission.json" | head -n 1; }
SUBMISSION="$(json_field id)"
STATUS="$(json_field status)"
/usr/bin/xcrun notarytool log "$SUBMISSION" --keychain-profile "$PROFILE" "$OUT/notary-log.json" \
  || echo "release: could not fetch the notary log for $SUBMISSION" >&2
[[ "$STATUS" == "Accepted" ]] || fail "notarization says $STATUS; see $OUT/notary-log.json"

# 5. Staple the ticket so the image opens without asking Apple, then check it the way a
#    downloader's Mac will: the image, and the app inside it.
/usr/bin/xcrun stapler staple "$DMG"
/usr/bin/xcrun stapler validate "$DMG"
/usr/sbin/spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
MOUNT="$OUT/mounted"
mkdir "$MOUNT"
/usr/bin/hdiutil attach "$DMG" -readonly -nobrowse -quiet -mountpoint "$MOUNT"
ACCEPTED=0
/usr/sbin/spctl --assess --type execute --verbose=2 "$MOUNT/OneHertz.app" && ACCEPTED=1
/usr/bin/hdiutil detach "$MOUNT" -quiet
[[ $ACCEPTED -eq 1 ]] || fail "Gatekeeper does not accept the app inside $DMG"

(cd "$OUT" && /usr/bin/shasum -a 256 OneHertz.dmg > OneHertz.dmg.sha256)

cat <<DONE

OneHertz $VERSION ($COMMIT) is signed, notarized and stapled:
  $DMG
  $(cat "$OUT/OneHertz.dmg.sha256")

Nothing is published yet. To publish it as the latest download (the asset name stays
OneHertz.dmg so https://github.com/$PUBLIC_REPO/releases/latest/download/OneHertz.dmg
always points at the newest one):
  gh release create "v$VERSION" "$DMG" "$OUT/OneHertz.dmg.sha256" \\
    --repo "$PUBLIC_REPO" --title "OneHertz $VERSION" --notes "<what changed>"
DONE
