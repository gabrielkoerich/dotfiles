#!/usr/bin/env bash

set -euo pipefail

# Phone mode: the phone gets a session of its own, and a pane picked from its list is swapped in
# with a placeholder left in its place, so no window on the Mac changes size, layout or zoom

session=phone

# True when the terminal this runs in is under @phone-width columns or @phone-height rows
sized() {
  local rows cols w h

  read -r rows cols < <(stty size 2>/dev/null) || return 1
  w="$(tmux show -gqv @phone-width)"
  h="$(tmux show -gqv @phone-height)"
  ((cols < ${w:-80} || rows < ${h:-25}))
}

attach() {
  local home

  if tmux has-session -t "=$session" 2>/dev/null; then
    back
    home="$(tmux list-panes -s -t "=$session" -F '#{pane_id} #{@phone_home}' | awk '$2 == 1 { print $1; exit }')"
    # A fresh list each time, and a session tmux-resurrect restored has no home pane
    if [[ -n "$home" ]]; then
      tmux respawn-pane -k -t "$home" "'$0' home"
    else
      tmux new-window -t "=$session:" -n panes "'$0' home"
    fi
  else
    tmux new-session -d -s "$session" -n panes "'$0' home"
  fi

  # The status line is the way back, a tap on it runs back, see MouseDown1Status in tmux.conf
  tmux set -t "=$session:" 'status-format[0]' ' #{?#{e|>|:#{window_panes},1},‹ panes   #[bold]#{=36:pane_title},panes · tap one to open it}'
  tmux set -w -t "=$session:" pane-border-status off
  exec tmux attach-session -t "=$session"
}

# Every pane but the sidebar and the ones of this script: agent state, task or command, folder, session:window
rows() {
  local mark label skip

  mark='#{?#{==:#{@agent_state},blocked},!,#{?#{==:#{@agent_state},asking},?,#{?#{==:#{@agent_state},waiting},●,#{?#{==:#{@agent_state},working},⠿,#{?@agent_state,○, }}}}}'
  label='#{?@agent_state,#{pane_title},#{?@ssh_host,#{@ssh_host},#{pane_current_command}}}'
  skip='#{||:#{@agent_sidebar},#{||:#{@phone_home},#{@phone_placeholder}}}'
  tmux list-panes -a -F "#{?$skip,,#{pane_id}	$mark #{p22:#{=22:$label}} #{p12:#{=12:#{b:pane_current_path}}} #{session_name}:#{window_index}}" | awk 'NF'
}

# The home pane: the list while it is alone in its window, asleep while a pane is on the phone
home() {
  local row

  tmux set -p -t "$TMUX_PANE" @phone_home 1
  printf '\033]2;panes\033\\'
  while true; do
    if [[ "$(tmux display -p -t "$TMUX_PANE" '#{window_panes}')" -gt 1 ]]; then
      tmux wait-for phone-home
      continue
    fi

    row="$(rows | fzf --delimiter '\t' --with-nth 2 --reverse --no-sort --info hidden --prompt '  ' \
      --bind 'left-click:accept')" || continue
    borrow "${row%%$'\t'*}"
  done
}

borrow() {
  local pane=$1 holder

  back
  holder="$(tmux split-window -d -t "$TMUX_PANE" -P -F '#{pane_id}' "'$0' placeholder")"
  tmux set -t "=$session:" @phone-borrowed "$pane $holder"
  # One command, so the pane's program is told its new size once
  tmux swap-pane -d -Z -s "$pane" -t "$holder" \; select-pane -t "$pane" \; resize-pane -Z -t "$pane"
}

back() {
  local pane holder active

  read -r pane holder <<<"$(tmux show -t "=$session:" -qv @phone-borrowed 2>/dev/null)"
  if [[ -z "${pane:-}" ]]; then
    return 0
  fi

  tmux set -t "=$session:" -u @phone-borrowed
  if tmux has-session -t "$pane" 2>/dev/null && tmux has-session -t "$holder" 2>/dev/null; then
    active="$(tmux display -p -t "$holder" '#{pane_active}')"
    tmux swap-pane -d -Z -s "$holder" -t "$pane"
    if [[ "$active" == 1 ]]; then
      tmux select-pane -t "$pane"
    fi
  fi

  # The home pane wakes to a window it has alone, and one command still signals when the holder runs this
  tmux kill-pane -t "$holder" \; wait-for -S phone-home 2>/dev/null || tmux wait-for -S phone-home
}

# Holds a pane's place in its window on the Mac while the pane is on the phone
placeholder() {
  tmux set -p -t "$TMUX_PANE" @phone_placeholder 1
  printf '\e]2;on the phone\e\\\e[?25l\n  This pane is on the phone.\n  Enter brings it back.\n'
  while true; do
    read -rs
    back
  done
}

# Run by hooks: the pane goes back when the phone detaches or the pane's program ends
tidy() {
  local pane

  read -r pane _ <<<"$(tmux show -t "=$session:" -qv @phone-borrowed 2>/dev/null)"
  if [[ -z "${pane:-}" ]]; then
    return 0
  fi

  if ! tmux has-session -t "$pane" 2>/dev/null || [[ "$(tmux display -p -t "=$session:" '#{session_attached}')" == 0 ]]; then
    back
  fi
}

case "${1:-}" in
  sized) sized ;;
  attach) attach ;;
  home) home ;;
  placeholder) placeholder ;;
  back) back ;;
  tidy) tidy ;;
  *)
    echo "usage: phone.sh sized|attach|back|tidy" >&2
    exit 2
    ;;
esac
