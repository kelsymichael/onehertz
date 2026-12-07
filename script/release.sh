#!/usr/bin/env bash
# Builds a public OneHertz release: Developer ID signed with the hardened runtime,
# notarized by Apple and stapled, in a disk image people can download, and the signed
# update feed (appcast.xml) that tells installed copies about it.
#
#   script/release.sh
#
# Writes a NEW folder dist/release-<version>-<time>/ holding OneHertz.dmg, its SHA-256,
# appcast.xml, Apple's notary log and the build. Publishes nothing: it prints the commands
# that do. One-time setup (certificate, notary profile, update key) is in docs/RELEASING.md.
#
# Like everything here it never deletes or overwrites a file. The two writes into existing
# files are `stapler staple`, which adds Apple's ticket to the disk image this run has just
# made, and `sign_update`, which adds the EdDSA signature to the appcast this run has just
# written.
set -euo pipefail
set -o noclobber

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROFILE="${ONEHERTZ_NOTARY_PROFILE:-onehertz-notary}"
KEY_ACCOUNT="${ONEHERTZ_UPDATE_KEY_ACCOUNT:-onehertz}"
VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' "$ROOT_DIR/Sources/OneHertzCore/OneHertz.swift")"
CHANGELOG="$ROOT_DIR/CHANGELOG.md"

fail() { echo "release: $*" >&2; exit 1; }
# A setting from the environment, else the first line of .local/<name> (git-ignored).
setting() {
  local value="$1"
  if [[ -z "$value" && -f "$ROOT_DIR/.local/$2" ]]; then value="$(head -n 1 "$ROOT_DIR/.local/$2")"; fi
  printf '%s' "$value"
}

# A release is a commit, not whatever is in the working tree.
[[ -z "$(git -C "$ROOT_DIR" status --porcelain)" ]] || fail "commit or stash your edits first"
COMMIT="$(git -C "$ROOT_DIR" rev-parse --short HEAD)"

IDENTITY="$(setting "${ONEHERTZ_RELEASE_IDENTITY:-}" release-identity)"
[[ "$IDENTITY" == "Developer ID Application:"* ]] \
  || fail "put your Developer ID Application identity in .local/release-identity (docs/RELEASING.md)"
# Read the whole list before matching: grep -q in a pipe can quit early, and pipefail then
# counts the writer's broken pipe as a failure.
[[ "$(/usr/bin/security find-identity -v -p codesigning)" == *"\"$IDENTITY\""* ]] \
  || fail "the identity \"$IDENTITY\" is not in your keychain"
/usr/bin/xcrun --find notarytool >/dev/null && /usr/bin/xcrun --find stapler >/dev/null \
  || fail "notarytool and stapler come with Xcode"
/usr/bin/xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null \
  || fail "no notary credentials named $PROFILE in your keychain (docs/RELEASING.md)"
command -v uvx >/dev/null || fail "the disk image needs uv (docs/RELEASING.md)"

# Where the release is published, and so where installed copies find it: the feed is the
# newest release's appcast.xml unless .local/update-feed-url names another https URL.
PUBLIC_REPO="$(setting "${ONEHERTZ_PUBLIC_REPO:-}" public-repo)"
[[ "$PUBLIC_REPO" =~ ^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]] \
  || fail "put the public repository, as <owner>/<name>, in .local/public-repo (docs/RELEASING.md)"
FEED_URL="$(setting "${ONEHERTZ_UPDATE_FEED_URL:-}" update-feed-url)"
FEED_URL="${FEED_URL:-https://github.com/$PUBLIC_REPO/releases/latest/download/appcast.xml}"
DOWNLOAD_URL="https://github.com/$PUBLIC_REPO/releases/download/v$VERSION/OneHertz.dmg"
# The release note is this version's section of CHANGELOG.md: the lines under its
# "## <version>" heading, up to the next heading, without blank lines at either end.
release_note() {
  awk -v version="$VERSION" '
    /^## / { heading = $2; sub(/[,:]$/, "", heading); inside = (heading == version); next }
    inside { lines[++count] = $0 }
    END {
      first = 1; while (first <= count && lines[first] == "") first++
      last = count; while (last >= first && lines[last] == "") last--
      for (i = first; i <= last; i++) print lines[i]
    }' "$CHANGELOG"
}
[[ -n "$(release_note)" ]] || fail "write what changed under \"## $VERSION\" in CHANGELOG.md and commit it"
if release_note | grep -q -F ']]>'; then fail "the $VERSION section of CHANGELOG.md cannot contain ]]>"; fi

# The update key. Sparkle's tools come with the package; resolving puts them in .build.
swift package --package-path "$ROOT_DIR" resolve >/dev/null
SPARKLE_BIN="$ROOT_DIR/.build/artifacts/sparkle/Sparkle/bin"
[[ -x "$SPARKLE_BIN/sign_update" && -x "$SPARKLE_BIN/generate_keys" ]] \
  || fail "Sparkle's sign_update and generate_keys are missing from $SPARKLE_BIN"
PUBLIC_KEY="$("$SPARKLE_BIN/generate_keys" --account "$KEY_ACCOUNT" -p)" \
  || fail "no update signing key named $KEY_ACCOUNT in your keychain (docs/RELEASING.md)"

OUT="$ROOT_DIR/dist/release-$VERSION-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$ROOT_DIR/dist"
mkdir "$OUT"   # fails rather than reuse a folder
NOTES="$OUT/release-note.md"
release_note > "$NOTES"
# The update window shows HTML: plain text would run the list together and show the
# Markdown marks. A pinned Markdown turns the note into a fragment; the style keeps the
# system font and follows light and dark mode. GitHub renders the Markdown itself.
NOTES_HTML="$OUT/release-note.html"
{
  printf '%s\n' '<style>:root { color-scheme: light dark; } body { font: -apple-system-body; margin: 0 2px; } ul { padding-left: 1.1em; margin: 0; } li { margin: 0 0 0.55em; } p { margin: 0 0 0.6em; }</style>'
  uvx --from 'markdown==3.8.2' markdown_py < "$NOTES"
} > "$NOTES_HTML"
if grep -q -F ']]>' "$NOTES_HTML"; then fail "the HTML release note cannot contain ]]>"; fi

