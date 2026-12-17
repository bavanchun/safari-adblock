#!/usr/bin/env bash
# Downloads EasyList and EasyPrivacy into lists/.
#
#   scripts/fetch-lists.sh         download; replace lists/ only if every file matches
#                                  lists/SHA256SUMS (the pinned snapshot), else exit 1
#   scripts/fetch-lists.sh --pin   download, replace lists/ and record a new snapshot
#
# EasyList only serves its latest version, so a fresh clone usually has to --pin, and its
# numbers will differ from measurements recorded against an older snapshot.
set -euo pipefail

usage() { echo "usage: $0 [--pin]" >&2; exit 2; }
pin=false
case "${1:-}" in
  "") ;;
  --pin) pin=true ;;
  *) usage ;;
esac
[[ $# -le 1 ]] || usage

root="$(cd "$(dirname "$0")/.." && pwd)"
lists_dir="$root/lists"
sums_file="$lists_dir/SHA256SUMS"

# name|url|minimum line count (guards against truncated downloads)
sources=(
  "easylist.txt|https://easylist.to/easylist/easylist.txt|30000"
  "easyprivacy.txt|https://easylist.to/easylist/easyprivacy.txt|10000"
)

mkdir -p "$lists_dir"
staging="$(mktemp -d "$lists_dir/.staging.XXXXXX")"
trap 'rm -rf "$staging"' EXIT

# Download and check every list before touching lists/, so a failure never leaves a mix of
# old and new files.
for entry in "${sources[@]}"; do
  IFS='|' read -r name url min_lines <<<"$entry"
  # No --retry: curl 8.14 exits 0 on an HTTP 404 when --retry is set.
  curl --proto '=https' --proto-redir '=https' --tlsv1.2 -fsSL \
    --connect-timeout 15 --max-time 300 --max-filesize 20M \
    -o "$staging/$name" "$url"

  if ! head -n 1 "$staging/$name" | grep -q '^\[Adblock Plus'; then
    echo "error: $name does not start with an [Adblock Plus] header" >&2
    exit 1
  fi
  lines="$(wc -l <"$staging/$name" | tr -d ' ')"
  if ((lines < min_lines)); then
    echo "error: $name has $lines lines, expected at least $min_lines (truncated?)" >&2
    exit 1
  fi
  echo "$name: $lines lines, sha256 $(shasum -a 256 "$staging/$name" | cut -d' ' -f1)"
done

if ! $pin; then
  if [[ ! -f "$sums_file" ]]; then
    echo "error: no lists/SHA256SUMS; run with --pin to record a snapshot" >&2
    exit 1
  fi
  if ! (cd "$staging" && shasum -a 256 -c "$sums_file" --quiet); then
    echo "error: upstream lists differ from the pinned snapshot; lists/ left unchanged." >&2
    echo "       run with --pin to adopt the new snapshot (and re-measure)." >&2
    exit 1
  fi
fi

for entry in "${sources[@]}"; do
  IFS='|' read -r name _ <<<"$entry"
  chmod 644 "$staging/$name"
  mv "$staging/$name" "$lists_dir/$name"
done

if $pin; then
  (cd "$lists_dir" && shasum -a 256 easylist.txt easyprivacy.txt >SHA256SUMS)
  echo "pinned snapshot in lists/SHA256SUMS, fetched $(date -u +%Y-%m-%dT%H:%M:%SZ)"
else
  echo "lists match the pinned snapshot"
fi
