#!/usr/bin/env bash
# Replay a capture made by history-capture.sh after a server restart.
#
# Usage: history-replay.sh CAPTURE_DIR [SESSION]
#
# The session defaults to $REX_SESSION, then the first session on the server.
# One tab is created per captured block, in the background. Shell blocks replay
# their .vt stream (scrollback and colors); TUI blocks replay their text
# snapshot. No running program is restarted.
set -euo pipefail

REX=${REX_BIN:-rex}
command -v "$REX" >/dev/null 2>&1 || { echo "rex not found" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "jq not found" >&2; exit 1; }

dir=${1:-}
if [ -z "$dir" ] || [ ! -f "$dir/manifest.tsv" ]; then
  echo "usage: $0 CAPTURE_DIR [SESSION]" >&2
  exit 2
fi

session=${2:-${REX_SESSION:-}}
if [ -z "$session" ]; then
  session=$("$REX" ls --json | jq -r '.sessions[0].session_id // empty')
fi
if [ -z "$session" ]; then
  echo "no session to replay into; pass SESSION" >&2
  exit 2
fi

count=0
failed=0
while IFS=$'\t' read -r idx window block label title proc cwd screen text html vt; do
  [ "$idx" = index ] && continue

  file=
  kind=
  if [ "$vt" != - ] && [ -f "$dir/$vt" ]; then
    file="$dir/$vt"
    kind=VT
  elif [ "$text" != - ] && [ -f "$dir/$text" ]; then
    file="$dir/$text"
    kind=text
  else
    continue
  fi

  name="replay: ${title}"
  if [ "$name" = "replay: -" ]; then
    if [ "$proc" != - ]; then
      name="replay: ${proc}"
    else
      name="replay: ${label}"
    fi
  fi
  [ "$window" != - ] && name="$name [$window]"
  name=${name//$'\t'/ }
  name=${name//$'\r'/ }
  name=${name//$'\n'/ }
  name=${name:0:100}

  if reply=$("$REX" window new -s "$session" --keep-open --focus=false --json \
    "$name" -- cat "$file" 2>/dev/null); then
    block_id=$(printf '%s' "$reply" | jq -r '.block_ids[0] // empty')
    count=$((count + 1))
    printf '%s\t%s\t%s\n' "$kind" "$name" "$block_id"
  else
    failed=$((failed + 1))
    printf 'failed: %s\n' "$name" >&2
  fi
done < "$dir/manifest.tsv"

echo "replayed $count tab(s), failed $failed" >&2