# 1. The app, through the same script as every dev build.
ONEHERTZ_RELEASE=1 ONEHERTZ_BUILD_CONFIGURATION=release ONEHERTZ_RELEASE_IDENTITY="$IDENTITY" \
  ONEHERTZ_UPDATE_FEED_URL="$FEED_URL" ONEHERTZ_UPDATE_PUBLIC_KEY="$PUBLIC_KEY" \
  ONEHERTZ_BUILD_RESULT="$OUT/app-path.txt" "$ROOT_DIR/script/build_app.sh"
APP="$(cat "$OUT/app-path.txt")"
plist() { /usr/bin/plutil -extract "$1" raw -o - "$APP/Contents/Info.plist"; }
BUILD_NUMBER="$(plist CFBundleVersion)"
[[ "$(plist SUFeedURL)" == "$FEED_URL" && "$(plist SUPublicEDKey)" == "$PUBLIC_KEY" ]] \
  || fail "$APP does not name the update feed and key it was built with"

# 2. Nothing from this Mac goes out inside it.
[[ ! -e "$APP/Contents/Resources/source-root.txt" ]] || fail "$APP still records its checkout"
if grep -r -a -l -F -e "$HOME" -e "$ROOT_DIR" "$APP"; then
  fail "the files above contain a path from this Mac"
fi
if /usr/bin/codesign --display --entitlements - --xml "$APP" 2>/dev/null | grep -q get-task-allow; then
  fail "$APP allows debugging (get-task-allow), which notarization rejects"
fi

# 3. The disk image: the app and a link to Applications, in a window laid out for
#    dragging one onto the other (script/make_dmg.sh).
"$ROOT_DIR/script/make_dmg.sh" "$APP" "$OUT/disk-image"
DMG="$OUT/disk-image/OneHertz.dmg"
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
# The image as people get it, the app inside it and the window layout: no home folder,
# from this Mac or any other, and no path of this checkout.
LOCAL_PATHS="$(grep -r -a -l -F -e "$HOME" -e "$ROOT_DIR" -e "/Users/" "$MOUNT" || true)"
/usr/bin/hdiutil detach "$MOUNT" -quiet
[[ $ACCEPTED -eq 1 ]] || fail "Gatekeeper does not accept the app inside $DMG"
[[ -z "$LOCAL_PATHS" ]] || fail "these files inside $DMG contain a path from a Mac: $LOCAL_PATHS"

(cd "$OUT/disk-image" && /usr/bin/shasum -a 256 OneHertz.dmg) > "$OUT/OneHertz.dmg.sha256"

# 6. The update feed. An installed OneHertz takes an update only when its EdDSA signature
#    matches the public key inside the app, so the disk image is signed in its final,
#    stapled form. The feed is signed too (SURequireSignedFeed): without that signature
#    Sparkle still installs a signed update but shows no notes or links from the feed.
SIGNATURE="$("$SPARKLE_BIN/sign_update" --account "$KEY_ACCOUNT" -p "$DMG")"
"$SPARKLE_BIN/sign_update" --account "$KEY_ACCOUNT" --verify "$DMG" "$SIGNATURE" \
  || fail "the update signature does not verify"
LENGTH="$(/usr/bin/stat -f %z "$DMG")"
PUBLISHED="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"
APPCAST="$OUT/appcast.xml"
cat > "$APPCAST" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>OneHertz</title>
    <link>https://github.com/$PUBLIC_REPO/releases</link>
    <item>
      <title>OneHertz $VERSION</title>
      <pubDate>$PUBLISHED</pubDate>
      <sparkle:version>$BUILD_NUMBER</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>27.0</sparkle:minimumSystemVersion>
      <description><![CDATA[$(cat "$NOTES_HTML")]]></description>
      <enclosure url="$DOWNLOAD_URL" length="$LENGTH" type="application/octet-stream" sparkle:edSignature="$SIGNATURE"/>
    </item>
  </channel>
</rss>
XML
/usr/bin/xmllint --noout "$APPCAST" || fail "$APPCAST is not well-formed XML"
"$SPARKLE_BIN/sign_update" --account "$KEY_ACCOUNT" "$APPCAST"
"$SPARKLE_BIN/sign_update" --account "$KEY_ACCOUNT" --verify "$APPCAST" \
  || fail "the appcast signature does not verify"

cat <<DONE

OneHertz $VERSION ($COMMIT, build $BUILD_NUMBER) is signed, notarized and stapled:
  $DMG
  $(cat "$OUT/OneHertz.dmg.sha256")
Installed copies look for updates at
  $FEED_URL

Nothing is published yet. First push the exported source this was built from, so the
release's tag points at it (docs/RELEASING.md). Then publish a draft, read it on GitHub,
and make it the latest release. The asset names never change, so
https://github.com/$PUBLIC_REPO/releases/latest/download/OneHertz.dmg is always the newest
download and installed copies find the newest appcast.xml:
  gh release create "v$VERSION" "$DMG" "$OUT/OneHertz.dmg.sha256" "$APPCAST" \\
    --repo "$PUBLIC_REPO" --title "OneHertz $VERSION" --notes-file "$NOTES" --draft
  gh release edit "v$VERSION" --repo "$PUBLIC_REPO" --draft=false --latest
DONE
