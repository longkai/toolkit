#!/usr/bin/env bash
# Capture every block in a Rex session before a server restart.
#
# Usage: history-capture.sh [SESSION]
#
# The session defaults to $REX_SESSION, then the first session on the server.
# Output goes to ${REX_HISTORY_DIR:-$XDG_STATE_HOME/rex/history}/<timestamp>.
#
# Every block gets plain text and HTML. Blocks on the primary screen also get a
# .vt stream; catting that stream in a new terminal restores scrollback and
# colors. Blocks on the alternate screen (vim, htop, Claude Code) get no .vt.
set -euo pipefail

REX=${REX_BIN:-rex}
command -v "$REX" >/dev/null 2>&1 || { echo "rex not found" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "jq not found" >&2; exit 1; }

session=${1:-${REX_SESSION:-}}
if [ -z "$session" ]; then
  session=$("$REX" ls --json | jq -r '.sessions[0].session_id // empty')
fi
if [ -z "$session" ]; then
  echo "usage: $0 [SESSION]" >&2
  exit 2
fi

base=${REX_HISTORY_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/rex/history}
stamp=$(date +%Y%m%d-%H%M%S)
out="$base/$stamp"
mkdir -p "$out"

"$REX" session inspect "$session" --json > "$out/session.json"

manifest="$out/manifest.tsv"
printf 'index\twindow\tblock\tlabel\ttitle\tprocess\tcwd\tscreen\ttext\thtml\tvt\n' > "$manifest"

clean() {
  local s=${1:-}
  s=${s//$'\t'/ }
  s=${s//$'\r'/ }
  s=${s//$'\n'/ }
  if [ -n "$s" ]; then printf '%s' "$s"; else printf '%s' '-'; fi
}

declare -A win_labels=()
while IFS=$'\t' read -r wid wlabel; do
  win_labels["$wid"]=$wlabel
done < <("$REX" window ls -s "$session" --json | jq -r '.windows[] | [.window_id, .label] | @tsv')

i=0
while IFS=$'\t' read -r bid blabel bwin; do
  i=$((i + 1))
  prefix=$(printf '%03d-%s' "$i" "${bid##*:}")
  wlabel=${win_labels[$bwin]:-}

  title=$("$REX" api call -s "$session" com.superlogical.terminal.title \
    "{\"block_id\":\"$bid\"}" 2>/dev/null | jq -r '.title // empty' || true)
  pwd=$("$REX" api call -s "$session" com.superlogical.terminal.pwd \
    "{\"block_id\":\"$bid\"}" 2>/dev/null | jq -r '.pwd // empty' || true)
  proc=$("$REX" api call -s "$session" com.superlogical.terminal.process \
    "{\"block_id\":\"$bid\"}" 2>/dev/null |
    jq -r '.foreground | if . then (.script // .argv0 // .name) else empty end' || true)
  screen=$("$REX" api call -s "$session" com.superlogical.terminal.modes \
    "{\"block_id\":\"$bid\"}" 2>/dev/null | jq -r '.screen // empty' || true)
  [ -n "$screen" ] || screen=unknown

  text=-
  html=-
  vt=-
  if "$REX" capture -s "$session" -b "$bid" --trim --unwrap \
    > "$out/$prefix.txt" 2>/dev/null; then
    text="$prefix.txt"
  fi
  if "$REX" capture -s "$session" -b "$bid" --format html \
    > "$out/$prefix.html" 2>/dev/null; then
    html="$prefix.html"
  fi
  if [ "$screen" = primary ] &&
    "$REX" capture -s "$session" -b "$bid" --format vt \
      > "$out/$prefix.vt" 2>/dev/null; then
    vt="$prefix.vt"
  fi

  printf '%d\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$i" "$(clean "$wlabel")" "$bid" "$(clean "$blabel")" "$(clean "$title")" \
    "$(clean "$proc")" "$(clean "$pwd")" "$screen" "$text" "$html" "$vt" >> "$manifest"
done < <("$REX" block ls -s "$session" --json |
  jq -r '.blocks[] | [.block_id, .label, .window_id] | @tsv')

cat > "$out/README.txt" <<EOF
Rex history capture: $stamp
Session: $session

Replay after restart:
  $(dirname "$0")/history-replay.sh "$out"

Files:
  *.txt   plain text snapshot (all blocks)
  *.html  color snapshot (all blocks)
  *.vt    full VT replay stream (primary screen only; safe to cat)

TUI blocks use the alternate screen and have no .vt file. Use the .html
snapshot, or the program's own resume (for Claude Code, claude --resume).
Running programs and interactive state are not restored.
EOF

echo "$out"
