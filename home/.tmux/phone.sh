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

borrowed() {
  tmux show -t "=$session:" -qv @phone-borrowed 2>/dev/null || true
}

# The pane the phone works in: the borrowed one, or the list while there is none
content_pane() {
  local pane

  read -r pane _ <<<"$(borrowed)"
  if [[ -n "${pane:-}" ]] && tmux has-session -t "$pane" 2>/dev/null; then
    echo "$pane"
  else
    home_pane
  fi
}

# The agents sidebar next to the content pane, if one is open there
sidebar_pane() {
  local content

  content="$(content_pane)"
  if [[ -n "$content" ]]; then
    tmux list-panes -t "$content" -F '#{pane_id} #{m:*scripts/sidebar*,#{pane_start_command}}' | awk '$2 == 1 { print $1; exit }'
  fi
}

phone_client() {
  tmux list-clients -t "=$session" -F '#{client_name}' 2>/dev/null | head -1
}

# Columns the sidebar takes with its border, the window is that much wider than the phone when it is open
side_width() {
  local w

  w="$(tmux show -gqv @agents-sidebar-width)"
  echo $((${w:-32} + 1))
}

# The window is wider than the phone while the sidebar is open, and the client shows the side that has
# the focus. The pan is set by hand from the left edge, tmux would follow the cursor and stop halfway
pan() {
  local client side

  client="$(phone_client)"
  if [[ -z "$client" ]]; then
    return 0
  fi

  side="$(sidebar_pane)"
  tmux refresh-client -t "$client" -L 500
  # Nothing to pan when both sides fit the screen, as on a phone held sideways
  if [[ -n "$side" && "$(tmux display -p -c "$client" -t "$side" '#{pane_active} #{?#{e|>|:#{window_width},#{client_width}},wide,fits}')" == "0 wide" ]]; then
    tmux refresh-client -t "$client" -R "$(side_width)"
  fi
}

# Run on attach, on rotation and when the sidebar opens or closes. ignore-size stops tmux sizing these windows
size() {
  local cw ch content view side id min

  read -r cw ch < <(tmux list-clients -t "=$session" -F '#{client_width} #{client_height}' 2>/dev/null) || return 0
  content="$(content_pane)"
  if [[ -z "$content" ]]; then
    return 0
  fi

  view="$(tmux display -p -t "$content" '#{window_id}')"
  side="$(sidebar_pane)"
  min="$(tmux show -gqv @phone-pane-min)"
  for id in $(tmux list-windows -t "=$session" -F '#{window_id}'); do
    tmux set -w -t "$id" pane-border-status off
    # The content pane keeps the phone's whole width, so the sidebar's columns are added to the window,
    # unless the screen has room for the sidebar and a pane of @phone-pane-min columns side by side
    if [[ "$id" == "$view" && -n "$side" ]] && ((cw - $(side_width) < ${min:-60})); then
      tmux resize-window -t "$id" -x "$((cw + $(side_width)))" -y "$((ch - 1))"
      tmux resize-pane -t "$side" -x "$(($(side_width) - 1))"
    else
      tmux resize-window -t "$id" -x "$cw" -y "$((ch - 1))"
      if [[ "$id" == "$view" && -n "$side" ]]; then
        tmux resize-pane -t "$side" -x "$(($(side_width) - 1))"
      fi
    fi
  done

  pan
}

open_sidebar() {
  local sidebar="$HOME/.tmux/plugins/tmux-agents/scripts/sidebar"

  if [[ -x "$sidebar" && -z "$(sidebar_pane)" ]]; then
    "$sidebar" toggle "$(tmux display -p -t "$(content_pane)" '#{window_id}')"
  fi
}

attach() {
  local home side

  if tmux has-session -t "=$session" 2>/dev/null; then
    back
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

  # The sidebar is the phone's way around, so it is open from the start with the focus. One left from an
  # earlier attach still runs the plugin's code of that day, so it is closed and opened again
  for side in $(tmux list-panes -s -t "=$session" -F '#{pane_id} #{m:*scripts/sidebar*,#{pane_start_command}}' | awk '$2 == 1 { print $1 }'); do
    tmux kill-pane -t "$side"
  done

  open_sidebar
  side="$(sidebar_pane)"
  if [[ -n "$side" ]]; then
    tmux select-pane -t "$side"
  fi

  # A tap on a zone of the status line runs tap, see MouseDown1Status in tmux.conf
  # A title comes from whatever runs in the pane, and tmux reads #[...] in it as a style, a tap zone included
  tmux set -t "=$session:" 'status-format[0]' ' #{?@phone-borrowed,#[range=user|back]‹ list#[norange]  ,}#[bold]#{=26:#{s/[#]//:pane_title}}#[nobold]#[align=right]#[range=user|side] ⇄ #{?@agent_sidebar,pane,sidebar} #[norange]'
  # No tab on the Mac, a wide client that goes there is sent back
  tmux set -t "=$session:" @tab 0
  # ignore-size keeps a Mac window at its size for the moment a sidebar row takes the phone to its session
  exec tmux attach-session -f ignore-size -t "=$session" \; run-shell -b "'$0' size"
}

