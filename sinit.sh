#!/usr/bin/env bash
# sinit.sh - set up a fresh machine: zsh (default shell, history, completion),
# a prompt with a git status line, git, gh, gitui, fzf, zoxide, tmux,
# tailscale, neovim, gcloud, uv, nvm + node. Versions are pinned below where the script can pin them.
#
# Supports: macOS, Ubuntu/Debian/Raspberry Pi OS (x86_64 + arm64),
#           Arch/Omarchy, Windows via WSL.
#
# Usage:  bash sinit.sh
#         SINIT_SKIP="gcloud tailscale" bash sinit.sh   # skip steps by name:
#         base gh gitui fzf zoxide tmux neovim tailscale gcloud uv node plugins zshrc shell
#
# Safe to run again: every step is idempotent. A second run changes a pinned
# tool only when its version below has changed.

set -uo pipefail

SINIT_SKIP="${SINIT_SKIP:-}"
PLUGIN_DIR="$HOME/.local/share/zsh/plugins"
GCLOUD_HOME_DIR="$HOME/.local/share/google-cloud-sdk"
NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
FAILED=()
SKIPPED=()

# Pinned versions, so every machine gets the same tools. Bump here, then run again.
# Homebrew and pacman cannot pin: on macOS and Arch, gitui, fzf, zoxide, uv and
# neovim follow the package manager. nvm, node and the zsh plugins are pinned everywhere.
GITUI_VERSION=0.28.1
FZF_VERSION=0.77.0
ZOXIDE_VERSION=0.11.0
UV_VERSION=0.13.17
NEOVIM_VERSION=0.13.0
NVM_VERSION=0.42.0
NODE_VERSION=26.15.0
ZSH_PLUGINS="zsh-users/zsh-autosuggestions@v0.7.1 zsh-users/zsh-completions@0.36.0 zsh-users/zsh-syntax-highlighting@0.8.0"

# ---------------------------------------------------------------- helpers --

if [ -t 1 ]; then B=$'\033[1m'; G=$'\033[32m'; Y=$'\033[33m'; R=$'\033[31m'; N=$'\033[0m'
else B=""; G=""; Y=""; R=""; N=""; fi

info() { printf '%s==>%s %s\n' "$B" "$N" "$*"; }
ok()   { printf '%s ok%s  %s\n' "$G" "$N" "$*"; }
warn() { printf '%swarn%s %s\n' "$Y" "$N" "$*" >&2; }
die()  { printf '%sfail%s %s\n' "$R" "$N" "$*" >&2; exit 1; }
has()  { command -v "$1" >/dev/null 2>&1; }
# is_ver CMD VERSION: true if CMD is installed and reports VERSION.
is_ver() { "$1" --version 2>/dev/null | head -n 1 | grep -qF "$2"; }

# Run one step in a subshell so a failure is reported but does not stop the rest.
step() {
  local name="$1" fn="$2" rc
  case " $SINIT_SKIP " in *" $name "*) SKIPPED+=("$name"); return 0 ;; esac
  info "$name"
  ( set -e; "$fn" ); rc=$?
  if [ "$rc" -eq 0 ]; then ok "$name"; else warn "$name failed (exit $rc)"; FAILED+=("$name"); fi
}

# --------------------------------------------------------------- platform --

OS="$(uname -s)"
ARCH="$(uname -m)"
PM=""
IS_WSL=0

case "$OS" in
  Darwin) PM=brew ;;
  Linux)
    grep -qi microsoft /proc/version 2>/dev/null && IS_WSL=1
    if has apt-get; then PM=apt
    elif has pacman; then PM=pacman
    else die "unsupported Linux: need apt-get or pacman"; fi ;;
  *) die "unsupported OS: $OS (on Windows, run this inside WSL)" ;;
esac

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  if has sudo; then SUDO="sudo"
  elif [ "$PM" != brew ]; then die "not root and sudo is not installed"; fi
fi

apt_install()    { $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$@"; }
pacman_install() { $SUDO pacman -S --needed --noconfirm "$@"; }

# ------------------------------------------------------------------ steps --

setup_pm() {
  case "$PM" in
    brew)
      if ! has brew; then
        NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
      fi ;;
    apt)    $SUDO apt-get update -y ;;
    pacman) $SUDO pacman -Syu --noconfirm ;;  # full upgrade: Arch does not support partial ones
  esac
}

