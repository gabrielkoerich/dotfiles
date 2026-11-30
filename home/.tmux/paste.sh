#!/usr/bin/env bash
# Cmd+V from Ghostty. Text is pasted, bracketed when the program asked for it. A clipboard with no text holds an
# image, and Claude Code reads one only on Ctrl+V, so that is what the pane gets: paste.sh <pane>
set -u
pane=${1:?usage: paste.sh <pane>}

if [[ $(pbpaste | head -c 1 | wc -c) -gt 0 ]]; then
  pbpaste | tmux load-buffer -b cmd-v - && tmux paste-buffer -p -d -b cmd-v -t "$pane"
else
  tmux send-keys -t "$pane" C-v
fi
