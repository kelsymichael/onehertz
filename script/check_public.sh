#!/usr/bin/env bash
# Looks for private or personal data in a folder before it goes public. Reads only.
#
#   script/check_public.sh <folder>             every file in the folder, except .git
#   script/check_public.sh <folder> --history   also every commit, author and message
#                                               in the folder's git history
#
# The patterns here are generic on purpose, so this public file names nobody. Your own
# names, handles, machine names and private project names go in .local/private-words
# (git-ignored; one per line, matched without case), or in the file named by
# ONEHERTZ_PRIVATE_WORDS_FILE. Strings that look personal but are meant to be public,
# like the bundle id on your own domain, go in script/public-allow.txt.
#
# Exits 1 and lists every hit when anything is found, 0 when the folder is clean.
set -euo pipefail
set -o noclobber
export LC_ALL=C

usage() { echo "usage: $0 <folder> [--history]" >&2; exit 2; }
[[ $# -ge 1 && $# -le 2 ]] || usage
TARGET="$1"
HISTORY="${2:-}"
[[ -z "$HISTORY" || "$HISTORY" == "--history" ]] || usage
[[ -d "$TARGET" ]] || { echo "$TARGET is not a folder" >&2; exit 2; }

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ALLOW="$ROOT_DIR/script/public-allow.txt"
WORDS="${ONEHERTZ_PRIVATE_WORDS_FILE:-$ROOT_DIR/.local/private-words}"

# name|extended regular expression
PATTERNS=(
  'email address|[A-Za-z0-9][A-Za-z0-9._%+-]*@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}'
  'home folder path|/(Users|home)/[A-Za-z0-9._-]+'
  'temporary folder that names a user or session|/(private/)?var/folders/[A-Za-z0-9_+-]{2}/[A-Za-z0-9_+-]+|/private/tmp/claude-[0-9]+'
  'private key|-----BEGIN [A-Z ]*PRIVATE KEY-----'
  'access token|(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-ant-[A-Za-z0-9_-]{10,}|sk-[A-Za-z0-9]{32,}|AKIA[0-9A-Z]{16}|xox[abprs]-[A-Za-z0-9-]{10,}|AIza[0-9A-Za-z_-]{35}'
  'signing identity|(Apple Development|Apple Distribution|Developer ID Application|Developer ID Installer|Mac Developer|3rd Party Mac Developer [A-Za-z]+): [^"<$)]+\([A-Z0-9]{10}\)'
  'Apple team id|(TeamIdentifier|[Tt]eam[ _-]?[Ii][Dd]|DEVELOPMENT_TEAM)["=: ]+[A-Z0-9]{10}'
  'local host name|[A-Za-z0-9-]+\.local([^A-Za-z0-9/_-]|$)'
  'private network address|(^|[^0-9.])(10|192\.168|172\.(1[6-9]|2[0-9]|3[01]))\.[0-9]{1,3}\.[0-9]{1,3}([^0-9.]|$)'
)

# Intended-public strings are masked before matching, so a line can still be caught for
# anything else it holds.
MASK=(-e 's~^~~')
if [[ -f "$ALLOW" ]]; then
  while IFS= read -r allowed; do
    [[ -z "$allowed" || "$allowed" == \#* ]] && continue
    MASK+=(-e "s~$allowed~(allowed)~g")
  done < "$ALLOW"
fi

PRIVATE_WORDS=()
if [[ -f "$WORDS" ]]; then
  while IFS= read -r word; do
    [[ -z "$word" || "$word" == \#* ]] && continue
    PRIVATE_WORDS+=("$word")
  done < "$WORDS"
else
  echo "note: no private words file at $WORDS, so only generic patterns are checked." >&2
fi

HITS=0
report() { # where, what, text
  HITS=$((HITS + 1))
  printf '%s\t%s\t%s\n' "$1" "$2" "$(printf '%s' "$3" | cut -c1-160)"
}

# Reads a stream on stdin, masks allowed strings, and reports each hit as <where>:<line>.
scan_stream() {
  local where="$1" masked line text spec name regex word
  masked="$(sed -E "${MASK[@]}" | tr -d '\000')"
  for spec in "${PATTERNS[@]}"; do
    name="${spec%%|*}"
    regex="${spec#*|}"
    while IFS= read -r line; do
      [[ -z "$line" ]] && continue
      report "$where:${line%%:*}" "$name" "${line#*:}"
    done < <(printf '%s\n' "$masked" | grep -n -o -E -e "$regex" || true)
  done
  if [[ ${#PRIVATE_WORDS[@]} -gt 0 ]]; then
    for word in "${PRIVATE_WORDS[@]}"; do
      while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        report "$where:${line%%:*}" "private word" "${line#*:}"
      done < <(printf '%s\n' "$masked" | grep -n -i -F -e "$word" || true)
    done
  fi
}

while IFS= read -r -d '' file; do
  relative="${file#"$TARGET"/}"
  # The allow list is this check's own configuration: its regexes spell the strings it allows.
  [[ "$relative" == "script/public-allow.txt" ]] && continue
  scan_stream "$relative" < "$file"
done < <(find "$TARGET" -path "$TARGET/.git" -prune -o -type f -print0 | sort -z)

if [[ "$HISTORY" == "--history" ]]; then
  if ! git -C "$TARGET" rev-parse --git-dir >/dev/null 2>&1; then
    echo "$TARGET has no git history to check" >&2
    exit 2
  fi
  # Read through < <(...), not a pipe: a pipe would count the hits in a subshell and lose them.
  # Every commit's author, committer and message:
  scan_stream "git history (line of git log)" < <(git -C "$TARGET" log --all --no-color \
    --format='commit %H%nauthor %an <%ae> %ad%ncommitter %cn <%ce> %cd%n%n%B')
  # and every change, except to the allow list, whose regexes spell what they allow:
  scan_stream "git history (line of git log -p)" < <(git -C "$TARGET" log --all --no-color -p \
    --format='commit %H' -- . ':(exclude)script/public-allow.txt')
  # Dates: a time zone other than UTC says where the author lives.
  while IFS= read -r line; do
    report "git history" "time zone in a commit date" "$line"
  done < <(git -C "$TARGET" log --all --format='%h %ad %cd' --date=iso | grep -v -E ' \+0000 .* \+0000$' || true)
fi

if [[ $HITS -gt 0 ]]; then
  echo "$HITS possible private or personal items in $TARGET (where, what, text above)." >&2
  exit 1
fi
echo "No private or personal data found in $TARGET."
