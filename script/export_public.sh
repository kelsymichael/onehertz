#!/usr/bin/env bash
# Makes a scrubbed copy of this repository, with a fresh one-commit history, for a public
# repository. Pushes nothing and changes nothing here.
#
#   script/export_public.sh <new folder> --author "Name <id+login@users.noreply.github.com>"
#   script/export_public.sh <new folder> --author "..." --onto <public repository URL or clone>
#
# Without --onto the copy is the first commit of a new history. With --onto it is one more
# commit on top of that repository's main, which is how each later version goes public: the
# new folder fetches main, and nothing in the repository or clone you name is changed.
# That commit is named for CHANGELOG.md: "onehertz <version>" with its section, or, while
# Unreleased lists anything, "onehertz: changes since <version>" with that list.
#
# - Copies the files committed at HEAD (never uncommitted edits), leaving out every path
#   listed in script/public-export.exclude.
# - In research/, writes local paths as placeholders: a home-folder path becomes
#   <local path> and an agent session's /private/tmp/... folder becomes <scratchpad>. The
#   records in this repository are evidence and stay exactly as they are.
# - Runs script/check_public.sh on the copy (with your .local/private-words), then makes
#   one commit with the author you give, dated noon UTC today, so no time zone or working
#   hours go public, and checks that history too.
#
# The author email must be a GitHub noreply address unless you pass --any-email.
# Every output is new: the folder must not exist yet.
set -euo pipefail
set -o noclobber

usage() {
  echo "usage: $0 <new folder> --author \"Name <id+login@users.noreply.github.com>\" [--onto <public repository>] [--any-email]" >&2
  exit 2
}

DEST=""
AUTHOR=""
ONTO=""
ANY_EMAIL=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --author) [[ $# -ge 2 ]] || usage; AUTHOR="$2"; shift 2 ;;
    --onto) [[ $# -ge 2 ]] || usage; ONTO="$2"; shift 2 ;;
    --any-email) ANY_EMAIL=1; shift ;;
    -*) usage ;;
    *) [[ -z "$DEST" ]] || usage; DEST="$1"; shift ;;
  esac
done
[[ -n "$DEST" && -n "$AUTHOR" ]] || usage

if [[ ! "$AUTHOR" =~ ^([^<>]+)\ \<([^<>@ ]+@[^<> ]+)\>$ ]]; then
  echo "--author must look like: Name <email>" >&2
  exit 2
fi
AUTHOR_NAME="${BASH_REMATCH[1]}"
AUTHOR_EMAIL="${BASH_REMATCH[2]}"
if [[ $ANY_EMAIL -eq 0 && "$AUTHOR_EMAIL" != *@users.noreply.github.com ]]; then
  echo "Use your GitHub noreply address (Settings > Emails on GitHub), or pass --any-email." >&2
  exit 2
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXCLUDE="$ROOT_DIR/script/public-export.exclude"
VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' "$ROOT_DIR/Sources/OneHertzCore/OneHertz.swift")"

if [[ -e "$DEST" ]]; then
  echo "$DEST already exists. Export into a new folder." >&2
  exit 1
fi
if [[ -n "$(git -C "$ROOT_DIR" status --porcelain)" ]]; then
  echo "note: uncommitted edits are not exported; the copy is HEAD ($(git -C "$ROOT_DIR" rev-parse --short HEAD))." >&2
fi