load_brew() {
  local b
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [ -x "$b" ]; then eval "$("$b" shellenv)"; return 0; fi
  done
}

install_base() {
  case "$PM" in
    brew)   brew install zsh git curl unzip ripgrep ;;
    apt)    apt_install zsh git curl wget ca-certificates gnupg tar unzip ripgrep build-essential ;;
    pacman) pacman_install zsh git curl wget tar unzip ripgrep base-devel ;;
  esac
}

install_gh() {
  case "$PM" in
    brew)   brew install gh ;;
    pacman) pacman_install github-cli ;;
    apt)
      local key=/etc/apt/keyrings/githubcli-archive-keyring.gpg
      $SUDO mkdir -p -m 755 /etc/apt/keyrings
      curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | $SUDO tee "$key" >/dev/null
      $SUDO chmod go+r "$key"
      echo "deb [arch=$(dpkg --print-architecture) signed-by=$key] https://cli.github.com/packages stable main" \
        | $SUDO tee /etc/apt/sources.list.d/github-cli.list >/dev/null
      $SUDO apt-get update -y
      apt_install gh ;;
  esac
}

install_gitui() {
  case "$PM" in
    brew)   brew install gitui ;;
    pacman) pacman_install gitui ;;
    apt)
      # Not in the apt repos: use the official static build.
      is_ver gitui "$GITUI_VERSION" && return 0
      local a tmp
      case "$ARCH" in
        x86_64)        a=x86_64 ;;
        aarch64|arm64) a=aarch64 ;;
        armv7l)        a=armv7 ;;
        armv6l)        a=arm ;;
        *)             die "no gitui build for $ARCH" ;;
      esac
      tmp="$(mktemp -d)"
      curl -fsSL "https://github.com/gitui-org/gitui/releases/download/v$GITUI_VERSION/gitui-linux-$a.tar.gz" \
        | tar -xz -C "$tmp"
      "$tmp/gitui" --version >/dev/null
      $SUDO install -m 755 "$tmp/gitui" /usr/local/bin/gitui
      rm -rf "$tmp" ;;
  esac
}

install_fzf() {
  case "$PM" in
    brew)   brew install fzf ;;
    pacman) pacman_install fzf ;;
    apt)
      # apt's fzf can be too old for `fzf --zsh`: use the official static build.
      is_ver fzf "$FZF_VERSION" && return 0
      local a tmp
      case "$ARCH" in
        x86_64)        a=amd64 ;;
        aarch64|arm64) a=arm64 ;;
        armv7l)        a=armv7 ;;
        armv6l)        a=armv6 ;;
        *)             die "no fzf build for $ARCH" ;;
      esac
      tmp="$(mktemp -d)"
      curl -fsSL "https://github.com/junegunn/fzf/releases/download/v$FZF_VERSION/fzf-$FZF_VERSION-linux_$a.tar.gz" \
        | tar -xz -C "$tmp"
      "$tmp/fzf" --version >/dev/null
      $SUDO install -m 755 "$tmp/fzf" /usr/local/bin/fzf
      rm -rf "$tmp" ;;
  esac
}

install_zoxide() {
  case "$PM" in
    brew)   brew install zoxide ;;
    pacman) pacman_install zoxide ;;
    apt)
      # apt's zoxide is old: use the official static build.
      is_ver zoxide "$ZOXIDE_VERSION" && return 0
      local a tmp
      case "$ARCH" in
        x86_64)        a=x86_64-unknown-linux-musl ;;
        aarch64|arm64) a=aarch64-unknown-linux-musl ;;
        armv7l)        a=armv7-unknown-linux-musleabihf ;;
        armv6l)        a=arm-unknown-linux-musleabihf ;;
        *)             die "no zoxide build for $ARCH" ;;
      esac
      tmp="$(mktemp -d)"
      curl -fsSL "https://github.com/ajeetdsouza/zoxide/releases/download/v$ZOXIDE_VERSION/zoxide-$ZOXIDE_VERSION-$a.tar.gz" \
        | tar -xz -C "$tmp"
      "$tmp/zoxide" --version >/dev/null
      $SUDO install -m 755 "$tmp/zoxide" /usr/local/bin/zoxide
      rm -rf "$tmp" ;;
  esac
}

install_tmux() {
  case "$PM" in
    brew)   brew install tmux ;;
    apt)    apt_install tmux ;;
    pacman) pacman_install tmux ;;
  esac
}

