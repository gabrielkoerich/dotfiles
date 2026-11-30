#!/usr/bin/env bash

set -euo pipefail

# Phone mode: a window whose last used client is narrower than @phone-width shows its active
# pane zoomed, and goes back to the full layout when a wide client uses it again

limit="$(tmux show-option -gqv @phone-width)"
limit="${limit:-80}"

# Sorted by activity so the client used last wins, the rule window-size latest sizes the window by
narrow="$(tmux list-clients -F '#{client_activity} #{window_id} #{client_width}' | sort -n |
  awk -v limit="$limit" '{ w[$2] = ($3 < limit) } END { for (id in w) if (w[id]) print id }')"

tmux list-windows -a -F '#{window_id} #{window_zoomed_flag} #{window_panes} #{@phone-zoom}' |
  while read -r id zoomed panes mark; do
    if grep -qx "$id" <<<"$narrow"; then
      if [[ "$zoomed" == 0 && "$panes" -gt 1 ]]; then
        tmux resize-pane -Z -t "$id"
        tmux set-option -w -t "$id" @phone-zoom 1
      fi
    elif [[ "$mark" == 1 ]]; then
      # Only windows this script zoomed are unzoomed, a zoom made by hand stays
      if [[ "$zoomed" == 1 ]]; then
        tmux resize-pane -Z -t "$id"
      fi
      tmux set-option -wu -t "$id" @phone-zoom
    fi
  done
