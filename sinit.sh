#!/usr/bin/env bash
# sinit.sh - set up a fresh machine: zsh (default shell, history, completion),
# git, gh, tailscale, neovim, gcloud, uv, nvm + node (stable).
#
# Supports: macOS, Ubuntu/Debian/Raspberry Pi OS (x86_64 + arm64),
#           Arch/Omarchy, Windows via WSL.
#
# Usage:  bash sinit.sh
#         SINIT_SKIP="gcloud tailscale" bash sinit.sh   # skip steps by name:
#         base gh neovim tailscale gcloud uv node plugins zshrc shell
#
# Safe to run again: every step is idempotent.

set -uo pipefail

SINIT_SKIP="${SINIT_SKIP:-}"
PLUGIN_DIR="$HOME/.local/share/zsh/plugins"
GCLOUD_HOME_DIR="$HOME/.local/share/google-cloud-sdk"
NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
FAILED=()
SKIPPED=()

# ---------------------------------------------------------------- helpers --

if [ -t 1 ]; then B=$'\033[1m'; G=$'\033[32m'; Y=$'\033[33m'; R=$'\033[31m'; N=$'\033[0m'
else B=""; G=""; Y=""; R=""; N=""; fi

info() { printf '%s==>%s %s\n' "$B" "$N" "$*"; }
ok()   { printf '%s ok%s  %s\n' "$G" "$N" "$*"; }
warn() { printf '%swarn%s %s\n' "$Y" "$N" "$*" >&2; }
die()  { printf '%sfail%s %s\n' "$R" "$N" "$*" >&2; exit 1; }
has()  { command -v "$1" >/dev/null 2>&1; }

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
      tmp="$(mktemp -d)"
      if curl -fsSL "https://github.com/neovim/neovim/releases/latest/download/nvim-linux-$a.tar.gz" \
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
      if has uv || [ -x "$HOME/.local/bin/uv" ]; then return 0; fi
      # Installs to ~/.local/bin; PATH is handled by the zshrc block.
      curl -LsSf https://astral.sh/uv/install.sh | env UV_NO_MODIFY_PATH=1 sh ;;
  esac
}

install_node() {
  # nvm from git (its documented manual install), pinned to the newest release tag.
  local tag
  if [ -d "$NVM_DIR/.git" ]; then git -C "$NVM_DIR" fetch --quiet --tags origin
  else git clone --quiet https://github.com/nvm-sh/nvm.git "$NVM_DIR"; fi
  tag="$(git -C "$NVM_DIR" describe --abbrev=0 --tags --match 'v[0-9]*' "$(git -C "$NVM_DIR" rev-list --tags --max-count=1)")"
  git -C "$NVM_DIR" checkout --quiet "$tag"
  # nvm.sh is not written for `set -eu`, so check results by hand.
  set +eu
  export NVM_DIR
  # shellcheck disable=SC1091
  . "$NVM_DIR/nvm.sh" || exit 1
  nvm install stable || exit 1
  nvm alias default stable >/dev/null || exit 1
  echo "nvm $tag, node $(node --version)"
}

install_zsh_plugins() {
  local repo dir
  mkdir -p "$PLUGIN_DIR"
  for repo in zsh-users/zsh-autosuggestions zsh-users/zsh-completions zsh-users/zsh-syntax-highlighting; do
    dir="$PLUGIN_DIR/${repo#*/}"
    if [ -d "$dir/.git" ]; then git -C "$dir" pull --quiet --ff-only || true
    else git clone --quiet --depth 1 "https://github.com/$repo.git" "$dir"; fi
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

# nvm + node (default alias: stable)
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
