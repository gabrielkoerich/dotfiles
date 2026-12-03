#!/usr/bin/env bash

set -euo pipefail

# Switches to the Nth session tab, counting only the sessions the status line shows, see @tab-visible

n="${1:?usage: tab.sh <n>}"
target="$(tmux list-sessions -f '#{E:@tab-visible}' -F '#{session_id}' | sort -k1.2n | sed -n "${n}p")"
if [[ -n "$target" ]]; then
  tmux switch-client -t "$target"
fi