install_neovim() {
  case "$PM" in
    brew)   brew install neovim ;;
    pacman) pacman_install neovim ;;
    apt)
      # apt's neovim is usually too old for current plugins; use the official build.
      local a tmp
      case "$ARCH" in
        x86_64)        a=x86_64 ;;
        aarch64|arm64) a=arm64 ;;
        *)             apt_install neovim; return ;;
      esac
      is_ver nvim "v$NEOVIM_VERSION" && return 0
      tmp="$(mktemp -d)"
      if curl -fsSL "https://github.com/neovim/neovim/releases/download/v$NEOVIM_VERSION/nvim-linux-$a.tar.gz" \
           | tar -xz -C "$tmp" && "$tmp/nvim-linux-$a/bin/nvim" --version >/dev/null 2>&1; then
        $SUDO rm -rf /opt/nvim
        $SUDO mv "$tmp/nvim-linux-$a" /opt/nvim
        $SUDO ln -sf /opt/nvim/bin/nvim /usr/local/bin/nvim
      else
        warn "official neovim build unusable here, falling back to apt"
        apt_install neovim
      fi
      rm -rf "$tmp" ;;
  esac
}

install_tailscale() {
  if [ "$IS_WSL" -eq 1 ]; then
    warn "WSL detected: install Tailscale on the Windows host instead (winget install Tailscale.Tailscale)"
    return 0
  fi
  case "$PM" in
    brew)
      if has tailscale || [ -d /Applications/Tailscale.app ]; then return 0; fi
      brew install --cask tailscale-app ;;
    pacman) pacman_install tailscale ;;
    apt)    has tailscale || curl -fsSL https://tailscale.com/install.sh | sh ;;
  esac
  if [ "$PM" != brew ] && [ -d /run/systemd/system ]; then
    $SUDO systemctl enable --now tailscaled
  fi
}

gcloud_tarball() {
  has python3 || die "gcloud installer needs python3"
  curl -fsSL https://sdk.cloud.google.com | bash -s -- --disable-prompts --install-dir="$(dirname "$GCLOUD_HOME_DIR")"
}

install_gcloud() {
  if has gcloud || [ -x "$GCLOUD_HOME_DIR/bin/gcloud" ]; then return 0; fi
  case "$PM" in
    brew) brew install --cask gcloud-cli ;;
    apt)
      local key=/usr/share/keyrings/cloud.google.gpg
      curl -fsSL https://packages.cloud.google.com/apt/doc/apt-key.gpg | $SUDO gpg --dearmor --yes -o "$key"
      echo "deb [signed-by=$key] https://packages.cloud.google.com/apt cloud-sdk main" \
        | $SUDO tee /etc/apt/sources.list.d/google-cloud-sdk.list >/dev/null
      $SUDO apt-get update -y
      apt_install google-cloud-cli ;;
    pacman)
      # Not in the official repos: AUR if a helper exists (Omarchy ships yay), else Google's installer.
      pacman_install python
      if [ "$(id -u)" -ne 0 ] && has yay && yay -S --needed --noconfirm google-cloud-cli; then return 0; fi
      gcloud_tarball ;;
  esac
}

install_uv() {
  case "$PM" in
    brew)   brew install uv ;;
    pacman) pacman_install uv ;;
    apt)
      is_ver "$HOME/.local/bin/uv" "$UV_VERSION" && return 0
      # Installs to ~/.local/bin; PATH is handled by the zshrc block.
      curl -LsSf "https://astral.sh/uv/$UV_VERSION/install.sh" | env UV_NO_MODIFY_PATH=1 sh ;;
  esac
}

install_node() {
  # nvm from git (its documented manual install), at the pinned release tag.
  local tag="v$NVM_VERSION"
  if [ -d "$NVM_DIR/.git" ]; then git -C "$NVM_DIR" fetch --quiet --tags origin
  else git clone --quiet https://github.com/nvm-sh/nvm.git "$NVM_DIR"; fi
  git -C "$NVM_DIR" checkout --quiet "$tag"
  # nvm.sh is not written for `set -eu`, so check results by hand.
  set +eu
  export NVM_DIR
  # shellcheck disable=SC1091
  . "$NVM_DIR/nvm.sh" || exit 1
  nvm install "$NODE_VERSION" || exit 1
  nvm alias default "$NODE_VERSION" >/dev/null || exit 1
  echo "nvm $tag, node $(node --version)"
}

