#!/usr/bin/env bash
# Downloads EasyList and EasyPrivacy into lists/ atomically and checks them
# against lists/SHA256SUMS. Pass --pin to record the downloaded snapshot instead.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
lists_dir="$root/lists"
pin=false
[[ "${1:-}" == "--pin" ]] && pin=true

# name|url|minimum line count (guards against truncated downloads)
sources=(
  "easylist.txt|https://easylist.to/easylist/easylist.txt|30000"
  "easyprivacy.txt|https://easylist.to/easylist/easyprivacy.txt|10000"
)

mkdir -p "$lists_dir"
for entry in "${sources[@]}"; do
  IFS='|' read -r name url min_lines <<<"$entry"
  tmp="$(mktemp "$lists_dir/.${name}.XXXXXX")"
  trap 'rm -f "$tmp"' EXIT

  # No --retry: curl 8.14 exits 0 on an HTTP 404 when --retry is set.
  curl --proto '=https' --proto-redir '=https' --tlsv1.2 -fsSL \
    --max-filesize 20M -o "$tmp" "$url"

  if ! head -n 1 "$tmp" | grep -q '^\[Adblock Plus'; then
    echo "error: $name does not start with an [Adblock Plus] header" >&2
    exit 1
  fi
  lines="$(wc -l <"$tmp" | tr -d ' ')"
  if ((lines < min_lines)); then
    echo "error: $name has $lines lines, expected at least $min_lines (truncated?)" >&2
    exit 1
  fi

  chmod 644 "$tmp"
  mv "$tmp" "$lists_dir/$name"
  trap - EXIT
  echo "$name: $lines lines, sha256 $(shasum -a 256 "$lists_dir/$name" | cut -d' ' -f1), fetched $(date -u +%Y-%m-%dT%H:%M:%SZ)"
done

cd "$lists_dir"
if $pin; then
  shasum -a 256 easylist.txt easyprivacy.txt >SHA256SUMS
  echo "pinned snapshot in lists/SHA256SUMS"
elif [[ -f SHA256SUMS ]]; then
  if shasum -a 256 -c SHA256SUMS --quiet; then
    echo "lists match the pinned snapshot"
  else
    echo "warning: lists differ from lists/SHA256SUMS; run with --pin to record a new snapshot" >&2
  fi
fi
