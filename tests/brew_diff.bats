#!/usr/bin/env bats

# A brew that answers from fixed lists, so the test never reads the real machine
setup() {
  WORK="$(mktemp -d)"
  mkdir -p "$WORK/bin"
  cat > "$WORK/bin/brew" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  "list --formula") printf '%s\n' ripgrep openssl@3 jq libidn2 orch ;;
  "leaves --installed-on-request") printf '%s\n' ripgrep openssl@3 jq gabrielkoerich/tap/orch ;;
  "outdated --formula --quiet") printf '%s\n' ripgrep gabrielkoerich/tap/orch ;;
  "list --cask") printf '%s\n' alfred openwhispr ;;
  "outdated --cask --quiet") printf '%s\n' alfred ;;
  "tap") printf '%s\n' homebrew/core gabrielkoerich/tap incoai/tap ;;
  # The alias openssl resolves to the installed openssl@3
  "list --versions openssl") echo "openssl@3 3.5.0" ;;
  "list --versions "*) exit 1 ;;
  *) echo "unexpected brew $*" >&2; exit 64 ;;
esac
EOF
  chmod +x "$WORK/bin/brew"
  SCRIPT="$BATS_TEST_DIRNAME/../bin/brew-diff"
  # Without mas on PATH the App Store section is skipped
  PATH="$WORK/bin:/usr/bin:/bin"
}

teardown() {
  /bin/rm -rf "$WORK"
}

# The lines after a heading, up to the next blank line
section() {
  printf '%s\n' "$output" | awk -v heading="$1" '$0 ~ "^" heading " \\(" {on=1; next} on && /^$/ {exit} on {print}'
}

@test "brew-diff parses" {
  run bash -n "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "missing, extra and outdated are told apart, and drift exits 1" {
  cat > "$WORK/Brewfile" <<'EOF'
tap "gabrielkoerich/tap"
tap "steipete/tap"
brew "ripgrep" # search
brew "openssl" # an alias
brew "gabrielkoerich/tap/orch"
brew "imagemagick"
cask "alfred"
cask "discord"
EOF
  run "$SCRIPT" "$WORK/Brewfile"
  [ "$status" -eq 1 ]

  [ "$(section 'missing formulae')" = "  imagemagick" ]
  [ "$(section 'extra formulae')" = "  jq" ]
  [ "$(section 'outdated formulae')" = "  orch, ripgrep" ]
  [ "$(section 'missing casks')" = "  discord" ]
  [ "$(section 'extra casks')" = "  openwhispr" ]
  [ "$(section 'outdated casks')" = "  alfred" ]
  [ "$(section 'missing taps')" = "  steipete/tap" ]
  [ "$(section 'extra taps')" = "  incoai/tap" ]
  [[ "$output" == *"mas is not installed"* ]]
}

@test "an outdated package alone is not drift" {
  cat > "$WORK/Brewfile" <<'EOF'
tap "gabrielkoerich/tap"
tap "incoai/tap"
brew "ripgrep"
brew "openssl"
brew "jq"
brew "gabrielkoerich/tap/orch"
cask "alfred"
cask "openwhispr"
EOF
  run "$SCRIPT" "$WORK/Brewfile"
  [ "$status" -eq 0 ]
  [ "$(section 'missing formulae')" = "  none" ]
  [ "$(section 'extra formulae')" = "  none" ]
  [ "$(section 'outdated formulae')" = "  orch, ripgrep" ]
  [[ "$output" == *"ok: the Brewfile and this machine list the same packages"* ]]
}

@test "a missing Brewfile is an error" {
  run "$SCRIPT" "$WORK/nope"
  [ "$status" -eq 2 ]
}