EXCLUDED=()
while IFS= read -r line; do
  [[ -z "$line" || "$line" == \#* ]] && continue
  EXCLUDED+=("$line")
done < "$EXCLUDE"

is_excluded() {
  local path="$1" prefix
  for prefix in "${EXCLUDED[@]}"; do
    [[ "$path" == "$prefix" || "$path" == "$prefix"* && "$prefix" == */ ]] && return 0
  done
  return 1
}

# Placeholders for local paths in research records. Generic, so they name nobody.
redact() {
  sed -E \
    -e 's~/private/tmp/claude-[0-9]+/[^/"[:space:]]+/[0-9a-f-]{36}/scratchpad~<scratchpad>~g' \
    -e 's~/(private/)?var/folders/[A-Za-z0-9_+-]{2}/[A-Za-z0-9_+-]+(/[^"[:space:],;)`]*)?~<temporary folder>~g' \
    -e 's~/(Users|home)/[A-Za-z0-9._-]+(/[^"[:space:],;)`]*)?~<local path>~g'
}

mkdir -p "$(dirname "$DEST")"
mkdir "$DEST"
DEST="$(cd "$DEST" && pwd)"

copied=0
skipped=0
redacted=0
while IFS= read -r -d '' entry; do
  meta="${entry%%$'\t'*}"
  path="${entry#*$'\t'}"
  read -r mode type object <<< "$meta"
  if is_excluded "$path"; then
    skipped=$((skipped + 1))
    continue
  fi
  [[ "$type" == "blob" ]] || { echo "$path is a $type; only files can be exported" >&2; exit 1; }
  mkdir -p "$DEST/$(dirname "$path")"
  if [[ "$mode" == "120000" ]]; then
    ln -s "$(git -C "$ROOT_DIR" cat-file blob "$object")" "$DEST/$path"
  elif [[ "$path" == research/* && "$(git -C "$ROOT_DIR" cat-file blob "$object" | LC_ALL=C grep -c -I '' || true)" != "0" ]]; then
    # A text record (grep -I counts no lines in a binary file).
    git -C "$ROOT_DIR" cat-file blob "$object" | redact > "$DEST/$path"
    redacted=$((redacted + 1))
  else
    git -C "$ROOT_DIR" cat-file blob "$object" > "$DEST/$path"
  fi
  [[ "$mode" == "100755" ]] && chmod +x "$DEST/$path"
  copied=$((copied + 1))
done < <(git -C "$ROOT_DIR" ls-tree -r -z HEAD)

echo "Copied $copied files into $DEST ($redacted research files with local paths replaced, $skipped left out)."

if ! "$ROOT_DIR/script/check_public.sh" "$DEST"; then
  echo "Not committed. Fix these in this repository (or list the path in" >&2
  echo "script/public-export.exclude), commit, and export again into a new folder." >&2
  exit 1
fi

DATE="$(date -u +%Y-%m-%dT12:00:00+0000)"
# A section of the copy's CHANGELOG.md: the lines under "## <name>", up to the next
# heading, without blank lines at either end.
changelog_section() {
  [[ -f "$DEST/CHANGELOG.md" ]] || return 0
  awk -v name="$1" '
    /^## / { heading = $2; sub(/[,:]$/, "", heading); inside = (heading == name); next }
    inside { lines[++count] = $0 }
    END {
      first = 1; while (first <= count && lines[first] == "") first++
      last = count; while (last >= first && lines[last] == "") last--
      for (i = first; i <= last; i++) print lines[i]
    }' "$DEST/CHANGELOG.md"
}
# Between releases the copy carries changes no download has yet: say so, and list them.
UNRELEASED="$(changelog_section Unreleased)"
if [[ -n "$UNRELEASED" ]]; then
  TITLE="onehertz: changes since $VERSION"
  BODY="$(printf 'Not in a download yet. From CHANGELOG.md:\n\n%s' "$UNRELEASED")"
else
  TITLE="onehertz $VERSION"
  BODY="$(printf 'The public source of onehertz at version %s.\n\n%s' "$VERSION" "$(changelog_section "$VERSION")")"
fi
git -C "$DEST" init -q -b main
git -C "$DEST" add -A
if [[ -z "$ONTO" ]]; then
  GIT_AUTHOR_NAME="$AUTHOR_NAME" GIT_AUTHOR_EMAIL="$AUTHOR_EMAIL" GIT_AUTHOR_DATE="$DATE" \
  GIT_COMMITTER_NAME="$AUTHOR_NAME" GIT_COMMITTER_EMAIL="$AUTHOR_EMAIL" GIT_COMMITTER_DATE="$DATE" \
    git -C "$DEST" -c commit.gpgsign=false commit -q \
      -m "onehertz $VERSION" \
      -m "The public source of onehertz, version $VERSION. Earlier history stays private."
else
  # One more commit on the public history: this copy's files, with the public main as
  # its parent. Only the new folder is written; the repository named is only read.
  [[ -d "$ONTO" ]] && ONTO="$(cd "$ONTO" && pwd)"
  git -C "$DEST" fetch -q "$ONTO" main
  PARENT="$(git -C "$DEST" rev-parse FETCH_HEAD)"
  TREE="$(git -C "$DEST" write-tree)"
  if [[ "$TREE" == "$(git -C "$DEST" rev-parse "$PARENT^{tree}")" ]]; then
    echo "Nothing to publish: this copy is the same as main in $ONTO." >&2
    exit 1
  fi
  COMMIT="$(GIT_AUTHOR_NAME="$AUTHOR_NAME" GIT_AUTHOR_EMAIL="$AUTHOR_EMAIL" GIT_AUTHOR_DATE="$DATE" \
    GIT_COMMITTER_NAME="$AUTHOR_NAME" GIT_COMMITTER_EMAIL="$AUTHOR_EMAIL" GIT_COMMITTER_DATE="$DATE" \
    git -C "$DEST" commit-tree "$TREE" -p "$PARENT" -m "$TITLE" -m "$BODY")"
  git -C "$DEST" update-ref refs/heads/main "$COMMIT"
fi

if ! "$ROOT_DIR/script/check_public.sh" "$DEST" --history; then
  echo "The commit in $DEST holds the items above. Do not push it: fix them in this" >&2
  echo "repository, commit, and export again into a new folder." >&2
  exit 1
fi

if [[ -z "$ONTO" ]]; then
  cat <<NEXT

$DEST holds one commit by $AUTHOR_NAME. Look through it, then, when you are ready to publish:
  git -C "$DEST" remote add origin <the new public repository's URL>
  git -C "$DEST" push -u origin main
NEXT
else
  # A clone was named: publish to where that clone publishes.
  PUSH_URL="$ONTO"
  if [[ -d "$ONTO" ]]; then
    PUSH_URL="$(git -C "$ONTO" remote get-url origin 2>/dev/null || echo "<the public repository's URL>")"
  fi
  cat <<NEXT

$DEST holds the public history plus one new commit by $AUTHOR_NAME. See what it changes:
  git -C "$DEST" show --stat main
then, when you are ready to publish:
  git -C "$DEST" remote add origin "$PUSH_URL"
  git -C "$DEST" push -u origin main
NEXT
fi
