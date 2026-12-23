#!/bin/zsh
# Start DeckBar in the background (terminal stays free).
cd "$(dirname "$0")"
pkill -x deckbar 2>/dev/null
nohup ./deckbar "$@" >/dev/null 2>&1 &
disown
echo "DeckBar started. Stop it with ./stop.sh (or tap the X on the right of the bar)."
