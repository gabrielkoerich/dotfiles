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

home_pane() {
  tmux list-panes -s -t "=$session" -F '#{pane_id} #{@phone_home}' 2>/dev/null | awk '$2 == 1 { print $1; exit }'
}

close_sidebars() {
  local id

  for id in $(tmux list-panes -s -t "=$session" -F '#{pane_id} #{@agent_sidebar}' 2>/dev/null | awk '$2 == 1 { print $1 }'); do
    tmux kill-pane -t "$id"
  done
}

attach() {
  local home

  if tmux has-session -t "=$session" 2>/dev/null; then
    back
    close_sidebars
    home="$(home_pane)"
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
  # No tab on the Mac, a wide client that goes there is sent back
  tmux set -t "=$session:" @tab 0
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

# The home pane: the list, asleep while a pane is on the phone
home() {
  local row

  tmux set -p -t "$TMUX_PANE" @phone_home 1
  printf '\033]2;panes\033\\'
  while true; do
    if [[ -n "$(tmux show -t "=$session:" -qv @phone-borrowed)" ]]; then
      # Seen only when a sidebar opens in this window and unzooms it
      printf '\033[2J\033[H\n  The pane list.\n  Tap the top bar\n  to go back.\n'
      tmux wait-for phone-home
      continue
    fi

    row="$(rows | fzf --delimiter '\t' --with-nth 2 --reverse --no-sort --info hidden --prompt '  ' \
      --bind 'left-click:accept')" || continue
    # A failed borrow must not end this pane, the session would end with it
    borrow "${row%%$'\t'*}" || true
  done
}

borrow() {
  local pane=$1 holder

  back
  close_sidebars
  holder="$(tmux split-window -d -t "$(home_pane)" -P -F '#{pane_id}' "'$0' placeholder")"
  tmux set -t "=$session:" @phone-borrowed "$pane $holder"
  # One command, so the pane's program is told its new size once, and if zooms only a window not yet zoomed
  tmux swap-pane -d -Z -s "$pane" -t "$holder" \; select-pane -t "$pane" \; if -F -t "$pane" '#{window_zoomed_flag}' '' "resize-pane -Z -t $pane"
}

# Run by hooks: two panes never share the phone's screen, a new sidebar gets all of it, then the active pane does
fit() {
  local side

  if [[ "${1:-}" == split ]]; then
    side="$(tmux list-panes -t "=$session:" -F '#{pane_id} #{m:*scripts/sidebar*,#{pane_start_command}}' 2>/dev/null | awk '$2 == 1 { print $1; exit }')"
    if [[ -n "$side" ]]; then
      tmux select-pane -t "$side"
    fi
  fi

  tmux if -F -t "=$session:" '#{||:#{window_zoomed_flag},#{==:#{window_panes},1}}' '' "resize-pane -Z -t =$session:" 2>/dev/null || true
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

# Run by a hook: a client too big to be a phone goes back to the session it came from, this one has no tabs.
# A phone that a sidebar row took to another session comes back, and the pane it went to comes with it
guard() {
  local w h name cw ch sess pane skip

  if ! tmux has-session -t "=$session" 2>/dev/null; then
    return 0
  fi

  w="$(tmux show -gqv @phone-width)"
  h="$(tmux show -gqv @phone-height)"
  tmux list-clients -F '#{client_name} #{client_session} #{client_width} #{client_height} #{pane_id} #{||:#{@agent_sidebar},#{@phone_placeholder}}' |
    while read -r name sess cw ch pane skip; do
      if [[ "$sess" != "$session" ]] && ((cw < ${w:-80} || ch < ${h:-25})); then
        tmux switch-client -c "$name" -t "=$session:"
        if [[ "$skip" != 1 ]]; then
          borrow "$pane" || true
        fi
      fi
    done

  tmux list-clients -t "=$session" -F '#{client_name} #{client_width} #{client_height}' 2>/dev/null |
    while read -r name cw ch; do
      if ((cw >= ${w:-80} && ch >= ${h:-25})); then
        tmux switch-client -c "$name" -l 2>/dev/null || tmux switch-client -c "$name" -n
        tmux display-message -c "$name" 'The phone session is for the phone, tmx opens it there'
      fi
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
  else
    # A sidebar closed in the phone's window leaves it unzoomed, the pane fills the screen again
    tmux if -F -t "$pane" '#{||:#{window_zoomed_flag},#{m:*1*,#{P:#{@agent_sidebar}}}}' '' "select-pane -t $pane ; resize-pane -Z -t $pane"
  fi
}

case "${1:-}" in
  sized) sized ;;
  attach) attach ;;
  home) home ;;
  placeholder) placeholder ;;
  back) back ;;
  tidy) tidy ;;
  guard) guard ;;
  fit) fit "${2:-}" ;;
  sync)
    guard
    fit
    ;;
  *)
    echo "usage: phone.sh sized|attach|back|tidy" >&2
    exit 2
    ;;
esac
