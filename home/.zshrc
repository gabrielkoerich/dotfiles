# Path to your oh-my-zsh configuration.
ZSH=$HOME/.oh-my-zsh

# Set name of the theme to load.
# Look in ~/.oh-my-zsh/themes/
ZSH_THEME="jcl"

# Set to this to use case-sensitive completion
# CASE_SENSITIVE="true"

# Uncomment this to disable bi-weekly auto-update checks
# DISABLE_AUTO_UPDATE="true"

# Uncomment to change how often before auto-updates occur? (in days)
# export UPDATE_ZSH_DAYS=13

# Uncomment following line if you want to disable colors in ls
# DISABLE_LS_COLORS="true"

# Uncomment following line if you want to disable autosetting terminal title.
DISABLE_AUTO_TITLE="true"

# Uncomment following line if you want to disable command autocorrection
# DISABLE_CORRECTION="true"

# Uncomment following line if you want red dots to be displayed while waiting for completion
COMPLETION_WAITING_DOTS="true"

# Uncomment following line if you want to disable marking untracked files under
# VCS as dirty. This makes repository status check for large repositories much,
# much faster.
# DISABLE_UNTRACKED_FILES_DIRTY="true"

# Uncomment following line if you want to  shown in the command execution time stamp
# in the history command output. The optional three formats: "mm/dd/yyyy"|"dd.mm.yyyy"|
# yyyy-mm-dd
HIST_STAMPS="yyyy-mm-dd"

# Keep only the first copy of each PATH entry, a nested shell adds .path again on top of the inherited one
typeset -U path PATH

# Sets HOMEBREW_PREFIX, which fpath below needs before oh-my-zsh runs compinit
eval "$(/opt/homebrew/bin/brew shellenv)"

fpath=($HOMEBREW_PREFIX/share/zsh/site-functions $HOME/.orbstack/shell/completions/zsh $fpath)

# Which plugins would you like to load? (plugins can be found in ~/.oh-my-zsh/plugins/*)
# Custom plugins may be added to ~/.oh-my-zsh/custom/plugins/
# Example format: plugins=(rails git textmate ruby lighthouse)
plugins=(
    git
    macos
    command-time
    z
)

source $ZSH/oh-my-zsh.sh

# Over ssh, title the pane user@host: dir so the local tmux sidebar can name it
if [[ -n $SSH_CONNECTION ]]; then
  _ssh_title() { print -Pn "\e]2;%n@%m: %~\a" }
  autoload -Uz add-zsh-hook
  add-zsh-hook precmd _ssh_title
fi

# Touch ID for sudo
# From: https://news.ycombinator.com/item?id=26304832
# https://gist.github.com/windyinsc/26aaa8783c7734529998062a11d80b96
# https://sixcolors.com/post/2023/08/in-macos-sonoma-touch-id-for-sudo-can-survive-updates/
function sudo() {
    unset -f sudo
    if [[ "$(uname)" == 'Darwin' ]] && ! grep 'pam_tid.so' /etc/pam.d/sudo --silent; then
        sudo sed -i -e '1s;^;auth       sufficient     pam_tid.so\n;' /etc/pam.d/sudo
    fi
    sudo "$@"
}

# NVM, before the dotfiles below, so .path puts ~/.bin ahead of the folder nvm adds
export NVM_DIR="$HOME/.nvm"
[ -s "/opt/homebrew/opt/nvm/nvm.sh" ] && . "/opt/homebrew/opt/nvm/nvm.sh"
[ -s "/opt/homebrew/opt/nvm/etc/bash_completion.d/nvm" ] && . "/opt/homebrew/opt/nvm/etc/bash_completion.d/nvm"

# Load the shell dotfiles, and then some:
# * ~/.path can be used to extend `$PATH`.
# * ~/.extra can be used for other settings you don’t want to commit.
for file in ~/.{path,exports,aliases,functions,extra,private,llm}; do
    [ -r "$file" ] && [ -f "$file" ] && source "$file";
done;
unset file;

# # Preferred editor for local and remote sessions
# if [[ -n $SSH_CONNECTION ]]; then
#   export EDITOR='vim'
# else
#   export EDITOR='nvim'
# fi

# Compilation flags
# export ARCHFLAGS="-arch x86_64"
# set +H
# set +o histexpand
# set histchars = ''
# histchars=""
# unsetopt banghist

# bun completions
[ -s "$HOME/.bun/_bun" ] && source "$HOME/.bun/_bun"