install_zsh_plugins() {
  local spec repo tag dir
  mkdir -p "$PLUGIN_DIR"
  for spec in $ZSH_PLUGINS; do
    repo="${spec%@*}" tag="${spec#*@}" dir="$PLUGIN_DIR/${repo#*/}"
    [ -d "$dir/.git" ] || git init --quiet "$dir"
    git -C "$dir" fetch --quiet --depth 1 "https://github.com/$repo.git" "refs/tags/$tag:refs/tags/$tag"
    git -C "$dir" checkout --quiet "$tag"
  done
}

write_zshrc() {
  local rc="$HOME/.zshrc" begin="# >>> sinit >>>" end="# <<< sinit <<<" tmp
  tmp="$(mktemp)"
  # Drop any previous sinit block, keep everything else the user has.
  if [ -f "$rc" ]; then
    awk -v b="$begin" -v e="$end" '$0==b{skip=1} !skip{print} $0==e{skip=0}' "$rc" > "$tmp"
  fi
  cat >> "$tmp" <<'ZSHRC'
# >>> sinit >>>
# Managed by sinit.sh - edits inside this block are overwritten on the next run.

# Homebrew (macOS)
for _b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
  [[ -x $_b ]] && { eval "$($_b shellenv)"; break; }
done
unset _b

# User-local binaries (uv, uvx, ...)
[[ -d $HOME/.local/bin ]] && path=("$HOME/.local/bin" $path)
typeset -U path

# Start in tmux: reattach to a detached session, or open a new one. Leaving tmux
# closes the terminal; if tmux fails, carry on in a plain shell. Not in editor or Rex
# terminals, under sudo, or for `zsh -ic`. Opt out: SINIT_TMUX=0 in ~/.zshenv.
if [[ ${SINIT_TMUX:-1} != 0 && -o interactive && -t 0 && -t 1 && -z $ZSH_EXECUTION_STRING &&
      -z $TMUX && -z $SUDO_USER && -z $REX_BLOCK && $TERM != dumb &&
      $TERM_PROGRAM != (vscode|zed) && $TERMINAL_EMULATOR != JetBrains* ]] &&
   command -v tmux >/dev/null; then
  _s="$(tmux list-sessions -F '#{session_attached} #{session_id}' 2>/dev/null | awk '$1==0{print $2; exit}')"
  if [[ -n $_s ]]; then tmux attach-session -t "$_s" && exit
  else SHELL="$(command -v zsh)" tmux new-session && exit; fi
  unset _s
fi

# History
HISTFILE="$HOME/.zsh_history"
HISTSIZE=100000
SAVEHIST=100000
setopt SHARE_HISTORY EXTENDED_HISTORY HIST_IGNORE_ALL_DUPS HIST_IGNORE_SPACE \
       HIST_REDUCE_BLANKS HIST_VERIFY

# Up/Down search history by what is already typed
autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
zle -N up-line-or-beginning-search
zle -N down-line-or-beginning-search
bindkey '^[[A' up-line-or-beginning-search
bindkey '^[OA' up-line-or-beginning-search
bindkey '^[[B' down-line-or-beginning-search
bindkey '^[OB' down-line-or-beginning-search

# Tab completion
_sinit_plugins="$HOME/.local/share/zsh/plugins"
fpath=("$_sinit_plugins/zsh-completions/src" $fpath)
autoload -Uz compinit && compinit -i
zstyle ':completion:*' menu select
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*'
zstyle ':completion:*' list-colors ''
setopt AUTO_CD COMPLETE_IN_WORD

# Prompt with a git status line: dir, branch, * unstaged, + staged, |action (rebase, merge, ...)
autoload -Uz vcs_info add-zsh-hook
zstyle ':vcs_info:*' enable git
zstyle ':vcs_info:git:*' check-for-changes true
zstyle ':vcs_info:git:*' unstagedstr '*'
zstyle ':vcs_info:git:*' stagedstr '+'
zstyle ':vcs_info:git:*' formats ' %F{magenta}%b%F{yellow}%u%c%f'
zstyle ':vcs_info:git:*' actionformats ' %F{magenta}%b%F{red}|%a%F{yellow}%u%c%f'
add-zsh-hook precmd vcs_info
setopt PROMPT_SUBST
PROMPT='%F{blue}%~%f${vcs_info_msg_0_} %(?.%F{green}.%F{red})%#%f '
[[ -n $SSH_CONNECTION ]] && PROMPT="%F{cyan}%m%f $PROMPT"

# gcloud (PATH for the home install, completion for all)
for _g in "$HOME/.local/share/google-cloud-sdk" "${HOMEBREW_PREFIX:-/nonexistent}/share/google-cloud-sdk" \
          /usr/share/google-cloud-sdk /usr/lib/google-cloud-sdk /opt/google-cloud-cli; do
  if [[ -r $_g/completion.zsh.inc ]]; then
    [[ $_g == $HOME/* && -r $_g/path.zsh.inc ]] && source "$_g/path.zsh.inc"
    source "$_g/completion.zsh.inc"
    break
  fi
done
unset _g

# uv
command -v uv >/dev/null && eval "$(uv generate-shell-completion zsh)"

# fzf: Ctrl-R searches history, Ctrl-T inserts a file path, Alt-C changes directory,
# `**<Tab>` completes fuzzily
command -v fzf >/dev/null && eval "$(fzf --zsh)"

# zoxide: `z foo` jumps to the best-matching visited dir, `zi` picks interactively (with fzf)
command -v zoxide >/dev/null && eval "$(zoxide init zsh)"

# nvm + node (default alias: the version sinit pinned)
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
[[ -s $NVM_DIR/nvm.sh ]] && source "$NVM_DIR/nvm.sh"
[[ -s $NVM_DIR/bash_completion ]] && source "$NVM_DIR/bash_completion"

command -v nvim >/dev/null && export EDITOR=nvim VISUAL=nvim

# History suggestions as you type (accept with Right arrow), then highlighting (must be last)
[[ -r $_sinit_plugins/zsh-autosuggestions/zsh-autosuggestions.zsh ]] &&
  source "$_sinit_plugins/zsh-autosuggestions/zsh-autosuggestions.zsh"
[[ -r $_sinit_plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ]] &&
  source "$_sinit_plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
unset _sinit_plugins
# <<< sinit <<<
ZSHRC
  # cat (not mv) so a symlinked ~/.zshrc keeps pointing at its dotfiles repo.
  cat "$tmp" > "$rc"
  rm -f "$tmp"
}

set_default_shell() {
  local zsh_path user current
  zsh_path="$(command -v zsh)"
  user="$(id -un)"
  if [ "$OS" = Darwin ]; then
    current="$(dscl . -read "/Users/$user" UserShell 2>/dev/null | awk '{print $2}')"
  else
    current="$(getent passwd "$user" | cut -d: -f7)"
  fi
  [ "$current" = "$zsh_path" ] && return 0
  grep -qxF "$zsh_path" /etc/shells || echo "$zsh_path" | $SUDO tee -a /etc/shells >/dev/null
  $SUDO chsh -s "$zsh_path" "$user"
}

# ------------------------------------------------------------------- main --

info "sinit: $OS $ARCH via $PM$([ "$IS_WSL" -eq 1 ] && echo ' (WSL)')"
[ -n "$SUDO" ] && { sudo -v || die "sudo authentication failed"; }

step pm setup_pm
[ "${#FAILED[@]}" -eq 0 ] || die "package manager setup failed, nothing else can run"
[ "$PM" = brew ] && { load_brew; has brew || die "Homebrew is not available"; }

step base      install_base
step gh        install_gh
step gitui     install_gitui
step fzf       install_fzf
step zoxide    install_zoxide
step tmux      install_tmux
step neovim    install_neovim
step tailscale install_tailscale
step gcloud    install_gcloud
step uv        install_uv
step node      install_node
step plugins   install_zsh_plugins
step zshrc     write_zshrc
step shell     set_default_shell

echo
[ "${#SKIPPED[@]}" -gt 0 ] && info "skipped: ${SKIPPED[*]}"
if [ "${#FAILED[@]}" -gt 0 ]; then
  warn "failed steps: ${FAILED[*]} - fix and run again (finished steps are skipped quickly)"
  exit 1
fi
ok "all done. Log out and back in (or run: exec zsh), then:"
cat <<'NEXT'
     gh auth login
     sudo tailscale up        # macOS: open the Tailscale app instead
     gcloud init
NEXT
