# sinit

One script that sets up a fresh machine the way I like it: zsh as the default
shell with history, completion and a git-aware prompt, plus the command-line
tools I use everywhere.

Supported: macOS, Ubuntu / Debian / Raspberry Pi OS (x86_64 and arm64),
Arch / Omarchy, and Windows through WSL.

## Run it

```sh
curl -fsSLO https://raw.githubusercontent.com/donny-son/sinit/main/sinit.sh
bash sinit.sh
```

It asks for your sudo password once. When it finishes, log out and back in
(or run `exec zsh`), then sign in to the tools that need it:

```sh
gh auth login
sudo tailscale up        # macOS: open the Tailscale app instead
gcloud init
```

## What it installs

| Step | What you get |
|---|---|
| `base` | zsh, git, curl, unzip, ripgrep, build tools |
| `gh` | GitHub CLI |
| `gitui` | terminal UI for git |
| `fzf` | fuzzy finder: `Ctrl-R` searches history, `Ctrl-T` inserts a file path, `Alt-C` changes directory, `**<Tab>` completes |
| `zoxide` | `z foo` jumps to the best-matching directory you have visited, `zi` picks one interactively with fzf |
| `tmux` | terminal multiplexer |
| `neovim` | Neovim, set as `EDITOR` |
| `tailscale` | Tailscale (skipped on WSL: install it on the Windows host) |
| `gcloud` | Google Cloud CLI |
| `uv` | Python package and project manager |
| `node` | nvm and Node.js |
| `plugins` | zsh-autosuggestions, zsh-completions, zsh-syntax-highlighting |
| `zshrc` | a managed block in `~/.zshrc` (see below) |
| `shell` | makes zsh your login shell |

Skip steps by name:

```sh
SINIT_SKIP="gcloud tailscale" bash sinit.sh
```

A failed step is reported at the end and does not stop the others.

## The prompt

```
~/work/sinit main*+ %
```

- the directory, then the git branch
- `*` unstaged changes, `+` staged changes
- `|rebase`, `|merge` and so on while one is in progress
- the `%` turns red when the last command failed
- the hostname is shown first when you are connected over SSH

## tmux by default

Every new terminal or SSH login starts in tmux. It reattaches to a detached
session if there is one, so a dropped SSH connection picks up where it left
off; otherwise it opens a new session. Detaching (`Ctrl-b d`) or exiting closes
the terminal. If tmux cannot start, you get a plain shell.

It stays out of VS Code, Zed, JetBrains and Rex terminals, and `sudo` shells.
When you SSH from inside tmux, the remote tmux is nested: press `Ctrl-b` twice
to reach it.

To turn it off on a machine:

```sh
echo 'SINIT_TMUX=0' >> ~/.zshenv
```

## Your `~/.zshrc`

sinit writes its settings between two markers and leaves the rest of the file
alone:

```sh
# >>> sinit >>>
...
# <<< sinit <<<
```

Each run replaces that block, so put your own settings outside it. Anything
after the block wins, including your own `PROMPT`.

## Versions

Versions are pinned at the top of `sinit.sh` so every machine gets the same
tools:

| Tool | Pinned on |
|---|---|
| nvm, Node.js, zsh plugins | every platform |
| gitui, fzf, zoxide, uv, neovim | Ubuntu / Debian / Raspberry Pi OS |

On macOS and Arch, gitui, fzf, zoxide, uv and neovim come from Homebrew and
pacman, which install their current version. Everything else (gh, tmux, tailscale,
gcloud, the base tools) follows the package manager on every platform.

## Running it again

Safe at any time. A pinned tool is left alone while it reports the pinned
version. To upgrade one, change its version in `sinit.sh` and run the script
again on each machine.

On Arch, each run does a full system upgrade (`pacman -Syu`), because Arch
does not support partial upgrades.
