set dotenv-load := true

# Show available Just targets.
_default:
    just --list

# Setup & Sync

# Run macos setup
[confirm("Setup Mac? This should be only done on a fresh install. (y/n)")]
[group('setup')]
setup:
    ./bin/macos

# Sync dotfiles to home directory
[confirm("This copies dotfiles into your home directory, files that are newer in ~ are kept. Continue? (y/n)")]
[group('setup')]
sync:
    #!/usr/bin/env bash
    # Decrypt into private/ and merge with --update, extracting into home/ would overwrite newer scripts in home/.bin
    # Machines without age or a key (e.g. a plain Linux box) just skip the private .bin merge
    if [ -f private.tar.age ] && command -v age >/dev/null 2>&1 \
        && { [ -n "${AGE_KEY_FILE:-}" ] || command -v passbox >/dev/null 2>&1; } \
        && ./bin/crypto/decrypt-dir private.tar.age private; then
        rsync private/.bin/ home/.bin/ --exclude ".DS_Store" -avh --no-perms --update;
    fi
    # --update keeps any file in ~ that is newer than the dotfiles copy, so a newer file is never overwritten by an older one
    rsync home/. ~ --exclude ".git/" --exclude ".DS_Store" --exclude ".keys" -avh --no-perms --update;
    # find, not git ls-files, so gitignored files are reported too
    newer="$(cd home && find . -type f -not -name .DS_Store -not -name .keys -not -path '*/.git/*' | sed 's#^\./##' | rsync -an --update --out-format='%n' --files-from=- ~/ . | sed '/\/$/d')"
    if [ -n "$newer" ]; then
        echo "Kept these files in ~ because they are newer than dotfiles (copy them back if the change should stay):"
        echo "$newer" | sed 's/^/  ~\//'
    fi
    rm -Rf private
    just _tmux || true
    exec $SHELL -l

# Install <target>, options: [brew, tmux, fonts, cask, agents, security, cron, pre-commit, touchid, tailnet-ssh]
[group('install')]
install target:
    just _{{ target }} || echo "Invalid install"

# Install Homebrew formulae from `Brewfile` (non-cask entries).
[confirm("Install brew dependencies? (y/n)")]
_brew:
    ./bin/install/brew

# Set a server up for remote agents over ssh: tmux, titles back to the Mac, a self-titling shell.
# The script travels as an argument, so the server keeps no copy: just tmux-host legion
[group('install')]
tmux-host host:
    ssh -t {{ host }} "bash -c $(printf %q "$(cat bin/install/tmux-host)")"

# Install TPM and tmux plugins declared in .tmux.conf.
_tmux:
    ./bin/install/tmux

# Install local fonts from the repository.
[confirm("Install fonts? (y/n)")]
_fonts:
    ./bin/install/fonts

# Install Homebrew cask applications from `Brewfile`.
[confirm("Install brew cask apps? (y/n)")]
_cask:
    ./bin/install/cask

# Link Codex and OpenCode AGENTS.md to ~/.claude/CLAUDE.md, and sync skills from the skills repos
[confirm("Link AGENTS.md and sync skills? (y/n)")]
_agents:
    ./bin/install/agents

# Run the repository security audit with default targets.
[confirm("Run security audit for install script? (y/n)")]
_security:
    ./bin/security-audit

# Install/update configured cron jobs.
[confirm("Install cron jobs? (y/n)")]
_cron:
    ./bin/install/cron

# Install pre-commit hooks locally
[confirm("Install pre-commit? (y/n)")]
_pre-commit:
    pre-commit install

# Enable Touch ID for sudo (writes /etc/pam.d/sudo_local, needs sudo).
[confirm("Enable Touch ID for sudo? (y/n)")]
_touchid:
    ./bin/install/touchid

# Run a key-only sshd on loopback and publish it to the tailnet, for a shell from the phone with Remote Login off.
[confirm("Start an sshd and publish it to the tailnet? (y/n)")]
_tailnet-ssh:
    ./bin/install/tailnet-ssh

# Apply closest deterministic machine baseline
[group('install')]
exact-apply:
    ./bin/install/exact-apply

# Check machine drift against repo baseline
[group('check')]
exact-check:
    ./bin/exact-check

# Compare the Brewfile with what is installed: missing, extra and outdated
[group('check')]
brew-diff:
    ./bin/brew-diff

# Run system/tooling checks
[group('check')]
doctor:
    ./bin/doctor

# Create install report under .build/reports/
[group('check')]
report:
    ./bin/install-report

# Run pre-commit checks on all files
[group('check')]
pre-commit-run:
    pre-commit run --all-files

# Run strict security audit (fails on non-ignored risky patterns)
[group('security')]
security-strict:
    ./bin/security-audit --strict

# Run CI-equivalent security audit (requires semgrep installed)
[group('security')]
security-ci:
    SECURITY_AUDIT_REQUIRE_SEMGREP=1 ./bin/security-audit --strict

# Generate an `age` key pair and store it in passbox as `age/dotfiles`.
[group('encryption')]
crypto-keygen:
    ./bin/crypto/keygen

# Encrypt one file to `.age` format.
[group('encryption')]
encrypt-file in out:
    ./bin/crypto/encrypt-file "{{ in }}" "{{ out }}"

# Decrypt one `.age` file to plaintext.
[group('encryption')]
decrypt-file in out:
    ./bin/crypto/decrypt-file "{{ in }}" "{{ out }}"

# Archive and encrypt an entire directory.
[group('encryption')]
encrypt-dir src out:
    ./bin/crypto/encrypt-dir "{{ src }}" "{{ out }}"

# Decrypt and extract an encrypted directory archive.
[group('encryption')]
decrypt-dir in out_dir:
    ./bin/crypto/decrypt-dir "{{ in }}" "{{ out_dir }}"

# Encrypt private
[confirm("This may overwrite current encrypted file. Continue? (y/n)")]
[group('encryption')]
encrypt-private:
    ./bin/crypto/encrypt-dir home/.bin private.tar.age

# Decrypt private
[group('encryption')]
decrypt-private:
    #!/usr/bin/env bash
    if [ -f "private.tar.age" ]; then
      ./bin/crypto/decrypt-dir private.tar.age home
    else
      echo "skip: private.tar.age not found"
    fi

# Run mackup backup (copy mode, no symlinks since 0.9.0)
[confirm("Run mackup backup? (y/n)")]
[group('backup')]
backup:
    mackup backup --force

# Restore mackup backup
[confirm("Restore mackup backup? This should be only done on a fresh install. (y/n)")]
[group('backup')]
restore:
    mackup restore

# Dry-run mackup backup to preview changes.
_backup-test args="":
    mackup backup --dry-run {{ args }}

# Dry-run mackup restore to preview changes.
_restore-test args="":
    mackup restore --dry-run {{ args }}

# Run bats tests
_install-test:
    bats tests

# Test install, mackup, options [backup, restore]
[group('check')]
test target args="":
    just _{{ target }}-test {{ args }}  || echo "Invalid test"