# Every pane but the sidebar and the ones of this script: agent state, task or command, folder, session:window
rows() {
  local mark label skip

  mark='#{?#{==:#{@agent_state},blocked},!,#{?#{==:#{@agent_state},asking},?,#{?#{==:#{@agent_state},waiting},●,#{?#{==:#{@agent_state},working},⠿,#{?@agent_state,○, }}}}}'
  label='#{?@agent_state,#{pane_title},#{?@ssh_host,#{@ssh_host},#{pane_current_command}}}'
  skip='#{||:#{@agent_sidebar},#{||:#{@phone_home},#{@phone_placeholder}}}'
  tmux list-panes -a -F "#{?$skip,,#{pane_id}	$mark #{p22:#{=22:$label}} #{p12:#{=12:#{b:pane_current_path}}} #{session_name}:#{window_index}}" | awk 'NF'
}

# The home pane: the list, asleep in a window of its own while a pane is on the phone
home() {
  local row

  tmux set -p -t "$TMUX_PANE" @phone_home 1
  printf '\033]2;panes\033\\'
  while true; do
    if [[ -n "$(borrowed)" ]]; then
      tmux wait-for phone-home
      continue
    fi

    row="$(rows | fzf --delimiter '\t' --with-nth 2 --reverse --no-sort --info hidden --prompt '  ' \
      --bind 'left-click:accept')" || continue
    # A failed borrow must not end this pane, the session would end with it
    borrow "${row%%$'\t'*}" || true
  done
}

# swap-pane trades two panes, so it runs twice: the pane trades with a placeholder in a new window,
# which puts the placeholder on the Mac, then with the list, which parks the list in that window
borrow() {
  local pane=$1 holder home

  back
  home="$(home_pane)"
  if [[ -z "$home" || "$pane" == "$home" ]] || ! tmux has-session -t "$pane" 2>/dev/null; then
    return 1
  fi

  holder="$(tmux new-window -d -t "=$session:" -n parked -P -F '#{pane_id}' "'$0' placeholder")"
  # The parked window gets the phone's size before the pane arrives, so its program is resized once
  size
  tmux set -t "=$session:" @phone-borrowed "$pane $holder"
  tmux swap-pane -d -Z -s "$pane" -t "$holder" \; swap-pane -d -s "$pane" -t "$home" \; select-pane -t "$pane"
  pan
}

back() {
  local pane holder home active side

  read -r pane holder <<<"$(borrowed)"
  if [[ -z "${pane:-}" ]]; then
    return 0
  fi

  tmux set -t "=$session:" -u @phone-borrowed
  home="$(home_pane)"
  if tmux has-session -t "$pane" 2>/dev/null && tmux has-session -t "$holder" 2>/dev/null; then
    active="$(tmux display -p -t "$holder" '#{pane_active}')"
    if [[ -n "$home" ]]; then
      tmux swap-pane -d -s "$home" -t "$pane"
    fi

    tmux swap-pane -d -Z -s "$pane" -t "$holder"
    if [[ "$active" == 1 ]]; then
      tmux select-pane -t "$pane"
    fi
  elif [[ -n "$home" ]]; then
    # The pane's program ended on the phone, so the list is still parked. It goes back beside the sidebar
    side="$(tmux list-panes -s -t "=$session" -F '#{pane_id} #{m:*scripts/sidebar*,#{pane_start_command}}' | awk '$2 == 1 { print $1; exit }')"
    if [[ -n "$side" ]]; then
      tmux join-pane -h -s "$home" -t "$side"
    else
      tmux select-window -t "$home"
      open_sidebar
    fi
  fi

  if [[ -n "$home" ]]; then
    tmux select-pane -t "$home"
  fi

  size
  # The home pane wakes to its place in the window, and one command still signals when the holder runs this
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

# Run by a hook: a phone that a sidebar row took to another session comes back with the pane it went to,
# and a client too big to be a phone goes back to the session it came from, this one has no tabs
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
        tmux switch-client -c "$name" -t "$(content_pane)"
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

# Run by hooks: the pane goes back when the phone detaches or its program ends, and the window is
# sized again, since the sidebar may have opened or closed
tidy() {
  local pane

  if ! tmux has-session -t "=$session" 2>/dev/null; then
    return 0
  fi

  read -r pane _ <<<"$(borrowed)"
  if [[ -n "${pane:-}" ]]; then
    if ! tmux has-session -t "$pane" 2>/dev/null || [[ "$(tmux display -p -t "=$session:" '#{session_attached}')" == 0 ]]; then
      back
      return 0
    fi
  fi

  size
}

# A tap on the status line: back sends the pane home, anything else gives the focus to the other side
tap() {
  local side

  if [[ "${1:-}" == back ]]; then
    back
    return 0
  fi

  side="$(sidebar_pane)"
  if [[ -n "$side" && "$(tmux display -p -t "$side" '#{pane_active}')" != 1 ]]; then
    tmux select-pane -t "$side"
  else
    tmux select-pane -t "$(content_pane)"
  fi

  pan
}

case "${1:-}" in
  sized) sized ;;
  attach) attach ;;
  home) home ;;
  placeholder) placeholder ;;
  back) back ;;
  tidy) tidy ;;
  guard) guard ;;
  size) size ;;
  focus) pan ;;
  tap) tap "${2:-}" ;;
  # The sidebar has just opened in the phone's window, so the window grows and the view goes to it
  opened)
    side="$(sidebar_pane)"
    if [[ -n "$side" ]]; then
      tmux select-pane -t "$side"
    fi

    size
    ;;
  *)
    echo "usage: phone.sh sized|attach|back|tap [back]|size|tidy|guard|focus|opened" >&2
    exit 2
    ;;
esac
