#!/bin/bash
# Start a Claude Code agent in the Agents app (no focus change).
# Usage: launch-agent.sh <name> <cwd> <prompt-file> [extra claude args...]
# The prompt is read from a file and stored as a JSON string; it is never passed through a shell.
set -euo pipefail
[ $# -ge 3 ] || { echo "usage: $0 <name> <cwd> <prompt-file> [extra claude args...]" >&2; exit 2; }
name=$1; cwd=$2; pf=$3; shift 3
[ -d "$cwd" ] || { echo "no such folder: $cwd" >&2; exit 1; }
[ -f "$pf" ] || { echo "no such prompt file: $pf" >&2; exit 1; }
cwd=$(cd "$cwd" && pwd)
dir="$HOME/Library/Application Support/Agents/requests"
mkdir -p "$dir"
tmp="$dir/.$$-$RANDOM.tmp"
plutil -create xml1 "$tmp"
plutil -insert name -string "$name" "$tmp"
plutil -insert cwd -string "$cwd" "$tmp"
plutil -insert prompt -string "$(cat "$pf")" "$tmp"
plutil -insert args -array "$tmp"
for a in "$@"; do plutil -insert args -string "$a" -append "$tmp"; done
plutil -convert json "$tmp"
out="$dir/$(date +%s)-$$-$RANDOM.json"
mv "$tmp" "$out"
open -g -a Agents
echo "$out"
